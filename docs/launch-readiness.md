# Launch preparation — pending, no submission authorized

This is a readiness record, not a statement that SameTable can ship. The $50 marketing allocation is for planning after release, not authorization to spend.

## Feature and release gates
| Area | Current evidence | Gate / next work |
|---|---|---|
| Solo focus / recovery | Local atomic journals, lifecycle and controller tests | Physical interrupted-write/termination/storage-pressure pass |
| Private accountability / rooms | Native builds and 59 emulator rules tests | Explicit approval to deploy reviewed rules/indexes, then staging-device acceptance; never loosen rules to avoid a deployment gate |
| Blocking | App/three extensions compile, simulator is mock | Physical checklist and Family Controls distribution approval for exact bundle IDs; independent native features continue |
| Widgets / activities / notifications | Extension builds and sanitized projection/race tests | Signed physical installation, system surfaces, privacy settings, permission, Focus modes, expiry and account-switch checks |
| StoreKit | Local configuration, deadline/grace policy and three hosted lifecycle/adverse-path tests | Final benefits/pricing approval and separate production implementation/testing; no live products configured |
| Accessibility | Native controls, semantic type, static system-surface art, adaptive composer/friend layouts | VoiceOver, largest type, Bold Text, contrast, Switch Control, Reduce Motion, light/dark and smallest supported screens on device |
| Branding / listing | Metadata, screenshot strategy and original light/dark Nib icon assets prepared; postcards render locally | Owner review, small/tinted device checks, final release screenshots and support/legal URLs |
| Safety / operations | Age screen, private groups, block/report | Real support address, named report reviewer and response cadence; region/age/legal review |
| Deletion / privacy | In-app account initiation + local journal removal | Historical/shared authored data and permanent award identifiers remain unresolved; a trusted cleanup/discovery path must cover departed groups and interrupted deletion before submission |

## Screenshot strategy
Capture real UI from the candidate release, with fictional consenting people and goals. No private production data, fake reviews, payment claims, rankings or unverified blocking screenshots. Use the established paper/ink palette and bundled Caveat for short captions; do not redesign screens for marketing.

1. **Make room for one thing** — Home/personal nook and one clear focus action.
2. **Lock in at your own pace** — active solo timer, Nib and optional blocking choice (only show verified shipping functionality).
3. **Keep a little promise** — personal daily/weekly commitments and completion.
4. **Together, even at different times** — private table, shared check-ins and encouragement, no simultaneous-session requirement.
5. **A nook that grows with you** — earned personal/shared room editor; no generic XP bars or paid items mixed with free earned furniture.
6. **Your pace. Your privacy.** — visibility review and generic system widget; use only device-verified surfaces.

Produce iPhone/iPad sizes required by the actual supported device families in App Store Connect, from the same tested build. Include a dark appearance example; keep captions outside controls and readable at thumbnail size. Check source screenshots for status bars, real identities, debug banners and unreleased UI. Screenshot exports and uploads require a later concrete submission review; this document is the strategy, not finished assets.

## Privacy and deletion acceptance
Inventory Firebase Auth/profile identifiers, friends/table/session goals and notes, commitments/audiences/check-ins, encouragement, reports and permanent room awards. Inventory device-only journals, selected Screen Time tokens, settings, reminder request IDs and public start/end projections. No analytics/crash SDK/APNs token is added. Verify SDK privacy manifests and required-reason API declarations in the final archive; provide accurate App Store privacy answers and publicly hosted retention/support terms.

Before deleting Firebase Auth, design and test a restartable cleanup of owned historical content including departed groups and author IDs in awards. Establish approved retention for safety reports and genuinely anonymous aggregates, with legal review. Preserve other members' work and room progress without retaining unnecessary author identifiers. A partial batch/re-auth/network failure must be clearly recoverable; never label partial deletion as complete. No destructive migration or rules deployment is approved by this plan. Apple's [account-deletion guidance](https://developer.apple.com/help/app-review/guideline-reference/5-1-1-account-deletion/) includes associated content; the current historical retention gap blocks submission, not independent development.

## Crash and failure recovery
- Force quit/start/background around start, optional shield setup, release, finish and durable check-out. Atomic journal is authoritative; never show success before save. Disk-full/corrupt-file cases must preserve evidence, provide an error and avoid overwriting unread history.
- Retry offline answers with persistent bounds; expose pending/rejected results and manual retry. Revoke membership/audience while offline and recover without re-sharing private content. Confirm account isolation and no guest upload.
- Permission, widget or StoreKit failure cannot prevent free focus or immediate safety release. No automatic background restoration of released locks. Expired activities become stale/zero without claiming the OS will dismiss them instantly.
- Use local Xcode device diagnostics and retain matching dSYMs outside Git for a future signed release. Do not add crash collection, analytics or report uploads without a concrete approved privacy plan. Manual reproduction notes must remove names, goals and identifiers.
- Test interrupted account cleanup separately before claiming deletion complete. Do not clear a failed journal or silently reset local purchases to hide a failure.

## $0 infrastructure and launch pacing
Keep Firebase Spark with no billing upgrade, Functions or paid services. Existing usage estimates in spark-limits.md are workload assumptions, not capacity guarantees. Sample console usage before and during a small owner-approved rollout; plan a 30% quota reserve. At 70% of a daily read/write budget, pause marketing/invitations and investigate listener/query churn. Keep solo focus/local commitments available when the server quota is exhausted; shared work remains cached/pending. No automatic account-wide switch can safely be treated as a security boundary.

New widgets, Live Activities, reminders, Shortcuts and the local cosmetic lab make **zero Firestore calls**. Account/table listeners remain bounded to existing UI needs. Worst-case loaded-promise queries, listener reconnects, rule-dependent reads, transactions and award writes must be included in observed usage. Keep daily deletes/storage/egress in view; permanent history grows even with low daily traffic. Do not enable paid TTL, backups/PITR or scheduled cleanup. Revisit retention locally/in tests before seeking approval for live changes. Reference: [Firestore quotas](https://firebase.google.com/docs/firestore/quotas).

After release and explicit spend approval, consider a single small marketing experiment capped at the total **$50** allocation. Use existing screenshots and organic feedback first; no campaign, ad account, payment method, tracker or spend has been created. Judge clarity and genuine return use from volunteered feedback, without claiming tracking is already available.

## Owner decisions needed before release, not before development
Physical test results and entitlement submission; real support/legal URLs and moderation owner; historical deletion policy; target regions/age answers; approved premium benefits/prices if monetization ships; explicit Firebase activation and App Store submission approvals. See family-controls-request.md and real-device-tests.md for the prepared device packet. Routine source commits/pushes continue without a new approval request.

Apple references: [review guidelines](https://developer.apple.com/app-store/review/guidelines/), [review preparation](https://developer.apple.com/app-store/review/). No legal-compliance or App Review acceptance claim is made.
