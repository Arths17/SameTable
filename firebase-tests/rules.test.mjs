import { test, before, after, beforeEach } from "node:test";
import { readFileSync } from "node:fs";
import { initializeTestEnvironment, assertFails, assertSucceeds } from "@firebase/rules-unit-testing";
import { doc, getDoc, setDoc, updateDoc, deleteDoc, writeBatch, serverTimestamp, collection, getDocs, query, where, Timestamp } from "firebase/firestore";

let env;
before(async () => {
  env = await initializeTestEnvironment({
    projectId: "demo-offlimits-rulestest",
    firestore: { rules: readFileSync("../firestore.rules", "utf8"), host: "127.0.0.1", port: 8180 },
  });
});
after(() => env.cleanup());

const as = (uid) => env.authenticatedContext(uid).firestore();
const NOW = serverTimestamp;
const pair = (a, b) => (a < b ? `${a}_${b}` : `${b}_${a}`);
const today = () => Math.floor(Date.now() / 86400000);
const ago = (mins) => Timestamp.fromMillis(Date.now() - mins * 60000);

// alice, bob, carol, dave, erin, fay, gus = people; g1 is a table
async function seed(fn) { await env.withSecurityRulesDisabled(async (c) => fn(c.firestore())); }
beforeEach(async () => {
  await env.clearFirestore();
  await seed(async (db) => {
    for (const u of ["alice", "bob", "carol", "dave", "erin", "fay", "gus"]) {
      await setDoc(doc(db, "profiles", u), { username: u, displayName: u });
      await setDoc(doc(db, "users", u), { inviteCode: `TBL-${u.slice(0, 1).toUpperCase()}222`, timeZone: "UTC", createdAt: Timestamp.now() });
    }
    await setDoc(doc(db, "friendships", pair("alice", "bob")), { members: ["alice", "bob"], status: "accepted", requestedBy: "alice", createdAt: Timestamp.now() });
    await setDoc(doc(db, "friendships", pair("alice", "dave")), { members: ["alice", "dave"], status: "pending", requestedBy: "alice", createdAt: Timestamp.now() });
  });
});

const allow = (db, blockee, blocker) => setDoc(doc(db, "permissions", `${blockee}_${blocker}`), { blockee, blocker, members: [blockee, blocker], createdAt: NOW() });
const grant = (blockee, blocker) => seed((db) => setDoc(doc(db, "permissions", `${blockee}_${blocker}`), { blockee, blocker, members: [blockee, blocker], createdAt: Timestamp.now() }));

