# App links: open the email links in the app

The reset-password and confirm-email emails link to the website (`WEB_BASE_URL` + `/reset-password?token=…`,
`/verify-email?token=…`). With app links (Android) and universal links (iOS) set up, those links open the app on
a phone that has it, on the matching screen; everyone else still gets the website. Signed in or not, both work.

Three things are needed, because they depend on your accounts and domain:

| What | Where it comes from |
| --- | --- |
| The website's domain, e.g. `insider-referral.com` | the host in the backend's `WEB_BASE_URL` |
| Android release signing SHA-256 | `keytool -list -v -keystore <release.jks>`, or Play Console → App integrity → App signing key |
| Apple Team ID | developer.apple.com → Membership |

## 1. The website serves two files

Fill in the placeholders in the two files here and serve them from the website's domain:

- `https://<domain>/.well-known/assetlinks.json` (as `application/json`)
- `https://<domain>/.well-known/apple-app-site-association` (no extension, as `application/json`, no redirects)

With the Angular app that means copying them to `web/public/.well-known/` and checking the host serves dotfolders
and the right content type.

## 2. Android

Build with the domain: `flutter build appbundle -PappLinkHost=<domain>` (or `appLinkHost=<domain>` in
`android/gradle.properties`, or the `APP_LINK_HOST` environment variable). The intent filter is in
`android/app/src/main/AndroidManifest.xml`.

Try it on a device or emulator without the website files (the app opens because the link is sent to it directly):

```bash
adb shell am start -a android.intent.action.VIEW -d "https://<domain>/reset-password?token=test" com.insider.insider_referral
```

## 3. iOS

1. On developer.apple.com, turn on **Associated Domains** for the App ID `com.insider.insiderReferral`
   (and refresh the provisioning profiles).
2. In `ios/Flutter/AppLinks.xcconfig`, set `APP_LINK_HOST = <domain>` and switch
   `RUNNER_ENTITLEMENTS` to `Runner/RunnerAppLinks.entitlements` (Sign in with Apple + associated domains).

It is off until then, so device builds keep working with today's profiles.

Try it in the simulator: `xcrun simctl openurl booted "https://<domain>/verify-email?token=test"`.
