# KaamNow Admin Web

Standalone Angular 22 + TypeScript admin frontend. It talks to the existing Node HTTP server through same-origin `/api/admin/v1` APIs. No browser code connects to PostgreSQL. This repository still does not contain persistent worker/business accounts, real payment-provider history, production mobile authentication, hosting, or all requested admin modules; do not expose the reference server publicly or treat this milestone as production-ready.

## Development setup

Requirements: Node.js 22.12+, Docker, and Docker Compose.

1. Start the local PostgreSQL service from `../server`: `docker compose up -d postgres`.
2. Copy `../server/.env.example` to `../server/.env`; replace `ADMIN_ENCRYPTION_KEY` with a freshly generated 32-byte hex value (`openssl rand -hex 32`). Local database credentials in the example are development-only.
3. Load the variables into the shell and start the server from `../server` with `npm install && npm start`. On startup it applies pending SQL migrations; `npm run migrate` runs migrations explicitly.
4. Create the initial MFA-enabled super-admin using `npm run admin:create`. Add the one-time authenticator URI printed by the command to an authenticator app. The password is read without terminal echo and is not accepted as a command-line argument.
5. In another terminal, start the Angular app from `../admin-web` with `npm install && npm start`. The dev proxy forwards `/api` to `http://127.0.0.1:8080`.
6. Run checks with `npm test -- --watch=false` and `npm run build` from `../admin-web`; run backend tests with `npm test` from `../server`.

The admin API expects `ADMIN_ORIGIN=http://127.0.0.1:4200` for this local setup. In production use one HTTPS origin, set `NODE_ENV=production`, configure a trusted TLS reverse proxy, set `ADMIN_ORIGIN` and a secret-manager-provided `ADMIN_ENCRYPTION_KEY`, use TLS PostgreSQL, rotate keys through a planned migration, restrict network/database roles, and configure backups/monitoring. Never ship local credentials or secrets. The sample PostgreSQL Compose password is not suitable for production.

## Implemented vertical slice

- Independent administrator accounts stored in PostgreSQL, with `super_admin`, `operations_admin`, `finance_admin`, and `support_admin` role permission mappings.
- Email/password verification with scrypt hashes, persistent email/IP lockout, TOTP MFA challenges, hashed opaque server sessions, 8-hour expiry, HttpOnly/SameSite cookies, CSRF double-submit validation, same-origin checks, and secure cookie flags in production.
- Initial super-admin bootstrap CLI; it does not expose an unauthenticated account-creation endpoint.
- Skills list/create/update/deactivate API with five required translations, server-side validation, permissions, correlation IDs, transactional audit records, and append-only audit trigger.
- The existing mobile `GET /skills` shape still contains `skillIds`; when PostgreSQL is configured it reads active, mobile-supported IDs from the same skills catalog. It adds metadata without removing the legacy field. New IDs are stored as unsupported by the current Flutter model; the UI discloses that they need a mobile release. Existing IDs and selections are retained.
- The compatible response extension includes localized `skills` definitions. The small Flutter change reads translations only for its known skill IDs and keeps bundled labels as fallback; older builds ignore the additional field.
- Angular skills table, search, add/edit/deactivate dialog, permission-aware controls, loading/error/empty states, CSRF header propagation, and actual server-side CRUD calls.

The local server retains the old in-memory mobile reference data and development bearer tokens. PostgreSQL persists admin identities, skills, sessions, MFA challenges, throttles, and audit events only; it does not convert the existing fixture workers, businesses, requests, purchases or subscriptions to database-backed records.

## Admin endpoints implemented

All routes below are under `/api/admin/v1`. The server returns no-store JSON and `X-Correlation-Id`.

| Method | Endpoint | Access and contract |
|---|---|---|
| `POST` | `/auth/login` | same-origin `{email,password}`; generic invalid credentials; returns an MFA challenge |
| `POST` | `/auth/mfa/verify` | same-origin `{challengeId,code}`; on success sets session and CSRF cookies and returns safe admin profile + expiry |
| `GET` | `/auth/session` | returns current admin session/profile; 401 when expired/revoked |
| `POST` | `/auth/logout` | authenticated + CSRF; revokes server session and clears cookies |
| `POST` | `/auth/password-reset` | currently returns generic 503 until a real email delivery provider and token workflow are configured |
| `GET` | `/skills?search=&category=&active=&limit=&cursor=` | `skills.read`; returns `{items,nextCursor,total}`; paginated records are data-minimized |
| `POST` | `/skills` | `skills.write`; creates a catalog item with English, Hindi, Kannada, Tamil and Telugu names |
| `PATCH` | `/skills/:id` | `skills.write`; edits translations/category/order or soft-deactivates; IDs cannot change |
| `GET` | `/audit-logs?targetType=&limit=&cursor=` | `audit.read`; append-only, paginated administrative events |

Mutation requests require a same-origin `Origin`, CSRF cookie/header pair, authenticated session, validated JSON and server-side permission. No CORS allowlist is enabled for arbitrary origins.

## Not implemented yet

The remaining dashboard, worker/business account management, verification/complaints, subscription plan mutations, payment ledger, contact usage analytics, app config, notifications, service areas, exports, privacy requests, full admin user management, password recovery delivery, and production integrations do **not** yet have backed services. Their current UI modules are only wired to the documented future endpoints; absent endpoints fail visibly and do not render mock records. Admin dashboard metrics cannot be accurate until workers, businesses, searches and provider-confirmed payments are persisted in the shared data store.

## Architecture constraints

- Existing backend: `../server/server.js`, dependency-free Node HTTP reference implementation; `pg` is now used only for the added admin/catalog vertical slice.
- Existing Flutter app: `../my_app`; this work adds a backward-compatible mobile `/skills` response, but does not claim unsupported dynamic new skill IDs work on existing app versions.
- Existing worker/business login and profile data are not backed by a production identity service. The dev bearer tokens and fixture directory remain unsuitable for deployment.
- Payments still rely on the reference webhook contract; no payment provider is integrated. Do not report pending/created orders as collected revenue.
- Before launch, design and migrate persistent worker/business/account, verification, subscription, payment, support/privacy, app-config and analytics data around the real onboarding/auth/payment integrations. Add operational audit retention, key rotation, transaction monitoring, database least-privilege roles and end-to-end security review.