/** The batch the app sends to lock someone. */
function lockBatch(db, { id = "b1", from = "alice", to = "bob", minutes = 30, until = false, message, groupId, lockDoc = true, lockMinutes, startedAt = NOW() } = {}) {
  const b = writeBatch(db);
  const lm = lockMinutes ?? (until ? 0 : minutes);
  const data = { members: [from, to], fromId: from, toId: to, untilUnlocked: until, lockMinutes: lm, startedAt, status: "active" };
  if (message !== undefined) data.message = message;
  if (groupId) data.groupId = groupId;
  b.set(doc(db, "blocks", id), data);
  if (lockDoc) b.set(doc(db, "activeBlocks", to), { blockId: id, fromId: from, startedAt: NOW(), lockMinutes: lm });
  return b;
}// ---------- friend requests ----------
test("friend request: I can ask someone who exists; they can accept; nobody else can", async () => {
  await assertSucceeds(setDoc(doc(as("carol"), "friendships", pair("carol", "bob")), { members: ["bob", "carol"], status: "pending", requestedBy: "carol", createdAt: NOW() }));
  await assertFails(updateDoc(doc(as("carol"), "friendships", pair("carol", "bob")), { status: "accepted" })); // can't accept my own
  await assertFails(updateDoc(doc(as("alice"), "friendships", pair("carol", "bob")), { status: "accepted" })); // stranger
  await assertSucceeds(updateDoc(doc(as("bob"), "friendships", pair("carol", "bob")), { status: "accepted" }));
  await assertFails(updateDoc(doc(as("bob"), "friendships", pair("carol", "bob")), { status: "pending" }));   // can't undo
});
test("friend request: can't fake it", async () => {
  const f = (db, data, id = pair("carol", "bob")) => setDoc(doc(db, "friendships", id), { createdAt: NOW(), ...data });
  await assertFails(f(as("carol"), { members: ["bob", "carol"], status: "accepted", requestedBy: "carol" }));           // already accepted
  await assertFails(f(as("carol"), { members: ["bob", "carol"], status: "pending", requestedBy: "bob" }));              // in someone else's name
  await assertFails(f(as("evil"), { members: ["bob", "carol"], status: "pending", requestedBy: "evil" }));               // not a member
  await assertFails(f(as("carol"), { members: ["carol", "bob"], status: "pending", requestedBy: "carol" }));             // unsorted
  await assertFails(f(as("carol"), { members: ["bob", "carol"], status: "pending", requestedBy: "carol" }, "wrong_id")); // wrong id
  await assertFails(f(as("carol"), { members: ["carol", "ghost"], status: "pending", requestedBy: "carol" }, pair("carol", "ghost"))); // no such user
});
test("friendship lookup before asking: a missing doc can be read only under my own id", async () => {
  await assertSucceeds(getDoc(doc(as("carol"), "friendships", pair("carol", "bob"))));    // not there yet, my id is in it
  await assertFails(getDoc(doc(as("carol"), "friendships", pair("alice", "bob"))));       // someone else's pair (exists)
  await assertFails(getDoc(doc(as("carol"), "friendships", pair("alice", "dave2"))));     // someone else's pair (doesn't exist)
});
test("friendships: only members read; either can delete; strangers can't", async () => {
  await assertSucceeds(getDoc(doc(as("bob"), "friendships", pair("alice", "bob"))));
  await assertFails(getDoc(doc(as("carol"), "friendships", pair("alice", "bob"))));
  await assertFails(deleteDoc(doc(as("carol"), "friendships", pair("alice", "bob"))));
  await assertSucceeds(deleteDoc(doc(as("bob"), "friendships", pair("alice", "bob"))));
});
test("friend list query: scoped to me works, unscoped does not", async () => {
  await assertSucceeds(getDocs(query(collection(as("bob"), "friendships"), where("members", "array-contains", "bob"))));
  await assertFails(getDocs(collection(as("bob"), "friendships")));
  await assertFails(getDocs(query(collection(as("bob"), "friendships"), where("members", "array-contains", "alice"))));
});

// ---------- tables (groups of 2 to 6) ----------
const mkGroup = (db, invited = ["bob", "carol"]) => setDoc(doc(db, "groups/g1"), { name: "Crew", createdBy: "alice", members: ["alice"], invited, createdAt: NOW() });
test("tables: make one, accept, decline, leave; can't add yourself or others", async () => {
  await assertSucceeds(mkGroup(as("alice")));
  await assertFails(setDoc(doc(as("bob"), "groups/g2"), { name: "x", createdBy: "bob", members: ["bob", "carol"], invited: [], createdAt: NOW() }));
  await assertFails(updateDoc(doc(as("dave"), "groups/g1"), { members: ["alice", "dave"] }));
  await assertSucceeds(updateDoc(doc(as("bob"), "groups/g1"), { members: ["alice", "bob"], invited: ["carol"] }));
  await assertFails(updateDoc(doc(as("carol"), "groups/g1"), { members: ["alice", "bob", "carol", "dave"], invited: [] }));
  await assertSucceeds(updateDoc(doc(as("carol"), "groups/g1"), { invited: [] }));
  await assertSucceeds(updateDoc(doc(as("bob"), "groups/g1"), { members: ["alice"] }));
  await assertFails(getDoc(doc(as("dave"), "groups/g1")));
  await assertSucceeds(getDocs(query(collection(as("alice"), "groups"), where("members", "array-contains", "alice"))));
});
test("tables: 6 seats at most", async () => {
  await assertFails(mkGroup(as("alice"), ["bob", "carol", "dave", "erin", "fay", "gus"])); // 7 people
  await assertSucceeds(mkGroup(as("alice"), ["bob", "carol", "dave", "erin", "fay"]));     // 6 people
  await seed((db) => setDoc(doc(db, "groups/g1"), { name: "Crew", createdBy: "alice", members: ["alice", "bob", "carol", "dave", "erin", "fay"], invited: ["gus"], createdAt: Timestamp.now() }));
  await assertFails(updateDoc(doc(as("gus"), "groups/g1"), { members: ["alice", "bob", "carol", "dave", "erin", "fay", "gus"], invited: [] }));
});

