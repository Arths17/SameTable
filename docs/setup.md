# SameTable setup

Existing BestieLock project/target and `com.atharvranjan.offlimits` identifiers are preserved. App display name: SameTable. Firebase Auth + Firestore on Spark; no Messaging, Functions, relay or push setup.

## Local development
- Use the existing resolved Firebase version; do not upgrade it. Keep GoogleService-Info.plist local and out of Git.
- Build: `xcodebuild -project BestieLock.xcodeproj -scheme BestieLock -configuration Debug -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build`.
- Core tests: `./tests/run-focus-tests.sh`.
- Rules: `cd firebase-tests && npm ci && npm test` (Node, Java and Firebase CLI required). Uses a demo project and local emulator; touches no live data.
- Debug-only offline UI preview: launch with `-focusPreview`. Add `-previewSession` to start a sample focus session; uses a separate journal and MockBackend, never Firebase. `-runFocusChecks` runs controller integration assertions and writes `Library/Application Support/focus-checks.txt` in the simulator container. These switches are absent from Release.

## Device blocking
AppConfig.useRealBlocking is enabled on phones; Simulator always mocks blocking and labels it as a preview. App + existing Monitor, Shield and ShieldAction targets need individual Family Controls capability and the existing App Group. Verify signing and Family Controls **distribution approval for each actual target** with Apple; entitlement files alone do not establish approval. No notification extension or APNs setup.

Selections remain in the device's App Group. Session journals live under Application Support/Focus, partitioned by guest/account ID; guest work is never imported or uploaded automatically. Older global participation records had no owner: the matching pending table seat can recover without blocking, but an unowned legacy lock is deliberately not reapplied. Server data/schema is unchanged.

Use docs/real-device-tests.md before claiming blocking works. Apple's DeviceActivity minimum interval is 15 minutes; callbacks are delivered when the device is used, not a guaranteed wall-clock alarm. Expiry is also checked in the app and shield extensions. Short remaining durations use the existing warning-window fallback, still requiring device verification.

## Release work requiring the owner
Real-device tests; Family Controls distribution approvals; real support inbox and report-response owner; legal/privacy review and App Store metadata. No Firebase rules deployment, purchases, App Store submission or spending without explicit approval. This repo does not establish which rules are currently deployed.

Actual extension bundle IDs currently in the preserved project: Monitor `com.atharvranjan.offlimits.monitor`; Shield `com.atharvranjan.offlimits.shieldaction`; ShieldAction `com.atharvranjan.offlimits.OfflimitsShieldAction`. The unusual names predate 2.0; verify approval against these exact IDs rather than guessing IDs from target names.

## Cooperative accountability
Shared promises use `groups/{g}/commitments/{id}` with `participants`, `periods` and `entries` subcollections. New rules are emulator-tested only, not deployed. Old live rules reject this new schema; pending work remains local. Deploying rules requires explicit approval. Debug `-focusPreview -previewCooperation` seeds fictional shared progress without Firebase. Shared caches/intents remain inside the existing account-partitioned journal. See docs/spark-limits.md for read/write bounds and docs/compliance.md for privacy/retention limits.

## Persistent spaces
Shared room state is `groups/{g}/nook/main`; immutable `roomAwards` prove unique kept-promise contributions. Styling is validated against earned progress and existing-member legacy streak proofs. Personal style/unlocks remain in the account-partitioned local journal. Latest accepted shared layout wins; counters never decrease. Preview the room editor with `-focusPreview -previewCooperation -previewNook`. These new rules remain undeployed.

## Optional local reminder
`./tests/run-reminder-tests.sh` tests the reminder coordinator without OS prompts. The Settings opt-in uses UserNotifications locally and needs no push entitlement, APNs setup, Firebase change or paid service. Debug `-focusPreview` uses a no-delivery transport. Physical delivery checks are in docs/real-device-tests.md.

## Local purchase testing (development only)
Use the shared **SameTableLocalStore** scheme for the unsynced StoreKit configuration and mock backend. The normal **BestieLock** scheme retains the ordinary app build/archive path. Hosted native transaction tests and exact constraints are in [storekit-testing.md](storekit-testing.md). No App Store Connect products or live purchase capability is configured; pricing remains unapproved.
