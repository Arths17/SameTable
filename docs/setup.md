# Offlimits setup: what you do

Project folder, target and Xcode project keep the name **BestieLock**. Only the app's display name and text are **Offlimits**.
I don't edit the Xcode project file. Everything below is what only you can do.

## Already done (by me, on Firebase project `offlimits-ed459`)
- Firebase CLI linked to the project (`.firebaserc`).
- Email/password sign-in turned on (`firebase deploy --only auth`).
- iOS app registered in Firebase: **Offlimits (temporary bundle ID)** (you also registered the real one, see part 2.4), bundle ID `devplaceholder.LAUY0BHV.BestieLock`, app ID `1:568303234319:ios:37284ee92a163b91c1e27a`.
- `GoogleService-Info.plist` downloaded into `BestieLock/`. It is git-ignored. It's in the synced folder, so Xcode bundles it by itself.
- Nothing else deployed: no Firestore database, no rules, no functions. See part 2.

## Part 1. Xcode (works with the free Personal Team, except 1.6 onward)

1. **Add the Firebase package.** File > Add Package Dependencies. URL `https://github.com/firebase/firebase-ios-sdk`, rule "Up to Next Major" from the newest release. Add to the **BestieLock** target: `FirebaseAuth`, `FirebaseFirestore`, `FirebaseFunctions`, `FirebaseMessaging`. (`FirebaseCore` comes along.)
2. **Linker flag.** Target BestieLock > Build Settings > search "Other Linker Flags" > add `-ObjC` for Debug and Release. (Firebase's own guidance: without it you can get a "found nil" crash at launch.)
3. **Display name.** Target > General > Display Name: `Offlimits`.
4. **Invite link scheme.** Target > Info > URL Types > + : Identifier `com.atharvranjan.offlimits`, URL Schemes `offlimits`.
5. Build and run on the simulator. With the package added, the app talks to Firebase instead of the mock. Create an account on the sign-in screen.
   - Until part 2 is done, sign-up will fail at the "bootstrap" step (functions aren't deployed). Sign-in itself works.
6. **Push notifications** (paid team only): Signing & Capabilities > + Capability > Push Notifications, then Background Modes > tick Remote notifications.
7. **Family Controls** (paid team only): + Capability > Family Controls. Also + Capability > App Groups > + `group.com.atharvranjan.offlimits`. (If Xcode says the group isn't available for the temporary bundle ID, wait for part 3.)
8. **Four extension targets** (paid team only). For each: File > New > Target, pick the type, use the name given, Embed in Application = BestieLock, then replace the generated Swift file with the file from `Extensions/` and delete the template's principal class.

   | Template | Name | Source file |
   |---|---|---|
   | Device Activity Monitor Extension | OfflimitsMonitor | `Extensions/OfflimitsMonitor/DeviceActivityMonitorExtension.swift` |
   | Shield Configuration Extension | OfflimitsShield | `Extensions/OfflimitsShield/ShieldConfigurationExtension.swift` |
   | Shield Action Extension | OfflimitsShieldAction | `Extensions/OfflimitsShieldAction/ShieldActionExtension.swift` |
   | Notification Service Extension | OfflimitsNotification | `Extensions/OfflimitsNotification/NotificationService.swift` |

   For **each** of the four: Signing & Capabilities > add **Family Controls** and **App Groups** (same group as 1.7). Then in the Project Navigator select each file in `BestieLock/Shared/` (`SharedModels.swift`, `ShieldController.swift`) and in the File Inspector tick the four extension targets under Target Membership. Their deployment target must be iOS 17.0.
9. In `BestieLock/App/AppConfig.swift` set `useRealBlocking = true`. Keep it `false` until the capabilities above work, or the app shows "Test mode".
10. Run the tests in `docs/real-device-tests.md` on two real phones **before** doing anything else. They decide whether instant blocking is reliable.

## Part 2. Firebase (project offlimits-ed459)

I stopped before these because they are permanent or may cost money. Say go on each.

1. **Create the Firestore database.** Console > Build > Firestore Database > Create database. **Production mode.** The **location can't be changed later.** Pick one near your users (for example `nam5` US, or `eur3` EU).
2. **Upgrade to the Blaze plan** (pay as you go, needs a card). Cloud Functions need it. Firestore, Auth and push (FCM) stay free within their quotas, and Blaze keeps the same free quota. Set a budget alert (Console > Usage and billing > Budgets) at a small amount, for example $5.
   - Why Functions: all writes (sending a lock, the 2 emergency unblocks a day, the 60 min cap, who may lock whom) are checked on the server. The rules deny direct writes from the app. Without Functions the app can sign in but can't do anything else.
3. Deploy, from this folder (I can run these for you once 1 and 2 are done):
   ```
   firebase deploy --only firestore:rules,firestore:indexes
   npm --prefix functions install
   firebase deploy --only functions
   ```
4. **Real bundle ID.** Already registered in Firebase (app ID `1:568303234319:ios:8b2b3c37f282ff6ac1e27a`), and its plist is saved in the project root as `GoogleService-Info.plist`. The root copy is **not** bundled, on purpose: a plist must match the app's bundle ID, and the app still uses the temporary one. **On the day you switch the bundle ID (part 3.2), replace `BestieLock/GoogleService-Info.plist` with the root copy.** If the two don't match, Firebase sign-in fails at launch. The temporary Firebase app can then be deleted.
5. **Push key:** Console > Project settings > Cloud Messaging > Apple app configuration > upload the APNs key (`.p8`) from part 3. Keep the `.p8` file out of Git and don't paste it into chat.
6. **Contact email:** replace `support@offlimits.example` in `AppConfig.swift` with a real inbox. App Review wants it for a user-to-user app.

## Part 3. Apple (needs the paid Developer Program to be active)

1. developer.apple.com > Account > check Membership shows Active. In Xcode > Settings > Accounts, the paid team should appear. Then set the Signing Team on all five targets.
2. **Bundle ID:** change the app target's Bundle Identifier from the temporary one to `com.atharvranjan.offlimits`. Extensions become `com.atharvranjan.offlimits.monitor`, `.shield`, `.shieldaction`, `.notification`. Update the Firebase app (part 2.4).
3. **Capabilities** on the App ID (Xcode ticks these for you with automatic signing): Push Notifications, App Groups (`group.com.atharvranjan.offlimits`), Family Controls (Development).
4. **Family Controls (Distribution)** request, needed before TestFlight or the App Store: https://developer.apple.com/contact/request/family-controls-distribution . Do this early, because forum posts report waits of two to three weeks. Do it for the app **and** each of the four extension bundle IDs. Suggested wording: "Offlimits lets people lock apps on their own phone for a set time, only after they agree to it, only apps they pick. They can end it any time (emergency unblock, switch off, take permission back). No data about which apps is collected."
5. **APNs key:** Account > Certificates, IDs & Profiles > Keys > + > tick Apple Push Notifications service > download the `.p8`. Note the Key ID and Team ID, and upload them in Firebase (part 2.5).

## Part 4. Before App Review
- App Privacy answers: email, name, username, user ID, friend list, messages (optional short text), push token. Not collected: which apps.
- Account deletion is in Settings. It runs a Cloud Function (deployed in part 2.3).
- Reports go to the `reports` collection (read it in the Firebase console and act within 24 hours).
- Review notes: give two test accounts, say Family Controls needs a real device, and mention the Distribution entitlement request.
- Set a privacy policy URL and a support URL.
