# Verification — 6 December 2026

## Phase 1
- Debug iOS Simulator build, app + Monitor/Shield/ShieldAction: passed.
- Unsigned Release iPhoneOS build including extensions: passed. This verifies compilation, not signing, entitlement approval or physical blocking.
- `./tests/run-focus-tests.sh`: passed lifecycle, expiry, early-release persistence, overlap refusal, elapsed minutes, offline journal/outbox, write/corruption errors, account/guest isolation, account deletion, legacy decoding, earned progress and age screening.
- `tests/run-simulator-checks.sh APP_PATH UDID`: passed actual AppModel + MockBackend controller recovery, repeated completion and table snapshot races. Uses isolated temporary journals; no live Firebase.
- `cd firebase-tests && npm test`: **42/42 passed**. Existing rules/schema unchanged; demo-project emulator only. Fixed test runner to avoid the standalone Firebase CLI's bundled Node treating `--test` as a filename.
- Simulator Home and focus screen visually inspected, including settled light/dark appearance. Native GUI automation connection could not access Simulator; screenshots were captured with simctl. No claim of interactive VoiceOver/device verification.
- `git diff --check`: passed.

## Phase 2 personal milestone
- FocusState tests: personal outcome linkage, one-off/daily/weekly recurrence, DST day boundaries, archive retention, round-trip storage and weekly recap passed.
- Actual controller checks passed for commitment completion, host-closure isolation, offline queue retention, persistent automatic retry cap and manual retry. Debug Simulator and unsigned Release iPhoneOS builds passed after these changes.
- Shared commitments remain unimplemented. No new Firestore collections, rules or paid services added.

## Outstanding manual release gates
Physical iPhone checks in docs/real-device-tests.md; Family Controls distribution approval for actual bundle IDs; VoiceOver, accessibility sizes, smallest screens, device offline/revocation tests; real support contact, report-response process and legal/privacy review. No rules deployment or live data migration performed.

## Compatibility and limits
Existing server data and Firebase versions untouched. Solo records stay local, guest/account histories stay separate, no cross-device solo sync. Unowned legacy pending table seats recover without applying restrictions. Host closure no longer stops another user's locally chosen timer/blocking. Offline table answers may remain pending after revoked membership or deletion; they remain visible locally instead of being lost. Current queue handles at most five answers per pass and three automatic attempts per answer across launches; manual retry is available. Rejected answers cannot block later answers; listeners are not added for solo focus.

## Phase 2 cooperative milestone
- Debug Simulator and unsigned Release iPhoneOS builds passed; all Screen Time extensions still compile.
- 52/52 emulator tests passed: explicit audience queries/pagination, opt-in authorship, metadata immutability, narrow-only privacy, immediate server access revocation, atomic period counters, self-reported time bounds, one-off/daily/weekly periods, duplicate/concurrent delivery recovery, archives, membership removal, plus existing accounts/tables/safety rules.
- Foundation tests passed shared UTC periods, audience/block filtering, shared solo pending uploads and persisted cooperation intents.
- Simulator controller checks passed offline creation + enrollment + solo linkage + direct check-ins, retries/replay, and prior lifecycle regressions. Debug `-focusPreview -previewCooperation` uses fictional people and a mock table; no Firebase connection.
- Firestore rules remain **undeployed**. Live new-schema functionality awaits approval; old accounts/tables retain their schema. Physical blocking remains unverified. Family Controls request packet: docs/family-controls-request.md.

## Phase 3 core progression milestone
- 59/59 emulator tests passed, including atomic room awards, replay protection after history removal, locked-style rejection, monotonic earned counters, legacy-member streak proofs, nonmember isolation and award privacy.
- Foundation tests passed permanent personal unlocks, history-clear retention, style/wardrobe round trips, legacy nook carry-forward, first-arrival furniture and respecting put-away pieces.
- Debug Simulator and unsigned Release iPhoneOS builds passed. Controller checks cover shared awards and offline layout replay preserving newer progress. Focus presentation waits for setup-sheet dismissal; nested commitments close before the study cover is revealed. Timer expiry updates pending check-out without interrupting another modal.
- Room-editor preview: `-focusPreview -previewCooperation -previewNook` uses isolated mock data, never Firebase. All Screen Time verification caveats remain unchanged.

