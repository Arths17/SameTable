# Offlimits setup: what you do

The Xcode project, target and folders keep the name **BestieLock**. The app's display name and all text say **Offlimits**.
I don't edit your Xcode project file. Everything here is what only you can do. Nothing here needs a card.

## State of things
- Firebase project `offlimits-ed459` on the free **Spark** plan. No Cloud Functions, no Blaze.
- Email/password sign-in is on. Both iOS apps are registered (`com.atharvranjan.offlimits` is the one in use).
- `BestieLock/GoogleService-Info.plist` is the one for `com.atharvranjan.offlimits` (git-ignored).
- Firestore database exists (nam5). **The rules currently live are an older, accounts-only version. The new rules are NOT deployed yet** (part 2).
- The Xcode target now **links the Firebase products** (FirebaseCore, Auth, Firestore, Messaging), has the `-ObjC` linker flag and the display name *Offlimits* (I edited the project file with your OK). Checked: the built app contains the Firebase backend and bundles `GoogleService-Info.plist`.
- Firestore rules and indexes in `firestore.rules` / `firestore.indexes.json` **are deployed** to `offlimits-ed459` (after all 68 emulator tests passed). New indexes take a few minutes to build.

## Part 1. Xcode
Already done for you: linking Firebase, `-ObjC`, display name. **Check on your iPhone:** make an account, then open Firebase console > Authentication. The user must appear there.
1. Target > Info > URL Types > +: identifier `com.atharvranjan.offlimits`, URL scheme `offlimits` (only needed for invite links).
2. Capabilities on the app target (you have Family Controls Development already): add **Push Notifications**, Background Modes > *Remote notifications*, and **App Groups** `group.com.atharvranjan.offlimits`.
7. The four extension targets (see `docs/real-device-tests.md` and the file headers in `Extensions/`): File > New > Target, with the names `OfflimitsMonitor`, `OfflimitsShield`, `OfflimitsShieldAction`, `OfflimitsNotification`, replace each template's Swift file with the one in `Extensions/<name>/`, add **Family Controls** and **App Groups** to each, and in the File Inspector tick each extension under Target Membership for `BestieLock/Shared/SharedModels.swift` and `BestieLock/Shared/ShieldController.swift`.
8. In `BestieLock/App/AppConfig.swift`, set `useRealBlocking = true` when you are ready to test real Screen Time blocking on a phone.

## Part 2. Firestore rules
The app writes straight to Firestore, protected only by `firestore.rules`. They are tested (`firebase-tests/`, 68 tests, `npm test` in that folder) and **deployed**. After any change to the rules: run the tests, then `firebase deploy --only firestore:rules,firestore:indexes --project offlimits-ed459`.

## Part 3. Instant locks while the other app is closed (optional, free, not proven)
Follow `docs/instant-block.md`, "What you have to set up". It needs an APNs key from your Apple account, a narrow Google service account, and a free Cloudflare account. It never needs a card. Do not paste any key in chat; the steps keep them out of the app and Git. Without it the app still works: a lock appears when the other person opens Offlimits.

## Part 4. Before App Review
- Family Controls *Distribution* approval is needed for **each** of these bundle IDs (Apple has to approve them individually; one approval has been reported to cover a team, but ask for all):
  - `com.atharvranjan.offlimits` (the app)
  - `com.atharvranjan.offlimits.monitor`
  - `com.atharvranjan.offlimits.shield`
  - `com.atharvranjan.offlimits.shieldaction`
  - `com.atharvranjan.offlimits.notification`
  Request: https://developer.apple.com/contact/request/family-controls-distribution
  Suggested wording: "Offlimits lets people lock apps on their own phone, only after they agree, only the apps they pick, for a time they were told about. They can end it any time (emergency unblock, switch blocking off, take permission back, ask for a break). No data about which apps is collected."
- Replace `support@offlimits.example` in `AppConfig.swift` with a real inbox.
- App Privacy answers: email, name, username, user ID, friend list, optional short messages, push token. Not collected: which apps.
- Account deletion is in Settings (asks for the password again).
- Reports go to the `reports` collection; read them in the Firebase console and act within 24 hours.
- Review notes: two test accounts; say Screen Time needs a real device.

## Running the tests yourself
- Rules: `cd firebase-tests && npm install && npm test`
- Relay: `cd relay && npm install && npm test` (and `npm run test:e2e`)
- Both need Java and the Firebase CLI (already on this Mac). They use local emulators and touch no live data.
