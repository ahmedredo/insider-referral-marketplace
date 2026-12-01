# Handoff — Insider Referral Marketplace (Flutter mobile app + username login)

Read this first in a new session. It says where the work stands, how to run everything, what was decided,
and what is left. Repository: `https://github.com/ahmedredo/insider-referral-marketplace` (monorepo:
`/api`, `/backend` Spring Boot, `/web` Angular, `/mobile` Flutter).

---

## 1. Where things stand (2026-12-01)

### Branches

```
origin/main (6a131a4)        Reda's work up to "Account review, referrer nicknames and job-seeker photos"
  └─ mobile-app              merge of origin/main (0b9a34a) + mobile restyle / English only / CV links
     (username-login e55de8b is contained in mobile-app; both were pushed 2026-11-30, nothing merged into main)
```

- `mobile-app` is checked out in `D:\Apps\insider-referral-marketplace`. It contains everything.
- 2026-12-01: merged Reda's 7 new main commits. Conflicts resolved keeping username login: the username
  migration is now **V12** (main took V8–V11), `MeResponse`/`AdminUserDto`/sign-up carry `username` plus main's
  approval status / bothRoles / nickname fields, web admin + account menu show `@username`, main's new backend
  tests sign up with usernames. Backend 111 tests + web 21 tests passed after the merge.
- Local `main` fast-forwarded to `origin/main`.

### Mobile app progress (the brief's 7-step work plan)

| Step | What | State |
|---|---|---|
| 1 | App shell, theme, i18n, API client + auth, router with role routing | done |
| 2 | Auth + onboarding + referrer LinkedIn verification | done (OTP removed later) |
| 3 | Candidate flows: opportunities, detail + request sheet, my requests, profile | done |
| 4 | Referrer flows: incoming, request actions, offers, post, commissions, profile | done |
| — | Username login, two roles, opportunity details | done |
| — | **Look like the website** (2026-12-01): web design tokens 1:1 (light + dark), Inter, radii 8/12/16, IR brand mark + theme toggle (System → Light → Dark) in the top bar, brand-soft active tab, web badges / notices / dashed empty states / shimmer skeletons / dark toasts, outlined "secondary" buttons | done |
| — | **English only** like the website (Reda removed Arabic): no ar.json, no RTL, no language setting | done |
| — | **CV links** instead of PDF (API changed): "My CVs" card (add/edit/open/delete, max 5), CV picker in the request sheet, referrer opens the CV link sent with a request | done, checked on the emulator end to end |
| 5 | Request detail: live chat (STOMP), proofs, payment card, interview confirm / dispute, reports, ratings | **next** |
| 6 | Push (FCM) + deep links from taps + offline cache + notifications screen | to do |
| 7 | Polish, accessibility, bundled fonts, golden tests, integration test, iOS setup, README | to do |

### Sign-in and layout redesign (2026-12-01, web + mobile the same)

- **Google only, no passwords** for job seekers and referrers (web: Google Identity button; mobile: `google_sign_in`
  7.x, `core/auth/google_auth.dart`). Admins keep username + password on the web behind "Admin sign-in"
  (`/login?admin=1`). Google sign-up needs no username (made from the Gmail address: `sara.ali@gmail.com` ->
  `sara.ali`, `sara.ali2`...).
- **Sign-up = choose (Look for a job / Refer people, "job search included") -> Continue with Google -> one page
  about you.** Referrers also give company + job title and pick "Show my name" or "Stay anonymous" with a name
  they choose (suggestions from the now-public `/referrer/nickname-suggestions`). It is ONE backend call
  (`POST /auth/google` with `companyName`, `roleTitle`, `anonymous`, `nickname`): nothing is created if e.g. the
  nickname is taken. The company code starts right away and is shown on the next page, with "Skip for now and
  look for jobs".
- **Every referrer can look for a job** (backend: a REFERRER sign-up always gets the job-seeker profile too).
- **Mobile = one layout, nothing to switch:** tabs Jobs · Requests · My posts (referrers) · Alerts · Profile.
  Requests has "To review" / "My applications" for referrers (`listRequests(as:)`, requests carry `viewerSide`).
  Profile has a "Referring" card (company status, referrer profile, commissions, or "Start referring").
  Referrer tabs show "Confirm your company" until verified; posting / commissions redirect to the code page.
  Old paths (`/candidate/requests`, `/referrer/requests`, `/candidate/profile`...) redirect to the new tabs.
- **Local testing without Google keys:** the dev server simulates Google when `GOOGLE_CLIENT_ID` is not set
  (`backend/src/test/.../dev/DevGoogleVerifier.java`; config returns client id `dev`). Web and mobile then ask for
  any email + name instead of opening Google.