## Phase 4 session-end reminder milestone
- `./tests/run-reminder-tests.sh` passed with an in-memory notification transport: default-off behavior, explicit opt-in, no duplicate schedule on snapshots, early completion, account replacement, late scheduling cleanup, denial/revocation, expired recovery, late permission approval and denial during context changes.
- App controller diagnostics cover reminder scheduling/cancellation alongside the existing focus, offline shared accountability and permanent-room checks. Closing unrelated sheets does not reopen an existing focus cover.
- Debug Simulator and unsigned Release iPhoneOS builds passed. The actual Apple notification API is compiled; physical notification delivery is **not** claimed verified. No new Firestore changes in this milestone; the 59-test rules result remains applicable.
- Session reminders contain no goal, table name, friend or app token. Debug focus previews use a no-delivery transport and never request real notification permission.

## Phase 4 native integration
- Added widget extension to the existing app, preserving bundle IDs/history and sharing only Nib art, theme, and the sanitized start/end projection. Debug Simulator and unsigned Release iPhoneOS builds include all four extensions; install validation also checks extension bundle versions.
- `tests/run-native-tests.sh`: public JSON schema/default privacy, expired projection, route round trips and malformed/duplicate/credential/path rejection. Reminder tests also cover separate daily opt-in, next local time, empty commitments and account cancellation. Existing lifecycle, journal, cooperative/offline and controller checks remain required.
- Shortcuts export compiler validation enforces application-name utterances. Intents are available on iOS 18+; widgets/Live Activities support the app's iOS 17 minimum. No notification, Live Activity or real blocking delivery is claimed verified on a physical device.
- No Firestore/schema changes; the prior 59-test emulator result remains applicable. No rules deployment, live product registration or publishing.

## Phase 5 local StoreKit and product refinement milestone
- `tests/run-store-tests.sh` passed recognized-product, verified/local-environment, expiration, revocation/upgrade and subscription/nonconsumable separation checks. Subscriptions require an expiration date.
- `tests/run-storekit-integration.sh E33522D9-2400-4063-BBD9-F2305D7FDE14` passed **1 hosted XCTest, 0 failures**. The case verifies the three-product local catalog, actual StoreKit 2 monthly/annual purchase flow, nonconsumable purchase, recovery and refund. Forced expiration is followed by explicit Restore: this Xcode test environment kept the earlier signed transaction/status cached until StoreKit sync. Automatic expiration delivery without Restore is **not** claimed verified. Cancellation, pending approvals and billing-state payment UI remain manual tests.
- StoreKitTest belongs only to the hosted XCTest target. Instantiating SKTestSession in a regular app process aborts because XCTest is absent; that attempted harness was removed before commit. The app lab instead requires an explicit test-scheme argument and a verified `.xcode` AppTransaction before any product or purchase API. Normal/Release launches have no purchase path.
- Reminder tests passed local-clock travel behavior, default-off scheduling and empty-commitment/account cancellation; lifecycle/route/privacy policy regressions passed. Composer/friend controls adapt at accessibility sizes; first-session and reviewed-invitation copy explain the same focus/commitment/nook loop. Device VoiceOver/system behavior remains pending.
- **59/59 Firestore emulator rules tests passed again**, with no deployed rules or schema changes. All native features/local commerce still add zero Firestore operations.
- Final Debug Simulator and unsigned Release iPhoneOS app/extensions builds passed. Actual controller checks passed again, including retaining reviewed links through account setup and dismissing an outer linked-table review before showing a newly started focus session. Release excludes the local purchase lab/StoreKitTest target.

## Phase 6 launch packet
- Metadata drafts checked against current Apple field limits: name 27, subtitle 30, keywords 81, promotional text 140, description 1,339 characters. Drafts only; no App Store Connect changes or upload.
- Launch readiness records screenshot strategy, privacy/account deletion gaps, failure recovery, Spark-only quota pacing, exact entitlement/device-test references and the unspent $50 post-release marketing allocation. Official Apple/Firebase references are linked in the drafts; no compliance/approval claim is made.
- Documentation-only milestone; `git diff --check` and metadata limit checks passed. Latest native/controller/StoreKit/59-rule results remain the implementation evidence above. Physical-device blocking, notification/system-surface behavior and automatic StoreKit expiry/payment edge cases remain pending.

