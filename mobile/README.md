# Insider Referral — mobile (Flutter, Android + iOS)

Candidates and referrers only; admin stays on the web. The Angular app in `/web` is the reference for
behaviour and wording.

## Run against the local backend

```bash
# 1. backend (embedded PostgreSQL, OTP codes in the log as [DEV SMS])
cd backend && PORT=8090 mvn spring-boot:test-run -Dspring-boot.run.main-class=com.insider.dev.DevServer

# 2. app
cd mobile
node tool/sync_i18n.js      # regenerate assets/i18n/{ar,en}.json from the web dictionaries
flutter pub get
flutter run                 # Android emulator -> http://10.0.2.2:8090, iOS simulator -> http://localhost:8090
flutter run --dart-define=API_BASE=https://staging.example.com   # any other backend
```

The WebSocket URL is derived from `API_BASE` (`http` → `ws`, `https` → `wss`, path `/ws`).
Debug Android builds allow plain HTTP only to `10.0.2.2`, `localhost` and `127.0.0.1`
(`android/app/src/debug/res/xml/network_security_config.xml`); release builds are HTTPS-only.

## Checks

```bash
flutter analyze
flutter test
# the app's Api class against a running dev backend (reads the OTP from its log; uses the dev admin)
dart run tool/smoke_auth.dart ../backend/backend.log http://localhost:8090        # sign-up, tokens, OTP, verification
dart run tool/smoke_candidate.dart ../backend/backend.log http://localhost:8090   # browse, offers, CV, request, interests
dart run tool/smoke_referrer.dart ../backend/backend.log http://localhost:8090    # post, dedup + join, review, offers, profile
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
lib/core/i18n/  translations + formatting; Arabic default, whole app RTL
lib/core/privacy.dart   the only way screens may label referrers and chat senders
lib/features/   screens
assets/i18n/    ar.json / en.json are generated; edit ar.mobile.json / en.mobile.json for app-only strings
```

## Translations

`node tool/sync_i18n.js` copies the web dictionaries and merges `assets/i18n/*.mobile.json`
(mobile-only keys are prefixed `m.`). A test fails if Arabic and English keys or `{placeholders}` differ,
or if the generated files are out of date.

## API gaps found while building the app

- **No way to change `locale` after sign-up.** `RegisterRequest.locale` exists, but there is no
  `PUT /me` (or similar). The app switches language locally; server-side texts (push, email) stay in
  the sign-up language until the API supports updating it.
- **No password reset.** There is no forgot-password / reset endpoint, so the login screen has no
  "Forgot password?" link.
- **The existing opportunity's id on OPPORTUNITY_EXISTS is only in the message text** ("… id=42").
  The app (like the web) parses it to offer "Join instead"; a structured field (e.g. `fields.opportunityId`)
  would be safer.
- **No way to change the phone number.** A user who typed a wrong number at sign-up can't fix it before
  the OTP step; the OTP screen says so and offers log out.

## Backend issue found (not changed here)

- **Refresh-token reuse doesn't revoke the other sessions.** `AuthService.refresh` calls
  `revokeAllForUser(...)` and then throws `ApiException` inside the same `@Transactional` method, so the
  revocation is rolled back: the reused token gets a 401, but the newest session stays alive.
  `verifyPhone` in the same class uses `@Transactional(noRollbackFor = ApiException.class)`; `refresh`
  probably needs the same. `tool/smoke_auth.dart` prints a WARN for this. The app is unaffected
  (it never sends a refresh token twice).
