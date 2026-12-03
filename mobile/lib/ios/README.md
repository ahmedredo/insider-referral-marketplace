# iPhone layer (branch `iphone`)

`main` is the source of truth for the app on every platform. This branch adds everything iPhone-only on top of it,
kept apart so `main` can be merged in at any time.

Only on this branch (removed from `main` in ecf09d2): Sign in with Apple in the app (`core/auth/apple_auth.dart`,
`AppleSignInPlugin` in `ios/Runner/AppDelegate.swift`, the entitlement), and the App Store setup (privacy manifest,
Release `API_BASE` check, `ITSAppUsesNonExemptEncryption`, iPhone-only device family; see `mobile/README.md`).
The server's Apple sign-in support stays on `main`, since one server serves every app.

The extras:

| Where | What |
|---|---|
| `lib/ios/` | All Dart code for the extras. Nothing here runs on Android or the web (`isIPhone`). |
| `ios/Runner/IPhoneFeatures.swift` | The native side, channel `insider/iphone`. |
| `ios/Runner/Info.plist` | Home Screen quick actions (`UIApplicationShortcutItems`). |

What it adds:

- **Home Screen quick actions**: long-press the icon for Find jobs, My requests, Chats, Alerts (`quick_actions.dart`).
  A quick action that launches the app waits until the session is restored.
- **Apple ID watch**: after Sign in with Apple the app keeps the Apple user id in the Keychain and asks iOS whether it
  is still allowed (on launch, on return to the app, and when iOS reports a revocation). If the person stopped using
  Sign in with Apple for this app in Settings, they are signed out (`apple_id_watch.dart`, App Store guideline 4.8 / 5.1.1).
- **Share a job** with the iOS share sheet (Messages, Mail, AirDrop, Copy) from the job page.
- **Open Mail** next to the email-verification step, and a note for Hide My Email (`@privaterelay.appleid.com`) addresses.

Hooks into shared code (one line each, so merges from `main` stay easy):
`app/app.dart` (wraps the app in `IPhoneLayer`), `core/auth/apple_auth.dart` (remembers the Apple user id),
`features/auth/account_screens.dart` (`IPhoneEmailHelp`), `features/opportunities/opportunity_detail_screen.dart` (`ShareJobButton`).

Keeping up with `main`: `git checkout iphone && git merge main`. Anything every platform needs belongs on `main`, not here.
