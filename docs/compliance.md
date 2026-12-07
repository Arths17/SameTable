# Compliance notes (working notes, not legal advice)

Nothing here claims SameTable is legally compliant. Items marked **LAWYER** need a lawyer before launch. Nothing has been published.

## Who the app is for
General audience, **ages 13 and over**. A neutral age screen at sign-up asks for a birth year only, never says the cut-off, and blocks the sign-up for under-13s without creating an account. It sends and stores nothing about them; the block is remembered only until the app is closed. Limits: a birth year is self-declared, and a year alone can't tell whether someone born 13 years ago has had their birthday, so that year is turned away (some 13-year-olds are blocked; asking the month fixes it). **LAWYER:** confirm this is enough for COPPA and for any other country you launch in (the UK, EU and others set their own ages).

## Standing rules
No third-party script or tracker before consent; no session replay or screen recording; fonts bundled; no marketing email or texts without a stored consent record; renewal terms beside any subscribe button; describe features, never clone other apps' characters, art or layouts. (Also in CLAUDE.md.)

## Locking is self-applied
"Lock myself" (planned) uses Family Controls in its individual mode: a person locks their own apps on their own phone, for focus and productivity. Nobody can lock, unlock or approve anything on someone else's phone, and no database field or rule lets one user command another's device. Apple's terms bar using the framework to manage another adult's device. App choices stay on the device. **LAWYER / Apple:** the Family Controls distribution request must describe it this way.

## What we collect, and where it lives
All in Google Firebase on the free plan. Cloud Firestore is in the US multi-region (nam5). Sign-in data is in Firebase Authentication.
| Data | Why | Where |
|---|---|---|
| Email, password (hashed by Google), account ID | sign-in | Firebase Authentication |
| First name, username, invite code, time zone | find friends, show you | Firestore |
| Friend list and requests | who you can invite | Firestore |
| Table names, members, invites | tables | Firestore |
| Session times, your goal and how it went (80 characters each), "locked myself" flag, "still here" times | the table view | Firestore |
| Cheers and nudges (80 characters), who sent them | messages between members | Firestore |
| Streak counts and week minutes | streaks and recap | Firestore |
| Reports you file | safety | Firestore, readable only by us |
| Google's own server logs (IP address, device info) | operating Firebase | Google |
Not collected: location, contacts, photos, advertising ID, analytics, crash reports, **push tokens** (push was removed with remote locking; update this if it comes back), and which apps you lock (stays on the phone).

## Third parties and trackers
Only Firebase Authentication and Cloud Firestore talk to a server. No analytics, ads, session replay or social SDKs are linked; the app contains no GoogleAppMeasurement code (checked by searching the built app). Firebase's helper libraries add the "app delegate swizzler". **To do:** confirm with a network capture on a real phone before launch. **LAWYER:** whether a consent screen is needed for Firebase's required processing in the regions you launch in.

## Open gaps (found, not fixed)
1. **Deleting an account leaves some data.** It removes your profile, username, friendships and streaks and takes you out of tables, but past session entries you wrote (goals, notes) and cheers you sent stay in the table's history. Fixing it needs a user-ID field on those documents and a rules change (needs your OK to deploy).
2. ~~No block button.~~ **Done:** Report and Block on every member, message and friend (rules and tests included). Limits: hiding a blocked person is done on your phone, so if you share a table they can still see you and the table. Blocking ends the friendship and stops their cheers, nudges and friend requests (the rules refuse them, and say nothing that reveals the block).
3. **Support email is a placeholder** (support@sametable.example). Guideline 1.2 wants real contact info.
4. **Reports are stored but only a person reads them.** Reports go to the admin-only `reports` collection (no app can read it; open it in the Firebase console), with a copy of the reported message or goal. For now the support email is the other route: the report confirmation tells people to email it for anything urgent. Nobody is notified automatically, because there is no server. Decide who checks it and how often (guideline 1.2 expects timely action).
5. **App Store Connect:** privacy answers ("nutrition label"), age rating, export compliance, and the privacy policy URL are yours to fill in.
6. **Acknowledgements screen** for the open-source licences below is not built yet.

## Dependencies and licences
Linked into the app (Swift packages, all Apache-2.0 unless noted; the licence files were read from the downloaded sources):
| Package | Licence |
|---|---|
| firebase-ios-sdk (FirebaseCore, FirebaseAuth, FirebaseFirestore) | Apache-2.0 |
| GoogleUtilities, GTMSessionFetcher, app-check, promises, interop-ios-for-google-sdks | Apache-2.0 |
| grpc-binary (prebuilt gRPC), abseil-cpp-binary | Apache-2.0 (gRPC also bundles BoringSSL and other code with their own notices) |
| leveldb | BSD-3-Clause |
| nanopb | zlib |
| Caveat font (bundled) | SIL Open Font License 1.1 (OFL.txt included) |

Resolved by Swift Package Manager but not linked: GoogleAppMeasurement, GoogleAdsOnDeviceConversion, GoogleDataTransport (the analytics and messaging pieces). Note GoogleAppMeasurement's downloaded binary has separate Google terms; keep it out. Dev tools, not shipped: firebase-tools (MIT), firebase JS SDK and rules-unit-testing (Apache-2.0).

**No AGPL, GPL or other restrictive licence found.** Apache-2.0 and BSD require keeping licence notices: build an Acknowledgements screen. I did not check BoringSSL's and the other bundled notices line by line. **LAWYER:** a quick check of the notice requirements.

