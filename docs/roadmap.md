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

## 4. Apple experience — session reminder milestone implemented
- Optional local session-end reminder, off by default; explicit permission, generic Lock Screen text, cancellation on completion/account changes and recovery after launch. No push server, marketing or repeated streak reminders.
- Reminder lifecycle/race tests and native builds pass; physical delivery under notification settings/Focus modes remains a manual check.
- Existing Dynamic Type, VoiceOver labels, Reduce Motion, light/dark and focus haptics are preserved; room editor checked in light/dark. Widgets, Live Activities and App Intents remain future focused enhancements, not prerequisites for core use.

## 5. Sustainable business
- Investigate StoreKit 2, premium customization/schedules/reports and optional cosmetic purchases. Core focus, basic blocking, friends and all safety features remain free. Pricing ($2.99–$4.99/month candidate) and live products require approval.

## Current work
Phase 2 and the core Phase 3 progression system are implemented. The optional native session-end reminder is implemented too. Next focused work: broader accessibility/device flow verification and useful widget/Live Activity design. These are independent of Firestore activation and Screen Time approval. Physical-device Screen Time verification gates only the blocking feature's release. Firestore deployment gates live new-schema features, not local implementation or emulator testing.

## Verification record
See docs/verification.md for commands, results and remaining manual checks. Routine commits and verified pushes to Arths17/SameTable are authorized. No rules deployment, paid services or publishing authorized. Preserve history and remote-locking; no force-pushes or branch deletions.
