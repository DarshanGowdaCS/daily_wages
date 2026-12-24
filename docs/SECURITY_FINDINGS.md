# Security Findings (2026-12-24)

Reference: OWASP Top 10 (2021). Findings are from source review plus executed tests; no penetration test was run.

| # | Finding | Severity | Status | Files | Fix | Effort | Depends on |
|---|---|---|---|---|---|---|---|
| S1 | Mobile authentication is a self-issued dev token. Anyone who can reach the API can claim any business or worker id, and `business:<id>:subscribed` grants a free plan. (A01, A07) | Critical | Mitigated for production: tokens are refused when `NODE_ENV=production` (test added). Real auth still missing. | `server/server.js` `auth()` | OTP login with hashed, rotating session tokens in PostgreSQL | XL | OTP provider |
| S2 | The Docker compose stack runs with `NODE_ENV=development`, so dev tokens work on whatever port is published. Published to loopback only (`127.0.0.1:8080`). | Medium | Open (dev only) | `docker-compose.yml` | Never deploy this file; use production config | S | |
| S3 | Flutter stores session data in plain `shared_preferences`; no secure storage. (A02) | Medium | Open | `my_app/lib/session_store.dart` | `flutter_secure_storage` for tokens; keep preferences for language | S | S1 |
| S4 | Worker phone numbers are held in plain memory; contact is gated by plan, `allowContact`, limit and rate limit and phones are not logged (test `contact requests are rate limited and phones are never logged`). Public search never returns phones. | Positive control | Verified by tests | `server/server.js`, `subscription.test.js` | Keep when moving to PostgreSQL; consider field encryption | M | D1 |
| S5 | Contact limits are in memory and reset on restart, so the limit can be bypassed by restarting the server. (A04) | High | Open | `server/server.js` | Persist `contact_events` with a unique (business, worker, subscription) key | M | D1 |
| S6 | Payment activation: only a valid HMAC webhook with matching amount activates; client success is never trusted; webhook refused if secret unset. Idempotent for repeated events. No real provider verification, no timestamp/replay window. (A08) | Medium | Partly verified (tests) | `server/server.js`, `subscription.test.js` | Add provider-specific signature scheme, event id store, replay window | M | Provider |
| S7 | Per-IP login throttling uses `socket.remoteAddress`. Behind nginx or an ALB every client appears as one IP, so one attacker can lock out the IP key for all admins (email-key throttle still works). (A07) | Medium | Open | `server/admin/api.js` `clientAddress` | Trusted-proxy setting that reads `X-Forwarded-For` only from the proxy | S | |
| S8 | Admin API: origin check, CSRF double submit, `__Host-` cookies and `Secure` in production, MFA TOTP with encrypted secrets, scrypt hashing, throttle and lockout, append-only audit. | Positive control | Verified by DB integration test and browser | `server/admin/*` | | | |
| S9 | `ADMIN_ORIGIN` now allows a comma-separated list. Wildcards are not supported, so exact origins only. | Info | Done | `server/admin/api.js` | | | |
| S10 | nginx container runs as root and has no CSP header. (A05) | Low | Open | `admin-web/Dockerfile`, `nginx.conf` | `nginxinc/nginx-unprivileged`, add `Content-Security-Policy`, HSTS behind TLS | S | |
| S11 | No `/health` endpoints, no container healthchecks for api and admin-web. | Low | Open | `docker-compose.yml` | Add `/healthz` and healthchecks | S | |
| S12 | No dependency or secret scanning in CI (no CI exists). `npm audit` not run in this audit. (A06) | Medium | Open | | CI with `npm audit`, `flutter pub outdated`, secret scan | M | AWS/GitHub |
| S13 | Password reset returns 503; no email channel. Admin recovery depends on a database operator. | Low | Open | `server/admin/api.js` | Out-of-band reset by super admin with MFA reset | M | |
| S14 | Demo admin `admin@kaamnow.local` exists in the dev database with a known password and MFA secret (created for testing). | Medium | Open until removed | dev DB | Delete before any shared or production environment: `DELETE FROM admin_users WHERE email='admin@kaamnow.local'` | S | |
| S15 | Mobile error bodies are generic (`failed`, `not found`); admin errors include a correlation id and no stack traces. | Positive control | Verified | `server/server.js`, `server/admin/api.js` | | | |
| S16 | Privacy: contact sharing consent, deletion and access requests are UI-only in Flutter; no backend records exist. DPDP Act 2023 obligations (notice, consent, erasure) are not yet met. | High | Open | `my_app/lib/account_api.dart` | Implement endpoints and retention policy | L | D1, legal review |

## Secrets handling

- `.env` (root) is git-ignored. It holds `ADMIN_ENCRYPTION_KEY` only. `PAYMENT_WEBHOOK_SECRET` is unset in compose, so webhooks are refused (safe default).
- Dev database credentials are committed in `docker-compose.yml` and `server/.env.example` as local-only values.
- No secrets were found in Flutter or Angular source. Flutter takes `API_TOKEN` as a build-time define for development only; it must not be set in release builds.
