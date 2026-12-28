# API Inventory (2026-12-24)

Source: `server/server.js`, `server/admin/api.js`. Auth column: "dev token" = `Authorization: Bearer role:id[:subscribed]`, which is a development stand-in and is rejected when `NODE_ENV=production`.

## Mobile API (in-memory state)

| Method | Path | Auth | Purpose | Used by Flutter | Notes |
|---|---|---|---|---|---|
| GET | `/skills` | dev token | Skill catalog; MongoDB-backed when the admin DB is configured, else built-in list | `HttpWorkerDirectory.fetchSkills` | Returns only active, mobile-supported skills |
| POST | `/workers/search` | business | Search by `skillIds`, `latitude`, `longitude`, `radiusKm` (5/10/20), `cursor`, `pageSize` | `HttpWorkerDirectory` | Ignores unknown skill ids; only listed, available workers; position rounded to 0.01 degree; no phone number |
| GET | `/subscription` | business | State: notSubscribed, active, expired, cancelled, paymentPending | `HttpSubscriptionApi` | |
| GET | `/subscription/plans` | business | Plans (id, name, priceInr, durationDays, contactLimit, benefits) | `HttpSubscriptionApi` | Constant in code |
| POST | `/subscription/purchases` | business | Start a purchase; needs `Idempotency-Key`; rate limited | `HttpSubscriptionApi` | Placeholder checkout URL |
| GET | `/subscription/purchases/:id` | business (owner) | Purchase status | `HttpSubscriptionApi` | |
| POST | `/workers/:id/contact` | business | Returns phone number if plan active, worker shares contact, limit not hit; rate limited | `HttpContactAccessService` | Entitlement checked before worker existence (no id probing) |
| POST | `/workers/me/availability` | worker | Set availability | not called | Flutter uses `DemoWorkerApi` |
| POST | `/requests` | business | Create job request (idempotent) | `HttpRequestApi` | |
| GET | `/requests/incoming`, `/requests/incoming/events` | worker | Pending requests, SSE stream | `HttpRequestApi` | |
| GET | `/requests/:id`, `/requests/:id/events` | owner | Status, SSE | `HttpRequestApi` | |
| POST | `/requests/:id/cancel` / `accept` / `decline` | business / worker | Settle request | `HttpRequestApi` | |
| POST | `/webhooks/payment` | HMAC `x-signature` | Provider event; amount verified; only path that activates a plan | provider | Refused when `PAYMENT_WEBHOOK_SECRET` is unset |

## Admin API (`/api/admin/v1`, MongoDB)

| Method | Path | Permission | Notes |
|---|---|---|---|
| POST | `/auth/login` | public + origin check | Returns MFA challenge; throttled |
| POST | `/auth/mfa/verify` | public + origin check | Sets session and CSRF cookies |
| POST | `/auth/password-reset` | public + origin check | Always 503 (not configured) |
| GET | `/auth/session` | session | |
| POST | `/auth/logout` | session + CSRF | |
| GET | `/skills` | `skills.read` | |
| POST | `/skills` | `skills.write` | Audited |
| PATCH | `/skills/:id` | `skills.write` | Audited |
| GET | `/audit-logs` | `audit.read` | Paged |
| GET | `/dashboard/summary` | `dashboard.read` | Skills, admins and audit counts only |

## Missing APIs required by the current Flutter and Angular code

| Needed by | Endpoint group | Severity | Effort |
|---|---|---|---|
| Flutter `AccountApi` | OTP login/register, sign out, profile photo upload/remove, phone change begin/verify, resend OTP, deletion verify/request, consent, privacy request, support report | Critical | XL |
| Flutter `WorkerApi` | worker skills update (availability endpoint exists but is unused) | High | M |
| Flutter | Subscription history | Medium | S |
| Angular `records-page` | `workers`, `businesses`, `subscriptions`, `payments`, `app-config`, `admin-users` (list/detail/block/unblock, plan CRUD) | High | L |

## Contract risks

