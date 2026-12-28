# Zludo Payment Implementation Report

Scope: prepaid, manual-renewal subscriptions, admin-managed versioned plans, server-side payment handling, refunds, and the Flutter and Angular screens around them. No live payment was made. Everything below was tested against a local stack or injected fakes, never a real gateway or store.

## 1. Existing features reused

Audited first; nothing that worked was rebuilt.

- `purchases` collection, idempotency key, unique store transaction id, per-business activation lock.
- `subscriptions` and `contact_events` (atomic contact allowance, repeat contacts are free).
- Plan snapshotting on purchases, `GET /subscription`, `GET /subscription/plans`, `POST /subscription/purchases`, `GET /subscription/purchases/:id`, `POST .../store-receipt`, `POST /webhooks/payment` (kept).
- Contact endpoint order (auth, entitlement, worker consent, limit, rate limit) and the Flutter contact bottom sheet with Call Now / Close.
- Flutter `SubscriptionApi`, `HttpSubscriptionApi`, `PurchaseController`, `subscription_page.dart`, `strings_subscription.dart`.
- Angular plans page, records page, admin auth, RBAC, audit log, `AdminApi` client.
- Store-billing interface `server/mobile/store-billing.js` (disabled default).

## 2. Features implemented

Server
- Billing service (`server/billing/`): provider abstraction, payment state machine (created, pending, processing, paid, failed, cancelled, partially_refunded, refunded) separate from the subscription lifecycle (pending/queued, active, expired, cancelled, revoked, refunded).
- Providers: Razorpay Payment Links (hosted checkout, no card data touches Zludo) and a development reference provider (disabled in production).
- Server-side initiation and amount verification; the client is never trusted for success.
- Signed, idempotent webhooks (event log with dedupe), out-of-order refund handling (409 so the provider retries), late paid events settle an order that timed out or was cancelled locally.
- Plan versioning: a price/duration/limit change creates a new immutable version; purchases keep the version they were bought on.
- Manual renewal stacking (a renewal starts when the current period ends), no auto-recurring.
- Full and partial refunds (admin initiated or provider webhook), refund revokes access only when fully refunded, manual revocation.
- Production gating: `PAYMENT_POLICY_VERIFIED`, `EXTERNAL_PAYMENT_PLATFORMS`; `payment_method_unavailable` (409) when a platform may not use an external checkout.
- Restore for store purchases: the server asks the store to confirm the receipt, applies it once, and says whether it was new.
- Google Play verification (`server/mobile/google-play.js`, Android Publisher API with a service account); a store purchase is acknowledged by the app only after the server confirmed it.
- Razorpay `payment.failed` (the order stays open, so a retry can still pay it) and `refund.failed` (refund marked failed, payment unchanged, audited).
- In-app notification inbox (`GET /notifications`, `POST /notifications/read`): payment received, payment failed, refund, plan ending soon, plan ended, plan revoked. Written once per event, private to the business. Reminders are created when the inbox is read.
- Append-only `billing_audit_logs`; new collections `payment_events`, `refunds`, `plan_versions`, `notifications`.
- Admin permissions enforced on the backend (`payments.read`, `payments.refund`, `reports.revenue`, `subscriptions.read/write`), added `support_admin`.

Angular admin
- Plans page: description, billing channel, store product ids, version column, version history modal, warnings from the server, validation.
- Payments list (8 statuses, provider filter) and payment detail (status history, refunds, provider events, audit trail, refund form with explicit confirmation and required reason).
- Refunds list, revenue report (gross, refunded, net, by plan, monthly, daily), subscriptions with revoke.
- No mock data; every screen calls the API.

Flutter
- "Choose Your Plan" with prepaid, no-auto-renew and no-carry-forward disclosure.
- "My Subscription" (days left, contacts used, Extend, Restore purchases) and Payment History and plan history.
- Contact flow keeps the selected worker through purchase: after a successful purchase the same worker is requested again and the Call Now sheet is shown. Nothing is dialled automatically.
- `x-platform` header, error mapping for unavailable payment, status mapping, 8 languages for all new text.
- Google Play billing (`in_app_purchase`): for a plan bought in the store the app shows the Play sheet, sends the receipt to the server, and shows the plan only when the server confirms. A purchase the server refused is not consumed; one the server could not be reached for is sent again.
- Restore purchases sends purchases Google Play still holds to the server, then refreshes the plan.
- Notifications screen (profile, with an unread count) written in the chosen language from the server's kind and data.

## 3. Files modified

