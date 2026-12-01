# Insider Referral Marketplace (MVP)

> *Get reviewed by an insider. Get referred if you're a match.*

Two-sided platform (Egypt): verified employees (referrers) review candidates' CVs and refer the
good matches to HR; the candidate pays after landing an interview; the platform takes a commission.

```
/api       OpenAPI contract (the API both clients follow)
/backend   Java 21, Spring Boot 3.3, PostgreSQL, Flyway, JWT, STOMP WebSocket, S3/MinIO
/web       Angular 19 app (candidates, referrers, admin panel), English
/mobile    Flutter app (Android + iOS) — not started; tool/sync_i18n.js shares the web translations
```

## Quick start without Docker (dev)

Backend on an embedded PostgreSQL, files on local disk (dev launcher lives in test sources, never shipped):

```bash
cd backend
PORT=8090 mvn spring-boot:test-run -Dspring-boot.run.main-class=com.insider.dev.DevServer
```

Web (proxies `/api` to the backend; set `API_TARGET` if it isn't on :8080):

```bash
cd web
npm install
API_TARGET=http://localhost:8090 npm start     # http://localhost:4200
```

Admin login: username `admin` / `admin12345`.

## Run locally with Docker

```bash
docker compose up --build
```

- Web app: http://localhost:4200 (nginx serving the built Angular app, proxying `/api` and `/ws`)
- API: http://localhost:8080 (health: `/actuator/health`)
- MinIO console: http://localhost:9001 (minioadmin / minioadmin)
- Mailpit (dev inbox for notification emails): http://localhost:8025
- Seeded admin: `admin` / `admin12345` (set via `ADMIN_USERNAME` / `ADMIN_PASSWORD`)
- Accounts have no phone number and no email: sign up with a username + password (3-30 of `a-z 0-9 . _`, case-insensitive) or with Google (which also asks for a username). Without email or phone there is no password reset and no notification emails for username accounts; Google accounts keep their Google email.
- Every new account is reviewed by an admin (name, company and photo must match LinkedIn). Until it is approved, a job
  seeker can't send requests and a referrer can't post or accept; a rejected user sees the reason, fixes their profile and
  asks again. Approving a referrer's LinkedIn code also approves the account. Set `app.accounts.auto-approve=true` to skip
  the review in development.
- Referrers show their real name and photo, or appear anonymously with a unique nickname ("Ginger Cat") and a nickname picture.
- One account can be a job seeker and a referrer at the same time (pick "both" at sign-up, or add the other role
  later). The login holds every role; each request knows which side you are on, so nothing needs switching.

Backend only (needs PostgreSQL on :5432 and MinIO on :9000, e.g. `docker compose up db minio minio-init`):

```bash
cd backend
mvn spring-boot:run
```

## Production

```bash
cp .env.example .env      # fill in every value; put the Firebase key at secrets/fcm.json if PUSH_PROVIDER=fcm
docker compose -f docker-compose.prod.yml up -d --build
```

Caddy terminates HTTPS for `DOMAIN` (and `files.DOMAIN` for signed file downloads), nginx serves the web app
on the same origin as the API, and Docker Compose refuses to start while a required value in `.env` is missing. **These compose
files have not been run yet** — try them on a staging server first.

| Setting | Values |
|---|---|
| `JWT_ACCESS_TTL` / `JWT_REFRESH_TTL` | Session lengths (`app.jwt.access-ttl` / `app.jwt.refresh-ttl`), ISO-8601: default `PT15M` (15 minutes) and `P30D` (30 days). Refresh tokens rotate on every use; reusing an old one signs the user out everywhere; expired ones are deleted nightly |
| `GOOGLE_CLIENT_ID` | Turns on "Continue with Google". Create an OAuth 2.0 *Web application* client in Google Cloud Console and add your site (e.g. `http://localhost:4200`) under *Authorized JavaScript origins*. Empty = button hidden |
| `PUSH_PROVIDER` | `log` (dev), `fcm` (`FCM_CREDENTIALS_FILE` = Firebase service-account JSON; dead device tokens are removed) |
| `MAIL_*` | SMTP for the bilingual HTML emails (links use `WEB_BASE_URL`) |
| `COOKIE_SECURE` | `true` behind HTTPS |
| `RATE_LIMIT_STORE` | `db` (default, shared by all instances) or `memory` |
| `WS_RELAY_HOST` | RabbitMQ (STOMP plugin) host when running more than one backend instance |

**Sessions:** browsers get the refresh token only as an HttpOnly, SameSite=Strict cookie; the short-lived access
token stays in memory, so a reload refreshes through the cookie. Mobile clients send `X-Client: mobile` and get
the refresh token in the body. **Several instances:** rate limits live in PostgreSQL, scheduled jobs take a
PostgreSQL advisory lock so each runs once, and live messages can go through RabbitMQ.

## Tests

```bash
cd backend && mvn test          # 98 tests, incl. end-to-end on real PostgreSQL
cd web && npm run test:ci       # 16 tests in headless Chrome
```

Integration tests run against real PostgreSQL: Testcontainers when Docker is available, otherwise
embedded PostgreSQL binaries (so they run on a machine without Docker too).

| Suite | Covers |
|---|---|
| `RequestStateMachineTest` | every allowed transition, actor permissions, terminal states, no step skipping |
| `ReferralRequestServiceTest` | one-active-request rule, re-request rules, points charge/refund, capacity, CLEAR, expiry, interview confirmation, rejection feedback, ownership |
| `PublicReferrerViewTest` | anonymous referrers never expose name / photo / LinkedIn / user id |
| `ReferralLifecycleIntegrationTest` | HTTP end-to-end: sign-up, LinkedIn verification by admin, dedup, anonymity, full lifecycle, CLEAR refund, authorization |
| `Phases5to7IntegrationTest` | HTTP end-to-end: chat (masking, attachments, access), proofs, Direct + Via-platform payments, commission dues and the overdue accept-block, interview dispute resolved by admin, report → block (blacklist, cancellations, refunds, login refused), unblock, ratings, admin stats |
| `ContactMaskerTest` | phones (incl. Arabic digits), emails (incl. "at/dot"), WhatsApp / Telegram / LinkedIn links masked; normal text untouched |
| `AuthHardeningIntegrationTest` | refresh cookie (HttpOnly, rotation, reuse rejected, logout), mobile token in body, failed logins counted across rollbacks |
| `NotificationTextsTest` | every notification has text, placeholders are filled, emails escape user text |
| `ApiSpecTest` | OpenAPI file is consistent |
| web: `auth.interceptor.spec` | refresh after reload via cookie, one shared refresh for parallel 401s, sign-out when refresh fails |
| web: `i18n.service.spec`, `shared.spec`, `realtime.service.spec` | English texts and formatting, error-code messages, anonymous label, route guards, live-message frames |

## Phase status

| Phase | Backend | Angular | Flutter |
|---|---|---|---|
| 1 Foundation — monorepo, compose, OpenAPI, JWT + refresh rotation, roles, file upload, English UI | ✅ | ✅ | ⏳ |
| 2 Onboarding & LinkedIn-OTP verification, admin queue | ✅ | ✅ | ⏳ |
| 3 Opportunities, dedup, join as referrer, company-wide + interest notifications | ✅ | ✅ | ⏳ |
| 4 Points + daily reset, state machine, rejection, CLEAR, expiry jobs, history + timeline | ✅ | ✅ | ⏳ |
| 5 Chat (WebSocket, masking, attachments), proofs | ✅ | ✅ | ⏳ |
| 6 Payments (Direct / Via platform), commission dues, reminders | ✅ | ✅ | ⏳ |
| 7 Reports, blocking, ratings, admin users + stats | ✅ | ✅ | ⏳ |
| 8 Landing page | — | ✅ (basic) | — |

## Phases 5–7 in short

- **Chat** (`/requests/{id}/chat`): opens when the referrer opens the request (UNDER_REVIEW), so they can ask
  questions or say "apply on the company site first" before deciding; writable until the request ends, readable forever.
  Inbox at `/chats` with unread counts, "seen" marks, "typing…", one grouped notification per conversation,
  and editing (15 minutes) or deleting your own messages; admins still see edited and deleted text.
  Phones (incl. Arabic digits), emails and WhatsApp/Telegram/LinkedIn links are replaced by `[hidden]`
  *before* storage. Messages carry the sender's role, never a user id. Delivered live on `/user/queue/chat`.
- **Proofs**: referral proof (optionally attached to "Sent to HR"), interview proof, payment and commission
  proofs. Chat attachments and proofs are downloadable only by the two parties and admins.
- **Payments** (`PaymentProvider` interface; MVP = manual InstaPay): payment becomes due when the interview
  is confirmed. Direct: candidate marks paid + screenshot → referrer confirms → commission due (20%) →
  referrer uploads proof → admin confirms. Unpaid commission past `payment.commissionOverdueDays` blocks
  accepting. Via platform: candidate pays the platform → admin confirms → admin records the payout (75%).
  Reminders on days 1/3/7 (10:00 Cairo) + a once-a-day "Remind candidate" button.
- **Disputes**: candidate can dispute a referrer's interview claim (stops auto-confirm). Either party can
  report from ACCEPTED onward. Admin case file = request, timeline, chat, proofs; actions: dismiss,
  block reported / reporter, confirm interview, close without payment. All audit-logged.
- **Blocking**: login refused immediately, tokens revoked, LinkedIn (and Google email, if any) blacklisted. A blocked referrer's
  offers close (pending candidates refunded); a blocked candidate's pending requests become `CANCELLED`
  (new terminal status, no refund). Unblock removes the blacklist entries.
- **Ratings**: after COMPLETED / NOT_SELECTED; candidate→referrer feeds the public track record,
  referrer→candidate is admin-only.
- **Admin**: payments / payouts / commissions queues, reports, user search + block/unblock, blacklist, stats
  (users, opportunities, requests by status, GMV, revenue collected, commission outstanding).

## Configuration

Every `[CONFIG]` value from the spec is a runtime setting (`SettingKey`), editable by admins at
`GET/PUT /api/v1/admin/settings`, e.g. `points.daily`, `points.requestCost`,
`request.responseTimeoutHours`, `request.acceptedTimeoutDays`, `request.allowReRequestAfterRejection`,
`request.clearIncludesAccepted`, `request.interviewConfirmDays`, `cv.maxBytes`,
`verification.otpTtlHours`, `verification.platformLinkedinUrl`, `offer.defaultPrice`,
`payment.commissionDirectPct`, `payment.commissionPlatformPct`, …

## Design decisions worth knowing

- **State machine is a pure table** (`RequestStateMachine`); `ReferralRequestService.apply` is the only
  place a status changes, so history, refunds and notifications can't be skipped.
- **DB-level guarantees**: partial unique index for "one active request per candidate + opportunity",
  and for "one open opportunity per company + job link / job id".
- **Anonymity** lives in one place: `PublicReferrerView.of`. Request history DTOs never include actor ids.
- **Points** reset at 00:00 Africa/Cairo and are also lazily reset on access; refunds are capped at the daily allowance and happen once per request.
- **Capacity** counts accepted requests; an accepted request that expires frees its slot.
- Blocked users lose access immediately (checked on every request, not only at token expiry).
- Usernames (lowercase), emails and LinkedIn URLs are normalized before uniqueness/blacklist checks. Migration V12 gave every existing account a username from its email (`sara@x.com` -> `sara`, `sara2` if taken).
