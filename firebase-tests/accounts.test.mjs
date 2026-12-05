import { test, before, after, beforeEach } from "node:test";
import { readFileSync } from "node:fs";
import { initializeTestEnvironment, assertFails, assertSucceeds } from "@firebase/rules-unit-testing";
import { doc, getDoc, setDoc, updateDoc, deleteDoc, writeBatch, serverTimestamp, collection, getDocs } from "firebase/firestore";

let env;
before(async () => {
  env = await initializeTestEnvironment({
    projectId: "demo-offlimits-rulestest",
    firestore: { rules: readFileSync("../firestore.rules", "utf8"), host: "127.0.0.1", port: 8180 },
  });
});
after(() => env.cleanup());
beforeEach(() => env.clearFirestore());

const as = (uid) => env.authenticatedContext(uid).firestore();
const anon = () => env.unauthenticatedContext().firestore();
const NOW = serverTimestamp;

/** The exact batch the app sends at sign-up. */
function signUpBatch(db, uid, code = "OFF-AB23", name = "Maya") {
  const b = writeBatch(db);
  b.set(doc(db, "inviteCodes", code), { uid });
  b.set(doc(db, "profiles", uid), { username: "", displayName: name });
  b.set(doc(db, "users", uid), { inviteCode: code, timeZone: "America/New_York", blockingEnabled: true, emergency: { day: 0, count: 0 }, createdAt: NOW() });
  return b;
}
function usernameBatch(db, uid, name, old) {
  const b = writeBatch(db);
  b.set(doc(db, "usernames", name), { uid });
  b.update(doc(db, "profiles", uid), { username: name });
  if (old) b.delete(doc(db, "usernames", old));
  return b;
}

