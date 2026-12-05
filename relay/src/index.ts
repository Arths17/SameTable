import { verifyIdToken, AuthError, type Jwk } from "./jwt.js";
import { fcmAccessToken, getDoc, sendFcm, type ServiceAccount } from "./google.js";

export interface Env {
  FIREBASE_PROJECT_ID: string;
  /** JSON of a Google service account that only has the "Firebase Cloud Messaging API Admin" role. A Worker secret. */
  FCM_SERVICE_ACCOUNT: string;
  // Test-only overrides (never set in production):
  FIRESTORE_BASE?: string; FCM_BASE?: string; TOKEN_URL?: string; ALLOW_UNSIGNED?: string;
}
export interface Deps { fetch: typeof fetch; now: () => number }

const FRESH_MS = 120_000;
const KINDS = ["block", "unblock", "ask", "answer", "activity"] as const;
type Kind = (typeof KINDS)[number];

const json = (status: number, body: unknown) => new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

// Best-effort memory (resets when the Worker restarts): one push per lock/ask per kind.
const sent = new Map<string, number>();
const jwksCache: { at: number; keys: Jwk[] } = { at: 0, keys: [] };
const JWKS_URL = "https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com";

const date = (v: unknown): number | null => (v instanceof Date ? v.getTime() : null);
const fresh = (v: unknown, now: number) => { const t = date(v); return t !== null && now - t <= FRESH_MS && t - now <= 60_000; };