- **Real Google on Android** needs, in Google Cloud Console: an OAuth **Web** client id (set it as
  `GOOGLE_CLIENT_ID` on the backend; the app uses it as `serverClientId`) and an OAuth **Android** client with the
  package name `com.insider.insider_referral` and the SHA-1 of the signing key (`cd mobile/android; ./gradlew
  signingReport`).

### Reda's main features the mobile app does NOT use yet

- **Account review**: new accounts wait for admin approval (`Me.approvalStatus/approvalReason/approvalNote`,
  re-review request). Mobile only shows the server error; no "waiting for review" banner yet.
  The dev server skips the review (same `DEV_AUTOVERIFY` switch as the LinkedIn skip).
- **Referrer nickname + nickname picture, job-seeker photo**, chat inbox / seen / typing / edit / delete,
  clearer rejection reasons with hints.

### Known not-done / stale

- `mobile/tool/smoke_*.dart` still use phone/email (stale since the username change; `flutter analyze` reports them).
  `flutter analyze lib test` is clean.
- `node mobile/tool/sync_i18n.js` regenerates `assets/i18n/en.json` (it now decodes `\uXXXX` escapes from the web files).
- Mobile Google sign-in UI is not built (API methods `googleSignIn` / `googleConfig` exist). Needs the
  `google_sign_in` plugin + an Android OAuth client id; backend Google sign-in is off unless `GOOGLE_CLIENT_ID` is set.
- Notifications tabs (candidate + referrer) are still "coming soon" placeholders; `/requests/:id/chat` too.

---

## 2. Run it locally (Windows, no Docker)

Installed during the session (not on PATH permanently — set per shell):

- Java 21: `C:\Program Files\Eclipse Adoptium\jdk-21.0.13.10002-hotspot`
- Maven 3.9.9: `%USERPROFILE%\tools\apache-maven-3.9.9`
- Node 20.17, Flutter 3.41.9 (`D:\Downloads\flutter`), Android SDK in `%LOCALAPPDATA%\Android\Sdk`, AVD `Pixel_7_API_36`

```powershell
# backend (embedded PostgreSQL, fresh DB every start, files on local disk) — port 8090
$env:JAVA_HOME = 'C:\Program Files\Eclipse Adoptium\jdk-21.0.13.10002-hotspot'
$env:Path = "$env:JAVA_HOME\bin;$env:USERPROFILE\tools\apache-maven-3.9.9\bin;$env:Path"
$env:PORT = '8090'
cd backend; mvn spring-boot:test-run "-Dspring-boot.run.main-class=com.insider.dev.DevServer"

# web — http://localhost:4200 (proxies /api to 8090)
cd web; npm install; $env:API_TARGET = 'http://localhost:8090'; npm start

# mobile — Android emulator reaches the host as 10.0.2.2:8090 (default API_BASE)
cd mobile; flutter pub get; flutter run -d emulator-5554
# another backend: flutter run --dart-define=API_BASE=https://staging.example.com
```

- Dev admin: username **`admin`** / `admin12345` (web only; admin accounts are web-only on mobile).
- Login is rate limited: 10 attempts per username per 15 min (smoke scripts log in as admin once per run).
- **LinkedIn verification is skipped on the dev server.** When a referrer submits company + role, the request is
  approved at once as the seeded admin (profile → VERIFIED, VERIFICATION_APPROVED notification, audit entry).
  Code: `backend/src/test/java/com/insider/dev/AutoApproveVerificationService.java`, wired in `DevServer`.
  It is on the test classpath only, so it is never in the production jar and `mvn test` is unaffected.
  To test the real admin flow: `$env:DEV_AUTOVERIFY = 'false'` before starting the dev server. On startup the
  log prints `[dev] LinkedIn verification is AUTO-APPROVED …` when the skip is on.

### Emulator gotchas on this PC (Windows 11 build 26300)

- The emulator fails with `WHPX: Failed to setup partition, hr=80070005` unless started **as administrator**:
  `Start-Process -Verb RunAs -FilePath "$env:LOCALAPPDATA\Android\Sdk\emulator\emulator.exe" -ArgumentList '-avd','Pixel_7_API_36','-no-boot-anim'`
  (the user approves a UAC prompt).
- The emulator treats the mouse as a stylus → Gboard showed a handwriting toolbar instead of a keyboard.
  Fixed on the AVD: `adb shell settings put secure stylus_handwriting_enabled 0` (undo: `settings delete …`)
  and `hw.keyboard=yes` in `%USERPROFILE%\.android\avd\Pixel_7_API_36.avd\config.ini`
  (backup `config.ini.bak-before-hwkeyboard`). Not an app bug.

