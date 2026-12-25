# Zludo Feature List

Scope: features observed working in the demo run (Android emulator debug build, Angular admin console in a browser, isolated demo database).
Status values: **Implemented** (exercised in the capture), **Partial** (works with a caveat), **Simulated** (works only because a provider was replaced by a test stand-in), **Not captured** (exists on screen but was deliberately not executed), **Not present** (no such feature was found in the build).
Evidence names refer to files under `Screenshots/` and to the captions in `Videos/`.

## 1. Shared mobile features (Worker and Business user)

| Feature | Status | Evidence | Notes |
|---|---|---|---|
| Language selection on first launch | Implemented | Worker/01, Worker/02, Business_User/01 | Hindi was selected on the worker run. |
| Role selection (I Want to Work / I Need Workers) | Implemented | Worker/03, Business_User/02 | Decides which app experience follows. |
| Mobile number entry with +91 prefix and validation | Implemented | Worker/04, 05, 06; Business_User/03, 04 | Invalid number shows an inline error. Numbers must start with 6 to 9. |
| One-time code sign-in (6 digits, auto-verify) | Implemented | Worker/07, 08; Business_User/05 | Wrong code is rejected. Code delivered by the development console provider, no SMS sent. |
| Location permission request | Implemented | Worker/15, Business_User/09 | Android system dialog. |
| Help and support screen | Implemented | Worker/28, Business_User/32 | |
| Privacy consent screen | Implemented | Worker/27, Business_User/33 | |
| Delete account screen | Not captured (screen only) | Worker/29, Business_User/34 | The confirmation was not submitted, to protect demo data. |
| Log out with confirmation | Implemented | Worker/30, 31; Business_User/35, 36 | A "session expired" toast was seen once after a normal logout (see report). |

## 2. Worker features

| Feature | Status | Evidence | Notes |
|---|---|---|---|
| Create profile (name) | Implemented | Worker/09, 10 | |
| Profile photo: prompt, crop, preview, save | Implemented | Worker/11 to 14 | A placeholder image was used. The system photo picker itself was not captured. |
| Worker home with availability and skills | Implemented | Worker/16, 19, 20 | |
| Skills list and multi-select | Implemented | Worker/17, 18 | |
| Available for Work switch | Implemented | Worker/20 | Only available workers appear in business searches. |
| Profile view | Implemented | Worker/21, 22 | Worker area text and experience are initialised from client-side defaults. |
| Edit profile | Implemented | Worker/23 | |
| Change language | Implemented | Worker/24 | |
| Change mobile number | Implemented | Worker/25 | Screen captured, change not completed. |
| Privacy policy | Implemented | Worker/26 | |

## 3. Business user features

| Feature | Status | Evidence | Notes |
|---|---|---|---|
| Create business profile (name, optional photo) | Implemented | Business_User/06, 07, 08 | Photo step skipped. |
| Search by area name | Partial | Business_User/11, 12, 13 | Returned the same workers as the GPS search in this run. |
| Search by device location | Implemented | Business_User/14 | Emulator GPS set with a mock fix. |
| Skill selection (one or more) | Implemented | Business_User/15 | |
| Nearby results with distance ranges (Under 1 km, About 2.5 km) | Implemented | Business_User/16, 17, 18 | Radius shown as Within 5 km. Map has no tiles because the emulator was offline. |
| Worker details | Implemented | Business_User/19, 26 | |
| Plan list | Implemented | Business_User/20 | Monthly (199 rupees, 30 days) and Quarterly (499 rupees, 90 days, marked Recommended) were visible on screen. |
| Payment flow | Simulated | Business_User/21, 22, 23 | Checkout address is unreachable by design. Payment settled by a signed test webhook. Leaving checkout shows Payment pending, Stop waiting cancels the order. |
| Subscription status | Implemented | Business_User/28 | Shows Subscription active with a validity date based on the emulator clock. |
| Contact a worker (number revealed, Call Now) | Implemented | Business_User/24 | Number is a dummy number. Call Now and WhatsApp were not triggered. A debug overflow stripe is visible on this sheet. |
| Worker who has not allowed contact | Implemented | Business_User/26, 27 | Toast: This worker has not allowed contact yet. |
| Business profile | Partial | Business_User/29, 30, 31 | Owner name, address and rating are client-side placeholder defaults. |

## 4. Administrator console

| Feature | Status | Evidence | Notes |
|---|---|---|---|
| Sign-in with email and password | Implemented | Admin/01, 02 | Password field masked. |
| Second factor (authenticator code) | Implemented | Admin/03 | |
| Overview dashboard | Implemented | Admin/04 | |
| Workers list with search | Implemented | Admin/05, 06 | Phone numbers masked. |
| Business users list | Implemented | Admin/07 | |
| Skills catalogue and edit dialog | Implemented | Admin/08, 09 | Dialog opened and cancelled. |
| Subscriptions list | Implemented | Admin/10 | |
| Payments list | Implemented | Admin/11 | Includes the order cancelled in the app (Pending). |
| Plans list and edit dialog | Implemented | Admin/12, 13 | Dialog opened and cancelled. |
| Audit logs | Implemented | Admin/14 | |
| Sign out | Implemented | Admin/15 | |
| Language management | Not present | | No page or route exists. |
| Application configuration | Not present | | No page or route exists. |
| Analytics | Not present | | No page or route exists. |

## 5. Items shown in the deck as proposals

Real SMS and payment providers, notifications, analytics, language and configuration pages, real profile data for owner and address, and iOS validation are listed on the "Possible future enhancements" slide as **Proposed**. None of these is implemented or claimed.