export async function handle(req: Request, env: Env, deps: Deps): Promise<Response> {
  const url = new URL(req.url);
  if (req.method !== "POST" || url.pathname !== "/notify") return json(404, { error: "not found" });
  const now = deps.now();

  // 1. Who is calling? Must be a real Firebase login for this project.
  const bearer = (req.headers.get("Authorization") ?? "").replace(/^Bearer /, "");
  let uid: string;
  try {
    uid = (await verifyIdToken(bearer, env.FIREBASE_PROJECT_ID, async () => {
      if (now - jwksCache.at > 3_600_000 || jwksCache.keys.length === 0) {
        const r = await deps.fetch(JWKS_URL);
        jwksCache.keys = ((await r.json()) as { keys: Jwk[] }).keys; jwksCache.at = now;
      }
      return jwksCache.keys;
    }, Math.floor(now / 1000), { allowUnsigned: env.ALLOW_UNSIGNED === "1" })).uid;
  } catch (e) {
    return json(401, { error: e instanceof AuthError ? e.message : "unauthorized" });
  }

  // 2. What are they asking about? Only an id; everything else is read from Firestore.
  let body: { kind?: string; id?: string };
  try { body = await req.json(); } catch { return json(400, { error: "bad body" }); }
  const kind = body.kind as Kind, id = body.id ?? "";
  if (!KINDS.includes(kind) || !/^[A-Za-z0-9_-]{1,128}$/.test(id)) return json(400, { error: "bad request" });

  const dedupe = `${uid}:${kind}:${id}`;
  for (const [k, t] of sent) if (now - t > 600_000) sent.delete(k);
  if (sent.has(dedupe)) return json(200, { sent: false, reason: "already sent" });

  const fs = env.FIRESTORE_BASE ?? "https://firestore.googleapis.com/v1";
  const pid = env.FIREBASE_PROJECT_ID;
  // Everything below reads AS THE CALLER, so Firestore's security rules decide what the caller may see.
  const read = (path: string) => getDoc(fs, pid, path, bearer, deps.fetch);

  let recipient = "", title = "", text = "";
  let data: Record<string, string> = {};
  const me = await read(`profiles/${uid}`);
  const myName = String(me?.displayName ?? "Someone");

  if (kind === "block" || kind === "unblock" || kind === "activity") {
    const b = await read(`blocks/${id}`);
    if (!b) return json(403, { error: "no such lock for you" });
    if (kind === "block") {
      if (b.fromId !== uid || b.status !== "active" || !fresh(b.startedAt, now)) return json(403, { error: "not a fresh lock of yours" });
      recipient = String(b.toId);
      const minutes = Number(b.lockMinutes ?? 0), until = b.untilUnlocked === true;
      const startedAt = date(b.startedAt)!;
      title = `${myName} locked you`;
      text = until ? "No end time." : `${minutes} min.`;
      if (typeof b.message === "string" && b.message) text += ` “${b.message}”`;
      data = { type: "block", blockId: id, fromId: uid, fromName: myName, message: typeof b.message === "string" ? b.message : "",
               groupId: typeof b.groupId === "string" ? b.groupId : "", expiresAt: until ? "never" : String(startedAt + minutes * 60_000) };
    } else if (kind === "unblock") {
      if (b.fromId !== uid || b.status !== "ended" || !["unlockedBySender", "requestApproved"].includes(String(b.endReason)) || !fresh(b.endedAt, now))
        return json(403, { error: "not a fresh unlock of yours" });
      recipient = String(b.toId); title = "Unlocked"; text = `${myName} unlocked you.`;
      data = { type: "unblock", blockId: id, fromId: uid };
    } else {
      if (b.toId !== uid || b.status !== "ended" || !["emergency", "turnedOff", "withdrawn"].includes(String(b.endReason)) || !fresh(b.endedAt, now))
        return json(403, { error: "not a fresh ending of yours" });
      recipient = String(b.fromId);
      const why = ({ emergency: "used an emergency unblock", turnedOff: "turned blocking off", withdrawn: "took back permission" } as Record<string, string>)[String(b.endReason)];
      title = "Lock ended"; text = `${myName} ${why}.`;
      data = { type: "activity", blockId: id };
    }
  } else {
    const r = await read(`unblockRequests/${id}`);
    if (!r) return json(403, { error: "no such request for you" });
    if (kind === "ask") {
      if (r.fromId !== uid || r.status !== "pending" || !fresh(r.createdAt, now)) return json(403, { error: "not a fresh ask of yours" });
      recipient = String(r.toId); title = `${myName} wants out`;
      const ask = r.ask as { kind?: string; minutes?: number } | undefined;
      text = ask?.kind === "minutes" ? `Asked for a ${ask.minutes} min break.` : "Asked for a full unlock.";
      if (typeof r.message === "string" && r.message) text += ` “${r.message}”`;
      data = { type: "ask", requestId: id };
    } else {
      if (r.toId !== uid || !["approved", "declined"].includes(String(r.status))) return json(403, { error: "not an answer of yours" });
      recipient = String(r.fromId);
      const ask = r.ask as { kind?: string; minutes?: number } | undefined;
      if (r.status === "declined") { title = "Not now"; text = `${myName} said not now.`; data = { type: "answer", blockId: id }; }
      else if (ask?.kind === "indefinitely") { title = "Unlocked"; text = `${myName} unlocked you.`; data = { type: "unblock", blockId: id, fromId: uid }; }
      else {
        const b = await read(`blocks/${id}`);
        if (!b || !fresh(b.pausedAt, now)) return json(403, { error: "no fresh break" });
        const pausedUntil = date(b.pausedAt)! + Number(b.pauseMinutes) * 60_000;
        title = "Break"; text = `${myName} gave you a ${b.pauseMinutes} min break.`;
        data = { type: "pause", blockId: id, fromId: uid, pausedUntil: String(pausedUntil) };
      }
    }
  }

  // 3. Where does the recipient's phone listen? Readable only by their friends (rules), so a stranger gets nothing.
  const tok = await read(`pushTokens/${recipient}`);
  if (!tok || typeof tok.token !== "string") return json(404, { error: "recipient has no push token" });

  // 4. Send through Firebase Cloud Messaging.
  let sa: ServiceAccount;
  try { sa = JSON.parse(env.FCM_SERVICE_ACCOUNT); } catch { return json(500, { error: "relay not configured" }); }
  const access = await fcmAccessToken(sa, deps.fetch, Math.floor(now / 1000), env.TOKEN_URL);
  const ok = await sendFcm(env.FCM_BASE ?? "https://fcm.googleapis.com/v1", pid, access, { token: tok.token, title, body: text, data }, deps.fetch);
  if (ok) sent.set(dedupe, now);
  return json(ok ? 200 : 502, { sent: ok });
}

export default { fetch: (req: Request, env: Env) => handle(req, env, { fetch: (...a) => fetch(...a), now: () => Date.now() }) };