### Checks

```powershell
cd backend; mvn test            # 106 tests (embedded PostgreSQL when Docker is absent)
cd web; npm run test:ci         # 21 tests, headless Chrome
cd mobile; flutter analyze; flutter test     # see "stale" note above
cd mobile; dart run tool/smoke_auth.dart <backend log> http://localhost:8090   # stale after username change
```

---

## 3. Decisions made (keep them)

### Backend / web (branch `username-login`)

- **Login = username + password.** Username: 3–30 of `a-z 0-9 . _`, not starting/ending with `.`,
  case-insensitive (stored lowercase), unique. Errors `USERNAME_TAKEN`, `INVALID_USERNAME`;
  `BAD_CREDENTIALS` = "wrong username or password".
- **No email on sign-up/login.** Google accounts keep their Google email (it links the Google identity).
  Migration `V12__username_login.sql` (was V8; renumbered after main added V8–V11) gave existing accounts a username from their email
  (`sara@x.com` → `sara`, `sara2` if taken), made `username` required + unique and `email` optional.
- Google sign-up also asks for a username (web suggests one from the Google email).
- Admin seeded from `ADMIN_USERNAME` (default `admin`) + `ADMIN_PASSWORD` (compose files, `.env.example`, DevServer updated).
- Consequences accepted: no password reset, no notification emails for username accounts, blocking
  stops re-registration only by LinkedIn (+ Google email).
- **Job link is optional on every post** (2026-11-30). The backend no longer returns `JOB_LINK_REQUIRED`.
  Ticking "Internal role" hides the job link field on web + mobile and no link is sent. Duplicate detection
  only works when a link or job ID is given.

### Mobile (from the user's brief — still the rules)

- Candidates + referrers only; admin stays web-only. **Match the web's flows and wording** (user asked to keep the
  mobile UI like the web). **English only** since 2026-12-01 (was Arabic-first; the website dropped Arabic).
- Riverpod (Notifier/AsyncNotifier), go_router, dio, flutter_secure_storage, file_picker + flutter_image_compress,
  url_launcher, intl, Material 3, Inter via google_fonts (bundle the font in step 7).
