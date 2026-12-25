# MongoDB as the primary database

Status: implemented and verified on the local Docker stack. Not deployed anywhere else. See "What is not done" before relying on this for production.

Both clients (Flutter and the Angular admin) talk only to the Node API. Only the API has MongoDB credentials.

```mermaid
flowchart LR
  F[Flutter app] -->|HTTPS /auth /workers /subscription ...| API
  A[Angular admin] -->|/api/admin/v1 via nginx| API
  API[Node API] -->|MONGODB_URI, app role| M[(MongoDB 7 replica set rs0)]
  API -->|MEDIA_DIR| S[(Object storage: disk volume today)]
  P[(PostgreSQL 17, legacy, read-only source and rollback copy)] -.->|migration/pg-to-mongo.js| M
```

## 1. Audit of the previous state

- Primary store was PostgreSQL 17 (`pg`), reached only through the Node API. No MongoDB existed anywhere.
- Images (profile photos, skill images) were `bytea` columns in PostgreSQL.
- Legacy tables: `admin_users`, `admin_sessions`, `admin_mfa_challenges`, `admin_auth_throttles`, `admin_audit_events`, `skills`, `skill_images`, `subscription_plans`, `mobile_users`, `mobile_otp_challenges`, `mobile_sessions`, `workers`, `worker_skills`, `businesses`, `purchases`, `subscriptions`, `contact_events`, `account_deletions`, `mobile_photos`. The SQL is kept in `server/legacy-pg/`.
- The HTTP API contract (paths, request and response bodies, photo URLs `/photos/<id>`) is unchanged. Flutter and Angular code was not modified for this migration.

## 2. Architecture decisions

| Topic | Decision |
|---|---|
| Server | `mongo:7`, single-node replica set `rs0` (required for transactions), authentication on, keyfile, not published to the host. `mongo:8` could not start on this Docker VM kernel, so 7 is used. |
| Driver | `mongodb@6.22.0` in the Node API only. |
| Accounts | Root `zludo_root` is used only by the one-shot `mongo-init` service and backups. The API uses `zludo_app` with custom role `zludoApp`: read/write on the application collections, **no update or delete on `admin_audit_events`**, no admin commands. |
| Ids | Preserved. uuids stay strings. Numeric worker, subscription and audit ids keep their values; new ones come from an atomic `counters` document. |
| Worker skills | Embedded as `workers.skills[]` (ids), indexed. |
| Location | GeoJSON `location` (`[lng, lat]`) with a `2dsphere` index. `$geoNear` distances are rescaled so results match the previous 6371 km formula (tested against the haversine value). |
| Money and limits | Purchases are idempotent (unique `(business_id, idempotency_key)`, unique `store_transaction_id`). Activation, contact counting and limit checks run in transactions; `subscriptions.contacted_count` is incremented atomically with the limit check; a per-business lock document serializes activations. Entitlements are checked server-side only. |
| Images | Bytes live in object storage; MongoDB keeps a `media_assets` reference. Today the storage driver is a disk volume (`MEDIA_DIR`, compose volume `zludo_media`). The driver has three methods (`put`, `get`, `remove`); an S3 driver is not written yet. |
| Validation | Strict `$jsonSchema` validators on every collection (action `error`), applied idempotently on startup by `ensureSchema`. |

## 3. Collections and indexes

Source of truth: `server/mongo/schema.js` (collections, validators, indexes). `mongo/init.js` lists the same collections for the role; keep the two in sync.

| Collection | Purpose | Notable indexes |
|---|---|---|
| `counters` | numeric id sequences and activation locks | `_id` |
| `admin_users` | admins, hashed password, encrypted MFA secret | unique `email` |
| `admin_sessions`, `admin_mfa_challenges`, `admin_auth_throttles` | admin auth state | `admin_id`, `expires_at` |
| `admin_audit_events` | append-only audit log | `occurred_at`, `(target_type, target_id, occurred_at)` |
| `skills` | catalogue with names per language, `image_asset_id` | `(is_active, mobile_supported, display_order, _id)` |
| `subscription_plans` | plans | `(is_active, display_order, _id)` |
| `mobile_users` | worker and business accounts | unique partial `phone` (absent after deletion), `(role, status)` |
| `mobile_otp_challenges`, `mobile_sessions` | sign-in codes, hashed session tokens | unique `access_hash`, `refresh_hash`, partial `reauth_hash` |
| `workers` | profile, availability, `skills[]`, `location` | `2dsphere location`, `skills`, unique `user_id` |
| `businesses` | business profile (`_id` = user id) | |
| `purchases`, `subscriptions`, `contact_events` | payments, entitlements, unlocked contacts | unique idempotency, store transaction, purchase, `(subscription_id, worker_id)` |
| `account_deletions` | deletion records | `user_id` |
| `media_assets` | image references | unique `(owner_type, owner_id)` |
| `migration_runs` | migration history | |

## 4. Migration

Script: `server/migration/pg-to-mongo.js` (`npm run migrate:pg-to-mongo` inside the api container).

- `--dry-run` reads PostgreSQL and prints counts; writes nothing.
- Default: apply schema, copy, seed any missing reference data, then validate. `--validate` validates only. `--report <file>` saves the JSON report.
- PostgreSQL is only read. Nothing is deleted or changed there.
- Writes are insert-if-missing: a document that already exists in MongoDB is skipped, never overwritten, so re-running is safe, including after cutover.
- Preserved: all ids, photo ids (existing `/photos/<id>` links keep working), logged-in sessions that are still valid, admin accounts, MFA secrets, audit history.
- Not copied on purpose: sign-in codes, MFA challenges, admin lockout counters, expired or revoked sessions.
- Images are copied to object storage and referenced from `media_assets`.
- Counters are raised to at least the largest imported id.