## Only you can do
1. Read, edit and have a lawyer review `docs/legal-drafts.md`, then host it and give App Store Connect the URL.
2. Replace the placeholder support email and set up the inbox.
3. Decide who reads reports, and how fast.
4. Answer App Store Connect's privacy, age-rating and export questions, and request Family Controls distribution (main app plus the monitor, shield and shield-action extensions).
5. Approve rules changes for account-deletion cleanup and blocking before any deploy.
6. Run a network capture on a real phone to confirm no other servers are contacted.
7. Create your business or developer entity details for the Terms (name, country) if you want them in the drafts.

## SameTable 2.0 changes and unresolved checks
- Solo focus and outcome history now stay in local Application Support, protected until first device unlock; no automatic guest upload. Journals are separated by account. Local device backup/retention and privacy-policy wording still need review. Deleting a signed-in account removes that account's local journal; independent guest history remains separately clearable.
- Guest entry uses the same neutral, conservative birth-year screening as account creation, storing only successful access, never the year or an underage answer. Existing year-only age-screen limitations still apply.
- Self-blocking now has an immediate release in the app and shield, plus schedule-error rollback and persistent release state. Physical-device timing, revocation, extensions and Apple distribution approval remain **unverified** (docs/real-device-tests.md).
- Local outcomes/progression are self-reported and cannot authorize premium entitlements. Offline table answers are pending until accepted by existing Firestore rules. Permanently rejected answers remain local; no silent claim of successful sharing.
- Earlier strangers/university discovery concepts in old design notes are retired; they are outside the private-friends product scope.

## Shared commitments (Phase 2)
Shared promises live inside private tables, readable only by their explicit audience and current table members. Participation is opt-in and self-authored. Check-ins contain outcome, occurrence time, a source ID and optional self-reported minutes; private session goals and notes are not copied. Audiences can only narrow after creation; new readers require a new promise. Changing visibility requires server acceptance. Already downloaded/offline copies cannot be recalled. Blocking still hides shared content locally and prevents messages; leaving a table or excluding someone from a promise controls server access.

Offline intents remain account-scoped and visibly pending until accepted; entries older than 14 days, revoked access or archived promises may need manual handling and remain local. All progression is cooperative/self-reported, never an entitlement or trusted verification of real-world work. Reports use existing member/goal reporting and human review. Retention/deletion of historical content and departed-group records still needs a launch review; no claim of legal compliance.

## Shared spaces (Phase 3)
Shared interiors and aggregate kept-promise counts are visible to current table members, including members outside an individual promise's audience; the participation copy explains this. Interiors do not include promise text or check-in notes. Award documents contain user/promise IDs and a period, are readable only by that author while a member, and are immutable to protect accumulated group progress. Legacy migration may retain the ID of the member whose earlier streak proved an unlock. **Launch review:** reconcile permanent award/aggregate retention and departed-member identifiers with account deletion/privacy policy obligations. No legal compliance is claimed. Cosmetics are not purchase entitlements or evidence that real-life work was verified.

## Optional session reminders
The reminder preference is device-scoped and off by default. Permission is requested only after an explicit Settings action. One local notification uses generic text, never the goal, table, friend names or app selection. Only a random request identifier and the opt-in preference are persisted; no APNs token, server push, marketing or recurring engagement notification is added. Completion/account transitions cancel the notice. Device delivery/Focus-mode behavior requires manual verification; this is separate from Screen Time entitlement approval.

## Native surfaces and daily commitment reminders (Phase 4)
Widgets read a separate App Group file containing only optional start/end dates, never journal goals, account IDs, tables, outcomes or friends. Countdown sharing and Live Activities are off by default; opting out/account changes clears the projection and ends local activities. Live Activity attributes use a random identifier and the same two dates. No push token or ActivityKit server is added. OS refresh/stale behavior remains subject to device testing.

Daily commitment reminders are a separate, explicitly enabled local notification with a user-chosen time and generic text. This updates the earlier session-only reminder scope; there is still no marketing, streak pressure or server notification. Empty commitment lists/account exits cancel the request. Preferences are device-owned. Custom-scheme invitations only prefill explicit review; table links convey no authorization. No universal-link association or web collection has been configured.

## Local commerce prototype (Phase 5)
Only a debug local StoreKit lab exists. A verified Xcode-environment AppTransaction and verified recognized local StoreKit entitlements gate cosmetic previews; no database/client premium flag authorizes purchases or shared access. There are no production products, payments, approved prices or subscription promises. Existing core features and standard progression remain free. Before live commerce, review renewal/restore/manage-subscription disclosures, hosted terms/privacy, support, storefronts and retention obligations; obtain explicit approval for benefits/pricing/product configuration. Local test expiration requires explicit Restore in the recorded integration run; this does not establish automatic production renewal/expiry handling.

## Deliberate postcard export
A new export schema accepts only the room style and optionally the current user's local weekly finished-goal/minute totals. It cannot accept names, user/group IDs, codes, goals, notes or friend activity. Numbers are off by default; shared-room cards never include a group summary. The app renders a separate original drawing in memory, shows a preview and uses the native share sheet only after the user acts. No screen capture, automatic posting, upload, contact access, referral tracking or new server storage is added. Recipients can retain what the user deliberately shares; this is an export, not a visibility change inside a private table.
