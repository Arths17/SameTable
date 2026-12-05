import { test, before, after } from "node:test";
import { readFileSync } from "node:fs";
import { initializeTestEnvironment, assertFails, assertSucceeds } from "@firebase/rules-unit-testing";
import { doc, getDoc, setDoc, updateDoc, deleteDoc, collection, query, where, getDocs, addDoc } from "firebase/firestore";

let env;
before(async () => {
  env = await initializeTestEnvironment({
    projectId: "demo-offlimits",
    firestore: { rules: readFileSync("../firestore.rules", "utf8"), host: "127.0.0.1", port: 8080 },
  });
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, "users/alice"), { inviteCode: "OFF-AAAA", blockingEnabled: true });
    await setDoc(doc(db, "users/bob"), { inviteCode: "OFF-BBBB" });
    await setDoc(doc(db, "profiles/alice"), { username: "alice", displayName: "Alice" });
    await setDoc(doc(db, "friendships/alice_bob"), { members: ["alice", "bob"], status: "accepted" });
    await setDoc(doc(db, "blocks/b1"), { members: ["alice", "bob"], fromId: "alice", toId: "bob", status: "active" });
    await setDoc(doc(db, "blocks/b2"), { members: ["carol", "dave"], fromId: "carol", toId: "dave", status: "active" });
    await setDoc(doc(db, "groups/g1"), { name: "Crew", members: ["alice", "bob"], invited: ["carol"], involved: ["alice", "bob", "carol"] });
    await setDoc(doc(db, "activity/a1"), { toId: "alice", actorId: "bob", kind: "unpaired" });
    await setDoc(doc(db, "usernames/alice"), { uid: "alice" });
    await setDoc(doc(db, "users/alice/devices/tok"), { at: 1 });
  });
});
after(() => env.cleanup());

const as = (uid) => env.authenticatedContext(uid).firestore();
const anon = () => env.unauthenticatedContext().firestore();

test("signed-out users read nothing", async () => {
  await assertFails(getDoc(doc(anon(), "profiles/alice")));
  await assertFails(getDoc(doc(anon(), "blocks/b1")));
});
test("my private user doc: me yes, others no", async () => {
  await assertSucceeds(getDoc(doc(as("alice"), "users/alice")));
  await assertFails(getDoc(doc(as("bob"), "users/alice")));
});
test("profiles: get ok for signed-in users, listing denied", async () => {
  await assertSucceeds(getDoc(doc(as("bob"), "profiles/alice")));
  await assertFails(getDocs(collection(as("bob"), "profiles")));
});
test("friendship readable by members only", async () => {
  await assertSucceeds(getDoc(doc(as("bob"), "friendships/alice_bob")));
  await assertFails(getDoc(doc(as("mallory"), "friendships/alice_bob")));
});
test("blocks: members read, strangers don't; queries must be scoped", async () => {
  await assertSucceeds(getDoc(doc(as("bob"), "blocks/b1")));
  await assertFails(getDoc(doc(as("mallory"), "blocks/b1")));
  await assertSucceeds(getDocs(query(collection(as("bob"), "blocks"), where("members", "array-contains", "bob"))));
  await assertFails(getDocs(collection(as("bob"), "blocks")));
  await assertFails(getDocs(query(collection(as("bob"), "blocks"), where("members", "array-contains", "carol"))));
});
test("groups: members and invitees read, outsiders don't, nobody writes", async () => {
  await assertSucceeds(getDoc(doc(as("bob"), "groups/g1")));
  await assertSucceeds(getDoc(doc(as("carol"), "groups/g1")));
  await assertFails(getDoc(doc(as("mallory"), "groups/g1")));
  await assertSucceeds(getDocs(query(collection(as("bob"), "groups"), where("involved", "array-contains", "bob"))));
  await assertFails(getDocs(collection(as("bob"), "groups")));
  await assertFails(updateDoc(doc(as("bob"), "groups/g1"), { members: ["bob"] }));
  await assertFails(setDoc(doc(as("mallory"), "groups/g2"), { members: ["mallory"], involved: ["mallory"] }));
});
test("activity readable only by the addressee", async () => {
  await assertSucceeds(getDoc(doc(as("alice"), "activity/a1")));
  await assertFails(getDoc(doc(as("bob"), "activity/a1")));
});
test("nobody can write directly: not even to their own docs", async () => {
  await assertFails(updateDoc(doc(as("alice"), "users/alice"), { blockingEnabled: false }));
  await assertFails(setDoc(doc(as("alice"), "profiles/alice"), { username: "root" }));
  await assertFails(updateDoc(doc(as("bob"), "blocks/b1"), { status: "ended" }));
  await assertFails(setDoc(doc(as("alice"), "blocks/new"), { members: ["alice", "bob"], fromId: "alice", toId: "bob" }));
  await assertFails(updateDoc(doc(as("alice"), "friendships/alice_bob"), { status: "accepted" }));
  await assertFails(deleteDoc(doc(as("alice"), "friendships/alice_bob")));
  await assertFails(addDoc(collection(as("alice"), "reports"), { reason: "x" }));
});
test("usernames, device tokens and reports are server-only", async () => {
  await assertFails(getDoc(doc(as("alice"), "usernames/alice")));
  await assertFails(getDoc(doc(as("alice"), "users/alice/devices/tok")));
  await assertFails(getDoc(doc(as("alice"), "inviteCodes/OFF-AAAA")));
});
