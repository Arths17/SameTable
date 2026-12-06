# Spark limits (free, no card, no Cloud Functions)

Daily Firestore allowance on Spark: **50,000 reads and 20,000 writes** ([Firebase pricing plans](https://firebase.google.com/docs/projects/billing/firebase-pricing-plans)). That page also says going over a no-cost quota shuts that product off until the period resets, so we plan with a 30% reserve and treat the numbers below as estimates, to be checked against real usage.

## How many sessions a day
Model: n people, L minutes, a heartbeat every h minutes.
- Writes per session = 2 + n x (L/h) + 4n (session open and close, join, check-out, streak, about one note each).
- Reads per session, worst case where everyone watches the table the whole time = n x (L/h) x (n-1) + about 7n + 5 x events. Heartbeats live in their own doc and are read only while a table screen is open, so real use should be well under this (phones are mostly face down).

| Table | Heartbeat | Writes / session | Sessions a day by writes | Reads / session (worst) | Sessions a day by reads |
|---|---|---|---|---|---|
| 4 people, 90 min | every 3 min | 138 | 144 (100 with reserve) | ~420 | 119 (83 with reserve) |
| 6 people, 120 min | every 3 min | 266 | 75 (52 with reserve) | ~1,360 | 36 (25 with reserve) |
| 6 people, 120 min | every 2 min | 386 | 51 (36 with reserve) | ~1,960 | 25 (17 with reserve) |

Reading it: with 3-minute beats and a mix of tables, about **25 sessions a day in the worst case and well over 50 in normal use**. That is plenty for a few dozen friends, and not enough for a public launch. Reads are the tighter limit.

## What the rules can and can't enforce
- Enforced and tested: only table members read or write a table's sessions, notes and seats; you write only your own seat, beats and streak; times come from the server; nudges are rate limited by doc id; text lengths are capped.
- Weaker: "did I finish" and "locked myself" are self-reported; streak days use UTC midnight; no server cleanup of old sessions; friends can spam cheers up to the rate limit; there is no push, so notes appear when the app is opened.

(Old remote-locking limits: branch `remote-locking`.)

## Shared accountability
No new permanent listeners. Opening/refreshing a table fetches one page of up to 20 visible promises; Home uses a two-minute cache and existing table IDs. Each loaded promise uses three bounded queries (participants, current period counters, recent entries). More promises load only on request. Entry histories cap at 100 per promise and explicitly mark partial summaries; period counters remain exact for loaded participants. An entry uses a transaction (entry + period counter), replay IDs prevent duplicate increments; local outboxes cap automatic attempts at three. Privacy updates require a connection. Budgets depend on actual group activity; no public scale or free-plan capacity is promised. Rules remain undeployed until owner approval.

## Persistent shared spaces
One `nook/main` document per group is fetched with a cooperation refresh, with no extra permanent listener. A normal check-in writes its entry and period counter. Crossing a promise's target adds a one-time `roomAwards` document and room increment in the same transaction (four writes total); replays cannot award again, even after the author removes history. Legacy migration reads an existing member's streak proof. A layout save changes only validated styling and preserves current counters. These are small-group, client-initiated transactions, not public-scale counters or paid services.