// alice, bob, carol sit at g1. dave and gus don't.
const tableSeed = () => seed((db) => setDoc(doc(db, "groups/g1"), { name: "Crew", createdBy: "alice", members: ["alice", "bob", "carol"], invited: [], createdAt: Timestamp.now() }));
const G = "groups/g1";
/** The batch the app sends to pull up the first chair. */
function startBatch(db, { uid = "alice", sid = "s1", minutes = 60, goal = "chapter 3", host = uid, startedAt = NOW(), seat = true, live = true } = {}) {
  const b = writeBatch(db);
  b.set(doc(db, `${G}/sessions/${sid}`), { hostId: host, startedAt, plannedMinutes: minutes });
  if (live) b.set(doc(db, `${G}/live/now`), { sessionId: sid, hostId: uid, startedAt: NOW(), plannedMinutes: minutes });
  if (seat) b.set(doc(db, `${G}/sessions/${sid}/seats/${uid}`), { goal, joinedAt: NOW(), outcome: "pending", note: "", lockedMyself: false });
  return b;
}
// A table that started (60 - minutesLeft) minutes ago, planned for 60.
const liveNow = (minutesLeft, host = "alice", sid = "s1") => seed(async (db) => {
  await setDoc(doc(db, `${G}/sessions/${sid}`), { hostId: host, startedAt: ago(60 - minutesLeft), plannedMinutes: 60 });
  await setDoc(doc(db, `${G}/live/now`), { sessionId: sid, hostId: host, startedAt: ago(60 - minutesLeft), plannedMinutes: 60 });
  await setDoc(doc(db, `${G}/sessions/${sid}/seats/${host}`), { goal: "x", joinedAt: ago(60 - minutesLeft), outcome: "pending", note: "", lockedMyself: false });
});
const sit = (db, uid, goal = "problem set") => setDoc(doc(db, `${G}/sessions/s1/seats/${uid}`), { goal, joinedAt: NOW(), outcome: "pending", note: "", lockedMyself: false });