## Phase 7 accomplishment-to-nook refinement
- Foundation tests passed durable reflection/arrival recovery, acknowledgement, retained totals after history removal, migration from older wardrobe-only progress, grouped next keepsakes, and no penalty/reward loss for an honest pause. Existing lifecycle/offline/account-partition tests and reminder tests passed.
- Debug Simulator and unsigned Release iPhoneOS app/extensions builds passed. Actual controller diagnostics passed again; **59/59 emulator rules tests passed**. No server-schema changes or additional Firestore work.
- Home now puts Start/Resume ahead of room art and gives saved outcomes an inline, recoverable Nib reflection. Personal/shared editors name the next lasting keepsakes; Home commitments open the existing actions. New `-focusPreview -previewArrival` renders fictional completed work in a separate local journal, without Firebase.
- Simulator screenshots inspected in light appearance and dark appearance at the largest accessibility type size; controls/text reflow in the scroll view. VoiceOver interaction and physical-device behavior remain pending. Static compact nooks and lifecycle-paused Nib timelines remove continuous animation from room lists; battery/memory gains are not claimed measured.

## Phase 7 privacy-conscious growth and brand assets
- Native surface tests passed the room-only default schema, exact allowed export keys, personal-stat opt-in and refusal to include group totals. Native controller diagnostics rendered a 1080px postcard and the original 1024px light/dark Nib icons; exported art was visually inspected. Icons are opaque source assets, not screenshots/build products. Debug/Release builds compile the asset catalog and identify AppIcon in the generated app metadata.
- Room-editor and personal-history postcard actions reuse the established nook and bundled Caveat. Previews explain unsaved looks and explicit sharing; no auto-post or live network operation was exercised. Device share-sheet destinations/tinted icon appearance remain manual checks.
- Debug Simulator and unsigned Release iPhoneOS builds passed; controller and offline regressions passed. Recent 59/59 emulator result remains applicable: there are no Firestore/schema changes or new reads/writes.
- Business document records dated US listing examples and qualitative review hypotheses, not representative prevalence or guaranteed revenue. Scenario arithmetic uses explicit price/mix/fee/retention assumptions. No production prices, products, campaigns, outreach, trackers or spending were configured.

## Phase 7 entitlement lifecycle resilience
- Foundation policy tests passed verified billing-grace evidence and exact deadlines, expiration without callbacks, duplicate observations, permanent cosmetics and explicit revocation. No access book is Codable or written to Firebase/UserDefaults.
- **3 hosted StoreKit XCTest cases, 0 failures**: monthly/annual purchases, forced expiration + explicit Restore, nonconsumable recovery/refunds, transient status error (including empty provider results) and recovery, neutral payment/Restore cancellation, pending Ask to Buy approval through the actual retained observer, and a fixture proven unfinished before startup and finished after delivery. Tests run serially against the local configuration.
- The local adapter is retained by the app model across shop dismissal, reconciles foreground state, tracks at most the three known products and uses one cancellable deadline task. A failed status read cannot extend prior signed access; recovery warnings cannot overwrite pending/payment feedback. Controller ticker tasks now cancel with their owner. No new Firestore calls, SDKs, product configuration or spending.
- Postcard VoiceOver preview descriptions now speak the exact opted-in personal totals and room pieces; nested export-schema tests forbid private metadata inside the style. Interactive device VoiceOver acceptance remains pending.
- Real StoreKit billing grace/retry, production account switching, multi-device restore and real automatic expiry still require approved configuration/device acceptance. The local forced-expiration cache caveat remains explicitly recorded; this is not a production commerce sign-off.
- Final Debug Simulator and unsigned Release iPhoneOS builds passed, including all extensions. Controller/offline/reflection/room and reminder regressions passed again; Release has no XCTest/StoreKitTest framework linkage. The unchanged Firestore schema retains the 59/59 rule-test result from this refinement pass.
