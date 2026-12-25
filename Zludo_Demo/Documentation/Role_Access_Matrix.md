# Zludo Role Access Matrix

Sources: (a) behaviour observed in the demo captures, (b) role definitions read from the code in `server/admin/permissions.js` and `admin-web/src/app/app.routes.ts`.
Legend: **Yes** = observed in the capture. **No** = the screen or action does not exist for that role in the UI that was seen. **Code** = defined in code but not exercised in the demo (only the Super Admin account was used).

## 1. Mobile app roles

| Capability | Worker | Business user (no plan) | Business user (active plan) |
|---|---|---|---|
| Language selection | Yes | Yes | Yes |
| Sign in with mobile number and one-time code | Yes | Yes | Yes |
| Create and edit own profile | Yes | Yes | Yes |
| Choose skills offered | Yes | No | No |
| Switch Available for Work | Yes | No | No |
| Search workers by area, location and skill | No | Yes | Yes |
| View worker details (name, availability, distance range, skills) | No | Yes | Yes |
| View plans and start a payment | No | Yes | Yes (Extend shown) |
| Reveal worker phone number | No | No (plan required) | Yes, if the worker has allowed contact |
| Contact a worker who has not allowed contact | No | No | No (toast: This worker has not allowed contact yet.) |
| Privacy policy, consent, help, delete account, log out | Yes | Yes | Yes |

Evidence: Worker/01 to 31, Business_User/01 to 36. The business "no plan" state is Business_User/19 and 20; the "active plan" state is Business_User/23, 24 and 28.

## 2. Administrator console

Single sign-in path for every administrator: email and password, then an authenticator code. Navigation items are shown only when the signed-in role holds the permission named in the route.

### Route permissions (code)

| Page | Route | Permission required |
|---|---|---|
| Overview | /dashboard | dashboard.read |
| Workers | /workers | workers.read |
| Business users | /business-users | businesses.read |
| Skills | /skills | skills.read |
| Subscriptions | /subscriptions | subscriptions.read |
| Payments | /payments | payments.read |
| Plans | /plans | subscriptions.read |
| Audit logs | /audit-logs | audit.read |
| Access denied | /access-denied | shown when a permission is missing |

### Role definitions (code)

| Role | Permissions defined |
|---|---|
| super_admin | All (wildcard) |
| operations_admin | dashboard.read, workers.read/write, businesses.read/write, verifications.write, skills.read/write, complaints.read/write, support.read/write, privacy.read/write, config.read, audit.read |
| finance_admin | dashboard.read, subscriptions.read/write, payments.read, reports.revenue, audit.read |
| support_admin | dashboard.read, workers.read, businesses.read, complaints.read/write, support.read/write, privacy.read/write |

### What each console role can open (derived from the two tables above)

| Page | super_admin | operations_admin | finance_admin | support_admin |
|---|---|---|---|---|
| Overview | Yes (observed) | Code | Code | Code |
| Workers | Yes (observed) | Code | No | Code |
| Business users | Yes (observed) | Code | No | Code |
| Skills | Yes (observed) | Code | No | No |
| Subscriptions | Yes (observed) | No | Code | No |
| Payments | Yes (observed) | No | Code | No |
| Plans | Yes (observed) | No | Code | No |
| Audit logs | Yes (observed) | Code | Code | No |

Notes
- Only the Super Admin account was created and used in the demo. The other three roles were not signed in, so their rows are derived from the code and were not observed.
- Permissions such as complaints, support, privacy, config, verifications and revenue reports are defined in the role table, but the web console navigation has no page for them.
- Records pages show masked phone numbers to the signed-in administrator.
- The skill and plan edit dialogs were opened and cancelled; no write action was executed.
