import { test } from "node:test";
import assert from "node:assert/strict";
import { generateKeyPairSync, createSign, createPublicKey } from "node:crypto";
import { handle } from "../lib/index.js";

const PID = "offlimits-ed459";
const b64u = (b) => Buffer.from(b).toString("base64url");

// A fake "Google": one signing key for ID tokens, one service account.
const google = generateKeyPairSync("rsa", { modulusLength: 2048 });
const jwk = { ...google.publicKey.export({ format: "jwk" }), kid: "k1", alg: "RS256" };
const other = generateKeyPairSync("rsa", { modulusLength: 2048 });
const saKey = generateKeyPairSync("rsa", { modulusLength: 2048 });
const SA = JSON.stringify({ client_email: "relay@x.iam.gserviceaccount.com", private_key: saKey.privateKey.export({ type: "pkcs8", format: "pem" }) });

function idToken(uid, { aud = PID, exp = 4102444800, key = google.privateKey, kid = "k1", alg = "RS256", iss } = {}) {
  const head = b64u(JSON.stringify({ alg, kid, typ: "JWT" }));
  const body = b64u(JSON.stringify({ iss: iss ?? `https://securetoken.google.com/${PID}`, aud, sub: uid, iat: 1700000000, exp }));
  if (alg === "none") return `${head}.${body}.`;
  const sig = createSign("RSA-SHA256").update(`${head}.${body}`).sign(key);
  return `${head}.${body}.${b64u(sig)}`;
}

const NOW = Date.parse("2026-12-05T20:00:00Z");
const ts = (ms) => ({ timestampValue: new Date(ms).toISOString() });
const str = (s) => ({ stringValue: s });
const fields = (o) => ({ fields: o });

/** Fake internet. `docs` maps a Firestore path to the fields the caller would be allowed to read. */
function world(docs) {
  const log = { fcm: [], fsPaths: [], fsBearers: [], assertion: null };
  const fetch = async (url, init = {}) => {
    url = String(url);
    if (url.includes("service_accounts/v1/jwk")) return Response.json({ keys: [jwk] });
    if (url.includes("oauth2.googleapis.com/token")) { log.assertion = new URLSearchParams(init.body).get("assertion"); return Response.json({ access_token: "ya29.fake" }); }
    if (url.includes("/messages:send")) { log.fcm.push({ auth: init.headers.Authorization, body: JSON.parse(init.body) }); return Response.json({ name: "m" }); }
    if (url.includes("/documents/")) {
      const path = url.split("/documents/")[1];
      log.fsPaths.push(path); log.fsBearers.push(init.headers?.Authorization);
      return docs[path] ? Response.json(docs[path]) : new Response("{}", { status: 403 });
    }
    return new Response("nope", { status: 500 });
  };
  return { fetch, log };
}
const env = { FIREBASE_PROJECT_ID: PID, FCM_SERVICE_ACCOUNT: SA };
const call = (w, uid, body, opts = {}, e = env) =>
  handle(new Request("https://relay.test/notify", { method: "POST", headers: { Authorization: `Bearer ${opts.token ?? idToken(uid)}` }, body: JSON.stringify(body) }), e, { fetch: w.fetch, now: () => NOW });

const lockDoc = (o = {}) => fields({ fromId: str("maya"), toId: str("dev"), status: str("active"), untilUnlocked: { booleanValue: false }, lockMinutes: { integerValue: "30" },
  startedAt: ts(NOW - 5000), message: str("library at 3"), ...o });
const baseDocs = (extra = {}) => ({
  "profiles/maya": fields({ displayName: str("Maya") }), "profiles/dev": fields({ displayName: str("Dev") }),
  "pushTokens/dev": fields({ token: str("fcm-token-dev") }), "pushTokens/maya": fields({ token: str("fcm-token-maya") }), ...extra });

