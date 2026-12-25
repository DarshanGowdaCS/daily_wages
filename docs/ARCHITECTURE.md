# Architecture (as built, 2026-12-24)

```mermaid
flowchart LR
  F[Flutter app<br/>worker + business] -->|Bearer dev token| API
  A[Angular admin<br/>nginx :8081] -->|/api/admin/v1 cookies + CSRF| API
  subgraph Server [server/server.js - Node http]
    API[Request router]
    MEM[(In-memory maps:<br/>workers, requests,<br/>subscriptions, purchases)]
    ADM[admin/api.js]
  end
  API --> MEM
  API --> ADM
  ADM --> PG[(MongoDB 7<br/>admin_*, skills, workers, ...)]
  PAY[Payment provider] -.->|signed webhook| API
```

## Components

- **Flutter** (`my_app/lib`): `AppState` (ChangeNotifier) composes service interfaces. With `--dart-define=API_BASE_URL` it uses `HttpWorkerDirectory`, `HttpContactAccessService`, `HttpRequestApi`, `HttpSubscriptionApi`. `WorkerApi` and `AccountApi` have no HTTP implementation. Without the define it runs on demo data.
- **Backend** (`server/server.js`): one process. Mobile routes use in-memory state and dev-token identity. Admin routes are delegated to `admin/api.js`, which uses MongoDB and enforces origin, CSRF, MFA, RBAC and audit.
- **Database**: one migration (`001_admin_foundation.sql`) applied automatically on API start by `admin/migrate.js`.
- **Admin web**: Angular standalone app, built in Docker and served by nginx, which proxies `/api/` to the API container.
- **Docker** (`docker-compose.yml`): `mongo` (replica set, auth), `mongo-init`, `postgres` (legacy copy), `api` (published on `127.0.0.1:8080`), `admin-web` (`127.0.0.1:8081`).

## Data flows verified

1. Admin creates or edits a skill (Angular) -> `/api/admin/v1/skills` -> MongoDB + audit row -> `GET /skills` returns it to Flutter. Covered by the DB integration test and `http_backend_test.dart`.
2. Admin login -> password -> TOTP -> session cookie + CSRF -> dashboard. Verified in a browser.

## Flows not yet real

Mobile login, worker availability and skills, search over registered workers, subscription state, payments, contact usage, account deletion. See `FEATURE_STATUS.md`.

## Target architecture (recommended)

- Keep one backend. Add a mobile identity and domain layer in PostgreSQL (migration `002`): `users`, `mobile_sessions` (hashed tokens, refresh rotation), `otp_challenges`, `workers`, `worker_skills`, `businesses`, `subscription_plans`, `subscriptions`, `payments`, `contact_events`, `job_requests`, `account_deletion_requests`.
- Keep the current mobile response shapes so the shipped Flutter code is unchanged where possible.
- Replace the in-memory maps with repository functions over `pg`; keep the router.
- OTP delivery and payments behind small provider interfaces so a provider can be chosen later without touching the routes.
- Split `server.js` (672 lines) into route modules as part of that work, not before.

## Planned domains (configuration only, not active)

`zludo.com` (site), `admin.zludo.com` (admin console), `api.zludo.com` (API). No DNS, TLS, hosting or CORS/origin settings have been enabled for them; local development continues to use `127.0.0.1`. The app display name is "Zludo" (Android/iOS), the admin console is "Zludo Admin", the application ID is `com.zludo.app`, and the Docker Compose project is `zludo`.
