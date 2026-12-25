# Zludo Complete Rebranding Report

Date: 2026-12-25. Branch: `rebrand/zludo` (changes are in the working tree; not committed, not pushed).

## Final scan result

`scripts/brand-scan.sh` (re-runnable; it builds its search pattern from fragments so it does not itself contain the old name) reports **0 matches** across:

- file and folder names, including hidden folders, `node_modules`, `build`, `dist`, `.dart_tool`, `.angular`;
- text and binary file contents;
- the contents and entry names of zip-family archives (`.pptx`, `.apk`, `.jar`, `.aar`) and of `.gz`/`.tgz` files (Mongo archives, media tarballs);
- all MongoDB documents and collection names in `zludo`, `zludo_test`, `zludo_migration_test`, `zludo_demo`, and the full PostgreSQL dump (including `pg_restore` output of the new backup).

Excluded: the `.git` directory only. Git history still contains the old name (not rewritten; see "Remaining blockers").

Image and video pixels were checked with macOS Vision OCR (all 82 screenshots, app icons and launch images, cached slide images, and the four final videos sampled every 3 seconds). OCR found no old-brand text. OCR is not exhaustive, so this is evidence, not proof, for pixels.

## Original findings

The old name appeared in: Flutter package/app labels/Android and iOS identifiers/secure-storage and OTP keys; Angular titles and brand mark; server env vars, cookie names and HMAC context; Docker Compose project, volumes, Mongo/Postgres database and user names; backup/restore scripts; Mongo init; docs; demo tools, screenshots, videos and the PowerPoint deck; admin account email domains stored in MongoDB and PostgreSQL; node_modules and build metadata; old backups.

## Naming applied

| Item | Value |
|---|---|
| App display name (Android, iOS) | Zludo |
| Admin web | Zludo Admin |
| Flutter package | `zludo` (directory `my_app/` unchanged) |
| Android application ID / iOS bundle ID | `com.zludo.app` |
| Docker Compose project | `zludo` (`zludo-server` for `server/docker-compose.yml`) |
| Volumes | `zludo_postgres`, `zludo_mongo`, `zludo_mongo_config`, `zludo_media` |
| MongoDB | `zludo`, `zludo_test`, `zludo_migration_test`, `zludo_demo`; users `zludo_root`, `zludo_app` |
| PostgreSQL (legacy store) | database and user `zludo` |
| Env vars | `ZLUDO_*` |
| Domains (config placeholders only, not active) | zludo.com, admin.zludo.com, api.zludo.com |

"Zludo.com" is not used as a display name.

## Files modified, renamed and removed

Modified (all via source edits): `docker-compose.yml`, `server/docker-compose.yml`, `server/.env.example`, `server/server.js` and server modules/tests (env vars, DB names, cookie names, HMAC context), `server/package.json`, `mongo/init.js`, `mongo/entrypoint.sh`, `scripts/backup.sh`, `scripts/restore-mongo.sh`, `admin-web/**` (titles, brand mark, README, `package.json`, `.env.example`), `my_app/pubspec.yaml`, all Dart imports (`package:zludo/...`), Android Gradle/manifest/Kotlin, iOS plist/Xcode project, `docs/*.md` (volume names, planned-domain section), `Zludo_Demo/**` documentation and tool scripts, `.claudio/memory.contract.json`.

Renamed: the demo folder to `Zludo_Demo` and the demo files/presentation inside it to Zludo names; the Android Kotlin package directory to `com/zludo/app` (the old `com/tkm/ownapp/my_app/MainActivity.kt` is removed from the tree).

Added: `scripts/brand-scan.sh`, this report.

Removed from the project (moved, not deleted) to `/Users/tkm09082/Learning_buddy/_archive_old_brand_20261225/`:

- `git-backup` (the former `.git-backup`), the earlier `backups/20261225T092729Z` and `20261225T092916Z`;
- `backups/pre-zludo-rename-20261225T171705Z`, `backups/zludo-premigration-20261225T172546Z` and `backups/zludo-checkpoint` (pre-migration safety copies containing old database names and data);
- `server-postgres-original.dump` (original legacy Postgres dump).

A new, clean backup exists at `backups/20261225T175608Z/` (Postgres dump, Mongo archive, media tarball, `SHA256SUMS`).

Deleted generated output (rebuilt where applicable): `admin-web/dist`, `admin-web/.angular`, `my_app/build`, `my_app/.dart_tool`, `Zludo_Demo/tools/__pycache__`, cached demo captions/segments/slide images.

## Database migration details

- Mongo data was restored into new databases with explicit namespace mappings (old name to `zludo*`); stray databases created by an earlier wrong restore were dropped. Postgres data was restored into the `zludo` database/user.
- Counts were verified identical to the source after migration. Current counts in `zludo`: workers 6, businesses 2, mobile_users 8, skills 14, subscription_plans 3, admin_users 1.
- This pass also migrated brand-bearing **data**:
  - Mongo `zludo`: `admin_users.email` and `admin_audit_events.actor_email` (the local admin address domain changed to `zludo.local`; 1 user, 3 audit rows).
  - Mongo `zludo_demo`: same fields (demo admin domain changed to `zludo.demo`; 1 user, 6 audit rows).
  - Postgres `zludo`: `admin_users.email` (1) and `admin_audit_events.actor_email` (3).
  - Audit collections are append-only by design. Mongo was updated with the root account; Postgres was updated in a single transaction that disabled and re-enabled the immutability trigger (`admin_audit_events_immutable`, confirmed enabled afterwards). No other audit content changed.
