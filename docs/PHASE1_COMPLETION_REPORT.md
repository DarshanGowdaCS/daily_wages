# Phase 1 Completion Report (interim, 2026-12-24)

Status: Day 1 audit complete. Days 2 to 4 are not complete; they are gated by the blockers below. Nothing in this report is claimed done unless it was executed.

## Completed

- Full audit of Flutter, backend, database, Angular admin, Docker and cloud readiness (see `docs/`).
- Git checkpoint: branch `phase1/hardening`, commit `a5025bd`.
- Production fail-closed for the dev-token mobile auth (`allowDevTokens`), with a test.
- Admin: login, MFA, RBAC, audit logs, skills CRUD, real dashboard counts, dynamic skill catalog reaching Flutter through `GET /skills`.
- Docker stack (postgres, api, admin web) running locally; `ADMIN_ORIGIN` accepts a list.

## Partially completed

- Contact entitlement, subscription state, purchase idempotency, webhook verification: correct logic and tests, but in memory only.
- Worker search, availability and skills in Flutter: UI and local state; availability and skills do not reach the server.
- Admin dashboard: only skill, admin and audit counts.

## Missing

- Mobile registration, OTP login, token refresh, server logout, profile photo, phone change, account deletion (Flutter `AccountApi` has no HTTP implementation, backend has no endpoints).
- Persistent workers, businesses, plans, subscriptions, payments, contact events.
- Payment provider integration.
- Admin modules: workers, business users, subscriptions, payments, app configuration, admin management, settings, skill image upload, plan administration.
- CI/CD, lint, health endpoints, IaC, secure token storage.

## Known bugs and risks

- Demo admin `admin@kaamnow.local` exists in the dev database (remove before sharing the environment).
- Per-IP admin login throttle will collapse to one key behind a proxy (S7).
- Store billing policy risk for the contact subscription (B6).

## Files modified in this phase

`server/server.js`, `server/subscription.test.js`, `server/admin/api.js`, `docker-compose.yml`, and new files under `docs/`. Earlier in the session (committed in the checkpoint): `server/admin/*`, `admin-web/*`, `server/Dockerfile`, Flutter skill-catalog changes.

## APIs added or changed

Added `GET /api/admin/v1/dashboard/summary`. Changed `ADMIN_ORIGIN` to accept a comma-separated list. Added server option `allowDevTokens`. No mobile route shapes changed.

## Database changes

None in this phase (no new migration).

## Test results (executed 2026-12-24)

| Suite | Result |
|---|---|
| `flutter analyze` | No issues |
| `flutter test` | 286 passed |
| Backend `npm test` | 15 passed, 1 skipped |
| Backend PostgreSQL integration test (throwaway DB) | 1 passed |
| Angular `npm test` | 6 passed |

Not run: Android device tests, profile-mode performance, iOS build, Angular lint (no script), load and security testing.

## Remaining blockers and decisions needed

1. OTP/SMS provider (for B1). A console provider can be built for development, but production needs a provider and India DLT registration.
2. Payment path (B3, B6): gateway in test mode with an external checkout, or Google Play Billing / Apple In-App Purchase.
3. Approval to replace the in-memory mobile state with PostgreSQL (migration `002`), keeping the current response shapes.
4. Store accounts and AWS account (owner action only).

## Update: registration follow-ups (executed 2026-12-25)

Changes (branch `phase1/hardening`):

- Demo mode registration now includes the name and photo steps, as server mode does.
- The worker location prompt moved from the phone step to Worker Home, after registration. A refusal shows a banner with a retry action.
- Android SMS autofill (`sms_autofill`, `OtpPanel`). The server can append the app hash to the OTP message through `OTP_APP_HASH`. The DLT-registered SMS template must be updated to carry that hash.
- Profile photo cropping (`image_cropper`, square crop).
- Store receipt verification interface: `POST /subscription/purchases/:id/store-receipt`, migration `005_store_transactions.sql`, replay guard on the store transaction id. The provider is disabled by default, so the route answers 501. No store provider is implemented and no payment is confirmed.
- Admin plan editing: Angular `management/plans-page` (create and edit, benefits, recommended, active, order). Changes apply to new purchases only.
- Fixed audit-log ordering: ids sorted as text once they reached three digits, so newest events were not first.
- Country codes stay India-only (+91) by decision.

Test results (executed 2026-12-25):

| Suite | Result |
|---|---|
| `flutter analyze` | No issues |
| `flutter test` | 327 passed |
| Backend `node --test` on the host (PostgreSQL tests skip) | 22 passed, 4 skipped, 0 failed |
| Backend `node --test` in the container with PostgreSQL | 26 passed, 0 failed |
| Angular `ng test` | 10 passed |
| Angular `ng build` | Succeeds |
| Android debug APK build | Succeeds |

Android emulator run (Pixel API 36 emulator, debug build against the local API through `adb reverse`, console OTP):

- Worker registration ran from phone number to Worker Home: phone, server OTP, name, photo, Home. No location prompt appeared at the phone step.
- The photo gallery picker opened, the square crop screen appeared and returned a cropped image, and the preview and Save worked.
- Location permission was already granted on the emulator, so the refusal banner and retry were not exercised on a device.

Not verified:

- SMS autofill with a real SMS (the console OTP provider sends no SMS and the emulator has no real SIM).
- The location refusal banner and retry on a device.
- The camera path, and any physical phone.
- iOS build (iOS is not configured on this machine).
- Any store billing: there is no provider, so no purchase can be confirmed.
- Complete manual testing of the remaining screens (business flow, subscription, account lifecycle).
