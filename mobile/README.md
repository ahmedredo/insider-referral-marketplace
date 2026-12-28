# ProLink — mobile (Flutter, Android + iOS)

Candidates and referrers only; admin stays on the web. The Angular app in `/web` is the reference for
behaviour and wording.

## Run against the local backend

```bash
# 1. backend (embedded PostgreSQL; dev admin admin@local.test / admin12345)
cd backend && PORT=8090 mvn spring-boot:test-run -Dspring-boot.run.main-class=com.insider.dev.DevServer

# 2. app
cd mobile
node tool/sync_i18n.js      # regenerate assets/i18n/en.json from the web dictionaries
flutter pub get
flutter run                 # Android emulator -> http://10.0.2.2:8090, iOS simulator -> http://localhost:8090
flutter run --dart-define=API_BASE=https://staging.example.com   # any other backend
```

The WebSocket URL is derived from `API_BASE` (`http` → `ws`, `https` → `wss`, path `/ws`). While signed in the app keeps
one STOMP connection there, like the website (`lib/core/realtime.dart`): chat messages, edits, deletes, read receipts,
"typing…" and new notifications arrive live; screens also refresh now and then, so nothing depends on it.
Debug Android builds allow plain HTTP only to `10.0.2.2`, `localhost` and `127.0.0.1`
(`android/app/src/debug/res/xml/network_security_config.xml`); release builds are HTTPS-only.

### iOS

Needs Xcode and CocoaPods (`brew install cocoapods`); the first `flutter run` / `flutter build ios` installs the pods.

```bash
open -a Simulator
flutter run -d "iPhone 17 Pro"            # the simulator reaches the dev backend at http://localhost:8090
flutter build ios --simulator --debug     # or just build: build/ios/iphonesimulator/Runner.app
```

- Plain HTTP is allowed only to local addresses (`NSAllowsLocalNetworking`: localhost, `192.168.x.x`, `*.local`), so a
  real iPhone on the same Wi-Fi works with `--dart-define=API_BASE=http://<LAN_IP>:8080` (see `docker-compose.phone.yml`);
  everything on the internet stays HTTPS-only. iOS asks once for local-network access.
