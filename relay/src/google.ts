// Thin wrappers for the three outside calls the relay makes. Each takes `fetch` so tests can fake it.

type Fetch = typeof fetch;

export interface ServiceAccount { client_email: string; private_key: string; project_id?: string }

const enc = (o: unknown) => btoa(JSON.stringify(o)).replace(/=+$/, "").replace(/\+/g, "-").replace(/\//g, "_");
const encBytes = (b: ArrayBuffer) => btoa(String.fromCharCode(...new Uint8Array(b))).replace(/=+$/, "").replace(/\+/g, "-").replace(/\//g, "_");

/** Turns the service account into a short-lived OAuth token that can only do what its role allows (FCM). */
export async function fcmAccessToken(sa: ServiceAccount, f: Fetch, nowSec: number, tokenUrl = "https://oauth2.googleapis.com/token"): Promise<string> {
  const pem = sa.private_key.replace(/-----[A-Z ]+-----/g, "").replace(/\s+/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
  const unsigned = enc({ alg: "RS256", typ: "JWT" }) + "." + enc({
    iss: sa.client_email, scope: "https://www.googleapis.com/auth/firebase.messaging", aud: tokenUrl, iat: nowSec, exp: nowSec + 3600,
  });
  const sig = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(unsigned));
  const res = await f(tokenUrl, {
    method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion: unsigned + "." + encBytes(sig) }),
  });
  if (!res.ok) throw new Error(`token exchange failed (${res.status})`);
  return ((await res.json()) as { access_token: string }).access_token;
}

type FsValue = Record<string, unknown>;
/** Firestore REST "typed value" -> plain JS. */
export function decodeValue(v: FsValue): unknown {
  if ("stringValue" in v) return v.stringValue;
  if ("integerValue" in v) return Number(v.integerValue);
  if ("doubleValue" in v) return v.doubleValue;
  if ("booleanValue" in v) return v.booleanValue;
  if ("timestampValue" in v) return new Date(v.timestampValue as string);
  if ("nullValue" in v) return null;
  if ("mapValue" in v) return decodeFields(((v.mapValue as { fields?: Record<string, FsValue> }).fields) ?? {});
  if ("arrayValue" in v) return (((v.arrayValue as { values?: FsValue[] }).values) ?? []).map(decodeValue);
  return undefined;
}
export function decodeFields(fields: Record<string, FsValue>): Record<string, unknown> {
  return Object.fromEntries(Object.entries(fields).map(([k, v]) => [k, decodeValue(v)]));
}

/** Reads one document AS THE CALLER. Firestore's security rules decide whether that works. Returns null if not allowed or missing. */
export async function getDoc(base: string, projectId: string, path: string, bearer: string, f: Fetch): Promise<Record<string, unknown> | null> {
  const res = await f(`${base}/projects/${projectId}/databases/(default)/documents/${path}`, { headers: { Authorization: `Bearer ${bearer}` } });
  if (!res.ok) return null;
  const body = (await res.json()) as { fields?: Record<string, FsValue> };
  return decodeFields(body.fields ?? {});
}

export interface Push { token: string; title: string; body: string; data: Record<string, string> }

export async function sendFcm(base: string, projectId: string, accessToken: string, p: Push, f: Fetch): Promise<boolean> {
  const res = await f(`${base}/projects/${projectId}/messages:send`, {
    method: "POST", headers: { Authorization: `Bearer ${accessToken}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      message: {
        token: p.token, data: p.data, notification: { title: p.title, body: p.body },
        // A visible alert with mutable-content, so the Notification Service Extension runs when the app is closed.
        apns: { headers: { "apns-priority": "10", "apns-push-type": "alert" }, payload: { aps: { sound: "default", "mutable-content": 1 } } },
      },
    }),
  });
  return res.ok;
}