test("a real lock is pushed to the right phone, as a visible alert the extension can run on", async () => {
  const w = world(baseDocs({ "blocks/l1": lockDoc() }));
  const r = await call(w, "maya", { kind: "block", id: "l1" });
  assert.equal(r.status, 200);
  const sent = w.log.fcm[0];
  assert.equal(sent.auth, "Bearer ya29.fake");
  assert.equal(sent.body.message.token, "fcm-token-dev");
  assert.equal(sent.body.message.apns.payload.aps["mutable-content"], 1);
  assert.equal(sent.body.message.apns.headers["apns-push-type"], "alert");
  assert.deepEqual({ ...sent.body.message.data }, { type: "block", blockId: "l1", fromId: "maya", fromName: "Maya", message: "library at 3", groupId: "", expiresAt: String(NOW - 5000 + 30 * 60000) });
  assert.match(sent.body.message.notification.title, /Maya locked you/);
});
test("the Firestore reads use the caller's own token, so the security rules apply", async () => {
  const w = world(baseDocs({ "blocks/l2": lockDoc() }));
  const tok = idToken("maya");
  await call(w, "maya", { kind: "block", id: "l2" }, { token: tok });
  assert.ok(w.log.fsBearers.length >= 3 && w.log.fsBearers.every((b) => b === `Bearer ${tok}`));
});
test("an indefinite lock is sent with no end time", async () => {
  const w = world(baseDocs({ "blocks/l3": lockDoc({ untilUnlocked: { booleanValue: true }, lockMinutes: { integerValue: "0" } }) }));
  await call(w, "maya", { kind: "block", id: "l3" });
  assert.equal(w.log.fcm[0].body.message.data.expiresAt, "never");
});
test("a group lock carries the group id", async () => {
  const w = world(baseDocs({ "blocks/l4": lockDoc({ groupId: str("g1") }) }));
  await call(w, "maya", { kind: "block", id: "l4" });
  assert.equal(w.log.fcm[0].body.message.data.groupId, "g1");
});

test("tokens: unsigned, forged, wrong project, wrong issuer and expired are all refused", async () => {
  const docs = baseDocs({ "blocks/l5": lockDoc() });
  for (const tok of [idToken("maya", { alg: "none" }), idToken("maya", { key: other.privateKey }), idToken("maya", { aud: "other-project" }),
                     idToken("maya", { iss: "https://securetoken.google.com/other" }), idToken("maya", { exp: 1700000001 }), "garbage", ""]) {
    const w = world(docs);
    const r = await call(w, "maya", { kind: "block", id: "l5" }, { token: tok });
    assert.equal(r.status, 401, "token should be refused");
    assert.equal(w.log.fcm.length, 0);
  }
});
test("the emulator's unsigned tokens work only when the test flag is on", async () => {
  const docs = baseDocs({ "blocks/l6": lockDoc() });
  const tok = idToken("maya", { alg: "none" });
  assert.equal((await call(world(docs), "maya", { kind: "block", id: "l6" }, { token: tok })).status, 401);
  assert.equal((await call(world(docs), "maya", { kind: "block", id: "l6" }, { token: tok }, { ...env, ALLOW_UNSIGNED: "1" })).status, 200);
});

test("refused: someone else's lock, an old lock, an ended lock, a missing lock", async () => {
  for (const [id, doc, uid] of [
    ["x1", lockDoc(), "dev"],                                         // caller isn't the sender
    ["x2", lockDoc({ startedAt: ts(NOW - 10 * 60000) }), "maya"],     // replay of an old lock
    ["x3", lockDoc({ status: str("ended") }), "maya"],                // already over
    ["x4", lockDoc({ startedAt: ts(NOW + 10 * 60000) }), "maya"],     // start time in the future
  ]) {
    const w = world(baseDocs({ [`blocks/${id}`]: doc }));
    const r = await call(w, uid, { kind: "block", id });
    assert.equal(r.status, 403, id);
    assert.equal(w.log.fcm.length, 0);
  }
  const w = world(baseDocs());
  assert.equal((await call(w, "maya", { kind: "block", id: "nothing" })).status, 403);   // rules said no (or it doesn't exist)
});
test("the recipient comes from the lock, never from the request", async () => {
  const w = world(baseDocs({ "blocks/l7": lockDoc(), "pushTokens/evil": fields({ token: str("fcm-evil") }) }));
  await call(w, "maya", { kind: "block", id: "l7", to: "evil", toId: "evil", token: "fcm-evil" });
  assert.equal(w.log.fcm[0].body.message.token, "fcm-token-dev");
});
test("no push token for the recipient: nothing sent", async () => {
  const docs = baseDocs({ "blocks/l8": lockDoc() }); delete docs["pushTokens/dev"];
  const w = world(docs);
  assert.equal((await call(w, "maya", { kind: "block", id: "l8" })).status, 404);
  assert.equal(w.log.fcm.length, 0);
});
test("the same lock isn't pushed twice", async () => {
  const w = world(baseDocs({ "blocks/l9": lockDoc() }));
  assert.equal((await call(w, "maya", { kind: "block", id: "l9" })).status, 200);
  const again = await (await call(w, "maya", { kind: "block", id: "l9" })).json();
  assert.equal(again.sent, false);
  assert.equal(w.log.fcm.length, 1);
});
test("bad requests", async () => {
  const w = world(baseDocs());
  assert.equal((await call(w, "maya", { kind: "bogus", id: "a" })).status, 400);
  assert.equal((await call(w, "maya", { kind: "block", id: "../etc" })).status, 400);
  assert.equal((await call(w, "maya", { kind: "block" })).status, 400);
  const get = await handle(new Request("https://relay.test/notify"), env, { fetch: w.fetch, now: () => NOW });
  assert.equal(get.status, 404);
});