- Colours/shapes come only from `core/theme/app_theme.dart` (`AppColors` = the web's `styles.scss` tokens); keep them in sync with the web.
- API contract only — **do not invent endpoints**; if the API lacks something, list it (README "API gaps").
- Auth: `X-Client: mobile` header (refresh token in body), refresh token only in secure storage, access token in
  memory, one shared refresh for parallel 401s, sign out only when the server rejects the refresh.
- Privacy: anonymous referrers never show name/photo/LinkedIn (use `core/privacy.dart`); chat messages only
  carry `senderRole` + `mine`, ADMIN = "Platform team"; InstaPay number only in the candidate's payment step;
  don't log tokens or CV contents.
- UX: skeletons not spinners, empty/error/offline states, primary action in a sticky bottom bar,
  confirmations as bottom sheets saying exactly what happens, copy buttons, haptics, 48dp targets, dark mode.
- Do not change backend behaviour unless the user asks (they did ask for the username change).

---

## 4. Mobile code map (`/mobile`)

```
lib/app/            router.dart (go_router, shells, routes), redirect.dart (pure rules, unit-tested),
                    paths.dart (every path; push links map here), shells.dart (bottom navs)
lib/core/api/       models.dart (typed mirror of openapi.yaml), api.dart (one method per operationId),
                    auth_interceptor.dart, api_error.dart
lib/core/auth/      session.dart (SessionController: restore/login/register/switchRole/signOut,
                    sessionKeyProvider = (account, role)), token_store.dart
lib/core/           config.dart (API_BASE, ws url, resolveFileUrl), files.dart (pick/compress/upload/open),
                    i18n/, theme/, preferences.dart, privacy.dart, catalog.dart
lib/features/       auth/ (onboarding, login, register), candidate/, opportunities/ (list, detail, request sheet,
                    badges, follow company), referrer/ (incoming, offers, post, commissions, profile, verification),
                    requests/ (list, detail with actions + timeline), common/ (widgets, forms, sheets,
                    settings, role_switch, placeholders)
assets/i18n/        en.json GENERATED by `node tool/sync_i18n.js` from the web dictionary;
                    app-only strings in en.mobile.json (keys prefixed `m.`)
tool/               sync_i18n.js, smoke_lib/auth/candidate/referrer.dart (run the real Api against a dev backend)
test/support/       fakes.dart (FakeAdapter, meJson, tokens), app_harness.dart (pumpApp: real session + Dio, tall viewport)
```

Patterns that matter:
- All bottom sheets use `useRootNavigator: true` (otherwise the tab bar covers them).
- `StickyActionScaffold` puts the bar in the Scaffold's bottom slot (snack bars appear above it).
- Role switching always goes through `/switch-role?to=…&next=…` with `context.go` (replaces the old role's pages);
  `RequestDetailController` throws `RoleSwitchNeeded` when a request belongs to the other role.
- Dev server returns relative signed URLs (`/dev-files?key=…`); `AppConfig.resolveFileUrl` resolves them.
- Proof photos are compressed to 1600px JPEG; CV ≤ 5 MB PDF, proofs ≤ 10 MB, checked before upload.
- Verification screen: after "change company/role" a new verification (new id) closes the form, so an approved
  result shows the approved view (fixed 2026-11-30; before, the screen stayed on the form).

---

## 5. Known issues to report / fix

- **Backend bug (still on main):** reusing a rotated refresh token is refused but does **not** revoke the other
  sessions — `AuthService.refresh` calls `revokeAllForUser` and then throws `ApiException` inside the same
  `@Transactional`, so it rolls back. Likely fix: `@Transactional(noRollbackFor = ApiException.class)` like
  `verifyPhone` used to have. Not changed (user decides).
- **API gaps** (listed in `mobile/README.md`): no password reset; no endpoint to change `locale` after sign-up;
  OPPORTUNITY_EXISTS carries the existing id only inside the message text ("… id=42").
- `mobile/README.md` still describes phone OTP in places — update in step 7.

---

## 6. What to do next (in order)

1. **Optional cleanup first:** bring `mobile/test` and `mobile/tool/smoke_*` up to date with username login
   (fakes already use `username`/`roles`; remaining failures are in old phone/email assumptions), re-run
   `flutter analyze && flutter test`.
2. **Step 5 — request detail** (`lib/features/requests/request_detail_screen.dart` has the base):
   - Live chat: port the STOMP 1.2 client from `web/src/app/core/realtime.service.ts` (frame/parse + tests),
     `web_socket_channel`, CONNECT with `Authorization: Bearer <access>`, subscribe `/user/queue/chat` and
     `/user/queue/notifications`, reconnect with backoff using a FRESH token, on reconnect fetch
     `GET /requests/{id}/chat?afterId=<lastId>`. Optimistic send with sending/failed + tap to retry, composer above
     the keyboard, attachment preview (upload `CHAT_ATTACHMENT`). Chat is writable from UNDER_REVIEW until the
     request ends, readable forever. Chat tab at `/requests/:id/chat`.
   - Proofs list + add (REFERRAL/INTERVIEW), payment card (`GET /requests/{id}/payment`): candidate sees amount +
     InstaPay `payTo` with copy button + "upload transfer screenshot" (`markPaid`); referrer sees net, "I received the
     money" (`confirmPaymentReceived`), "Remind candidate" once a day (`remindCandidate`).
   - Interview confirm (`confirmInterview`) / "That's not true" (`disputeInterview`), report problem
     (`createReport` with attachments), rating after COMPLETED / NOT_SELECTED (`myRating` / `rate`).
   - Web reference: `web/src/app/features/requests/{request-detail,chat-panel,payment-panel,proofs-panel}.component.ts`.
3. **Step 6:** firebase_core + firebase_messaging (run with push disabled when google-services.json /
   GoogleService-Info.plist are missing), `POST /devices {token, platform}` after login, `DELETE /devices/{token}` on
   logout, map `data.link` (`/requests/42`, `/requests/42/chat`, `/opportunities/7`, `/referrer/commissions`,
   `/referrer/verification`, `/referrer/profile`, `/opportunities/7?join=1` for colleagues) from background /
   terminated / foreground taps; notifications screen grouped by day, swipe to mark read; cache last lists offline.
4. **Step 7:** bundle Cairo/Inter fonts, accessibility pass (Semantics, 200% text, TalkBack in RTL, contrast),
   golden tests (AR RTL + EN LTR, light + dark), integration_test (register candidate + referrer → verify via
   admin API → request → accept → chat → referred → interview → payment → rating), Android POST_NOTIFICATIONS +
   notification channel + app links, iOS push capability / usage descriptions / localizations, README.
5. Ask the user before pushing branches or opening PRs.

Commit after each step with a clear message ending with:
`Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`
