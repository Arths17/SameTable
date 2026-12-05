// End to end: the real Worker code against the real Firestore security rules (emulator). Only Google's FCM is faked.
import { test } from "node:test";
import assert from "node:assert/strict";
import { generateKeyPairSync } from "node:crypto";
import { handle } from "../lib/index.js";

const PID = "offlimits-ed459";
const FS = "http://127.0.0.1:8180/v1";
const AUTH = "http://127.0.0.1:9199/identitytoolkit.googleapis.com/v1";
const DOCS = `projects/${PID}/databases/(default)/documents`;
const sa = generateKeyPairSync("rsa", { modulusLength: 2048 });
const SA = JSON.stringify({ client_email: "r@x", private_key: sa.privateKey.export({ type: "pkcs8", format: "pem" }) });

async function signUp(name) {
  const r = await fetch(`${AUTH}/accounts:signUp?key=x`, { method: "POST", headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ email: `${name}@t.dev`, password: "secret123", returnSecureToken: true }) });
  const j = await r.json(); return { uid: j.localId, token: j.idToken };
}
const S = (s) => ({ stringValue: s }), B = (b) => ({ booleanValue: b }), I = (n) => ({ integerValue: String(n) });
const T = () => ({ timestampValue: new Date().toISOString() });
const adminWrite = (path, fields) => fetch(`${FS}/${DOCS}/${path}`, { method: "PATCH", headers: { Authorization: "Bearer owner", "Content-Type": "application/json" }, body: JSON.stringify({ fields }) });
const pair = (a, b) => (a < b ? `${a}_${b}` : `${b}_${a}`);

/** What the app sends to lock someone: a block and its one-lock marker in a single commit, as the caller. */
async function lock(from, to, minutes = 30, id = "lock" + Math.random().toString(36).slice(2, 8)) {
  const now = (path, fields) => ({ update: { name: `${DOCS}/${path}`, fields }, updateTransforms: [{ fieldPath: "startedAt", setToServerValue: "REQUEST_TIME" }] });
  const res = await fetch(`${FS}/projects/${PID}/databases/(default)/documents:commit`, { method: "POST", headers: { Authorization: `Bearer ${from.token}`, "Content-Type": "application/json" },
    body: JSON.stringify({ writes: [
      now(`blocks/${id}`, { members: { arrayValue: { values: [S(from.uid), S(to.uid)] } }, fromId: S(from.uid), toId: S(to.uid), untilUnlocked: B(false), lockMinutes: I(minutes), status: S("active") }),
      now(`activeBlocks/${to.uid}`, { blockId: S(id), fromId: S(from.uid), lockMinutes: I(minutes) }),
    ] }) });
  return { ok: res.ok, id };
}

function relay() {
  const fcm = [];
  const fetchImpl = async (url, init) => {
    url = String(url);
    if (url.includes("oauth2.googleapis.com")) return Response.json({ access_token: "ya29.fake" });
    if (url.includes("/messages:send")) { fcm.push(JSON.parse(init.body).message); return Response.json({}); }
    return fetch(url, init);                       // Firestore: the real emulator, with the caller's token
  };
  const env = { FIREBASE_PROJECT_ID: PID, FCM_SERVICE_ACCOUNT: SA, FIRESTORE_BASE: FS, ALLOW_UNSIGNED: "1" };
  const call = (user, kind, id) => handle(new Request("https://r/notify", { method: "POST", headers: { Authorization: `Bearer ${user.token}` }, body: JSON.stringify({ kind, id }) }), env, { fetch: fetchImpl, now: () => Date.now() });
  return { fcm, call };
}

test("consent decides: with it a push goes out, without it nothing does", async () => {
  const maya = await signUp("maya"), dev = await signUp("dev"), carol = await signUp("carol"), sam = await signUp("sam");
  for (const [u, n] of [[maya, "Maya"], [dev, "Dev"], [carol, "Carol"], [sam, "Sam"]]) {
    await adminWrite(`profiles/${u.uid}`, { username: S(n.toLowerCase()), displayName: S(n) });
    await adminWrite(`users/${u.uid}`, { blockingEnabled: B(true), inviteCode: S("OFF-AAAA"), timeZone: S("UTC"), emergency: { mapValue: { fields: { day: I(0), count: I(0) } } }, createdAt: T() });
  }
  await adminWrite(`pushTokens/${dev.uid}`, { token: S("fcm-dev"), at: T() });
  // Maya and Dev are friends; Maya and Sam are friends; Carol is a stranger.
  for (const other of [dev, sam]) await adminWrite(`friendships/${pair(maya.uid, other.uid)}`, { members: { arrayValue: { values: [S([maya.uid, other.uid].sort()[0]), S([maya.uid, other.uid].sort()[1])] } }, status: S("accepted"), requestedBy: S(maya.uid), createdAt: T() });
  await adminWrite(`pushTokens/${sam.uid}`, { token: S("fcm-sam"), at: T() });
  // Only Dev said yes to Maya.
  await adminWrite(`permissions/${dev.uid}_${maya.uid}`, { blockee: S(dev.uid), blocker: S(maya.uid), members: { arrayValue: { values: [S(dev.uid), S(maya.uid)] } }, createdAt: T() });

  // 1. With consent: the rules accept the lock, then the relay pushes it.
  const good = await lock(maya, dev);
  assert.ok(good.ok, "rules should accept a lock with consent");
  const r = relay();
  const res = await r.call(maya, "block", good.id);
  assert.equal(res.status, 200, await res.clone().text());
  assert.equal(r.fcm.length, 1);
  assert.equal(r.fcm[0].token, "fcm-dev");
  assert.equal(r.fcm[0].data.type, "block");
  assert.equal(r.fcm[0].data.fromName, "Maya");

  // 2. No consent (Sam never said yes): the rules refuse the lock, so there is nothing to push.
  const bad = await lock(maya, sam);
  assert.equal(bad.ok, false, "rules must refuse a lock without consent");
  const r2 = relay();
  assert.equal((await r2.call(maya, "block", bad.id)).status, 403);
  assert.equal(r2.fcm.length, 0);

  // 3. A stranger can't make the relay push someone else's real lock.
  const r3 = relay();
  assert.equal((await r3.call(carol, "block", good.id)).status, 403);
  assert.equal(r3.fcm.length, 0);

  // 4. The locked person can't push it either (they aren't the sender).
  const r4 = relay();
  assert.equal((await r4.call(dev, "block", good.id)).status, 403);
  assert.equal(r4.fcm.length, 0);

  // 5. A stranger can't read Dev's push token, so even a forged lock can't be aimed at him.
  const tokRead = await fetch(`${FS}/${DOCS}/pushTokens/${dev.uid}`, { headers: { Authorization: `Bearer ${carol.token}` } });
  assert.equal(tokRead.ok, false);
  const friendRead = await fetch(`${FS}/${DOCS}/pushTokens/${dev.uid}`, { headers: { Authorization: `Bearer ${maya.token}` } });
  assert.equal(friendRead.ok, true);
});