Local run (2026-12-25 on the dev stack): `docs/migration-reports/dev-migration-report.json`.

## 5. Data validation report (local dev data)

Validation compares every source row with its MongoDB document field by field (not only counts), checks relationships, image bytes and counters. The dev run passed 41 of 41 checks: values identical for 14 collections, matching counts, 0 orphans in 8 relationship checks plus worker skills existing in `skills`, 1 image byte-identical in storage, counters at or above the maximum source id (workers, subscriptions, audit events).

Source rows: 1 admin, 14 skills, 3 plans, 7 users, 6 workers, 1 business, 0 purchases, 0 subscriptions, 3 audit events, 1 photo, 1 live mobile session, 1 live admin session. **This is a small development data set; it says nothing about production volume.**

An automated test (`server/migration/pg-to-mongo.test.js`) repeats this on fixtures: copy, validate, ids, images, search distance parity, second run inserts nothing and does not overwrite changed MongoDB data.

## 6. Security verification

Verified:
- No MongoDB credential in Flutter or Angular source (search found no "mongo" in `my_app/lib` or `admin-web/src`).
- The only file containing a `mongodb://` string is `docker-compose.yml`, and it holds a `${MONGO_APP_PASSWORD}` reference, not the value. Passwords are in `.env`, which is git-ignored; `backups/` is git-ignored too.
- MongoDB and PostgreSQL ports are not published to the host. Only the API (127.0.0.1:8080) and admin web (127.0.0.1:8081) are.
- Authentication is on; the API never uses the root account.
- The application role cannot update or delete audit events (tested: both operations are rejected with "not authorized").
- Existing server checks pass on MongoDB: admin MFA, CSRF, origin, RBAC, blocked accounts end sessions, one-time code lockout, refresh-token replay detection, photo content sniffing and size limits.

Not done or not verified:
- TLS to MongoDB. Dev compose runs without TLS inside the compose network. Production must use `tls=true` and a managed or hardened deployment.
- Encryption at rest, network policy, key rotation: deployment concerns, not implemented here.
- Field-level encryption beyond the existing admin MFA secret encryption.

## 7. Performance

`server/migration/benchmark-search.js` on a disposable database, 50,000 synthetic workers spread over south India, 300 real store queries (radius 25 km, page of 20), on a laptop Docker VM:

| p50 | p95 | p99 | max |
|---|---|---|---|
| 1.0 ms | 2.2 ms | 2.8 ms | 4.9 ms |

The plan uses the `2dsphere` index (195 documents and 166 keys examined). Raw output: `docs/migration-reports/search-benchmark.json`. Single client, no concurrency, no network: this shows the index is used, not production capacity.

## 8. Backup and recovery

- `scripts/backup.sh` writes `backups/<UTC time>/` with `postgres.dump`, `mongo.archive.gz`, `media.tar.gz` and `SHA256SUMS`.
- `scripts/restore-mongo.sh <archive> <target-db> RESTORE` restores into a named database (drops that database first, so it needs the confirmation word).
- Verified: a post-migration backup restored into a scratch database with identical counts (8 users, 6 workers, 14 skills, 3 audit events, 1 media asset), then the scratch database was dropped.
- Not verified: restore of the media archive, point-in-time recovery, scheduled backups, off-machine copies. A production setup needs managed backups with retention and regular restore drills.

## 9. Cutover and rollback plan

Cutover (controlled, not zero-downtime; no zero-downtime claim is made):
1. `scripts/backup.sh`.
2. Stop writes (stop the old API).
3. `node migration/pg-to-mongo.js --dry-run`, then the real run; it must end with every check PASS.
4. Start the new API image against MongoDB; smoke test sign-in, search, subscription, admin login.
5. Keep PostgreSQL untouched and running read-only for the observation period.

Rollback:
- Before new writes matter: stop the new API, start the previous API image (git revision before this change) with `DATABASE_URL`. PostgreSQL still holds all pre-cutover data.
- After users have written data to MongoDB, rollback loses that data unless it is copied back. **A MongoDB-to-PostgreSQL reverse copy is not built.** Decide the observation window with that in mind, or build the reverse copy before production cutover.
- `server/legacy-pg/` and `server/mobile/store-pg.js` are the retained legacy code.

## 10. Functionality test report

Verified by running:
- Server suite in the container against real MongoDB: 28 of 28 pass (admin auth/MFA/RBAC/skills/audit/skill images, admin records and plans, account lifecycle including photos and deletion, mobile sign-in, search, subscriptions, contact limits with concurrency, store transaction uniqueness, session rotation and replay, migration).
- Live smoke on the rebuilt stack: readiness, admin login lookup of the migrated admin (wrong password gives 401), phone sign-in with the console provider, nearby worker search returning the migrated workers, skills list.

Client regression after the migration: Flutter `analyze` clean and 327 of 327 tests pass; Angular 13 of 13 tests pass. These tests use fakes or the in-process server, not the live MongoDB stack.

Not run: the emulator or device flow against the MongoDB stack, the admin web UI in a browser (no browser tool available), a full admin login with the real admin password and MFA.

## 11. What is not done

- S3-compatible object storage driver; production still needs one.
- TLS to MongoDB, production sizing, managed replica set, scheduled backups.
- Reverse (MongoDB to PostgreSQL) copy.
- The enterprise configuration brief (languages and translations collections, app configuration, announcements, privacy requests, payment event log) was never built in either database.
- Real payment provider and store billing verification: unchanged, still disabled or fake.
- Production data volume migration test.
