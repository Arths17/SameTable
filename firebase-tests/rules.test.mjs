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

// alice = locker, bob = locked person, carol = outsider, dave = another friend
async function seed(fn) { await env.withSecurityRulesDisabled(async (c) => fn(c.firestore())); }
beforeEach(async () => {
  await env.clearFirestore();
  await seed(async (db) => {
    for (const u of ["alice", "bob", "carol", "dave"]) {
      await setDoc(doc(db, "profiles", u), { username: u, displayName: u });
      await setDoc(doc(db, "users", u), { inviteCode: `OFF-${u.slice(0, 1).toUpperCase()}222`, timeZone: "UTC", blockingEnabled: true, emergency: { day: 0, count: 0 }, createdAt: Timestamp.now() });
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
}

// ---------- friend requests ----------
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

// ---------- permission (consent) ----------
test("permission: only the person being locked can grant it, and only to a friend", async () => {
  await assertSucceeds(allow(as("bob"), "bob", "alice"));
  await assertFails(allow(as("alice"), "bob", "alice"));            // alice can't grant on bob's behalf
  await assertFails(allow(as("carol"), "carol", "alice"));          // not friends
  await assertFails(allow(as("bob"), "bob", "dave"));               // dave hasn't accepted
  await assertFails(setDoc(doc(as("bob"), "permissions", "wrong"), { blockee: "bob", blocker: "alice", members: ["bob", "alice"], createdAt: NOW() }));
});
test("permission: blocker and blockee read it, strangers don't; only blockee can take it back", async () => {
  await grant("bob", "alice");
  await assertSucceeds(getDoc(doc(as("alice"), "permissions/bob_alice")));
  await assertSucceeds(getDoc(doc(as("bob"), "permissions/bob_alice")));
  await assertFails(getDoc(doc(as("carol"), "permissions/bob_alice")));
  await assertFails(deleteDoc(doc(as("alice"), "permissions/bob_alice")));
  await assertSucceeds(deleteDoc(doc(as("bob"), "permissions/bob_alice")));
});

// ---------- locking ----------
test("lock: works with consent", async () => {
  await grant("bob", "alice");
  await assertSucceeds(lockBatch(as("alice")).commit());
  await assertSucceeds(getDoc(doc(as("bob"), "blocks/b1")));
});
test("lock: NOT without the person's one-time yes", async () => {
  await assertFails(lockBatch(as("alice")).commit());
});
test("lock: a yes to one person isn't a yes to another (alice vs dave)", async () => {
  await seed((db) => setDoc(doc(db, "friendships", pair("bob", "dave")), { members: ["bob", "dave"], status: "accepted", requestedBy: "bob", createdAt: Timestamp.now() }));
  await grant("bob", "alice");
  await assertFails(lockBatch(as("dave")).commit());
});
test("lock: consent is one-way (alice allowing bob doesn't let alice lock bob)", async () => {
  await grant("alice", "bob");
  await assertFails(lockBatch(as("alice")).commit());
  await assertSucceeds(lockBatch(as("bob"), { from: "bob", to: "alice", id: "b2" }).commit());
});
test("lock: taking permission back stops new locks", async () => {
  await grant("bob", "alice");
  await seed((db) => deleteDoc(doc(db, "permissions/bob_alice")));
  await assertFails(lockBatch(as("alice")).commit());
});
test("lock: not after unfriending, even if the old yes is still there", async () => {
  await grant("bob", "alice");
  await seed((db) => deleteDoc(doc(db, "friendships", pair("alice", "bob"))));
  await assertFails(lockBatch(as("alice")).commit());
});
test("lock: not if the person turned blocking off", async () => {
  await grant("bob", "alice");
  await seed((db) => updateDoc(doc(db, "users/bob"), { blockingEnabled: false }));
  await assertFails(lockBatch(as("alice")).commit());
});

test("lock length: any whole number of minutes from 1 to a year, nothing else", async () => {
  await grant("bob", "alice");
  for (const minutes of [1, 5, 15, 45, 61, 120, 600, 1440, 10080, 525600]) {
    await env.clearFirestore(); await beforeEachSeed(); await grant("bob", "alice");
    await assertSucceeds(lockBatch(as("alice"), { minutes }).commit());
  }
  await env.clearFirestore(); await beforeEachSeed(); await grant("bob", "alice");
  for (const minutes of [0, -1, -30, 525601, 100000000, 30.5, "30"]) {
    await assertFails(lockBatch(as("alice"), { minutes }).commit());
  }
});
test("indefinite lock: allowed with consent, stored as 0 minutes", async () => {
  await grant("bob", "alice");
  await assertSucceeds(lockBatch(as("alice"), { until: true }).commit());
});
async function beforeEachSeed() {
  await seed(async (db) => {
    for (const u of ["alice", "bob", "carol"]) {
      await setDoc(doc(db, "profiles", u), { username: u, displayName: u });
      await setDoc(doc(db, "users", u), { inviteCode: `OFF-${u.slice(0, 1).toUpperCase()}222`, timeZone: "UTC", blockingEnabled: true, emergency: { day: 0, count: 0 }, createdAt: Timestamp.now() });
    }
    await setDoc(doc(db, "friendships", pair("alice", "bob")), { members: ["alice", "bob"], status: "accepted", requestedBy: "alice", createdAt: Timestamp.now() });
  });
}
test("indefinite lock: 0 minutes means indefinite and nothing else may use it", async () => {
  await grant("bob", "alice");
  await assertFails(lockBatch(as("alice"), { minutes: 0 }).commit());                         // timed lock of 0 minutes
  await assertFails(lockBatch(as("alice"), { until: true, lockMinutes: 60 }).commit());       // "until unlocked" with a time
  await assertFails(lockBatch(as("alice"), { until: true, lockMinutes: 720 }).commit());      // the old 12-hour trick is gone
});
test("lock: start time must be the server's, not the phone's", async () => {
  await grant("bob", "alice");
  await assertFails(lockBatch(as("alice"), { startedAt: Timestamp.fromMillis(Date.now() + 3600_000) }).commit()); // future start stretches the lock
  await assertFails(lockBatch(as("alice"), { startedAt: Timestamp.now() }).commit());                               // phone clock, not server time
});
test("lock: message is capped at 80 characters", async () => {
  await grant("bob", "alice");
  await assertFails(lockBatch(as("alice"), { message: "x".repeat(81) }).commit());
  await assertSucceeds(lockBatch(as("alice"), { message: "x".repeat(80) }).commit());
});
test("lock: can't send in someone else's name, can't skip the one-lock marker", async () => {
  await grant("bob", "alice");
  await assertFails(lockBatch(as("carol"), { from: "alice", to: "bob" }).commit());
  await assertFails(lockBatch(as("alice"), { lockDoc: false }).commit());
});
test("lock: one at a time. A second is refused while the first runs, and allowed once it has run out", async () => {
  await grant("bob", "alice");
  await seed((db) => setDoc(doc(db, "friendships", pair("bob", "carol")), { members: ["bob", "carol"], status: "accepted", requestedBy: "bob", createdAt: Timestamp.now() }));
  await grant("bob", "carol");
  await assertSucceeds(lockBatch(as("alice")).commit());
  await assertFails(lockBatch(as("carol"), { from: "carol", id: "b2" }).commit());   // bob is already locked
  await assertFails(lockBatch(as("alice"), { id: "b3" }).commit());                  // even by the same person
  // time passes: the first lock was 31 minutes ago and only lasted 30
  await seed((db) => setDoc(doc(db, "activeBlocks/bob"), { blockId: "b1", fromId: "alice", startedAt: ago(31), lockMinutes: 30 }));
  await assertSucceeds(lockBatch(as("carol"), { from: "carol", id: "b2" }).commit());
});
test("lock: still running at 29 of 30 minutes means still refused", async () => {
  await grant("bob", "alice");
  await seed((db) => setDoc(doc(db, "activeBlocks/bob"), { blockId: "old", fromId: "carol", startedAt: ago(29), lockMinutes: 30 }));
  await assertFails(lockBatch(as("alice")).commit());
});
test("indefinite lock: never frees up by itself, however long it has been", async () => {
  await grant("bob", "alice");
  await seed((db) => setDoc(doc(db, "activeBlocks/bob"), { blockId: "old", fromId: "carol", startedAt: ago(60 * 24 * 400), lockMinutes: 0 }));
  await assertFails(lockBatch(as("alice")).commit());
  // only ending it (by the locker) frees the person
  await seed(async (db) => { await setDoc(doc(db, "blocks/old"), { members: ["carol", "bob"], fromId: "carol", toId: "bob", untilUnlocked: true, lockMinutes: 0, startedAt: ago(60 * 24 * 400), status: "active" }); });
  const db = as("carol"); const b = writeBatch(db);
  b.update(doc(db, "blocks/old"), { status: "ended", endedAt: NOW(), endReason: "unlockedBySender" });
  b.delete(doc(db, "activeBlocks/bob"));
  await assertSucceeds(b.commit());                       // the locker unlocks...
  await assertSucceeds(lockBatch(as("alice"), { id: "next" }).commit());   // ...and now someone else can lock bob
});
test("lock: strangers can't read locks", async () => {
  await grant("bob", "alice"); await lockBatch(as("alice")).commit();
  await assertFails(getDoc(doc(as("carol"), "blocks/b1")));
  await assertFails(getDoc(doc(as("carol"), "activeBlocks/bob")));
  await assertSucceeds(getDoc(doc(as("alice"), "activeBlocks/bob")));
  await assertFails(getDocs(collection(as("carol"), "blocks")));
});

// ---------- ending a lock ----------
async function locked() { await grant("bob", "alice"); await lockBatch(as("alice")).commit(); }
const endBatch = (db, reason, extra = (b) => {}) => {
  const b = writeBatch(db);
  b.update(doc(db, "blocks/b1"), { status: "ended", endedAt: NOW(), endReason: reason });
  b.delete(doc(db, "activeBlocks/bob"));
  extra(b);
  return b;
};
test("end: the person who locked can unlock any time", async () => {
  await locked();
  await assertSucceeds(endBatch(as("alice"), "unlockedBySender").commit());
});
test("end: the locked person can't use the locker's unlock, a stranger can't end anything", async () => {
  await locked();
  await assertFails(endBatch(as("bob"), "unlockedBySender").commit());
  await assertFails(endBatch(as("carol"), "unlockedBySender").commit());
  await assertFails(endBatch(as("alice"), "emergency").commit());            // not the locker's reason
  await assertFails(endBatch(as("alice"), "expired").commit());
});
test("end: ending must also clear the one-lock marker", async () => {
  await locked();
  const db = as("alice"); const b = writeBatch(db);
  b.update(doc(db, "blocks/b1"), { status: "ended", endedAt: NOW(), endReason: "unlockedBySender" });
  await assertFails(b.commit());
});
test("end: can't rewrite the lock's length or who it's for", async () => {
  await locked();
  await assertFails(updateDoc(doc(as("alice"), "blocks/b1"), { lockMinutes: 1 }));
  await assertFails(updateDoc(doc(as("alice"), "blocks/b1"), { toId: "carol" }));
  await assertFails(updateDoc(doc(as("bob"), "blocks/b1"), { lockMinutes: 1 }));
});
test("emergency: 2 a day, the 3rd is refused, and the locker is told", async () => {
  const emergency = (db, id, count) => {
    const b = writeBatch(db);
    b.update(doc(db, "blocks", id), { status: "ended", endedAt: NOW(), endReason: "emergency" });
    b.delete(doc(db, "activeBlocks/bob"));
    b.update(doc(db, "users/bob"), { emergency: { day: today(), count } });
    b.set(doc(db, "activity", `${id}_emergencyUnblock`), { kind: "emergencyUnblock", actorId: "bob", toId: "alice", at: NOW() });
    return b;
  };
  await grant("bob", "alice");
  await assertSucceeds(lockBatch(as("alice"), { id: "e1" }).commit());
  await assertSucceeds(emergency(as("bob"), "e1", 1).commit());
  await assertSucceeds(lockBatch(as("alice"), { id: "e2" }).commit());
  await assertSucceeds(emergency(as("bob"), "e2", 2).commit());
  await assertSucceeds(lockBatch(as("alice"), { id: "e3" }).commit());
  await assertFails(emergency(as("bob"), "e3", 3).commit());   // the 3rd is refused
  await assertFails(emergency(as("bob"), "e3", 2).commit());   // and so is not counting it
  // the locker can see both emergencies they were told about
  await assertSucceeds(getDoc(doc(as("alice"), "activity/e1_emergencyUnblock")));
  await assertSucceeds(getDoc(doc(as("alice"), "activity/e2_emergencyUnblock")));
});
test("emergency: can't skip the counter or the heads-up to the locker", async () => {
  await locked();
  const db = as("bob");
  await assertFails(endBatch(db, "emergency", (b) => b.set(doc(db, "activity/b1_emergencyUnblock"), { kind: "emergencyUnblock", actorId: "bob", toId: "alice", at: NOW() })).commit()); // no counter
  await assertFails(endBatch(db, "emergency", (b) => b.update(doc(db, "users/bob"), { emergency: { day: today(), count: 1 } })).commit());                                                       // no heads-up
});
test("emergency: yesterday's uses don't count", async () => {
  await locked();
  await seed((db) => updateDoc(doc(db, "users/bob"), { emergency: { day: today() - 1, count: 2 } }));
  const db = as("bob");
  await assertSucceeds(endBatch(db, "emergency", (b) => {
    b.update(doc(db, "users/bob"), { emergency: { day: today(), count: 1 } });
    b.set(doc(db, "activity/b1_emergencyUnblock"), { kind: "emergencyUnblock", actorId: "bob", toId: "alice", at: NOW() });
  }).commit());
});
test("turn blocking off: always allowed, ends the lock, and the locker is told", async () => {
  await locked();
  const db = as("bob");
  await assertFails(endBatch(db, "turnedOff").commit());   // without flipping the switch or telling anyone
  await assertSucceeds(endBatch(db, "turnedOff", (b) => {
    b.update(doc(db, "users/bob"), { blockingEnabled: false });
    b.set(doc(db, "activity/b1_blockingTurnedOff"), { kind: "blockingTurnedOff", actorId: "bob", toId: "alice", at: NOW() });
  }).commit());
});
test("withdraw: taking permission back ends the lock at once and tells the locker", async () => {
  await locked();
  const db = as("bob");
  await assertFails(endBatch(db, "withdrawn").commit());   // permission still there
  await assertSucceeds(endBatch(db, "withdrawn", (b) => {
    b.delete(doc(db, "permissions/bob_alice"));
    b.set(doc(db, "activity/b1_withdrew"), { kind: "withdrew", actorId: "bob", toId: "alice", at: NOW() });
  }).commit());
});

// ---------- asking to be unlocked ----------
const ask = (db, a = { kind: "minutes", minutes: 15 }, id = "b1", from = "bob", to = "alice", message) =>
  setDoc(doc(db, "unblockRequests", id), { blockId: id, fromId: from, toId: to, members: [from, to], ask: a, status: "pending", createdAt: NOW(), ...(message === undefined ? {} : { message }) });
const fresh = async () => { await env.clearFirestore(); await beforeEachSeed(); await locked(); };
test("ask: the locked person can ask for a break (5, 15, 30 or any length up to a day) or a full unlock", async () => {
  for (const a of [{ kind: "minutes", minutes: 5 }, { kind: "minutes", minutes: 15 }, { kind: "minutes", minutes: 30 }, { kind: "minutes", minutes: 1 },
                   { kind: "minutes", minutes: 47 }, { kind: "minutes", minutes: 1440 }, { kind: "indefinitely" }]) {
    await fresh(); await assertSucceeds(ask(as("bob"), a));
  }
});
test("ask: nothing silly, nobody else", async () => {
  await fresh();
  for (const a of [{ kind: "minutes", minutes: 0 }, { kind: "minutes", minutes: -5 }, { kind: "minutes", minutes: 1441 }, { kind: "minutes", minutes: 5.5 },
                   { kind: "minutes", minutes: "5" }, { kind: "forever" }, { kind: "indefinitely", minutes: 5 }, { kind: "minutes" }]) {
    await assertFails(ask(as("bob"), a));
  }
  await assertFails(ask(as("alice"), { kind: "minutes", minutes: 15 }, "b1", "alice", "bob"));   // the locker can't ask themselves
  await assertFails(ask(as("carol"), { kind: "minutes", minutes: 15 }, "b1", "carol", "alice"));
});
test("ask: a short message is fine, a long or odd one is not", async () => {
  await fresh(); await assertSucceeds(ask(as("bob"), { kind: "minutes", minutes: 15 }, "b1", "bob", "alice", "exam is over at 3"));
  await fresh(); await assertSucceeds(ask(as("bob"), { kind: "minutes", minutes: 15 }, "b1", "bob", "alice", "x".repeat(80)));
  await fresh(); await assertFails(ask(as("bob"), { kind: "minutes", minutes: 15 }, "b1", "bob", "alice", "x".repeat(81)));
  await fresh(); await assertFails(ask(as("bob"), { kind: "minutes", minutes: 15 }, "b1", "bob", "alice", 12345));
});
test("ask: can't ask about a lock that has ended", async () => {
  await locked(); await assertSucceeds(endBatch(as("alice"), "unlockedBySender").commit());
  await assertFails(ask(as("bob")));
});
test("answer: only the locker answers, and the locked person can't approve themselves", async () => {
  await locked(); await ask(as("bob"));
  await assertFails(updateDoc(doc(as("bob"), "unblockRequests/b1"), { status: "approved" }));
  await assertFails(updateDoc(doc(as("carol"), "unblockRequests/b1"), { status: "approved" }));
  await assertSucceeds(updateDoc(doc(as("alice"), "unblockRequests/b1"), { status: "declined" }));
  await assertFails(updateDoc(doc(as("alice"), "unblockRequests/b1"), { status: "approved" }));  // already answered
});
test("approve 'for good': ends the lock, but only with the request approved in the same batch", async () => {
  await locked(); await ask(as("bob"), { kind: "indefinitely" });
  await assertFails(endBatch(as("alice"), "requestApproved").commit());   // not approved
  const db = as("alice");
  await assertSucceeds(endBatch(db, "requestApproved", (b) => b.update(doc(db, "unblockRequests/b1"), { status: "approved" })).commit());
});
test("approve 'for N minutes': pauses for exactly the asked time", async () => {
  await locked(); await ask(as("bob"), { kind: "minutes", minutes: 15 });
  const db = as("alice");
  const pause = (minutes) => { const b = writeBatch(db); b.update(doc(db, "unblockRequests/b1"), { status: "approved" }); b.update(doc(db, "blocks/b1"), { pausedAt: NOW(), pauseMinutes: minutes }); return b; };
  await assertFails(pause(60).commit());   // asked 15, can't give 60
  await assertFails(pause(5).commit());    // ...or less
  await assertSucceeds(pause(15).commit());
});
test("approve a custom break: the lock pauses for exactly the asked custom time", async () => {
  await locked(); await ask(as("bob"), { kind: "minutes", minutes: 47 });
  const db = as("alice");
  const b = writeBatch(db); b.update(doc(db, "unblockRequests/b1"), { status: "approved" }); b.update(doc(db, "blocks/b1"), { pausedAt: NOW(), pauseMinutes: 47 });
  await assertSucceeds(b.commit());
});
test("pause: can't be set without an approved request", async () => {
  await locked();
  await assertFails(updateDoc(doc(as("alice"), "blocks/b1"), { pausedAt: NOW(), pauseMinutes: 15 }));
  await assertFails(updateDoc(doc(as("bob"), "blocks/b1"), { pausedAt: NOW(), pauseMinutes: 15 }));
});
test("ask again after a break has run out, but not while it's running", async () => {
  await locked(); await ask(as("bob"), { kind: "minutes", minutes: 15 });
  const db = as("alice"); const b = writeBatch(db);
  b.update(doc(db, "unblockRequests/b1"), { status: "approved" }); b.update(doc(db, "blocks/b1"), { pausedAt: NOW(), pauseMinutes: 15 });
  await b.commit();
  await assertFails(updateDoc(doc(as("bob"), "unblockRequests/b1"), { status: "pending", ask: { kind: "minutes", minutes: 5 }, createdAt: NOW() })); // break still on
  await seed((db) => updateDoc(doc(db, "blocks/b1"), { pausedAt: ago(20) }));                                                                        // 20 min ago: the 15 min break is over
  await assertSucceeds(updateDoc(doc(as("bob"), "unblockRequests/b1"), { status: "pending", ask: { kind: "minutes", minutes: 5 }, message: "one more?", createdAt: NOW() }));
});
test("ask again after 'not now'", async () => {
  await locked(); await ask(as("bob"));
  await updateDoc(doc(as("alice"), "unblockRequests/b1"), { status: "declined" });
  await assertSucceeds(updateDoc(doc(as("bob"), "unblockRequests/b1"), { status: "pending", ask: { kind: "indefinitely" }, createdAt: NOW() }));
});

// ---------- telling the locker ----------
test("activity: only about people you allowed, only as yourself; only they can read it", async () => {
  await grant("bob", "alice");
  const a = (db, data, id = "x1") => setDoc(doc(db, "activity", id), { at: NOW(), ...data });
  await assertSucceeds(a(as("bob"), { kind: "screenTimeRevoked", actorId: "bob", toId: "alice" }));
  await assertFails(a(as("bob"), { kind: "screenTimeRevoked", actorId: "alice", toId: "bob" }, "x2"));  // forged actor
  await assertFails(a(as("bob"), { kind: "screenTimeRevoked", actorId: "bob", toId: "carol" }, "x3"));  // never allowed carol: no spam
  await assertFails(a(as("bob"), { kind: "madeUp", actorId: "bob", toId: "alice" }, "x4"));
  await assertSucceeds(getDoc(doc(as("alice"), "activity/x1")));
  await assertFails(getDoc(doc(as("bob"), "activity/x1")));
  await assertFails(getDoc(doc(as("carol"), "activity/x1")));
});

// ---------- groups ----------
const mkGroup = (db, invited = ["bob", "carol"]) => setDoc(doc(db, "groups/g1"), { name: "Crew", createdBy: "alice", members: ["alice"], invited, createdAt: NOW() });
test("groups: make one, accept, decline, leave; can't add yourself or others", async () => {
  await assertSucceeds(mkGroup(as("alice")));
  await assertFails(setDoc(doc(as("bob"), "groups/g2"), { name: "x", createdBy: "bob", members: ["bob", "carol"], invited: [], createdAt: NOW() })); // can't add carol directly
  await assertFails(updateDoc(doc(as("dave"), "groups/g1"), { members: ["alice", "dave"] }));                                                       // not invited
  await assertSucceeds(updateDoc(doc(as("bob"), "groups/g1"), { members: ["alice", "bob"], invited: ["carol"] }));
  await assertFails(updateDoc(doc(as("carol"), "groups/g1"), { members: ["alice", "bob", "carol", "dave"], invited: [] }));                          // slipping dave in
  await assertSucceeds(updateDoc(doc(as("carol"), "groups/g1"), { invited: [] }));                                                                  // decline
  await assertSucceeds(updateDoc(doc(as("bob"), "groups/g1"), { members: ["alice"] }));                                                             // leave
  await assertFails(getDoc(doc(as("dave"), "groups/g1")));
  await assertSucceeds(getDocs(query(collection(as("alice"), "groups"), where("members", "array-contains", "alice"))));
});
async function groupWithConsent() {
  await mkGroup(as("alice"));
  await updateDoc(doc(as("bob"), "groups/g1"), { members: ["alice", "bob"], invited: ["carol"] });
}
const gAllow = (db, blockee, blocker, g = "g1") => setDoc(doc(db, "groupPermissions", `${g}__${blockee}__${blocker}`), { groupId: g, blockee, blocker, members: [blockee, blocker], createdAt: NOW() });
test("group permission: only members, only the person being locked", async () => {
  await groupWithConsent();
  await assertSucceeds(gAllow(as("bob"), "bob", "alice"));
  await assertFails(gAllow(as("alice"), "bob", "alice"));    // alice can't say yes for bob
  await assertFails(gAllow(as("bob"), "bob", "carol"));      // carol hasn't joined
  await assertFails(gAllow(as("dave"), "dave", "alice"));    // dave isn't in the group
});
test("group lock: needs the group yes, not the friend yes", async () => {
  await groupWithConsent();
  await assertFails(lockBatch(as("alice"), { groupId: "g1" }).commit());
  await gAllow(as("bob"), "bob", "alice");
  await assertSucceeds(lockBatch(as("alice"), { groupId: "g1" }).commit());
});
test("group lock: a friend yes doesn't open a group lock, a group yes doesn't open a direct lock", async () => {
  await groupWithConsent();
  await gAllow(as("bob"), "bob", "alice");
  await assertFails(lockBatch(as("alice")).commit());                       // direct lock needs the direct yes
  await env.clearFirestore(); await beforeEachSeed(); await groupWithConsent(); await grant("bob", "alice");
  await assertFails(lockBatch(as("alice"), { groupId: "g1" }).commit());    // group lock needs the group yes
});
test("group lock: leaving the group ends the right to lock", async () => {
  await groupWithConsent(); await gAllow(as("bob"), "bob", "alice");
  await updateDoc(doc(as("alice"), "groups/g1"), { members: ["bob"] }).catch(() => {});
  await seed((db) => updateDoc(doc(db, "groups/g1"), { members: ["bob"] }));
  await assertFails(lockBatch(as("alice"), { groupId: "g1" }).commit());
});

// ---------- push tokens, reports ----------
test("push tokens: I write mine, friends can read it, strangers can't", async () => {
  await assertSucceeds(setDoc(doc(as("bob"), "pushTokens/bob"), { token: "abc", at: NOW() }));
  await assertFails(setDoc(doc(as("alice"), "pushTokens/bob"), { token: "evil", at: NOW() }));
  await assertSucceeds(getDoc(doc(as("alice"), "pushTokens/bob")));
  await assertFails(getDoc(doc(as("carol"), "pushTokens/bob")));
});
test("reports: can file, can't read", async () => {
  await assertSucceeds(setDoc(doc(as("bob"), "reports/r1"), { reporter: "bob", reported: "alice", reason: "Spam", at: NOW() }));
  await assertFails(setDoc(doc(as("bob"), "reports/r2"), { reporter: "alice", reported: "bob", reason: "Spam", at: NOW() }));
  await assertFails(getDoc(doc(as("bob"), "reports/r1")));
});
test("everything else is closed", async () => {
  await assertFails(setDoc(doc(as("bob"), "whatever/x"), { a: 1 }));
  await assertFails(getDoc(doc(as("bob"), "whatever/x")));
});
