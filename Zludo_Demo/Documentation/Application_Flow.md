# Zludo Application Flow

Flows below were walked through in the capture runs. Screen numbers refer to files in `Screenshots/`.

## 1. Platform overview

```mermaid
flowchart LR
    W[Worker app] --> API[REST API]
    B[Business user app] --> API
    A[Admin console] --> API
    API --> DB[(MongoDB)]
    API -.-> OTP[OTP provider: console in demo]
    API -.-> PAY[Payment gateway: simulated by signed webhook]
```

Solid arrows were used in the demo. Dotted arrows are external services that were replaced by stand-ins.

## 2. Sign-in (both mobile roles)

```mermaid
flowchart TD
    L[Launch] --> LANG[Choose language]
    LANG --> ROLE{Role}
    ROLE -->|I Want to Work| PH[Enter mobile number]
    ROLE -->|I Need Workers| PH
    PH --> OTP[Enter 6-digit code]
    OTP -->|wrong code| OTP
    OTP --> NEW{First sign-in?}
    NEW -->|yes| PROF[Create profile: name, optional photo]
    NEW -->|no| HOME[Home]
    PROF --> LOC[Location permission]
    LOC --> HOME
```

## 3. Worker flow

| Step | Screen | Evidence |
|---|---|---|
| 1 | Language, role | Worker/01, 02, 03 |
| 2 | Mobile number, validation error, valid entry | Worker/04, 05, 06 |
| 3 | One-time code, wrong code, correct code | Worker/07, 08 |
| 4 | Name | Worker/09, 10 |
| 5 | Photo: prompt, crop, preview, saved | Worker/11 to 14 |
| 6 | Location permission | Worker/15 |
| 7 | Home with no skills, then skills list and selection | Worker/16, 17, 18, 19 |
| 8 | Switch to Available for Work | Worker/20 |
| 9 | Profile, edit profile | Worker/21, 22, 23 |
| 10 | Change language, change mobile number | Worker/24, 25 |
| 11 | Privacy policy, consent, help | Worker/26, 27, 28 |
| 12 | Delete account screen (not submitted) | Worker/29 |
| 13 | Log out, confirmation, role screen | Worker/30, 31 |

## 4. Business user flow

```mermaid
flowchart TD
    HOME[Business home] --> LOCSEL{Set location}
    LOCSEL -->|area name| AREA[Which area?]
    LOCSEL -->|device location| GPS[My location]
    AREA --> SK[Choose skills]
    GPS --> SK
    SK --> FIND[Find Workers]
    FIND --> RES[Workers found within 5 km]
    RES --> DET[Worker details]
    DET --> CONTACT{Active plan?}
    CONTACT -->|no| PLAN[Choose Your Plan]
    PLAN --> PAY[Checkout]
    PAY -->|left without paying| PEND[Payment pending]
    PEND -->|Stop waiting| CANC[Payment cancelled]
    PAY -->|payment confirmed| DET
    CONTACT -->|yes| ALLOW{Worker allows contact?}
    ALLOW -->|yes| NUM[Contact sheet: number, Call Now]
    ALLOW -->|no| TOAST[Toast: not allowed contact yet]
```

| Step | Screen | Evidence |
|---|---|---|
| 1 | Language, role | Business_User/01, 02 |
| 2 | Mobile number, one-time code | Business_User/03, 04, 05 |
| 3 | Business name, optional photo (skipped), location permission | Business_User/06 to 09 |
| 4 | Home, area sheet, area entered, area selected | Business_User/10 to 13 |
| 5 | Device location, skills selected | Business_User/14, 15 |
| 6 | Searching, results, expanded list | Business_User/16, 17, 18 |
| 7 | Worker details | Business_User/19 |
| 8 | Choose plan, payment pending, payment cancelled | Business_User/20, 21, 22 |
| 9 | Payment confirmed, back at worker details | Business_User/23 |
| 10 | Contact sheet | Business_User/24 |
| 11 | Second search, worker who has not allowed contact, toast | Business_User/25, 26, 27 |
| 12 | Subscription tab (active) | Business_User/28 |
| 13 | Profile, help, consent, delete account screen | Business_User/29 to 34 |
| 14 | Log out | Business_User/35, 36 |

## 5. Payment simulation

1. The app creates an order through the API and opens the checkout address.
2. The checkout address is unreachable by design (a reserved test domain), so no payment page loads.
3. Returning to the app without a confirmation shows Payment pending with Check Again and Stop waiting.
4. Stop waiting cancels the order (Payment cancelled).
5. For the successful path, the demo script sends a signed webhook to the demo API. The app then recognises the active plan and returns to the worker details screen.

No real money, card, UPI or gateway account was involved.

## 6. Administrator flow

```mermaid
flowchart LR
    S[Sign in: email and password] --> M[Authenticator code]
    M --> O[Overview]
    O --> WK[Workers]
    O --> BU[Business users]
    O --> SK[Skills]
    O --> SU[Subscriptions]
    O --> PA[Payments]
    O --> PL[Plans]
    O --> AU[Audit logs]
    AU --> OUT[Sign out]
```

| Step | Screen | Evidence |
|---|---|---|
| 1 | Sign-in, credentials entered, MFA prompt | Admin/01, 02, 03 |
| 2 | Overview | Admin/04 |
| 3 | Workers, search | Admin/05, 06 |
| 4 | Business users | Admin/07 |
| 5 | Skills, edit dialog (cancelled) | Admin/08, 09 |
| 6 | Subscriptions, payments | Admin/10, 11 |
| 7 | Plans, edit dialog (cancelled) | Admin/12, 13 |
| 8 | Audit logs | Admin/14 |
| 9 | Sign out | Admin/15 |

## 7. End-to-end story used in the videos

1. A worker signs up, picks skills and switches to Available for Work.
2. A business user signs up, searches by area or device location and skill, and finds available workers.
3. The business user opens a worker, is asked for a plan, and subscribes (simulated payment).
4. The business user contacts a worker with an active plan. A worker who has not allowed contact cannot be contacted.
5. An administrator signs in with a second factor and sees the workers, business users, subscriptions, payments and audit logs.