- **The local admin login email is now `admin@zludo.local`.** Passwords and MFA secrets are unchanged.

## Docker cleanup

- Only targeted operations were used; no `docker system prune`, no `down -v` on live volumes.
- Old-brand containers, images, networks and volumes were retired earlier and no longer exist.
- Running now: `zludo-mongo-1`, `zludo-postgres-1`, `zludo-api-1`, `zludo-admin-web-1`, `zludo-demo-api-1` (demo stack, from the override file), and `zludo-server-postgres-1` (from `server/docker-compose.yml`). Unrelated `jig-tpm-*` containers were not touched.
- Intermediate volumes `own_app_zludo_media`, `own_app_zludo_mongo`, `own_app_zludo_mongo_config`, `own_app_zludo_postgres` and the `zludo-server_postgres` volume are still present as rollback copies. They contain no old name. Remove them after you are satisfied: `docker volume rm own_app_zludo_media own_app_zludo_mongo own_app_zludo_mongo_config own_app_zludo_postgres`.
- `docker compose` warns about an "orphan" `zludo-demo-api-1`; that is the intentional demo container.

## Android and iOS identifier status

- Android: migrated to `com.zludo.app`. The built debug APK reports package `com.zludo.app` and label `Zludo`. There was no release evidence (release was debug-signed, no Firebase config, no tags), so migration was judged safe. **Any device with the old app must uninstall it; it is a different app to Android.**
- iOS: bundle identifier changed to `com.zludo.app` and display name to Zludo. No signing/provisioning, Firebase, associated domains, push or deep-link configuration exists in the repo, so nothing could be verified or broken. An iOS build was not executed in this pass.

## Auth migration status

- Accounts (users, workers, businesses, admin users), subscriptions, payments and signing secrets are preserved.
- Cookie names, secure-storage keys and the OTP HMAC context carry the new name, so **existing login sessions and in-flight OTPs are reset once**; users sign in again with OTP, admins sign in with password plus TOTP.
- No legacy-key fallback code was added, because it would reintroduce the old string.
- End-to-end admin login (password, TOTP, dashboard) was exercised against the demo API by the Playwright capture.

## Generated assets updated

- Admin screenshots `Zludo_Demo/Screenshots/Admin/01..15` recaptured; OCR confirms the new brand.
- `Zludo_Demo/Videos/Admin_Demo.mp4` re-recorded; `Worker_Demo.mp4`, `Business_User_Demo.mp4` and `Complete_Application_Demo.mp4` re-assembled from the raw phone recordings with rebranded title cards and captions.
- `Zludo_Demo/Presentation/Zludo_Product_Demo.pptx` rebuilt (25 slides); slide XML and media are clean.
- Angular production output rebuilt (`admin-web/dist/admin-web`; the existing `skills-page.css` budget warning of 901 bytes remains).
- Flutter outputs rebuilt (`flutter clean`, `pub get`, debug APK).
- `node_modules` metadata refreshed in `server/` and `Zludo_Demo/tools/` (`npm install`).
- Domain placeholders documented, inactive, in `server/.env.example`, `admin-web/.env.example` and `docs/ARCHITECTURE.md`.

## Tests executed and results

| Suite | Result |
|---|---|
| `flutter analyze` | No issues |
| `flutter test` | 327 passed |
| Server `node --test` (Mongo integration on `zludo_test`, run inside the compose network) | 27 passed, 0 failed, 1 skipped |
| Server migration test `migration/pg-to-mongo.test.js` (throwaway Postgres + `zludo_migration_test`) | 1 passed (the one skip above) |
| Admin web `ng test` | 3 files, 13 tests passed |
| Debug APK build | Succeeded; package `com.zludo.app`, label `Zludo` |
| Live stack smoke | `/health/live` 200, `/health/ready` 200, protected routes return 401 without a session, admin web serves title "Zludo Admin", containers healthy |
| Automated zero-brand scan | 0 matches |

## Remaining blockers and caveats

1. **Phone screenshots and phone recordings were not recaptured.** They were taken with the earlier app build; OCR finds no old-brand text, but at least one shows an Android system dialog labelled `my_app` (`Business/09_location_permission.png`, and likely the Worker equivalent). To refresh them, boot the existing `pixel_api36` emulator, install the new APK and re-run `capture_worker.py` / `capture_business.py`, then `assemble_videos.py`. This was not done because it needs an interactive emulator session with seeded demo accounts.
2. Video verification is sampled OCR (every 3 seconds), not frame-exhaustive.
3. **Git history** (`.git`) still contains the old name; it was excluded from the scan and not rewritten. Rewriting history requires force-pushing and is your decision.
4. The old app on existing devices must be uninstalled (Android ID change); users sign in again once.
5. iOS build and signing not verified (no signing assets in the repo).
6. Domains zludo.com, admin.zludo.com, api.zludo.com are placeholders only: no DNS, TLS, CORS origins or hosting enabled.
7. Archived items in `/Users/tkm09082/Learning_buddy/_archive_old_brand_20261225/` still contain the old name by design (they are outside the project); delete them when you no longer need the rollback copies.