Server: `server/server.js`, `server/mobile/store-memory.js`, `server/mobile/store-mongo.js`, `server/mongo/schema.js`, `server/mongo/seed.js`, `server/admin/{api,permissions,records}.js`, `server/admin/records.test.js`, `server/subscription.test.js`, `server/package.json`, `server/.env.example`, `mongo/init.js`, `docker-compose.yml`.
New server: `server/billing/{entitlement,providers,config,service}.js`, `server/mobile/store-mongo-billing.js`.

Angular: `app.routes.ts`, `core/admin-api.ts`, `layout/admin-shell.ts`, `management/{plans-page.ts,plans-page.html,plans-page.spec.ts,records-page.ts,records-page.html,records-page.css}`. New: `management/{payment-detail-page.ts,revenue-page.ts,billing-pages.spec.ts}`.

Flutter: `lib/{subscription_api,http_backend,strings_subscription,app_state,main}.dart`, `pubspec.yaml`, `pubspec.lock`, `lib/screens/business/{subscription_page,contact_worker,business_profile_page}.dart`, tests `http_backend_test.dart`, `profile_account_test.dart`, `purchase_controller_test.dart`, `find_workers_test.dart`. New: `lib/{store_billing,play_billing}.dart`, `lib/screens/business/{my_subscription_page,notifications_page}.dart`. Server also: `server/billing/service.js`, `server/mobile/{store-memory,store-mongo-billing}.js`; new `server/mobile/google-play.js`, `server/google-play.test.js`, `server/billing/mongo-billing.test.js`.

Docs: `docs/API_INVENTORY.md`, `docs/FEATURE_STATUS.md`.

Not by this task (already modified in the working tree): `my_app/lib/models.dart`, `my_app/lib/skill_widgets.dart`, `my_app/android/app/src/debug/AndroidManifest.xml`, `.claudio/memory.contract.json`.

## 4. APIs created

Mobile (routes keep their existing names, no `/api` prefix)

| Method | Path | Notes |
|---|---|---|
| GET | `/subscription` | Extended: `autoRenew:false`, `daysRemaining`, `contactsUsed`, `contactsLimit`, `pendingOrderId` |
| POST | `/subscription/purchases` | Extended: `x-platform`; 409 `payment_method_unavailable`, 501, 502, 503 |
| POST | `/subscription/purchases/:id/cancel` | Abandon an unpaid checkout |
| GET | `/subscription/history` | Subscription periods |
| GET | `/payments/history` | Payments |
| POST | `/subscription/restore` | Store receipt; 200 `{restored}`, 404 nothing to restore, 402/409 refused, 501 store not configured, 502 store unreachable |
| GET | `/notifications` | Inbox `{unread, notifications}` |
| POST | `/notifications/read` | Mark the inbox read |
| POST | `/webhooks/razorpay` | `X-Razorpay-Signature`; paid, expired, cancelled, payment.failed, refund.processed, refund.failed |

Admin (`/api/admin/v1`): `GET /payments`, `GET /payments/:ref`, `POST /payments/:ref/refund`, `GET /refunds`, `GET /revenue`, `GET /subscriptions?status=`, `POST /subscriptions/:id/revoke`, `GET /plans/:id/versions`; `GET/POST/PATCH /plans` extended with versioning and billing fields.

## 5. Database changes

MongoDB 7, applied idempotently by `ensureSchema` with strict validators.
- New: `payment_events` (unique provider and event id), `refunds`, `billing_audit_logs` (the app role can insert and read only), `plan_versions`, `notifications` (unique per business and dedupe key).
- Extended: `purchases` (provider, provider ref and payment id, status history, refunded amount, plan version, platform), `subscription_plans` (version, description, billing provider, store product ids), `subscriptions` (cancel reason).
- Old purchase indexes that conflicted are retired by `retireIndexes`; `mongo/init.js` grants the app role rights on the new collections.
- Seed plans are version 1. No existing data was deleted.

## 6. Provider configuration required

Environment (see `server/.env.example`; also passed through `docker-compose.yml`):
- `RAZORPAY_KEY_ID`, `RAZORPAY_KEY_SECRET`, `RAZORPAY_WEBHOOK_SECRET` (all three required), `RAZORPAY_CALLBACK_URL` (optional).
- `PAYMENT_POLICY_VERIFIED=true`: required before any `rzp_live_` key is accepted. Leave unset until the store policy question is answered.
- `EXTERNAL_PAYMENT_PLATFORMS`: default is all platforms in development and `web` only in production. Android and iOS in production get 409 until this is set deliberately.
- `PAYMENT_WEBHOOK_SECRET`: development reference provider only.
- Razorpay dashboard: register `https://<api-host>/webhooks/razorpay` with `payment_link.paid`, `payment_link.expired`, `payment_link.cancelled`, `refund.processed`, and also tick `payment.failed` and `refund.failed`, which are off by default.
- Google Play: `GOOGLE_PLAY_PACKAGE_NAME` and `GOOGLE_PLAY_SERVICE_ACCOUNT_JSON` (or `_FILE`); both are required or store purchases answer 501. In the Play Console the app needs in-app products matching each plan's `googleProductId`, and the service account needs access to the app. Apple App Store verification is not implemented.

