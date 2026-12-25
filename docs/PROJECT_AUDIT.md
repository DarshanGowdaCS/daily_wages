# KaamNow Project Audit (Day 1, 2026-12-24)

Scope: `my_app/` (Flutter), `server/` (Node API), `admin-web/` (Angular), Docker files at the repo root.
Method: source inspection plus tests actually executed on 2026-12-24. Nothing here is claimed to work unless it was traced to code that calls a real backend, or executed.
Effort scale: S (hours), M (about a day), L (several days), XL (a week or more). These are relative sizes, not commitments.

## 1. Verified baseline (executed today)

| Check | Result |
|---|---|
| `flutter analyze` (my_app) | No issues |
| `flutter test` (my_app) | 286 passed |
| Backend `npm test` (server) | 15 passed, 1 skipped (DB test needs `KAAMNOW_TEST_DATABASE_URL`) |
| Backend DB integration test against a throwaway PostgreSQL 17 database | 1 passed |
| Angular `npm test` (Vitest) | 6 passed |
| Angular production build (Docker image build) | Succeeded |
| Docker stack (`docker compose up`) | postgres healthy, api and admin-web running; admin login + MFA + dashboard verified in a browser |

Not run: Android device testing, Flutter profile-mode performance, any load test, any penetration test. Angular has no lint script, so lint was not run.

## 2. Technology actually in use

| Layer | Technology | Evidence |
|---|---|---|
| Mobile | Flutter 3.50.2 / Dart 3.14.2, `ChangeNotifier` (`AppState`), `shared_preferences`, `geolocator`, `flutter_map`, `url_launcher` | `my_app/pubspec.yaml`, `lib/app_state.dart` |
| Backend | Node 22, dependency-free `http` server, `pg` | `server/server.js`, `server/package.json` |
| Database | PostgreSQL 17, only for admin data (admins, sessions, MFA, skills, audit). Everything mobile-facing is in process memory. | `server/admin/001_admin_foundation.sql`, `server/server.js` |
| Admin web | Angular 22 standalone + Tailwind, Vitest, served by nginx | `admin-web/` |
| Container | Compose with `postgres`, `api`, `admin-web` | `docker-compose.yml` |
| CI/CD, cloud IaC | None | no `.github/`, no Terraform/CDK |

## 3. Critical blockers (production)

| # | Blocker | Severity | Effort | Depends on |
|---|---|---|---|---|
| B1 | No real mobile authentication. The backend accepts a development token (`business:<id>[:subscribed]`, `worker:<id>`); the `:subscribed` form grants a free plan. Flutter has no login API (`UnavailableAccountApi`, no OTP call). | Critical | XL | SMS/OTP provider decision |
| B2 | No persistent mobile data. Workers, businesses, plans, subscriptions, purchases, contact usage and job requests live in memory and reset on restart. Workers come from `server/dev-workers.json`. | Critical | XL | B1 data model |
| B3 | No payment provider. Checkout URL is a placeholder (`https://pay.example.invalid/...`). Only a generic HMAC webhook exists. | Critical | L | Provider choice and test credentials |
| B4 | Flutter does not sync worker availability or skills. `DemoWorkerApi` is a no-op and the backend has no worker-skills endpoint. | High | M | B2 |
| B5 | Admin modules for workers, businesses, subscriptions, payments, app configuration and admin management have UI but no backend endpoints. | High | L | B2 |
| B6 | App store billing policy risk: a subscription that unlocks contact data inside the app is likely a digital good, which may have to use Google Play Billing / Apple In-App Purchase rather than an external checkout URL. | High | needs legal/policy review | Store account access |
| B7 | Session tokens will be stored in plain `shared_preferences`. | Medium | S | B1 |
| B8 | No CI/CD, no health endpoints, no lint, no deployment IaC. | Medium | M | AWS account |

## 4. Changes made on 2026-12-24 (this audit)

- Git checkpoint: branch `phase1/hardening`, commit `a5025bd` (excludes `.claudio/` and `.env`).
- `server/server.js`: new `allowDevTokens` option, off when `NODE_ENV=production`, with a test. Production now fails closed (all mobile routes return 401) instead of accepting self-issued tokens.
- `docker-compose.yml`: API published on `127.0.0.1:8080` for local device/emulator testing.

## 5. Recommended execution order

1. B1 + B2 together: add a PostgreSQL migration for users, sessions, workers, businesses, worker skills, plans, subscriptions, purchases and contact events; add an OTP auth API with a provider interface (console provider only outside production).
2. Wire Flutter `AccountApi` / `WorkerApi` to those endpoints; move tokens to secure storage (B4, B7).
3. Move search, contact and subscription logic in `server.js` onto the database, keeping the existing response shapes so Flutter keeps working.
4. Pick a payment provider, then implement initiate / verify / webhook against the stored purchases (B3), after resolving B6.
5. Add the admin endpoints (B5) and extend the Angular pages already in place.
6. CI, health endpoints, AWS deployment (B8).

Each finding in the other documents lists source files, severity, fix, effort and dependencies.