test("pull up a chair: a member starts a table; strangers and bad batches can't", async () => {
  await tableSeed();
  await assertSucceeds(startBatch(as("alice")).commit());
  await assertFails(startBatch(as("dave"), { uid: "dave" }).commit());                       // not at this table
  await assertFails(startBatch(as("alice"), { host: "bob" }).commit());                      // in someone else's name
  await assertFails(startBatch(as("alice"), { seat: false }).commit());                      // host must sit down too
  await assertFails(startBatch(as("alice"), { live: false }).commit());                      // must open the table
  await assertFails(startBatch(as("alice"), { startedAt: ago(1) }).commit());                // phone clock
});
test("session length: 15 minutes to 4 hours, whole minutes", async () => {
  await tableSeed();
  for (const m of [14, 241, 0, 60.5]) await assertFails(startBatch(as("alice"), { minutes: m, sid: `x${m}` }).commit());
  await assertSucceeds(startBatch(as("alice"), { minutes: 15, sid: "a" }).commit());
  await seed((db) => deleteDoc(doc(db, `${G}/live/now`)));
  await assertSucceeds(startBatch(as("alice"), { minutes: 240, sid: "b" }).commit());
});
test("one table at a time: refused while running, allowed once it has run out", async () => {
  await tableSeed(); await liveNow(30);
  await assertFails(startBatch(as("bob"), { uid: "bob", sid: "s2" }).commit());
  await seed((db) => deleteDoc(doc(db, `${G}/live/now`)));
  await liveNow(-5);                                            // ran out 5 minutes ago
  await assertSucceeds(startBatch(as("bob"), { uid: "bob", sid: "s2" }).commit());
});
test("sit down: members only, with a goal, while the table is open", async () => {
  await tableSeed(); await liveNow(30);
  await assertSucceeds(sit(as("bob"), "bob"));
  await assertFails(sit(as("dave"), "dave"));                                                                                  // not a member
  await assertFails(sit(as("carol"), "bob"));                                                                                  // someone else's seat
  await assertFails(sit(as("carol"), "carol", ""));                                                                            // no goal
  await assertFails(sit(as("carol"), "carol", "x".repeat(81)));                                                                // too long
  await assertSucceeds(sit(as("carol"), "carol", "x".repeat(80)));
  await assertFails(setDoc(doc(as("bob"), `${G}/sessions/s1/seats/bob`), { goal: "a", joinedAt: NOW(), outcome: "done", note: "", lockedMyself: false })); // can't start as done
});
test("sit down: not after the table ran out", async () => {
  await tableSeed(); await liveNow(-1);
  await assertFails(sit(as("bob"), "bob"));
});
test("seats and sessions: members read, strangers don't", async () => {
  await tableSeed(); await liveNow(30);
  await assertSucceeds(getDoc(doc(as("bob"), `${G}/sessions/s1/seats/alice`)));
  await assertSucceeds(getDoc(doc(as("bob"), `${G}/sessions/s1`)));
  await assertSucceeds(getDoc(doc(as("bob"), `${G}/live/now`)));
  await assertFails(getDoc(doc(as("dave"), `${G}/sessions/s1/seats/alice`)));
  await assertFails(getDoc(doc(as("dave"), `${G}/live/now`)));
  await assertFails(deleteDoc(doc(as("bob"), `${G}/sessions/s1`)));                                                           // sessions are never changed
  await assertFails(updateDoc(doc(as("alice"), `${G}/sessions/s1`), { plannedMinutes: 240 }));
});
test("check-out: say how it went once; goal never changes; only your own seat", async () => {
  await tableSeed(); await liveNow(30);
  const s = (u) => doc(as(u), `${G}/sessions/s1/seats/alice`);
  await assertFails(updateDoc(s("bob"), { outcome: "done" }));                                  // not my seat
  await assertFails(updateDoc(s("alice"), { goal: "something easier" }));
  await assertFails(updateDoc(s("alice"), { outcome: "crushed it" }));
  await assertFails(updateDoc(s("alice"), { outcome: "done", note: "x".repeat(81) }));
  await assertSucceeds(updateDoc(s("alice"), { outcome: "partly", note: "got halfway" }));
  await assertFails(updateDoc(s("alice"), { outcome: "done" }));                                // no re-writing history
  await assertSucceeds(updateDoc(s("alice"), { lockedMyself: true }));                          // a note about my own lock is fine
});
test("heartbeat: mine only, server time, not faster than about every 2 minutes", async () => {
  await tableSeed(); await liveNow(30);
  const beat = (db, u, at = NOW()) => setDoc(doc(db, `${G}/sessions/s1/beats/${u}`), { at });
  await assertSucceeds(beat(as("bob"), "bob"));
  await assertFails(beat(as("bob"), "bob"));                                                    // too soon
  await assertFails(beat(as("carol"), "bob"));                                                  // someone else's
  await assertFails(beat(as("carol"), "carol", ago(1)));                                        // phone clock
  await assertFails(beat(as("dave"), "dave"));                                                  // stranger
  await seed((db) => setDoc(doc(db, `${G}/sessions/s1/beats/bob`), { at: ago(2) }));
  await assertSucceeds(beat(as("bob"), "bob"));                                                 // 2 minutes later is fine
  await assertSucceeds(getDoc(doc(as("alice"), `${G}/sessions/s1/beats/bob`)));
  await assertFails(getDoc(doc(as("dave"), `${G}/sessions/s1/beats/bob`)));
});
test("closing the table: host any time, members once it ran out, strangers never", async () => {
  await tableSeed(); await liveNow(30);
  await assertFails(deleteDoc(doc(as("bob"), `${G}/live/now`)));
  await assertFails(deleteDoc(doc(as("dave"), `${G}/live/now`)));
  await assertSucceeds(deleteDoc(doc(as("alice"), `${G}/live/now`)));
  await liveNow(-5);
  await assertSucceeds(deleteDoc(doc(as("bob"), `${G}/live/now`)));
});

