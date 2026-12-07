# SameTable commercial strategy

Working hypotheses, US storefront snapshot checked 6 December 2026. No sales forecast, approved pricing, production product setup, advertising or outreach. Keep development infrastructure at $0; $50 is reserved for an approved experiment after release.

## Positioning and evidence
**A private study nook that grows through the promises you keep together—even on different schedules.** Lead with accomplishments and belonging, not a stricter blocker. Target people who already study/work with a small trusted group; solo value must work before their first friend joins.

| Competitor / public evidence | Listed US purchase examples | Implication for SameTable |
|---|---|---|
| [Focus Friend](https://apps.apple.com/us/app/focus-friend-by-hank-green/id6742278016): cozy timer, room decoration, character skins | Pro $3.99/month, $19.99/year, $39.99 lifetime; cosmetic packs $2.99–$5.99 | Closest substitute. A cute timer/room alone is insufficient differentiation. Emphasize asynchronous private commitments and outcomes. |
| [Forest](https://apps.apple.com/us/app/forest-focus-for-productivity/id866450515): timer-grown trees, synchronous co-planting, subscription and currency purchases | Early Bird $5.99/month, $35.99/year; consumables listed from $0.99 | Tangible progress is appealing; keep permanent earned items and avoid paid multipliers or punitive withering. |
| [Opal](https://apps.apple.com/us/app/opal-screen-time-control/id1497465230): blocking, schedules, reports and leaderboards | $19.99/month, $99.99/year; other offers also listed | Do not compete on maximum restriction or benchmark rankings. Free voluntary blocking and immediate release are product commitments. |
| [Finch](https://apps.apple.com/us/app/finch-self-care-pet/id1528595748): companion, self-care goals and room/accessory identity | Several Finch Plus offers, including $9.99, $39.99 and $69.99; public SKU labels do not reliably identify every duration | Emotional attachment matters. Avoid making empty checklist taps the whole experience; celebrate actual self-reported work and reflection. |
| [Flora](https://apps.apple.com/us/app/flora-green-focus/id1225155794): shared planting, to-do/habit tracking | Regional tour purchases $0.99–$1.99 | Friends and visible growth are established demand signals; differentiate through different-time participation and private audiences. |

Prices are listing examples, not a complete offer inventory or guaranteed in-app checkout price. Storefronts, promotions and cohorts vary. Ratings/review excerpts are selectively displayed, sometimes years old; this is qualitative discovery, not a representative complaint-frequency study or measured market gap.

Review themes: Focus Friend's featured reviews praise simple starts and decorating, and request flexible session lengths; a developer response says a stopwatch was added. Forest's featured review describes the burden of restarting habits after a missed day. A Finch review questions sustained growth and describes checklist gaming/friends dropping away. A Flora review reports difficulty allowing needed background apps. These suggest testing **low-friction starts, visible durable accomplishments, gentle returns and owner control**, not copying characters, adding surveillance proof, public feeds or feature bloat. Validate these hypotheses with consenting users; competitor claims are not clinical evidence.

## Priorities and the commercial test
1. **First useful visit:** choose one goal → focus → honest outcome → a visible lasting change. Put Start/Resume before secondary navigation. An arrival should survive app restart; clearing private history must not erase earned progression.
2. **Return without pressure:** show the next named keepsake and why it belongs in the room. Keep solo value when friends are offline. Existing shared weekly commitments serve as group challenges; improve their clarity before adding a separate challenge system.
3. **Earned organic sharing:** preview a beautiful original Nib/room postcard. Default to art and brand only; personal numbers require explicit selection. Never export private goals, names, group titles/codes, friend activity or member lists. Sharing is a user gesture, with no auto-post, reward-for-invites or contact upload.
4. **Trust before conversion:** reliable recovery, truthful saved/pending states, deletion completion, safe moderation and restoration/expiration take priority over a paywall. No live launch while deletion/entitlement/device gates remain unresolved.

For every proposed change, record which of enjoyment, return value, organic sharing, differentiation or customer value it improves and whether effort is justified. Reject decorative dashboards, public social systems, coins/loot, paid streak repair and generic features that dilute the loop.

## Monetization proposal — approval required
Test willingness to pay around **$3.99/month and $24.99/year** (about **48% less than twelve monthly payments**). This is a hypothesis, not a selected price; it is above Focus Friend's listed annual example and must earn that premium through cooperative value/content quality. If the paid catalog is thin, launch free and test one-time packs first rather than manufacturing subscription value. Keep local StoreKit fixtures unchanged.

Premium value candidates: original premium room collections, Nib accessories, saved personal layout variants and useful local insights/scheduling tools once polished. Standard earned furniture, personal/shared commitments, solo focus, basic voluntary blocking, private friend tables and every privacy/safety feature remain free. No faster progression purchase, arbitrary group-cap paywall, trial ambiguity or default annual selection. Show full renewal terms, Restore and management access; core use continues after expiration.

One-time permanent cosmetic packs: test roughly $1.99 for a small accessory collection and $3.99–$4.99 for a substantial room collection. No consumable currency, random drops, timers or scarcity. Previously purchased packs remain usable/restorable independently of a subscription. Avoid a lifetime subscription until content/support economics are understood.

Shared premium benefits are promising but **deferred**: one purchaser could eventually sponsor a shared visual collection without charging every friend. Do not authorize this through a Firestore premium flag or gate free table access. Trusted receipt verification and sharing/license semantics must be designed within explicitly approved infrastructure before offering it. Local-only artwork previews are not production group entitlements.

## Economics: scenarios, not promises
Illustrative steady-state mix: 60% annual at $24.99, 40% monthly at $3.99. Gross normalized revenue is $2.8455 per paying user/month. Annual cash arrives upfront; this normalized figure is not monthly cash receipts. Apple's [Small Business Program](https://developer.apple.com/app-store/small-business-program/) can reduce commission to 15% for approved eligible developers; model 30% sensitivity and verify actual agreements/storefront/tax treatment. No program enrollment is assumed.

| Hypothetical MAU | Paid share | Paying users | Monthly-equivalent proceeds at 15% / 30% commission |
|---:|---:|---:|---:|
| 1,000 | 1% | 10 | $24 / $20 |
| 6,000 | 3% | 180 | $435 / $359 |
| 20,000 | 5% | 1,000 | $2,419 / $1,992 |

These are App Store proceeds only, before refunds, tax, developer membership, art/content, support, marketing and founder labor. They are not profit. Larger shared-usage scenarios are **not Spark capacity promises**; limit rollout using measured quotas (spark-limits.md) and seek approval before any paid infrastructure. Solo/local work adds no Firestore traffic.

At $3.99/month and assumed 15% commission, six paid months yield about $20.35 before other costs; twelve yield $40.70. Retention is unmeasured. First-year annual proceeds are about $21.24 before other costs; do not assume renewal. A provisional CAC ceiling below one-third of the conservative six-month proceeds is about $6.78, subject to real margins/refunds. For $50 spent, 100 installs at 3% conversion imply ~$16.67 CAC; 50 at 2% imply $50; 250 at 5% imply $4. These examples show why tiny paid campaigns cannot establish reliable CAC/LTV. Organic installs still cost effort.

## Organic launch and App Store conversion
Use the existing title **SameTable: Lock In Together** and subtitle draft **Focus, friends & a little nook**. Test screenshot messaging around “one goal,” “different schedules, same table,” “a nook you keep,” and privacy. Keep the keyword draft focused on study/timer/accountability/commitments rather than stuffing competitor brands or unverified medical claims. App icon recognition should come from original Nib, warm paper and a clear silhouette; check at small sizes and in dark/tinted appearances before final assets.

A 15–20 second silent-readable preview can show: choose a goal → focus with Nib → honest check-out → furniture arrival → a friend's asynchronous check-in. Record actual release UI; no fabricated blocking/results. For StudyTok/creators, prepare a genuine study-with-me clip and room postcard with a clear app name. Offer to explain the cooperative loop; no unapproved contact, gifting, sponsorship or paid campaign. Never solicit positive reviews or incentivize teenage users to share.

Invitation links currently work for an installed app and preserve explicit review through sign-in. A production universal-link domain, install fallback and actual App Store URL need owner-controlled configuration/publication. Do not invent them. Postcards can carry the brand without an invite code; Friends retains deliberate code/link sharing.

Use volunteered feedback and later App Store Connect aggregate acquisition/sales reports when available. No tracker/analytics SDK is authorized. Start with consenting small groups and observe whether they can start unaided, understand pending sharing, notice earned pieces, return in a later week and voluntarily invite a friend. Any numerical targets are hypotheses; no retention/conversion data exists yet. Spend none of the reserved $50 until release, approval and a concrete conversion question justify it.
