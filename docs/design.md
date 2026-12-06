# SameTable design

A study app for small private groups of friends. A late-night library with people you know. (Old Offlimits remote-locking design: branch `remote-locking`.)

## Lock myself (planned, not built yet)
A lock is **self-applied**: you choose it, on your own phone, for your own focus and productivity, which is how Apple's Family Controls terms allow it. There is no database field, rule or code that lets one person lock, unlock or approve anything on another person's phone, and no push or relay. Friends only ever see a small lock icon on your seat. Planned pieces: "Apps I lock" picker (on-device), an optional toggle in Pull up a chair, ending early with a 30-second wait and an optional why, 2 emergency unblocks a day on the device, optional study-hours schedule (DeviceActivity needs at least 15 minutes), and a Shield screen with Nib and the table's name. A "lock me too" invite to table members would be an in-app message the member can say yes to; a push for it needs a push server we don't have.

## Rules that don't bend
- Private groups of people who already know each other. No strangers in v1.
- **Nobody manages anyone else's device.** Apple's Family Controls terms bar managing another adult's device and allow individuals to manage their own for focus and productivity. The only Screen Time feature is an optional "lock myself" that starts, ends and lives on your own phone. Copy always says "you chose this".
- Cheers and nudges are messages only. They never change anything on your phone.
- Firebase Spark, $0, no Cloud Functions. `firestore.rules` is the security model.

## What makes it different
Other apps are strangers in silent rooms (Orbit study room), "leave the app and you fail" (BeWithly, StudySync), numbers and stats (Study Mate), or solo timers (Momo). SameTable is friends at a table, a goal you say out loud and whether you did it, and a weekly note from the group. No leaderboards.

## Screens
1. Sign in, username (reused)
2. Tables: your groups (2 to 6 people), who is sitting down now
3. A table: seats with name, goal, "here for 40 min", cheer and nudge
4. Pull up a chair: table, length (15 min to 4 h), one-line goal, optional "lock myself"
5. Studying: calm timer, your goal, who is here; ending early asks to confirm (30-second wait, optional why, only if you locked yourself)
6. Check-out: "Did you finish it?" done / partly / not today, optional line (self-reported)
7. Notes: cheers and nudges you got
8. Weekly recap per table
9. Friends, invites, Settings (reused)

## Data model
- Reused: `users`, `usernames`, `friendships`, `groups` (shown as tables, 2 to 6 members).
- `sessions/{id}`: groupId, hostId, startedAt (server time), plannedMinutes, status.
- `sessions/{id}/seats/{uid}`: goal (<=80), joinedAt, outcome (pending/done/partly/no), note (<=80), lockedMyself (self-reported). Only you write your seat.
- `sessions/{id}/beats/{uid}`: lastBeat. Written every 3 minutes (never faster than 2). "Here" means a beat in the last 7 minutes. Read only while a table screen is open.
- `groups/{g}/notes/{id}`: fromId, toId, kind cheer|nudge, text (preset or <=80). One nudge per person per 10 minutes, enforced by doc id and rules.
- `streaks/{group}_{uid}`: days, lastDay, weekMinutes. You write your own; rules check it against your own seats.
- Weekly recap is computed on the phone from that week's sessions. No server jobs.
- Removed: permissions, groupPermissions, activeBlocks, unblockRequests, blocks, relay, push extension, consent screens.
- No push. A friend with the app closed sees a nudge when they open it.

## Look: late-night library (now with Nib)
- Each person is **Nib**, a small book creature with page-ear flaps, a spine, a title plate and a bookmark tail, drawn in code (`UI/Character.swift`). Its mood follows how you're doing. The table screen is a **nook** that grows with the group's streak (0 bare, 3 rug, 7 plant, 14 bookshelf, 30 window and fairy lights). Wardrobe and unlocks (30 min, 2, 5, 10 h of study) come later.

- Cream paper `#F1E7D0`, deep green `#1E3A2B` (table, primary buttons), amber `#D9902F` (lamp, "here now"), brown ink `#2B2118`. "Lights low" dark mode keeps green and amber on dark brown `#17110C`.
- Paper grain drawn in code, a soft amber lamp glow behind the table. No purple or blue gradients, no glass cards, no sparkles, no emoji icons. SF Symbols only.
- Type: New York serif for headings, SF for body, monospaced digits for time, **Caveat** (SIL OFL, bundled with its licence file) for handwritten accents only: goals, cheers, recap notes. Everything else scales with Dynamic Type.
- Signature moment: pulling up a chair. Your seat slides in, your lamp turns amber, one soft haptic. Reduce Motion: fade.
- Voice: warm, specific, a little funny. "Maya pulled up a chair." "Nobody's here yet. Be the first." Never preachy.
- Accessibility: one VoiceOver element per seat ("Maya, studying, 40 minutes, goal: finish chapter 3"), 44pt targets, colour never the only signal, Reduce Motion respected.

## Phase 2 idea only (not built): study with strangers
Not in v1. If ever built, it needs all of this first:
- **Opt-in, 18+.** Off by default, a separate switch, age confirmed at opt-in. A self-declared age is not verified, so treat it as a limit on the audience, not proof.
- **Nicknames only.** No real names, photos, contacts or links to friends.
- **Preset cheers only.** No free text, no direct messages, no images. This also keeps clear of Apple's ban on random or anonymous chat.
- **Report and block** on every seat and after every session. Blocked people never match you again.
- **App Review guideline 1.2** (user-generated content): a way to report, timely action on reports, a way to block abusive users, and published contact details. The wording changes between versions, so reread the live guidelines before building.
- **A human has to act on reports.** On Spark there is no server to moderate automatically. If nobody can review reports quickly, we don't ship this.
- Rate limits and matching rules would have to live in Firestore rules, and are weaker than a server.

## Phase 2 idea only (not built): universities
Not in v1. Ideas, smallest first:
1. **School tag** on a profile. Optional, shown only to people at your tables.
2. **School tables** for a campus or a class. Joined by invite or class code, never listed publicly.
3. **Campus streak**: one shared number for days in a row that anyone at the school studied. No individual rankings, ever.
4. **Optional .edu verification** with Firebase's free email-link check. Rules can read `email_verified` and the email domain, so no server is needed. Other countries use other domains (.ac.uk and so on), so it needs an allow-list.

**Safety design:** opt-in and off by default; 18+ confirmed at opt-in (self-declared, so not proof); nicknames or first names only; report and block on every person and table; preset cheers only in school tables (no free chat); contact details published. App Review guideline 1.2 (user-generated content) needs a way to report, timely action, a way to block, and contact info. A person has to read reports, because Spark has no server to moderate.

**Spark limits:** a campus streak is one document many people write, and Firestore handles about one write a second per document. Fine for a few dozen people, a problem for hundreds. It would need sharded counters, which cost more writes. Reads grow with campus size too, so school tables stay small (6 seats) and only the streak is shared. A big campus would outgrow the free plan.

**What could go wrong:**
- Strangers on a campus are still strangers, which brings in the 1.2 duties and harassment risk.
- Many students are under 18, and a self-declared age doesn't stop them.
- Campus streaks can pressure people or be gamed with fake sessions.
- A school tag can out someone's school to people they didn't choose.
- Graduates keep .edu addresses for a while, and addresses can be shared.
- Schools may ask how student data is handled. We'd need a privacy policy first.
- If nobody can review reports quickly, this shouldn't ship.