// cheers and nudges
const note = (db, { kind = "cheer", from = "alice", to = "bob", text = "you got this", mark = true } = {}) => {
  const b = writeBatch(db);
  b.set(doc(db, `${G}/notes/${kind}-${from}-${to}-${Math.random()}`), { kind, fromId: from, toId: to, text, at: NOW() });
  if (mark) b.set(doc(db, `${G}/marks/${kind}_${from}_${to}`), { kind, fromId: from, toId: to, at: NOW() });
  return b;
};
test("cheer: a member can send one to another member, with the mark in the same batch", async () => {
  await tableSeed();
  await assertSucceeds(note(as("alice")).commit());
  await assertFails(note(as("alice"), { mark: false }).commit());                    // no mark, no note
  await assertFails(note(as("alice"), { to: "dave" }).commit());                     // not at the table
  await assertFails(note(as("dave"), { from: "dave" }).commit());
  await assertFails(note(as("alice"), { to: "alice" }).commit());                    // not to yourself
  await assertFails(note(as("alice"), { from: "bob" }).commit());                    // in someone else's name
  await assertFails(note(as("alice"), { text: "" }).commit());
  await assertFails(note(as("alice"), { text: "x".repeat(81) }).commit());
  await assertFails(note(as("alice"), { kind: "lock", to: "carol" }).commit());      // messages only: no other kinds
});
test("nudge: one per person per 10 minutes; a cheer once a minute", async () => {
  await tableSeed();
  await assertSucceeds(note(as("alice"), { kind: "nudge" }).commit());
  await assertFails(note(as("alice"), { kind: "nudge" }).commit());                  // too soon
  await assertSucceeds(note(as("alice"), { kind: "nudge", to: "carol" }).commit());  // someone else is fine
  await seed((db) => setDoc(doc(db, `${G}/marks/nudge_alice_bob`), { kind: "nudge", fromId: "alice", toId: "bob", at: ago(11) }));
  await assertSucceeds(note(as("alice"), { kind: "nudge" }).commit());               // 11 minutes later
  await assertSucceeds(note(as("alice"), { kind: "cheer" }).commit());
  await assertFails(note(as("alice"), { kind: "cheer" }).commit());                  // too soon
  await seed((db) => setDoc(doc(db, `${G}/marks/cheer_alice_bob`), { kind: "cheer", fromId: "alice", toId: "bob", at: ago(2) }));
  await assertSucceeds(note(as("alice"), { kind: "cheer" }).commit());
});
test("notes: only the two people read them; only the receiver deletes; nobody edits", async () => {
  await tableSeed();
  await note(as("alice")).commit();
  const q = (u) => getDocs(query(collection(as(u), `${G}/notes`), where("toId", "==", u)));
  await assertSucceeds(q("bob"));
  await assertFails(getDocs(collection(as("carol"), `${G}/notes`)));                // can't list everyone's
  await assertFails(q("dave"));
  const id = (await getDocs(query(collection(as("bob"), `${G}/notes`), where("toId", "==", "bob")))).docs[0].id;
  await assertFails(updateDoc(doc(as("bob"), `${G}/notes/${id}`), { text: "x" }));
  await assertFails(deleteDoc(doc(as("carol"), `${G}/notes/${id}`)));
  await assertSucceeds(deleteDoc(doc(as("bob"), `${G}/notes/${id}`)));
});

