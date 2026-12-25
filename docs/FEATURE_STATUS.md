# Feature Status (verified 2026-12-24)

Legend: IMPLEMENTED (works end to end against persistent data), PARTIALLY IMPLEMENTED, NOT IMPLEMENTED, BROKEN, NEEDS VERIFICATION.
"Backend" means the real chain Flutter -> API -> database. The current mobile backend is in-memory, so nothing mobile-facing is IMPLEMENTED end to end yet. Flutter tests use fakes and the in-memory server, not a device.

## Worker module

| Feature | Status | Evidence / files | Gap |
|---|---|---|---|
| Registration | NOT IMPLEMENTED | `screens/login_page.dart`, `app_state.dart` sign-in is local only; `main.dart` comment: no login talks to the backend | No register API, no OTP |
| Login / OTP | NOT IMPLEMENTED | `otp_widgets.dart` is UI only | B1 |
| Session persistence | PARTIALLY IMPLEMENTED | `session_store.dart` (shared_preferences) | Local only, not secure storage, no token |
| Token refresh | NOT IMPLEMENTED | none | B1 |
| Language selection (en, hi, kn, ta, te) and persistence | PARTIALLY IMPLEMENTED | `models.dart`, `strings*.dart`, `session_store.dart`, tests | Local persistence works; not stored per user on the server |
| Home screen, Available toggle | PARTIALLY IMPLEMENTED | `worker_home_page.dart`, `availability_toggle.dart` | UI and state work; `DemoWorkerApi` is a no-op, so the server never learns availability (the endpoint `POST /workers/me/availability` exists but Flutter never calls it) |
| Skill selection, add/remove | PARTIALLY IMPLEMENTED | `skills_page.dart`, `worker_api.dart` | Saved locally only; no server endpoint for worker skills |
| Dynamic skill catalog | IMPLEMENTED (catalog only) | `GET /skills` backed by PostgreSQL `skills`; Flutter `HttpWorkerDirectory.fetchSkills`; `admin skills` -> app tested by `http_backend_test.dart` | Needs a device check |
| Profile picture | NOT IMPLEMENTED against backend | `account/profile_photo.dart` -> `UnavailableAccountApi.uploadProfilePhoto` | No upload API or storage |
| Edit profile | PARTIALLY IMPLEMENTED | `account/edit_profile_screen.dart` | Local state only |
| Change mobile number + OTP | NOT IMPLEMENTED against backend | `account/change_phone_screen.dart`, `account_api.dart` | No endpoints |
| Delete account | NOT IMPLEMENTED against backend | `account/delete_account_screen.dart` waits for server status (correct pattern) | No endpoints, so it always reports unavailable |
| Logout | PARTIALLY IMPLEMENTED | `AppState.signOut` clears local state | No server session revocation |
| Location permission / services | NEEDS VERIFICATION | `location_gate.dart`, `location_activation.dart`, `location_detect_test.dart` | Unit tests pass; not verified on a real Android device |
| Incoming job requests | PARTIALLY IMPLEMENTED | `worker/job_requests_section.dart`, `job_request.dart`, `HttpRequestApi`, server `/requests*` | Works against the in-memory server only |

## Business module

| Feature | Status | Evidence / files | Gap |
|---|---|---|---|
| Registration / login | NOT IMPLEMENTED | as worker | B1 |
| Multi-skill selection | PARTIALLY IMPLEMENTED | `worker_search_screen.dart`, `skill_widgets.dart` | UI and request shape work |
| Worker search (skills, lat/lng, 5/10/20 km, paging) | PARTIALLY IMPLEMENTED | `POST /workers/search`, `HttpWorkerDirectory` | Searches fixture workers in memory; no registered workers. A worker with several matching skills appears once (verified by the server filter) |
| Map | NEEDS VERIFICATION | `search_map.dart`, `search_map_tiles.dart` | Offline map by default; tile URL is a dart-define |
| Worker details | IMPLEMENTED (UI) | `business/worker_detail_screen.dart` shows only Contact; there is no Request Worker button | Data source is the in-memory search |
| Contact flow | PARTIALLY IMPLEMENTED | `business/contact_worker.dart`, `POST /workers/:id/contact` checks subscription, `allowContact`, limit, rate limit, and never logs the phone; tested in `subscription.test.js` | State is in memory; depends on dev-token identity |
| Subscription plans | PARTIALLY IMPLEMENTED | `GET /subscription/plans`; Flutter does not hardcode prices | Plans are a code constant on the server, no admin management |
| Subscription purchase | PARTIALLY IMPLEMENTED | `POST /subscription/purchases` is idempotent; activation only via signed webhook | Checkout URL is a placeholder; no provider |
| Subscription status / history | PARTIALLY IMPLEMENTED | `GET /subscription` | No history endpoint |
| Business profile | PARTIALLY IMPLEMENTED | `business/business_profile_page.dart`, `account/common_profile_screen.dart` | Local state only |
| Account deletion | NOT IMPLEMENTED against backend | as worker | |

## Angular admin

| Feature | Status | Evidence | Gap |
|---|---|---|---|
| Login with password + TOTP MFA | IMPLEMENTED | `server/admin/api.js`, `auth/*`, `api.test.js` (DB), browser-verified | Password reset returns 503 (not configured), no email delivery |
| Session, CSRF, guards, RBAC | IMPLEMENTED | `core/*`, `permissions.js` | |
| Dashboard | PARTIALLY IMPLEMENTED | `GET /dashboard/summary` | Real counts of skills, admins, audit events only; worker, business, subscription and revenue metrics have no data source |
| Skills management | IMPLEMENTED (without image upload) | `management/skills-page.*`, `/skills` CRUD, audit, mobile catalog | No skill image upload |
| Audit logs | IMPLEMENTED | `/audit-logs`, append-only trigger | |
| Workers, Business users, Subscriptions, Payments, App configuration, Admin management | NOT IMPLEMENTED | `records-page.ts` calls endpoints that return 404 and shows an error state | B5 |
| Settings | NOT IMPLEMENTED | no handler | |

## Update (2026-12-25)

This file's tables were written on 2026-12-24 and are partly out of date. Changes since then, each covered by automated tests only (no device verification):

| Area | Status | Notes |
|---|---|---|
| Demo registration (name and photo steps) | IMPLEMENTED (demo mode, local state) | `demo_registration_test.dart` |
| Location prompt | MOVED to Worker Home after registration, with retry banner | `worker_location_banner.dart`; not verified on a device |
| Android SMS autofill | IMPLEMENTED (Dart and server hash support) | Needs the app hash in the DLT template; not verified with a real SMS |
| Profile photo cropping | IMPLEMENTED (client) | `photo_picker.dart`; not verified on a device |
| Country codes | India (+91) only, by decision | |
| Store receipt verification | INTERFACE ONLY, disabled by default | `POST /subscription/purchases/:id/store-receipt` returns 501; no provider |
| Plan administration (Angular) | IMPLEMENTED (create and edit) | `management/plans-page.*`; applies to new purchases only |
