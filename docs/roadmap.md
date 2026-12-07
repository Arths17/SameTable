# SameTable roadmap

## 1. Core focus — implemented, physical-device gate pending
- Solo focus without friends/account; study, reading, homework, work, projects.
- One active session; wall-clock recovery after background/termination; goal and outcome history stored before success. Offline solo start/finish; table check-out queue with bounded retry and visible status.
- Home combines personal focus with existing private tables; preserve Nib, safety, age screen and account workflows.
- Voluntary Screen Time: individual permission, local selection, timed release, rollback on schedule failure, persistent early/safety release, revoke/relaunch handling, stale callback isolation.
- Gate: simulator build including extensions, lifecycle/recovery tests, existing Firebase rules tests pass. **Real-device blocking verification and distribution entitlement approval remain required before shipping.**

## 2. Cooperative accountability — implemented and tested
- Personal and shared one-off/daily/weekly commitments; explicit audience within existing private tables, opt-in participation and individual period totals.
- Existing focus picker links solo or table sessions to shared promises. Asynchronous check-ins need no timer or simultaneous presence. Private goals/notes stay local.
- Home/table summaries, group weekly stories, cheers/nudges and report/block controls; no rankings. Shared periods use UTC, personal periods retain local calendar behavior.
- Durable account-scoped creation/join/check-in intents, atomic replay-safe counters, bounded retries, cached paginated reads, visible pending/partial summaries. Narrow-only audiences prevent surprise history sharing; privacy changes require server acceptance.
- Gates passed: native builds, lifecycle/controller/offline tests and 52 emulator rules tests. **Live activation awaits approved Firestore rules deployment**; no deployment performed. Historical deletion/retention review remains a launch concern in docs/compliance.md.

## 3. Nib and spaces — core progression implemented
- Permanent shared nooks, unique kept-promise awards per participant/period, atomic room counters and verified carry-forward of earlier study milestones.
- One room editor for personal/shared spaces; woven rug, fern, bookshelf, night window, pennant, three room themes and three Nib accessories, drawn in the established style.
- New furniture arrives once; removed pieces stay on the shelf. Unlocks do not decay, and personal history removal preserves earned cosmetics. Offline layout replay cannot overwrite earned counters.
- Gates: 59 emulator tests, Foundation progression/recovery tests and native builds. Physical-device blocking and live rules activation remain separate gates.

## 4. Apple experience — native integration implemented, device gates pending
- Home/Lock widgets and optional local Live Activities reuse Nib and the paper/ink palette. Public projection contains only optional start/end dates; countdown/activity sharing is off by default. No private goals, people, group names or journal/account IDs.
- iOS 18+ App Intents open the focus composer or current nook; user confirmation still starts focus and optional blocking. Reviewed friend/table deep links survive account setup and never send requests or grant access themselves.
- Separate optional session-end and daily commitment reminders, generic text, permission only after explicit opt-in; cancellation/recovery uses generation guards. Solo journal recovery remains wall-clock based and offline.
- Native builds include the widget and three Screen Time extensions. Focus/route/privacy/reminder/controller regressions tested. Device notification delivery, Live Activity/system-widget behavior, VoiceOver and Family Controls remain manual release checks in docs/real-device-tests.md.

## 5. Sustainable business — local StoreKit foundation implemented
- Debug-only StoreKit 2 lab, unsynced local configuration and hosted XCTest target. Monthly/annual subscription fixtures and an independent one-time cosmetic fixture; all prices explicitly test-only, no live products or pricing approval.
- Local verified AppTransaction gates the lab. Verified recognized transactions, active subscription status, expiration/revocation/upgrade checks, updates, explicit Restore and recovery; no Firestore/client premium fields. Release has no paywall or purchase APIs.
- All existing solo focus, basic voluntary blocking, private tables, commitments, standard earned furniture/accessories, privacy and safety remain free. Premium artwork/catalog, schedules/insights and production monetization remain future work subject to approved benefits/pricing.
- Product refinements: clearer first-session and asynchronous invitation copy, adaptive large-text duration/friend controls, daily reminders follow local clock time when travelling and reconcile immediately after commitment changes.
- Gates: Foundation entitlement policy and actual hosted StoreKit purchase/refund/recovery tests. Forced expiration is checked after explicit Restore; automatic expiration, cancellation/pending and billing-state UI remain manual checks. See docs/storekit-testing.md.

## 6. Launch preparation — draft packet prepared
- App Store name/subtitle/description/keywords/review-note drafts and a six-scene screenshot strategy based on real shipping UI; no unverified blocking or premium claims.
- Production readiness, privacy/deletion inventory, crash/offline recovery, Spark quota/rollout plan and Family Controls/device instructions consolidated in docs/launch-readiness.md.
- Explicit remaining launch gates: physical-device results, distribution entitlement, historical data deletion/retention, support/legal/moderation ownership, final assets/privacy answers and approved rules activation. Pricing/live commerce and publication require separate approval.
- $50 remains a post-release marketing planning allocation only. No campaign, deployment, App Store submission, live purchases or spending performed.

## 7. Product refinement and commercial readiness — in progress
- Implemented the accomplishment-to-nook loop: durable saved-session reflections, named furniture arrivals, gentle pause copy, and a shared next-keepsake vocabulary across Home, personal rooms and tables.
- Permanent personal totals survive clearing private history; older cleared journals carry forward their highest proven reward. Start/Resume now precedes the room illustration, commitment rows open their actions, and unavailable shared updates have a truthful cached-work state.
- Compact room thumbnails are static; animated Nib rests offscreen/background and honors Reduce Motion. No new currency, punitive streak, scarcity or Firestore operations.
- Implemented preview-first room and personal weekly postcards, with no names/goals/codes/friend activity and personal numbers off by default. Shared-room exports contain art only; no automatic posting or invitation rewards. Original light/dark Nib icons are bundled.
- Commercial positioning, five-competitor pricing/review research, proposed subscriptions/cosmetic packs, acquisition assumptions and conservative proceeds/CAC scenarios are recorded in docs/business-strategy.md. Pricing remains a proposal; local StoreKit fixtures and all live configuration stay unchanged.
- Hardened local entitlement lifecycle: verified signed-grace evidence, finite access deadlines, transient-status recovery, explicit refund handling, retained observer, neutral cancellation, deferred approval and unfinished-purchase recovery. Three hosted StoreKit tests pass; no live purchase path is enabled.
- Next commercially meaningful priority: reliable historical-data deletion/retention and release acceptance, before any paywall or launch. Core value remains free. Historical deletion, moderation ownership, hosted support/legal pages, real-device acceptance and production configuration remain explicit release work.

## Current work
Refine the existing loop rather than expand feature count. Prioritize first-session value, meaningful returns while friends are offline, deliberate privacy-conscious sharing and trustworthy monetization. Evaluate work against enjoyment, retention, organic growth, differentiation, customer value and effort. No deployment, publication, live purchases or spending is authorized; the $50 marketing allocation remains reserved for after release.

## Verification record
See docs/verification.md for commands, results and remaining manual checks. Routine commits and verified pushes to Arths17/SameTable are authorized. No rules deployment, paid services or publishing authorized. Preserve history and remote-locking; no force-pushes or branch deletions.
