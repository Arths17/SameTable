// Verifies a Firebase Auth ID token with Google's public keys. Uses only Web Crypto, so it runs in a Worker.

const b64u = (s: string): Uint8Array<ArrayBuffer> => {
  const pad = s.length % 4 === 0 ? "" : "=".repeat(4 - (s.length % 4));
  const bin = atob(s.replace(/-/g, "+").replace(/_/g, "/") + pad);
  return Uint8Array.from(bin, (c) => c.charCodeAt(0)) as Uint8Array<ArrayBuffer>;
};
const text = (b: Uint8Array) => new TextDecoder().decode(b);

export interface Jwk { kid: string; kty: string; n: string; e: string; alg?: string }
export type JwksFetcher = () => Promise<Jwk[]>;

export interface Verified { uid: string }

export class AuthError extends Error {}

export async function verifyIdToken(
  token: string, projectId: string, jwks: JwksFetcher, nowSec: number, opts: { allowUnsigned?: boolean } = {},
): Promise<Verified> {
  const parts = token.split(".");
  if (parts.length !== 3) throw new AuthError("malformed token");
  let header: { alg?: string; kid?: string }, payload: Record<string, unknown>;
  try { header = JSON.parse(text(b64u(parts[0]))); payload = JSON.parse(text(b64u(parts[1]))); }
  catch { throw new AuthError("malformed token"); }

  if (header.alg === "none") {
    // The Firebase Auth emulator issues unsigned tokens. Only ever allowed when the caller opts in (local tests).
    if (!opts.allowUnsigned) throw new AuthError("unsigned token");
  } else {
    if (header.alg !== "RS256" || !header.kid) throw new AuthError("bad algorithm");
    const key = (await jwks()).find((k) => k.kid === header.kid);
    if (!key) throw new AuthError("unknown signing key");
    const pub = await crypto.subtle.importKey("jwk", { kty: key.kty, n: key.n, e: key.e, alg: "RS256", ext: true },
      { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["verify"]);
    const ok = await crypto.subtle.verify("RSASSA-PKCS1-v1_5", pub, b64u(parts[2]), new TextEncoder().encode(parts[0] + "." + parts[1]));
    if (!ok) throw new AuthError("bad signature");
  }

  if (payload.aud !== projectId) throw new AuthError("wrong audience");
  if (payload.iss !== `https://securetoken.google.com/${projectId}`) throw new AuthError("wrong issuer");
  if (typeof payload.exp !== "number" || payload.exp <= nowSec) throw new AuthError("expired");
  if (typeof payload.iat === "number" && payload.iat > nowSec + 300) throw new AuthError("issued in the future");
  const uid = payload.sub;
  if (typeof uid !== "string" || uid.length === 0 || uid.length > 128) throw new AuthError("no subject");
  return { uid };
}