- Sign in with Google needs an **iOS** OAuth client id (Google Cloud Console → Credentials → iOS, bundle id
  `com.insider.insiderReferral`): build with `--dart-define=GOOGLE_IOS_CLIENT_ID=<id>.apps.googleusercontent.com` and
  set its reversed form in `ios/Flutter/Google.xcconfig`. Without it the Google button is hidden on iOS (the dev
  server's simulated Google still shows). The server keeps verifying tokens for the web client id.
- Universal links (reset-password / confirm-email): `ios/Flutter/AppLinks.xcconfig`.

## Android release (Google Play)

App id `com.prolinkcareers.app` (`com.prolink.app` is taken on Google Play). Release builds are signed with the **upload key**: `android/key.properties` (git-ignored)
points to the keystore and holds its passwords. Without that file the release build is signed with the debug key,
which Google Play rejects. Keep a backup of the keystore and its password: losing them means asking Google for an
upload-key reset.

```bash
# The store bundle: the production server must be HTTPS (release builds refuse plain HTTP)
flutter build appbundle --release --dart-define=API_BASE=https://<api-domain> --dart-define=WEBSITE_BASE=https://<site-domain> -PappLinkHost=<site-domain>

# A release APK for testing on the emulator against the local docker stack (never upload this one)
flutter build apk --release --dart-define=API_BASE=http://10.0.2.2:8080 --dart-define=WEBSITE_BASE=http://10.0.2.2:4200 -PlocalTestHttp=10.0.2.2
```

`-PlocalTestHttp=<hosts>` allows plain HTTP only to the listed hosts, for local testing. Backups are off
(`allowBackup="false"`, `res/xml/data_extraction_rules.xml`): the sign-in tokens are encrypted with a key that stays on
the phone. With Play App Signing, put Play's **app signing** SHA-256 (Play Console → App integrity) in
`app_links/assetlinks.json` and in the Google Cloud Android OAuth client, as well as the upload key's.

## Checks

```bash
flutter analyze
flutter test
# the app's Api class against a running dev backend (the dev admin approves the new accounts and work checks)
dart run tool/smoke_auth.dart http://localhost:8090        # sign-up, tokens, password, LinkedIn code, review, work check
dart run tool/smoke_candidate.dart http://localhost:8090   # taxonomy, skills, filters, offers, CV links, request, job alerts
dart run tool/smoke_referrer.dart http://localhost:8090    # post, dedup + join, review, offers, profile, live chat, proofs, payment, report, rating
```

Login is rate limited (10 per email per 15 minutes); the scripts log in as the dev admin once per run.

Signed file URLs: production returns absolute S3 URLs; the dev server returns `/dev-files?key=…`, which the app
resolves against `API_BASE` (`AppConfig.resolveFileUrl`).

## Layout

```
lib/app/        router (go_router), role redirect rules, bottom-nav shells
lib/core/api/   models.dart (typed mirror of api/openapi.yaml), api.dart (one method per operationId),
                auth_interceptor.dart (bearer token, one shared refresh, retry once)
lib/core/auth/  session (access token in memory, refresh token in flutter_secure_storage)
lib/core/i18n/  translations + formatting (English by default, Arabic in Settings)
lib/core/privacy.dart   the only way screens may label referrers and chat senders
lib/features/   screens
assets/i18n/    en.json is generated; edit en.mobile.json for app-only strings, ar.json for Arabic
```

## Translations

`node tool/sync_i18n.js` copies the web's English dictionary and merges `assets/i18n/en.mobile.json`
(mobile-only keys are prefixed `m.`). A test fails if the generated file is out of date.

The app starts in English; Settings → Language switches to Arabic (right to left) and the phone remembers it.
`assets/i18n/ar.json` is written by hand: every new English key needs its Arabic text there, with the same
`{placeholders}`, or a test fails. Arabic plurals go in extra keys ending in `#zero`, `#one`, `#two` or `#few`.
Job categories come from the server in English; their Arabic names are the `cat.field.*`, `cat.spec.*` and
`cat.industry.*` keys, and a category without one keeps the server's name. Join mixed text with `t.dots([...])`,
not `' · '`, so English names stay in order inside Arabic lines.

## Accounts (same as the website)

- Sign in with "Continue with Google" when the server has a Google client id (`GET /auth/google/config`; the
  button is hidden otherwise). Sign in with Apple and the App Store setup live on the `iphone` branch.
- Delete the account: Settings → Delete account (`DELETE /me`). Refused while a referral is under way
  (ACTIVE_REFERRALS); otherwise open offers and unreferred requests close and personal data is erased.
- Sign-up has two separate steps after the form, done in any order: confirm the email, and add + verify the
  LinkedIn profile with a code. Our team then reviews the account; the banner above the tabs shows what is open.
- Forgot / reset password, confirm email and change password have their own screens
  (`/forgot-password`, `/reset-password?token=…`, `/verify-email?token=…`, `/account/password`).
  The links in the emails point to the website (`WEB_BASE_URL`). With app links / universal links set up for that
  domain they open these screens in the app: see [app_links/README.md](app_links/README.md).

## Same as the website

Everything a job seeker or referrer can do on the website is in the app (admin stays web-only): jobs and filters
(with the related-skills hint), requests and their whole flow, chat (inbox, live messages, attachments, seen,
typing, edit within 15 minutes, delete), proofs, payment, "Report a problem", ratings, notifications, profiles
with photos, verification, posts, offers and commissions.

Only in the app: `POST /devices` / `DELETE /devices/{token}` (push-notification tokens). `lib/core/push.dart`
registers the phone after sign-in (asking for notification permission first) with the app's language, again when the
language changes in Settings (the server writes the notification in it), removes it on sign-out, and opens the
`data.link` page when a notification is tapped. Firebase project `prolink-fe85f` (its app config is in push.dart, so no
google-services.json / GoogleService-Info.plist). For push to reach phones the server needs `PUSH_PROVIDER=fcm` and a
service-account key from that project (Firebase console → Project settings → Service accounts) at `secrets/fcm.json`;
iPhones also need an APNs key (.p8) from the paid Apple account, uploaded under Project settings → Cloud Messaging.

## API gaps found while building the app

- **The existing opportunity's id on OPPORTUNITY_EXISTS is only in the message text** ("… id=42").
  The app (like the web) parses it to offer "Join instead"; a structured field (e.g. `fields.opportunityId`)
  would be safer.