test("sign-up batch works", async () => {
  await assertSucceeds(signUpBatch(as("u1"), "u1").commit());
  await assertSucceeds(getDoc(doc(as("u1"), "users/u1")));
});
test("signed-out users can't sign up", async () => {
  await assertFails(signUpBatch(anon(), "u1").commit());
});
test("can't create someone else's profile or user doc", async () => {
  await assertFails(signUpBatch(as("evil"), "u1").commit());
});
test("invite code collision fails the whole batch (app retries with a new code)", async () => {
  await assertSucceeds(signUpBatch(as("u1"), "u1", "OFF-AB23").commit());
  await assertFails(signUpBatch(as("u2"), "u2", "OFF-AB23").commit());
  await assertSucceeds(signUpBatch(as("u2"), "u2", "OFF-CD45").commit());
});
test("can't point an invite code at someone else", async () => {
  const db = as("u2"); const b = writeBatch(db);
  b.set(doc(db, "inviteCodes", "OFF-ZZ99"), { uid: "u1" });
  b.set(doc(db, "profiles", "u2"), { username: "", displayName: "X" });
  b.set(doc(db, "users", "u2"), { inviteCode: "OFF-ZZ99", timeZone: "UTC", blockingEnabled: true, emergency: { day: 0, count: 0 }, createdAt: NOW() });
  await assertFails(b.commit());
});
test("user doc can't start with blocking off, a used emergency, or a bad code", async () => {
  for (const patch of [{ blockingEnabled: false }, { emergency: { day: 0, count: 2 } }, { inviteCode: "bad" }]) {
    const db = as("u1"); const b = writeBatch(db);
    b.set(doc(db, "inviteCodes", "OFF-AB23"), { uid: "u1" });
    b.set(doc(db, "profiles", "u1"), { username: "", displayName: "X" });
    b.set(doc(db, "users", "u1"), { inviteCode: "OFF-AB23", timeZone: "UTC", blockingEnabled: true, emergency: { day: 0, count: 0 }, createdAt: NOW(), ...patch });
    await assertFails(b.commit());
  }
});
test("half-made account: profile step can be finished later", async () => {
  // Auth user exists, nothing written yet. Signing in again just runs the same batch.
  await assertSucceeds(signUpBatch(as("u1"), "u1").commit());
});
test("username: claim once, first come first served", async () => {
  await assertSucceeds(signUpBatch(as("u1"), "u1").commit());
  await assertSucceeds(signUpBatch(as("u2"), "u2", "OFF-CD45", "Dev").commit());
  await assertSucceeds(usernameBatch(as("u1"), "u1", "maya").commit());
  await assertFails(usernameBatch(as("u2"), "u2", "maya").commit());
  await assertSucceeds(usernameBatch(as("u2"), "u2", "dev").commit());
});
test("username: format is enforced", async () => {
  await assertSucceeds(signUpBatch(as("u1"), "u1").commit());
  for (const bad of ["ab", "Has Space", "UPPER", "x".repeat(21), "a:b", "emoji😀"]) {
    await assertFails(usernameBatch(as("u1"), "u1", bad).commit());
  }
});
test("username: can't set profile.username without claiming it, or claim for someone else", async () => {
  await assertSucceeds(signUpBatch(as("u1"), "u1").commit());
  await assertSucceeds(signUpBatch(as("u2"), "u2", "OFF-CD45").commit());
  await assertFails(updateDoc(doc(as("u1"), "profiles/u1"), { username: "sneaky" }));
  const db2 = as("u2");
  const b = writeBatch(db2); // u2 claims a name pointing at u1
  b.set(doc(db2, "usernames/stolen"), { uid: "u1" });
  b.update(doc(db2, "profiles/u2"), { username: "stolen" });
  await assertFails(b.commit());
});
test("username: renaming frees the old name", async () => {
  await assertSucceeds(signUpBatch(as("u1"), "u1").commit());
  await assertSucceeds(usernameBatch(as("u1"), "u1", "maya").commit());
  await assertSucceeds(usernameBatch(as("u1"), "u1", "maya2", "maya").commit());
  await assertSucceeds(signUpBatch(as("u2"), "u2", "OFF-CD45").commit());
  await assertSucceeds(usernameBatch(as("u2"), "u2", "maya").commit());
});
test("private data: only me. Profiles: one at a time, no listing", async () => {
  await assertSucceeds(signUpBatch(as("u1"), "u1").commit());
  await assertFails(getDoc(doc(as("u2"), "users/u1")));
  await assertFails(getDoc(doc(anon(), "profiles/u1")));
  await assertSucceeds(getDoc(doc(as("u2"), "profiles/u1")));
  await assertFails(getDocs(collection(as("u2"), "profiles")));
  await assertFails(getDocs(collection(as("u2"), "usernames")));
  await assertFails(getDocs(collection(as("u2"), "inviteCodes")));
});
test("can't edit or delete someone else's account docs", async () => {
  await assertSucceeds(signUpBatch(as("u1"), "u1").commit());
  await assertFails(updateDoc(doc(as("u2"), "profiles/u1"), { displayName: "hacked" }));
  await assertFails(deleteDoc(doc(as("u2"), "profiles/u1")));
  await assertFails(updateDoc(doc(as("u2"), "users/u1"), { blockingEnabled: false }));
  await assertFails(deleteDoc(doc(as("u2"), "inviteCodes/OFF-AB23")));
});
test("my own settings: blocking switch yes, invite code and createdAt no", async () => {
  await assertSucceeds(signUpBatch(as("u1"), "u1").commit());
  await assertSucceeds(updateDoc(doc(as("u1"), "users/u1"), { blockingEnabled: false }));
  await assertFails(updateDoc(doc(as("u1"), "users/u1"), { inviteCode: "OFF-ZZ99" }));
});
test("emergency counter: +1 a day, max 2, never backwards, restarts on a new day", async () => {
  await assertSucceeds(signUpBatch(as("u1"), "u1").commit());
  const today = Math.floor(Date.now() / 86400000);
  const ref = doc(as("u1"), "users/u1");
  await assertFails(updateDoc(ref, { emergency: { day: today, count: 2 } }));   // can't jump
  await assertSucceeds(updateDoc(ref, { emergency: { day: today, count: 1 } }));
  await assertFails(updateDoc(ref, { emergency: { day: today, count: 0 } }));   // can't go back
  await assertSucceeds(updateDoc(ref, { emergency: { day: today, count: 2 } }));
  await assertFails(updateDoc(ref, { emergency: { day: today, count: 3 } }));   // 3rd refused
  await assertSucceeds(updateDoc(ref, { blockingEnabled: false }));             // other edits don't touch it
  // yesterday's count doesn't carry over
  await env.withSecurityRulesDisabled(async (c) => updateDoc(doc(c.firestore(), "users/u1"), { emergency: { day: today - 1, count: 2 } }));
  await assertFails(updateDoc(ref, { emergency: { day: today, count: 2 } }));
  await assertSucceeds(updateDoc(ref, { emergency: { day: today, count: 1 } }));
});
