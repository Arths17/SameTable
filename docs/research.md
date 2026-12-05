# Offlimits research (5 Dec 2026)

Method: web searches, mostly Apple's docs and Apple Developer Forums, plus Firebase's docs. Where only forum posts back a claim, it is marked **(forum)**. Nothing here has been tested on a device. Treat every "reliable" claim as unproven until it works on a real iPhone.

## 1. Screen Time APIs

| Piece | What we need from it | Notes |
|---|---|---|
| [FamilyControls](https://developer.apple.com/documentation/familycontrols) | Authorization, `FamilyActivityPicker`, opaque tokens | `AuthorizationCenter.shared.requestAuthorization(for: .individual)` shows a biometric prompt for the device owner. Apple says to ask at first launch. ([AuthorizationCenter](https://developer.apple.com/documentation/familycontrols/authorizationcenter)) |
| [ManagedSettings](https://developer.apple.com/documentation/managedsettings) | `ManagedSettingsStore.shield.applications = tokens` | The shield stays applied until cleared, even if the app is killed. |
| [DeviceActivity](https://developer.apple.com/documentation/deviceactivity) | `DeviceActivityMonitor` extension, `intervalDidEnd` clears the shield | Runs in an extension, so it works when the app is closed. |
| Shield extensions (ShieldConfiguration, ShieldAction) | Custom shield screen and button handling | Separate extension targets. |

- **Entitlement.** Xcode adds `com.apple.developer.family-controls`. Development builds work on a paid team. Release builds need Apple's separate *Family Controls (Distribution)* request ([Configuring Family Controls](https://developer.apple.com/documentation/xcode/configuring-family-controls)). Forum reports say approval takes 1 to 3+ weeks with no status updates ([forum](https://developer.apple.com/forums/thread/821964), [forum](https://developer.apple.com/forums/thread/824665)). Extensions each need the entitlement too ([forum](https://developer.apple.com/forums/thread/783656)). Profiles sometimes lack it even after approval ([forum](https://developer.apple.com/forums/thread/823934)).
- **Free Personal Team:** the Family Controls capability is not available, so none of the real blocking can run. This is why the `MockBlockingService` exists.
- **Minimum schedule length: 15 minutes.** Apple's docs say the minimum interval for monitoring device activity is fifteen minutes ([DeviceActivitySchedule](https://developer.apple.com/documentation/deviceactivity/deviceactivityschedule)). Shorter intervals throw `intervalTooShort` **(forum)**. Our shortest block is 15 minutes, so a schedule fits. Do not compute the end as "now + 15 min" to the second. Use whole minutes and add 1 minute of margin to the schedule while the app's own timestamp stays the source of truth.
- **Callbacks are not guaranteed.** Developers report `intervalDidStart/End` sometimes not firing ([forum](https://developer.apple.com/forums/thread/757722), [forum](https://developer.apple.com/forums/thread/736682)). So expiry has three layers: the DeviceActivity end callback, a check whenever the app or shield extension runs, and the 12h/60min cap stored with the block.
- **Tokens are opaque.** `ApplicationToken` and `FamilyActivitySelection` are only readable on the device that made them (the picker's output is not meaningful to a server). The app stores the selection locally (App Group) and never uploads it.
- **Revocation detection is weak.** `authorizationStatus` often stays `.approved` after a user turns access off in Settings, and the publisher doesn't fire in the background ([forum](https://developer.apple.com/forums/thread/820796), [forum](https://developer.apple.com/forums/thread/747768)). Plan: re-check on every foreground, compare against the last known state, and send "Screen Time access looks off" to the partner when we notice. We cannot promise to detect it while the app is closed. This is a known limit, called out in the UI copy.

## 2. Applying a block when the receiving app is closed (UNPROVEN)

Options:

1. **Visible push + Notification Service Extension (NSE).** The NSE runs on arrival of an alert push with `mutable-content: 1`, even if the app is closed. Apple engineers point developers to the NSE as the alternative to throttled silent pushes. It only runs if the notification is shown (not for silent pushes, and not if the user disables notifications) ([forum](https://developer.apple.com/forums/thread/760097), [forum](https://developer.apple.com/forums/thread/811446)). **Open question:** whether an NSE may write to `ManagedSettingsStore`. No confirmed answer exists. It needs the Family Controls entitlement and an App Group, and the 30-second limit is fine. This is the primary plan and must be tested on a real phone.
2. **Silent / background push (`content-available`).** Apple throttles it, and it is not delivered if the user force-quits the app ([forum](https://developer.apple.com/forums/thread/803102), [forum](https://developer.apple.com/forums/thread/761212)). Use only as a secondary nudge.
3. **Tap the notification.** The app opens and applies the block. Reliable, but needs the user.
4. **On next app open / foreground,** the app reads the active block from Firestore and applies it. Always runs as a backstop.
5. **`DeviceActivitySchedule` as a remote trigger:** can't be triggered remotely, so no.
6. **Location push extension / PushKit:** wrong category for this app, and risky in review. Not used.

**Decision (updated):** every lock needs the blocked person's one-time yes first (per person, or per group member). Build 1+3+4 and treat 1 as an experiment. If the NSE cannot apply the shield, the app falls back to what you described: the blocked person taps once to accept, then only the partner can unblock. The code is structured so the switch is one flag (`RemoteApplyMode`).

Known failure case: if the blocked person turns off notifications and force-quits the app, nothing remote can reach them. That's acceptable. It is also a reason users can always turn blocking off.

## 3. Firebase

- Swift Package Manager is the supported install. Modules: FirebaseAuth, FirebaseFirestore, FirebaseMessaging, FirebaseFunctions ([iOS setup](https://firebase.google.com/docs/ios/setup)).
- **Plans** ([pricing plans](https://firebase.google.com/docs/projects/billing/firebase-pricing-plans)): Auth, Firestore (free quota) and FCM are available on the free Spark plan. **Cloud Functions need the Blaze (pay-as-you-go) plan.** Blaze has free monthly quota but requires a billing account. *This costs money potentially, so I won't enable or deploy it without you saying so.* Functions are used for the server-side rules (daily limits, friend checks, push sending).
- **Push to iOS** needs an APNs authentication key from your paid Apple account, uploaded under Project settings, Cloud Messaging ([phone auth guide](https://firebase.google.com/docs/auth/ios/phone-auth) shows the same APNs steps). Not possible on a Personal Team.
- Sign-in: **email and password** (enabled on project offlimits-ed459). It works on the free Personal Team and needs no Apple capability. Sign in with Apple is not offered, so guideline 4.8 doesn't apply (it only applies when a third-party or social login is offered). Password reset by email is built in.
- Firestore Security Rules enforce who can read and write what. Anything the client can't be trusted with (counting emergency unblocks, creating blocks) goes through callable Functions, and the rules deny direct client writes to those collections.

## 4. App Store review

- **5.1.1(v) account deletion:** apps with account creation must let users start deletion inside the app ([Apple](https://developer.apple.com/support/offering-account-deletion-in-your-app)). Plan: Settings, Delete account, which calls a Function that removes the user's documents and Auth user. If Sign in with Apple is used, also revoke the token (Apple's rule; Functions step documented in setup.md).
- **4.8 login services:** apps that use a third-party/social login must offer an equivalent privacy-preserving one. We only offer Sign in with Apple, so this is satisfied. *(Guideline text not re-fetched in this search; check [the guidelines](https://developer.apple.com/app-store/review/guidelines/) at submission.)*
- **1.2 user-generated content / safety:** apps with user content or user-to-user interaction need a way to report, a way to block abusive users, and published contact info; reports are expected to be acted on quickly ([guidelines](https://developer.apple.com/app-store/review/guidelines/)). Our free-text message is user content, so: report user, mute/remove, a profanity/length limit, contact email in Settings.
- **Screen Time / Family Controls:** distribution entitlement request needs a short written use case. Apple will care that it is consent-based, reversible and not hidden. That is why the user can always turn blocking off, pairing needs explicit agreement, and the partner is told about it.
- **Privacy:** App Privacy "nutrition label" must list the username, user ID, friend graph and messages. App tokens are never collected.
- Review notes should include a demo way to see the feature (two test accounts).

## 5. Similar apps (what to learn, not copy)

- The App Store has several friend-lock apps, e.g. [Friend Controls](https://apps.apple.com/app/id6651826679), [Screen Time Buddy](https://apps.apple.com/us/app/screen-time-buddy-control/id6535687314), [Snitch](https://apps.apple.com/app/id6753588362), [PeerPause](https://apps.apple.com/app/id6754638744). The common model is: you hit a limit or lock, a friend must approve more time. I could not find LockPact or reliable user-review text for any of them. My search returned mostly store listings, so **the complaints below are partly inferred, not measured.**
- Opal-style blockers: users complain about price and easy bypass; one reviewer says deleting the blocker app undoes the blocks ([AppBlock listing review](https://apps.apple.com/ca/app/appblock-apps-web-blocker/id1515753232)). A comparison blog says apps that show a clear "blocking is active" state get fewer bypass complaints ([unstar.app](https://unstar.app/blog/opal-forest-freedom-one-sec-jomo-screen-time-apps-ranked-2026)). Both are weak sources.
- A vendor blog claims a Screen Time passcode can be recovered without the partner ([techlockdown](https://techlockdown.com/blog/accountability-apps-for-iphone)). Unverified, and it is a competitor.
- Sign-up friction for the *partner* was a complaint in one review. Takeaway for us: invite link, minimal onboarding.
- Takeaways applied: always show who blocked you and for how long; make the partner's actions visible both ways; don't pretend to be unbypassable (deleting the app can drop shields. We should state that and notify the partner when we notice).

## 6. Risks to tell the user

1. Real blocking can't run until the paid team is active and the capability is on the profile.
2. Distribution entitlement approval may take weeks. Plan TestFlight timing around it.
3. Remote apply via NSE is unproven.
4. Revocation detection is best-effort.
5. Cloud Functions need Blaze billing.
