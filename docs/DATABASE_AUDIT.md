# Database Audit (2026-12-24)

Technology: PostgreSQL 17 (Docker image `postgres:17-alpine`), accessed with `pg`. Verified from `docker-compose.yml`, `server/admin/database.js`, `server/admin/001_admin_foundation.sql` and `\dt` against the running container.

## Existing schema

| Table | Purpose | Constraints and indexes |
|---|---|---|
| `schema_migrations` | Applied migration names | |
| `admin_users` | Administrators | unique lowercase email; role CHECK; password hash (scrypt); MFA secret encrypted (`bytea`); lockout fields |
| `admin_sessions` | Cookie sessions | token and CSRF stored as hashes; FK to admin with cascade; expiry CHECK; indexes |
| `admin_mfa_challenges` | One-time MFA challenges | FK; attempts CHECK 0 to 5; consumed marker |
| `admin_auth_throttles` | Login throttling | keyed by hash |
| `skills` | Catalog (id, 5-language names as JSON, category, order, active, mobile_supported) | id and category CHECK patterns; catalog index |
| `admin_audit_events` | Audit trail | append-only trigger rejects UPDATE and DELETE; FK to admin `ON DELETE SET NULL`; indexes |

Seed: 14 default skills. Current row counts in the dev volume: 1 admin (demo), 14 skills.

## Not present (no persistent store)

Users, workers, businesses, worker skills, plans, subscriptions, payments, contact events, job requests, privacy/consent records, deletion requests, app configuration. The mobile server keeps workers, requests, subscriptions and purchases in memory, so all of it is lost on restart. The audit requests (subscription, payment and contact-access records) therefore have nothing to inspect. Severity Critical; effort XL; depends on the B1 data model.

## Findings

| # | Finding | Severity | Files | Fix | Effort |
|---|---|---|---|---|---|
| D1 | No mobile data model (see above) | Critical | `server/server.js` | Migration `002` with FKs, unique phone, partial indexes, geo index (PostGIS or earthdistance, or bounding-box + btree) | XL |
| D2 | Migrations are tracked per file and run in a transaction, but without a lock; two API instances starting together can race on an unapplied migration | Medium | `admin/migrate.js` | Add `pg_advisory_lock` around the loop; keep migrations additive | S |
| D3 | No backup or restore process | High | `docker-compose.yml` | RDS automated backups + snapshot policy; document `pg_dump` for local | S |
| D4 | Dev DB password is in compose and `.env.example` | Low (dev only) | `docker-compose.yml`, `server/.env.example` | Production secrets from Secrets Manager; never reuse | S |
| D5 | Production requires TLS (`rejectUnauthorized: true`), good, but no CA bundle option for RDS | Low | `admin/database.js` | Support `DATABASE_SSL_CA` | S |
| D6 | Audit events can retain actor email after admin deletion (by design) | Info | `001_admin_foundation.sql` | Document retention policy | S |
| D7 | Sensitive data: MFA secrets are encrypted at rest with `ADMIN_ENCRYPTION_KEY`; passwords hashed; session tokens hashed. Worker phone numbers will need encryption or at least strict access control once stored. | Medium (future) | | Decide field-level encryption for phone numbers | M |

## Data integrity checks performed

- `\dt` shows all seven tables after migration in a fresh volume.
- DB integration test inserts, updates and audits skills and verifies the mobile catalog in a throwaway database `kaamnow_test`.

## Safety notes

No destructive migration exists. Do not run `docker compose down -v`, which deletes the database volume `own_app_kaamnow_postgres`. Earlier development used a separate volume `server_kaamnow_postgres` from `server/docker-compose.yml`; it is not used by the root compose file.