// streaks
const wk = () => Math.floor((today() + 3) / 7);
async function checkout(db, u, sid, outcome, streak) {
  const b = writeBatch(db);
  b.update(doc(db, `${G}/sessions/${sid}/seats/${u}`), { outcome });
  b.set(doc(db, `${G}/streaks/${u}`), streak);
  return b;
}
const base = (o = {}) => ({ days: 1, lastDay: today(), weekNo: wk(), weekMinutes: 45, lastSessionId: "s1", ...o });
test("streak: first one needs a seat checked out as done or partly, and a believable number of minutes", async () => {
  await tableSeed(); await liveNow(30);
  await seed((db) => setDoc(doc(db, `${G}/sessions/s1/seats/bob`), { goal: "x", joinedAt: ago(30), outcome: "pending", note: "", lockedMyself: false }));
  await assertFails((await checkout(as("bob"), "bob", "s1", "no", base())).commit());                    // said "not today"
  await assertFails((await checkout(as("bob"), "bob", "s1", "done", base({ weekMinutes: 61 }))).commit()); // more than the session
  await assertFails((await checkout(as("bob"), "bob", "s1", "done", base({ days: 5 }))).commit());        // can't start at 5
  await assertFails((await checkout(as("bob"), "bob", "s1", "done", base({ lastDay: today() - 3 }))).commit());
  await assertSucceeds((await checkout(as("bob"), "bob", "s1", "done", base())).commit());
});
test("streak: next day adds one, a gap starts again, can't count the same session twice, can't write someone else's", async () => {
  await tableSeed(); await liveNow(30);
  await seed(async (db) => {
    await setDoc(doc(db, `${G}/sessions/s1/seats/bob`), { goal: "x", joinedAt: ago(30), outcome: "pending", note: "", lockedMyself: false });
    await setDoc(doc(db, `${G}/streaks/bob`), { days: 4, lastDay: today() - 1, weekNo: wk(), weekMinutes: 100, lastSessionId: "old" });
    await setDoc(doc(db, `${G}/streaks/carol`), { days: 9, lastDay: today() - 4, weekNo: wk(), weekMinutes: 100, lastSessionId: "old" });
    await setDoc(doc(db, `${G}/sessions/s1/seats/carol`), { goal: "x", joinedAt: ago(30), outcome: "pending", note: "", lockedMyself: false });
  });
  await assertFails((await checkout(as("bob"), "bob", "s1", "done", base({ days: 7, weekMinutes: 130 }))).commit()); // skipping ahead
  await assertFails((await checkout(as("bob"), "bob", "s1", "done", base({ days: 5, weekMinutes: 400 }))).commit()); // too many minutes
  await assertSucceeds((await checkout(as("bob"), "bob", "s1", "done", base({ days: 5, weekMinutes: 130 }))).commit());
  await assertFails(setDoc(doc(as("alice"), `${G}/streaks/bob`), base({ days: 6, weekMinutes: 160, lastSessionId: "s2" }))); // not alice's streak
  await assertFails(setDoc(doc(as("bob"), `${G}/streaks/bob`), base({ days: 5, weekMinutes: 175 })));                      // same session counted twice
  await assertSucceeds((await checkout(as("carol"), "carol", "s1", "partly", base({ days: 1, weekMinutes: 145 }))).commit()); // gap: back to 1
});
test("streak: strangers and other people's streaks are closed", async () => {
  await tableSeed(); await liveNow(30);
  await assertFails(setDoc(doc(as("bob"), `${G}/streaks/alice`), base()));
  await assertFails(setDoc(doc(as("dave"), `${G}/streaks/dave`), base()));
  await assertFails(getDoc(doc(as("dave"), `${G}/streaks/alice`)));
});

