# Developer Account Checklist (2026-12-24)

No account was created or accessed. Registration, identity verification and payment must be completed by the account owner through the official provider flows. Do not share passwords, one-time codes, card details or identity documents in any chat or ticket.
Fees, thresholds and policies change; confirm each on the provider's official page before paying.

## Google Play Console

| Item | Detail |
|---|---|
| Where | Google Play Console sign-up (play.google.com/console) |
| Account types | Personal or Organization |
| Fee | One-time registration fee (historically USD 25) |
| Identity | Government ID verification of the account owner; contact email and phone verification; Organization accounts need a D-U-N-S number and legal entity details; a payments profile |
| Documents | Government ID; for Organization: business registration and D-U-N-S |
| Security | Google account with 2-Step Verification; a dedicated account, not a personal mailbox |
| Before first production release | Personal accounts created recently have been required to run a closed test with a minimum number of testers for a minimum number of days before production access. Confirm the current numbers in Play Console help. |
| App requirements | Data safety form, privacy policy URL, content rating, target audience, account deletion URL and in-app deletion path (applies because the app has accounts), signed Android App Bundle, Play App Signing |
| Payments | Digital goods or services sold in the app generally must use Google Play Billing. Review whether a contact-access subscription is in scope before using an external checkout (blocker B6). |
| Remaining manual actions | Register, verify identity, create the app listing, complete the forms, add testers |

## Apple Developer Program

| Item | Detail |
|---|---|
| Where | Apple Developer Program enrollment (developer.apple.com/programs/enroll) |
| Account types | Individual or Organization |
| Fee | Annual membership (historically USD 99 per year, charged in local currency); fee waivers exist only for eligible nonprofits, education and government |
| Identity | Apple Account with two-factor authentication; Individual needs government ID verification; Organization needs legal entity status, a D-U-N-S number, a public website and authority to sign for the company |
| Documents | Government ID; for Organization: D-U-N-S, legal entity proof |
| Security | Dedicated Apple Account, two-factor authentication on |
| App requirements | App Store Connect record, privacy policy URL, App Privacy details, account deletion inside the app (required for apps with account creation), App Review test account with working OTP, signing certificates and provisioning managed by Xcode |
| Payments | Digital goods or services must use In-App Purchase unless an exception applies; review guideline 3.1 for the contact-access subscription (blocker B6). |
| Build requirement | A Mac with Xcode (available) and an iOS build of the Flutter app, which has not been built or tested in this audit |
| Remaining manual actions | Enroll, wait for approval, create the App Store Connect app, provide review credentials |

## AWS account

| Item | Detail |
|---|---|
| Where | AWS account sign-up (aws.amazon.com, "Create an AWS account") |
| Account type | Standard account; use AWS Organizations later if more than one environment |
| Fee | No registration fee; pay-as-you-go. New accounts may receive free-tier credits; confirm current terms on the AWS Free Tier page |
| Identity | Email, phone verification, billing address, payment card; Indian accounts may need additional KYC and tax details (GST) |
| Documents | Business or personal tax details if invoicing is needed |
| Security | MFA on the root user, then stop using root; IAM Identity Center admin user; billing budget alert; CloudTrail enabled |
| Remaining manual actions | Create the account, enable MFA, create the admin user, set budgets, request any service quota increases |

## Other external accounts the plan will need (not created)

| Need | Why | Status |
|---|---|---|
| SMS/OTP provider (plus DLT registration in India) | Mobile login and phone change | Not chosen |
| Payment gateway (test mode first) or store billing | Subscriptions | Not chosen |
| Domain name and email | HTTPS, store listings, support contact | Not verified |
| Maps tile provider or hosted OSM tiles with proper terms | Production map | Not chosen |