## 7. Tests executed and results

| Suite | Command | Result |
|---|---|---|
| Server, in memory | `cd server && npm test` | 55 pass, 0 fail, 6 skipped (the Mongo-only suites, which need the Mongo env) |
| Server, real MongoDB 7 replica set (Docker) | serial, `--test-force-exit` | 60 pass, 0 fail, 1 skipped (the PG to Mongo migration test). Run before the last small server change (the idempotent replay of a store order now carries `productId`); that change is covered by the in-memory suite only |
| Angular | `npm test -- --watch=false` | 21 pass |
| Angular build | `npm run build` | OK; budget warning for `skills-page.css` (about 7.9 kB of 7 kB, below the error limit) |
| Flutter | `flutter analyze`, `flutter test` | no issues; 357 pass |
| End to end | Docker api image rebuilt with this code, real Mongo | Passed: OTP sign-in, 3 plans, purchase with `x-platform: android` returned a pending order, contact refused with 402, wrong-amount webhook 400, correct webhook 200 and subscription active (30 days left), payment and period history returned, refund webhook 200, subscription ended with `endReason: refunded` and payment `refunded` |

Behaviour covered by automated tests: unsigned and wrongly signed webhooks; webhook replay and duplicate event ids; two events for one order; wrong amount; unknown order; failed and cancelled; failure cannot undo a paid order; late paid after timeout or cancel; idempotent purchases; ownership checks; renewal stacking; expiry and fresh renewal; full and partial refund, over-refund rejected, refund before payment, refunding one of two stacked periods; history privacy; atomic allowance under concurrent contacts; platform routing 409; store plan without and with store billing; store receipt and restore; Razorpay link creation, signature, amount, provider-reference mismatch, refund matched by payment id, ignored events, outage, failed attempt keeps the order payable, failed refund; notification inbox privacy, dedupe, reminders, read state; Google Play verifier against a fake Google (purchased, pending, cancelled, wrong product, replay, outage); admin permissions, refund, revoke, revenue; Flutter store purchase (buy, cancel, pending, refused receipt, retry, no store), restore, notification screen, contact, purchase, history and error flows.

Not tested: anything against a real Razorpay sandbox, real Google Play (the verifier only ran against a fake), Apple, a real device purchase, load or penetration testing, the Android UI on the emulator for the new screens (widget tests only), the admin UI in a browser against the rebuilt stack (unit tests and build only).

## 8. Remaining blockers and limits

1. Payment-policy classification is unverified. Whether Google Play and Apple require their own billing for contact-access subscriptions is a policy decision I cannot make. Live payments are gated off (`PAYMENT_POLICY_VERIFIED`, production allows external payment on web only).
2. The Razorpay request and webhook shapes follow its documented Payment Links API but have not been exercised against a Razorpay sandbox. Run the sandbox before trusting them.
3. Google Play verification is implemented but only tested against a fake Google; it needs the Play Console products, a service account and a real-device test purchase. Apple App Store verification is not implemented, so iOS store plans answer 501. Google RTDN and Apple server notifications are not implemented, so a Play refund, chargeback or cancellation is not seen automatically; grace period and on-hold states are unsupported.
4. Store purchase and Restore exist for Android only (Google Play). On iOS there is no store billing.
5. Notifications are in-app only. There is no push (FCM/APNs): a business sees them when it opens the inbox, and plan reminders are created when the inbox is read.
6. A failed admin-initiated refund is recorded as failed and audited, not retried.
7. Refunds for store purchases are recorded and must be completed manually in the store console.
8. No automatic recurring renewal, by design.
9. The PG to Mongo migration test was skipped in the Mongo run.
10. `skills-page.css` is over its soft budget; new billing CSS lives in the `plans-page.ts` inline styles to avoid this.
11. The running dev stack has no webhook secret set, so reference-provider webhooks are refused until `PAYMENT_WEBHOOK_SECRET` is provided. The end-to-end run set it temporarily and the api container was then recreated without it.
12. Translations of the new text (8 languages) need review by native speakers.
13. Changes are committed locally only; nothing is pushed.