test("the old remote-lock collections are closed for good", async () => {
  for (const p of ["permissions/alice_bob", "groupPermissions/g__a__b", "blocks/b1", "activeBlocks/bob", "unblockRequests/b1", "activity/a1", "pushTokens/alice"]) {
    await assertFails(setDoc(doc(as("alice"), p), { fromId: "alice", toId: "bob" }));
  }
});
test("reports: can file about a member or a message; can't read, change, spoof or flood fields", async () => {
  const rep = (db, d, id = "r" + Math.random()) => setDoc(doc(db, "reports", id), { reporter: "bob", reported: "alice", reason: "Spam", at: NOW(), ...d });
  await assertSucceeds(rep(as("bob"), {}));
  await assertSucceeds(rep(as("bob"), { kind: "message", groupId: "g1", excerpt: "x".repeat(120) }));
  await assertSucceeds(rep(as("bob"), { kind: "goal", excerpt: "bad goal" }));
  await assertFails(rep(as("bob"), { reporter: "alice" }));                    // in someone else's name
  await assertFails(rep(as("bob"), { reported: "bob" }));                      // about yourself
  await assertFails(rep(as("bob"), { kind: "whatever" }));
  await assertFails(rep(as("bob"), { excerpt: "x".repeat(121) }));
  await assertFails(rep(as("bob"), { reason: "" }));
  await assertFails(rep(as("bob"), { reason: "x".repeat(101) }));
  await assertFails(rep(as("bob"), { extra: 1 }));
  await assertFails(rep(as("bob"), { at: ago(5) }));                           // phone clock
  await assertFails(setDoc(doc(as("bob"), "reports/r1"), { reporter: "bob", reported: "alice", reason: "Spam", at: NOW() }).then(() => getDoc(doc(as("bob"), "reports/r1"))));
  await assertFails(updateDoc(doc(as("bob"), "reports/r1"), { reason: "changed" }));
  await assertFails(deleteDoc(doc(as("bob"), "reports/r1")));
});

// ---------- blocking ----------
const blk = (db, blocker, blocked, d = {}) => setDoc(doc(db, "userBlocks", `${blocker}_${blocked}`), { blocker, blocked, at: NOW(), ...d });
test("block: I can block someone; only I can read or lift it; nobody blocks as someone else", async () => {
  await assertSucceeds(blk(as("bob"), "bob", "carol"));
  await assertSucceeds(getDoc(doc(as("bob"), "userBlocks/bob_carol")));
  await assertFails(getDoc(doc(as("carol"), "userBlocks/bob_carol")));         // the blocked person can't see it
  await assertSucceeds(getDocs(query(collection(as("bob"), "userBlocks"), where("blocker", "==", "bob"))));
  await assertFails(getDocs(query(collection(as("carol"), "userBlocks"), where("blocker", "==", "bob"))));
  await assertFails(deleteDoc(doc(as("carol"), "userBlocks/bob_carol")));
  await assertFails(blk(as("carol"), "bob", "carol"));                         // in bob's name
  await assertFails(blk(as("bob"), "bob", "bob"));                             // yourself
  await assertFails(setDoc(doc(as("bob"), "userBlocks/wrong"), { blocker: "bob", blocked: "dave", at: NOW() }));
  await assertFails(blk(as("bob"), "bob", "dave", { at: ago(5) }));
  await assertFails(blk(as("bob"), "bob", "dave", { extra: 1 }));
  await assertSucceeds(deleteDoc(doc(as("bob"), "userBlocks/bob_carol")));
});
test("block: a blocked person can't friend-request the blocker, and the blocker can't ask them either", async () => {
  await seed((db) => blk(db, "bob", "carol", { at: Timestamp.now() }));
  const ask = (from, to) => setDoc(doc(as(from), "friendships", pair(from, to)), { members: [from, to].sort(), status: "pending", requestedBy: from, createdAt: NOW() });
  await assertFails(ask("carol", "bob"));
  await assertFails(ask("bob", "carol"));
  await assertSucceeds(ask("carol", "dave"));                                  // others unaffected
});
test("block: a blocked person can't send cheers or nudges to the blocker", async () => {
  await tableSeed();
  await seed((db) => blk(db, "bob", "carol", { at: Timestamp.now() }));
  await assertFails(note(as("carol"), { from: "carol", to: "bob" }).commit());
  await assertFails(note(as("bob"), { from: "bob", to: "carol" }).commit());   // the blocker doesn't message them either
  await assertSucceeds(note(as("carol"), { from: "carol", to: "alice" }).commit());
});
test("everything else is closed", async () => {
  await assertFails(setDoc(doc(as("bob"), "whatever/x"), { a: 1 }));
  await assertFails(getDoc(doc(as("bob"), "whatever/x")));
});
