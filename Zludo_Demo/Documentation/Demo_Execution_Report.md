# Zludo Demo Execution Report

This report states how the demo package was produced, what was verified, and what was not. Nothing in the package was invented: every screenshot and video frame comes from the running application.

## 1. Environment

| Item | Value |
|---|---|
| Mobile app | Flutter debug build, package `com.tkm.ownapp.my_app` |
| Device | Android emulator, 1080x1920, Android 16 |
| Emulator clock | 25 Dec 2026 (so the subscription reads "Valid until 24 Jan 2027") |
| API | Node 22 service in an isolated container on 127.0.0.1:8082 |
| Database | MongoDB database `zludo_demo` (separate from the development database) |
| OTP provider | Console provider: codes are printed to the API log, no SMS is sent |
| Payments | Simulated (see section 4) |
| Admin console | Angular build served on 127.0.0.1:4210, driven with Playwright and Microsoft Edge |
| Development stack | Not touched. It kept running on ports 8080 and 8081 throughout |

The app source (`my_app/`) has no changes from this work. No file under `my_app/lib` or `admin-web/src` is newer than the first demo tool. The uncommitted MongoDB-port changes in `server/`, `admin-web/`, `docker-compose.yml` and `docs/` existed before the demo work and are unchanged by it.

## 2. Deliverables

| Deliverable | Result |
|---|---|
| `Screenshots/Worker` | 31 images |
| `Screenshots/Business_User` | 36 images |
| `Screenshots/Admin` | 15 images |
| `Videos/Worker_Demo.mp4` | 4 min 54 s |
| `Videos/Business_User_Demo.mp4` | 5 min 33 s |
| `Videos/Admin_Demo.mp4` | 1 min 20 s |
| `Videos/Complete_Application_Demo.mp4` | 11 min 58 s |
| `Presentation/Zludo_Product_Demo.pptx` | 25 slides, 16:9 |
| `Documentation/` | Feature_List, Role_Access_Matrix, Application_Flow, this report |

All videos are 1920x1080, 30 fps, H.264, with no audio. The folder `tools/` holds the capture, assembly and build scripts so the package can be rebuilt. `tools/_work` holds intermediate recordings and can be deleted to save about 89 MB.

## 3. Method

- **Phone screens:** driven by scripted `adb` input (taps, text, back) against the emulator. Stills use `screencap`. Videos use `screenrecord`.
- **Admin console:** driven by Playwright. Stills are page screenshots. Video is Playwright's recorder.
- **Post-processing, stills:** the first frame of the stale green recording buffer was removed and the keyboard toolbar was avoided. Images were otherwise left as captured.
- **Post-processing, videos:** captions and a title panel were added with ffmpeg. Phone recordings were placed on a 1920x1080 canvas and converted from variable to a fixed 30 fps. The admin video carries a visible pointer ring injected into the page by the capture script. Nothing was added to the app or the console.
- **Presentation:** built with python-pptx from the real screenshots. Proposed features are on their own slide, labelled "Proposed".
- **Data:** dummy only. Mobile numbers are of the form +9160000000NN, names are invented, profile photos are generated placeholders.
- **Admin role:** only the Super Admin demo account was used. It was created for this demo in the demo database.

## 4. Payment simulation

No real payment was made and no gateway account was used.

1. The app creates an order and opens the checkout address. The address is a reserved test domain, so no checkout page loads.
2. Going back to the app without a confirmation shows "Payment pending". "Stop waiting" shows "Payment cancelled". That order is the Pending payment seen in the admin Payments page.
3. For the paid path, the capture script posted a signed webhook to the demo API. The app then showed the active plan.

The Chrome checkout page itself was not captured because it does not exist in this setup.

## 5. Placeholders in the app

These values are fixed in the app code on the client side. They are not data from the account that was signed in:

- Owner "Mr. Sharma", address "Sector 12, Near Bus Stand" and rating 4.6 on worker details.
- Worker area "Sector 12" and experience 5 on result cards.

They appear in the screenshots as the app shows them. They were not changed.

## 6. Not present in the admin console

The console has no pages for language management, app configuration or analytics. Complaints, support, privacy, configuration, verifications and revenue reports have permissions in the role table but no pages. These are not shown or claimed in the package.

## 7. Not captured

- The system photo picker (outside the app).
- The browser checkout page.
- Destructive or external actions: confirming Delete Account, Call Now, WhatsApp.
- Saving a row edit in the admin console. The skill and plan edit dialogs were opened and cancelled.
- iOS. Only the Android emulator was run.
- Administrator roles other than Super Admin. Their access is documented from the permission table in the code, not from a signed-in session.

## 8. Observations

These were noticed during capture. None were changed.

| # | Observation | Where |
|---|---|---|
| 1 | A "Session expired" message appears after a normal log out. | Worker and business log out |
| 2 | A yellow and black "BOTTOM OVERFLOWED BY 25 PIXELS" stripe shows on the worker contact sheet. It is a debug-build marker and a layout issue on this screen size. | Business_User/24 |
| 3 | The map shows an offline grid with no map tiles. | Business search |
| 4 | Searching by area name returned the same workers as device location. | Business search |
| 5 | Distances are shown as ranges, not exact values. | Search results |
| 6 | With skills already selected, "My location" starts the search immediately. | Business home |
| 7 | A worker who has not allowed contact shows "This worker has not allowed contact yet." | Business_User/27 |
| 8 | The keyboard's floating toolbar is visible in the business video while the area is typed. It is a recording artifact of the emulator keyboard. | Business video |
| 9 | The status bar shows "3G". It is the emulator's network label. | All phone captures |
| 10 | Admin payments and audit logs contain only the demo runs, so they are short. | Admin |

## 9. Validation performed

| Check | Result |
|---|---|
| Each of the four videos decodes end to end with no errors | Pass |
| Video format 1920x1080, 30 fps, H.264 | Pass |
| Sample frames from all videos reviewed | Pass |
| Screenshots reviewed as contact sheets | Pass |
| PPTX opens in python-pptx (25 slides) and in PowerPoint | Pass |
| PPTX structural audit (shapes inside the slide, no overlaps) | 0 problems |
| Credential values found in docs, scripts or PPTX | None |
| Credentials file is git-ignored and mode 600 | Yes |
| Changes to `my_app/` | None |
| Development API and admin still answering | Yes (API 401 without a token, admin 200) |

Limits of the validation:

- The PPTX was not rendered to images, because no renderer was available in this environment. Layout was checked structurally, and slides should be glanced through once in PowerPoint before presenting.
- The videos were checked by decoding and sampled frames, not played in real time end to end by a person.
- Real SMS, real payments, push notifications and iOS were not tested.

## 10. Notes for presenting

- Use the Complete_Application_Demo video for a single walkthrough, or the three role videos for focused sessions.
- Slide 23 (partial) and slide 24 (proposed) should be presented as such. Slide 24 lists ideas, not features that exist.
- Dates in the screenshots follow the emulator clock (December 2026).
- The demo credentials are in `tools/.demo-credentials` (git-ignored). Delete the file before sharing the folder.