test("unlock, ask, answer and activity go to the right person", async () => {
  const endedBy = (reason, who = "maya") => lockDoc({ status: str("ended"), endReason: str(reason), endedAt: ts(NOW - 3000), fromId: str(who === "maya" ? "maya" : "maya") });
  let w = world(baseDocs({ "blocks/u1": endedBy("unlockedBySender") }));
  assert.equal((await call(w, "maya", { kind: "unblock", id: "u1" })).status, 200);
  assert.equal(w.log.fcm[0].body.message.token, "fcm-token-dev"); assert.equal(w.log.fcm[0].body.message.data.type, "unblock");

  w = world(baseDocs({ "blocks/u2": endedBy("emergency") }));            // Dev ends it with an emergency unblock; Maya must be told
  assert.equal((await call(w, "dev", { kind: "activity", id: "u2" })).status, 200);
  assert.equal(w.log.fcm[0].body.message.token, "fcm-token-maya"); assert.match(w.log.fcm[0].body.message.notification.body, /emergency unblock/);

  w = world(baseDocs({ "unblockRequests/a1": fields({ fromId: str("dev"), toId: str("maya"), status: str("pending"), createdAt: ts(NOW - 2000),
        ask: { mapValue: fields({ kind: str("minutes"), minutes: { integerValue: "15" } }) }, message: str("need to submit") }) }));
  assert.equal((await call(w, "dev", { kind: "ask", id: "a1" })).status, 200);
  assert.equal(w.log.fcm[0].body.message.token, "fcm-token-maya"); assert.match(w.log.fcm[0].body.message.notification.body, /15 min break.*need to submit/);

  w = world(baseDocs({
    "unblockRequests/a2": fields({ fromId: str("dev"), toId: str("maya"), status: str("approved"), ask: { mapValue: fields({ kind: str("minutes"), minutes: { integerValue: "5" } }) } }),
    "blocks/a2": lockDoc({ pausedAt: ts(NOW - 1000), pauseMinutes: { integerValue: "5" } }) }));
  assert.equal((await call(w, "maya", { kind: "answer", id: "a2" })).status, 200);
  assert.equal(w.log.fcm[0].body.message.data.type, "pause"); assert.equal(w.log.fcm[0].body.message.data.pausedUntil, String(NOW - 1000 + 5 * 60000));
  assert.equal(w.log.fcm[0].body.message.token, "fcm-token-dev");
});
test("an ask or an answer from the wrong person is refused", async () => {
  const req = fields({ fromId: str("dev"), toId: str("maya"), status: str("pending"), createdAt: ts(NOW - 2000), ask: { mapValue: fields({ kind: str("indefinitely") }) } });
  let w = world(baseDocs({ "unblockRequests/z1": req }));
  assert.equal((await call(w, "maya", { kind: "ask", id: "z1" })).status, 403);          // the locker can't send "ask"
  w = world(baseDocs({ "unblockRequests/z2": req }));
  assert.equal((await call(w, "dev", { kind: "answer", id: "z2" })).status, 403);        // the asker can't send "answer"
});

test("the service account is used only to mint an FCM token, and the assertion is properly signed", async () => {
  const w = world(baseDocs({ "blocks/s1": lockDoc() }));
  await call(w, "maya", { kind: "block", id: "s1" });
  const [h, p, s] = w.log.assertion.split(".");
  const claims = JSON.parse(Buffer.from(p, "base64url"));
  assert.equal(claims.scope, "https://www.googleapis.com/auth/firebase.messaging");
  assert.equal(claims.iss, "relay@x.iam.gserviceaccount.com");
  const ok = (await import("node:crypto")).verify("RSA-SHA256", Buffer.from(`${h}.${p}`), saKey.publicKey, Buffer.from(s, "base64url"));
  assert.ok(ok);
});
test("the secret never appears in any response or log", async () => {
  const w = world(baseDocs({ "blocks/s2": lockDoc() }));
  const r = await call(w, "maya", { kind: "block", id: "s2" });
  const body = await r.text();
  assert.ok(!body.includes("PRIVATE KEY") && !body.includes("client_email"));
});