- Mobile errors are `{ "error": "<string>" }`; admin errors are `{ "error": { code, message, correlationId } }`. Inconsistent, but changing the mobile shape would break the shipped app, so leave it.
- No API versioning on mobile routes.
- No `/health` endpoint on either API.

## Update (2026-12-25)

- `POST /subscription/purchases/:id/store-receipt` (mobile, authenticated): 501 when store billing is not configured (default), 404 unknown purchase, 409 not pending, 400 invalid body, 502 provider error, 402 receipt invalid, 409 receipt already used, 200 when the provider confirms.
- `POST /api/admin/v1/plans` and `PATCH /api/admin/v1/plans/:id` are used by the Angular plans page.
- Server option `OTP_APP_HASH` appends the Android SMS Retriever app hash to OTP messages.

## Billing update

Mobile (business token; routes keep their existing names):

| Method | Path | Notes |
|---|---|---|
| GET | `/subscription` | Adds `autoRenew:false`, `daysRemaining`, `contactsUsed`, `contactsLimit`, `pendingOrderId` |
| POST | `/subscription/purchases` | `Idempotency-Key` and optional `x-platform` (android/ios/web). 409 `payment_method_unavailable`, 501 `store_billing_unavailable`, 503 `payments_unavailable`, 502 `payment_unavailable` |
| POST | `/subscription/purchases/:id/cancel` | Abandon an unpaid checkout; a later verified payment still settles |
| GET | `/subscription/history` | `{subscriptions}` |
| GET | `/payments/history` | `{payments}` |
| POST | `/subscription/restore` | Store receipt (`platform`, `productId`, `token`); 200 `{restored}` (`false` when the server already had it), 404 nothing to restore, 402/409 refused, 501 when that store is not configured, 502 store unreachable |
| GET | `/notifications` | In-app inbox, newest first: `{unread, notifications:[{id,kind,data,createdAt,read}]}`. Plan reminders are created when this is read. Kinds: `payment_succeeded`, `payment_failed`, `payment_refunded`, `subscription_expiring`, `subscription_expired`, `subscription_revoked` |
| POST | `/notifications/read` | Marks the inbox read; `{}` body; returns `{unread}` |
| POST | `/webhooks/razorpay` | `X-Razorpay-Signature`; `payment_link.paid/expired/cancelled`, `payment.failed` (order stays open), `refund.processed`, `refund.failed` |
| POST | `/webhooks/google-play?token=` | Pub/Sub push of Play real-time notifications; the shared `GOOGLE_PLAY_RTDN_TOKEN` is the only trust. A voided one-time purchase refunds the plan; 401 bad token, 503 token not set, 404 Google Play not configured |
| POST | `/webhooks/app-store` | App Store Server Notifications V2 (`{signedPayload}`), trusted only through its Apple certificate chain. `REFUND` and `REVOKE` refund the plan; others are acknowledged and ignored; 401 bad signature, 404 App Store not configured |
| POST | `/webhooks/payment` | Generic signed JSON (reference provider) |

Admin (`/api/admin/v1`):

| Method | Path | Permission |
|---|---|---|
| GET | `/plans`, `/plans/:id/versions` | `subscriptions.read` |
| POST, PATCH | `/plans`, `/plans/:id` | `subscriptions.write` (price changes create a version) |
| GET | `/payments`, `/payments/:ref` | `payments.read` (filters: status, provider, search) |
| POST | `/payments/:ref/refund` | `payments.refund` (`amountInr?`, `reason`) |
| GET | `/refunds` | `payments.read` |
| GET | `/revenue?from&to` | `reports.revenue` |
| GET | `/subscriptions?status=` | `subscriptions.read` |
| POST | `/subscriptions/:id/revoke` | `subscriptions.write` (`reason`) |

Environment: see `server/.env.example` (`RAZORPAY_*`, `GOOGLE_PLAY_*`, `APP_STORE_*`, `PAYMENT_POLICY_VERIFIED`, `EXTERNAL_PAYMENT_PLATFORMS`, `PAYMENT_WEBHOOK_SECRET`). A store plan's `POST /subscription/purchases` answer has `productId` and no `checkoutUrl`; Google Play receipts are verified with the Android Publisher API.
