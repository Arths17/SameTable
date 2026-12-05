import { initializeApp } from "firebase-admin/app";
import { getFirestore, FieldValue, Timestamp, DocumentReference, Transaction } from "firebase-admin/firestore";
import { getAuth } from "firebase-admin/auth";
import { getMessaging } from "firebase-admin/messaging";
import { onCall, HttpsError, CallableRequest } from "firebase-functions/v2/https";
import { randomInt } from "node:crypto";
import {
  RuleError, validateSend, validateEmergency, dayKey, cleanUsername, pairId, ALLOWED_MINUTES, GROUP_NAME_MAX, GROUP_MAX_MEMBERS,
} from "./rules";

initializeApp();
const db = getFirestore();

// ---------- helpers ----------

function uidOf(req: CallableRequest): string {
  if (!req.auth) throw new HttpsError("unauthenticated", "Sign in first.");
  return req.auth.uid;
}

/** Turns RuleError into the HttpsError the app shows to the user. */
async function guard<T>(fn: () => Promise<T>): Promise<T> {
  try { return await fn(); }
  catch (e) {
    if (e instanceof RuleError) throw new HttpsError(e.code, e.message);
    throw e;
  }
}

function str(v: unknown, max = 200): string {
  if (typeof v !== "string" || v.length === 0 || v.length > max) throw new HttpsError("invalid-argument", "Bad input.");
  return v;
}

const friendshipRef = (a: string, b: string) => db.collection("friendships").doc(pairId(a, b));

interface Friendship {
  members: string[]; status: "pending" | "accepted"; requestedBy: string;
  muted: Record<string, boolean>;
  /** allow[uid].agreed: uid said the OTHER person may lock uid. The apps stay on uid's phone. */
  allow: Record<string, { agreed: boolean; choseApps: boolean }>;
}

interface Group {
  name: string; createdBy: string; members: string[]; invited: string[]; involved: string[];
  /** allow[blockee] = members the blockee said may lock them */
  allow: Record<string, string[]>;
  choseApps: Record<string, boolean>;
}

const mayLockMe = (f: Friendship | undefined, me: string) => f?.allow?.[me]?.agreed === true;

/** Everyone who is currently allowed to lock `uid`: they're the ones to tell when uid turns blocking off, etc. */
async function whoMayLock(uid: string): Promise<string[]> {
  const out = new Set<string>();
  const fs = await db.collection("friendships").where("members", "array-contains", uid).get();
  for (const f of fs.docs) {
    const fr = f.data() as Friendship;
    if (mayLockMe(fr, uid)) out.add(fr.members.find((m) => m !== uid)!);
  }
  const gs = await db.collection("groups").where("members", "array-contains", uid).get();
  for (const g of gs.docs) for (const m of ((g.data() as Group).allow?.[uid] ?? [])) out.add(m);
  out.delete(uid);
  return [...out];
}

async function notify(uid: string, title: string, body: string, data: Record<string, string>, opts: { mutable?: boolean; fromId?: string } = {}) {
  try {
    if (opts.fromId) {
      const f = (await friendshipRef(uid, opts.fromId).get()).data() as Friendship | undefined;
      if (f?.muted?.[uid]) return;   // I muted them: no pushes from them
    }
    const tokens = (await db.collection("users").doc(uid).collection("devices").get()).docs.map((d) => d.id);
    if (tokens.length === 0) return;
    const res = await getMessaging().sendEachForMulticast({
      tokens, data,
      notification: { title, body },
      // Visible alert + mutable-content so the Notification Service Extension can run when the app is closed.
      apns: { headers: { "apns-priority": "10", "apns-push-type": "alert" },
              payload: { aps: { sound: "default", "mutable-content": 1, "interruption-level": "time-sensitive" } } },
    });
    // Clean up dead tokens.
    await Promise.all(res.responses.map((r, i) =>
      !r.success && /registration-token-not-registered|invalid-argument/.test(r.error?.code ?? "")
        ? db.collection("users").doc(uid).collection("devices").doc(tokens[i]).delete() : null));
  } catch (e) { console.warn("push failed", e); }
}

async function addActivity(kind: string, actorId: string, toId: string) {
  await db.collection("activity").add({ kind, actorId, toId, at: Timestamp.now() });
}

async function nameOf(uid: string): Promise<string> {
  return ((await db.collection("profiles").doc(uid).get()).data()?.displayName as string) ?? "Someone";
}

/** Ends a block inside a transaction. Also clears the target's activeBlock pointer. */
function endBlockTx(tx: Transaction, blockRef: DocumentReference, toId: string, reason: string) {
  tx.update(blockRef, { status: "ended", endedAt: Timestamp.now(), endReason: reason });
  tx.update(db.collection("users").doc(toId), { activeBlock: FieldValue.delete() });
}

async function endLiveBlocksBetween(a: string, b: string, reason: string) {
  const snap = await db.collection("blocks").where("members", "array-contains", a).where("status", "==", "active").get();
  for (const d of snap.docs) {
    const bl = d.data();
    if (!(bl.members as string[]).includes(b)) continue;
    await db.runTransaction(async (tx) => {
      const fresh = await tx.get(d.ref);
      if (fresh.data()?.status === "active") endBlockTx(tx, d.ref, bl.toId, reason);
    });
  }
}

// ---------- accounts ----------

export const bootstrap = onCall(async (req) => {
  const uid = uidOf(req);
  const displayName = str(req.data?.displayName, 40);
  const timeZone = typeof req.data?.timeZone === "string" ? req.data.timeZone : "UTC";
  const ref = db.collection("users").doc(uid);
  await db.runTransaction(async (tx) => {
    const cur = await tx.get(ref);
    if (cur.exists) return;
    // 8 chars from an unambiguous alphabet
    const code = "OFF-" + Array.from({ length: 4 }, () => "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"[randomInt(32)]).join("");
    tx.set(ref, { inviteCode: code, timeZone, blockingEnabled: true, createdAt: Timestamp.now(), emergency: { day: "", count: 0 } });
    tx.set(db.collection("inviteCodes").doc(code), { uid });
    tx.set(db.collection("profiles").doc(uid), { username: "", displayName });
  });
  return { ok: true };
});

export const registerDevice = onCall(async (req) => {
  const uid = uidOf(req);
  const token = str(req.data?.token, 400);
  await db.collection("users").doc(uid).collection("devices").doc(token).set({ at: Timestamp.now() });
  return { ok: true };
});

export const claimUsername = onCall((req) => guard(async () => {
  const uid = uidOf(req);
  const name = cleanUsername(str(req.data?.username, 40));
  if (!name) throw new RuleError("invalid-argument", "3 to 20 letters, numbers, _ or .");
  await db.runTransaction(async (tx) => {
    const nameRef = db.collection("usernames").doc(name);
    const profRef = db.collection("profiles").doc(uid);
    const [n, p] = await Promise.all([tx.get(nameRef), tx.get(profRef)]);
    if (n.exists && n.data()?.uid !== uid) throw new RuleError("already-exists", "Someone has that one.");
    const old = p.data()?.username as string | undefined;
    if (old && old !== name) tx.delete(db.collection("usernames").doc(old));
    tx.set(nameRef, { uid });
    tx.set(profRef, { username: name }, { merge: true });
  });
  return { ok: true };
}));

export const deleteAccount = onCall(async (req) => {
  const uid = uidOf(req);
  const profile = (await db.collection("profiles").doc(uid).get()).data();
  const user = (await db.collection("users").doc(uid).get()).data();

  // Partners get told that the lock is gone because the account is gone.
  const friendships = await db.collection("friendships").where("members", "array-contains", uid).get();
  for (const f of friendships.docs) {
    const other = (f.data().members as string[]).find((m) => m !== uid)!;
    await endLiveBlocksBetween(uid, other, "withdrawn");
    await f.ref.delete();
  }
  const batch = db.batch();
  for (const col of ["blocks", "unblockRequests"]) {
    for (const d of (await db.collection(col).where("members", "array-contains", uid).get()).docs) batch.delete(d.ref);
  }
  for (const d of (await db.collection("activity").where("toId", "==", uid).get()).docs) batch.delete(d.ref);
  for (const d of (await db.collection("activity").where("actorId", "==", uid).get()).docs) batch.delete(d.ref);
  for (const d of (await db.collection("users").doc(uid).collection("devices").get()).docs) batch.delete(d.ref);
  if (profile?.username) batch.delete(db.collection("usernames").doc(profile.username));
  if (user?.inviteCode) batch.delete(db.collection("inviteCodes").doc(user.inviteCode));
  for (const g of (await db.collection("groups").where("involved", "array-contains", uid).get()).docs) {
    const gr = g.data() as Group;
    const members = gr.members.filter((m) => m !== uid);
    if (members.length === 0) batch.delete(g.ref);
    else batch.update(g.ref, { members, invited: gr.invited.filter((m) => m !== uid), involved: [...members, ...gr.invited.filter((m) => m !== uid)] });
  }
  batch.delete(db.collection("profiles").doc(uid));
  batch.delete(db.collection("users").doc(uid));
  await batch.commit();
  // TODO(apple): if the user signed in with Apple, revoke the Apple token here (docs/setup.md, part 3).
  await getAuth().deleteUser(uid);
  return { ok: true };
});

// ---------- friends ----------

export const addFriend = onCall((req) => guard(async () => {
  const uid = uidOf(req);
  const q = str(req.data?.query, 40).trim();
  let targetId: string | undefined;
  if (/^off-/i.test(q)) targetId = (await db.collection("inviteCodes").doc(q.toUpperCase()).get()).data()?.uid;
  else {
    const name = cleanUsername(q.replace(/^@/, ""));
    if (name) targetId = (await db.collection("usernames").doc(name).get()).data()?.uid;
  }
  if (!targetId) throw new RuleError("not-found", "Couldn't find them.");
  if (targetId === uid) throw new RuleError("invalid-argument", "That's you.");

  const ref = friendshipRef(uid, targetId);
  const result = await db.runTransaction(async (tx) => {
    const cur = await tx.get(ref);
    if (cur.exists) {
      const f = cur.data() as Friendship;
      if (f.status === "accepted") throw new RuleError("already-exists", "Already friends.");
      if (f.requestedBy !== uid) { tx.update(ref, { status: "accepted" }); return "accepted"; }  // they had asked me already
      return "pending";
    }
    tx.set(ref, { members: [uid, targetId], status: "pending", requestedBy: uid, muted: {}, allow: {}, createdAt: Timestamp.now() });
    return "pending";
  });
  if (result === "pending") await notify(targetId, "New friend request", `${await nameOf(uid)} wants to be friends.`, { type: "friendRequest" });
  return { ok: true };
}));

export const respondFriend = onCall((req) => guard(async () => {
  const uid = uidOf(req);
  const from = str(req.data?.fromId, 128);
  const ref = friendshipRef(uid, from);
  await db.runTransaction(async (tx) => {
    const s = await tx.get(ref);
    const f = s.data() as Friendship | undefined;
    if (!f || f.status !== "pending" || f.requestedBy !== from) throw new RuleError("not-found", "No request from them.");
    if (req.data?.accept === true) tx.update(ref, { status: "accepted" }); else tx.delete(ref);
  });
  return { ok: true };
}));

export const removeFriend = onCall((req) => guard(async () => {
  const uid = uidOf(req);
  const other = str(req.data?.friendId, 128);
  await endLiveBlocksBetween(uid, other, "withdrawn");
  await friendshipRef(uid, other).delete();
  return { ok: true };
}));

export const setMuted = onCall((req) => guard(async () => {
  const uid = uidOf(req);
  const other = str(req.data?.friendId, 128);
  const ref = friendshipRef(uid, other);
  if (!(await ref.get()).exists) throw new RuleError("not-found", "Not friends.");
  await ref.update({ [`muted.${uid}`]: req.data?.muted === true });
  return { ok: true };
}));

export const reportUser = onCall(async (req) => {
  const uid = uidOf(req);
  await db.collection("reports").add({
    reporter: uid, reported: str(req.data?.userId, 128), reason: str(req.data?.reason, 100), at: Timestamp.now(),
  });
  return { ok: true };
});

// ---------- blocks ----------

export const sendBlock = onCall((req) => guard(async () => {
  const uid = uidOf(req);
  const toId = str(req.data?.toId, 128);
  const groupId = typeof req.data?.groupId === "string" ? req.data.groupId : undefined;
  const untilUnlocked = req.data?.untilUnlocked === true;
  const minutes = typeof req.data?.minutes === "number" ? req.data.minutes : undefined;
  const message = typeof req.data?.message === "string" && req.data.message.trim() ? req.data.message.trim() : undefined;

  const blockRef = db.collection("blocks").doc();
  const now = Date.now();
  await db.runTransaction(async (tx) => {
    const fRef = friendshipRef(uid, toId);
    const reads: Promise<FirebaseFirestore.DocumentSnapshot>[] = [tx.get(fRef), tx.get(db.collection("users").doc(toId))];
    if (groupId) reads.push(tx.get(db.collection("groups").doc(groupId)));
    const [fs, target, gs] = await Promise.all(reads);
    const f = fs.data() as Friendship | undefined;
    const g = gs?.data() as Group | undefined;
    const t = target.data();
    const active = t?.activeBlock as { expiresAt: Timestamp } | undefined;
    const related = groupId ? !!g && g.members.includes(uid) && g.members.includes(toId) : f?.status === "accepted";
    const allowed = groupId ? (g?.allow?.[toId] ?? []).includes(uid) : mayLockMe(f, toId);
    const { expiresInMs } = validateSend({
      senderId: uid, targetId: toId, areFriendsOrGroupmates: related, isAllowed: allowed,
      minutes, untilUnlocked, message,
      targetHasLiveBlock: !!active && active.expiresAt.toMillis() > now,
      targetAcceptsBlocks: !!t && t.blockingEnabled !== false && !f?.muted?.[toId],
    });
    const expiresAt = Timestamp.fromMillis(now + expiresInMs);
    tx.set(blockRef, {
      members: [uid, toId], fromId: uid, toId, groupId: groupId ?? null,
      duration: untilUnlocked ? { kind: "untilUnlocked" } : { kind: "minutes", minutes },
      startedAt: Timestamp.fromMillis(now), expiresAt, message: message ?? null, status: "active",
    });
    tx.update(db.collection("users").doc(toId), { activeBlock: { id: blockRef.id, fromId: uid, expiresAt } });
  });

  const name = await nameOf(uid);
  await notify(toId, `${name} locked you`,
    untilUnlocked ? "Until they unlock it." : `${minutes} min.${message ? " “" + message + "”" : ""}`,
    { type: "block", blockId: blockRef.id, fromId: uid, fromName: name, message: message ?? "", groupId: groupId ?? "",
      expiresAt: String(now + (untilUnlocked ? 12 * 3600_000 : minutes! * 60_000)) },
    { fromId: uid });
  return { blockId: blockRef.id };
}));

export const endBlock = onCall((req) => guard(async () => {
  const uid = uidOf(req);
  const ref = db.collection("blocks").doc(str(req.data?.blockId, 128));
  let toId = "";
  await db.runTransaction(async (tx) => {
    const b = (await tx.get(ref)).data();
    if (!b || b.fromId !== uid) throw new RuleError("permission-denied", "Only the one who locked can unlock.");
    if (b.status !== "active") return;
    toId = b.toId;
    endBlockTx(tx, ref, b.toId, "unlockedBySender");
  });
  if (toId) await notify(toId, "Unlocked", `${await nameOf(uid)} unlocked you.`, { type: "unblock", blockId: ref.id, fromId: uid });
  return { ok: true };
}));

export const emergencyUnblock = onCall((req) => guard(async () => {
  const uid = uidOf(req);
  const ref = db.collection("blocks").doc(str(req.data?.blockId, 128));
  const userRef = db.collection("users").doc(uid);
  let fromId = "";
  await db.runTransaction(async (tx) => {
    const [bs, us] = await Promise.all([tx.get(ref), tx.get(userRef)]);
    const b = bs.data(); const u = us.data();
    if (!b || b.toId !== uid) throw new RuleError("permission-denied", "That's not your lock.");
    if (b.status !== "active") return;
    const today = dayKey(new Date(), u?.timeZone ?? "UTC");
    const used = u?.emergency?.day === today ? (u.emergency.count as number) : 0;
    validateEmergency(used);
    tx.update(userRef, { emergency: { day: today, count: used + 1 } });
    endBlockTx(tx, ref, uid, "emergency");
    fromId = b.fromId;
  });
  if (fromId) {
    await addActivity("emergencyUnblock", uid, fromId);
    await notify(fromId, "Emergency unblock", `${await nameOf(uid)} used an emergency unblock.`, { type: "activity" });
  }
  return { ok: true };
}));

export const setBlockingEnabled = onCall((req) => guard(async () => {
  const uid = uidOf(req);
  const on = req.data?.on === true;
  await db.collection("users").doc(uid).update({ blockingEnabled: on });
  if (!on) {
    const live = await db.collection("blocks").where("toId", "==", uid).where("status", "==", "active").get();
    for (const d of live.docs) {
      const b = d.data();
      await db.runTransaction(async (tx) => {
        if ((await tx.get(d.ref)).data()?.status === "active") endBlockTx(tx, d.ref, uid, "turnedOff");
      });
    }
  }
  // Tell everyone who may lock me, either way, so nobody is surprised.
  const name = await nameOf(uid);
  for (const other of await whoMayLock(uid)) {
    await addActivity(on ? "blockingTurnedOn" : "blockingTurnedOff", uid, other);
    await notify(other, on ? "Blocking is back on" : "Blocking is off", `${name} turned blocking ${on ? "back on" : "off"}.`, { type: "activity" });
  }
  return { ok: true };
}));

export const reportRevoked = onCall(async (req) => {
  const uid = uidOf(req);
  const name = await nameOf(uid);
  for (const other of await whoMayLock(uid)) {
    await addActivity("screenTimeRevoked", uid, other);
    await notify(other, "Screen Time looks off", `${name}'s Screen Time access looks switched off.`, { type: "activity" });
  }
  return { ok: true };
});

// ---------- permission ("they may lock me") ----------

export const setPermission = onCall((req) => guard(async () => {
  const uid = uidOf(req);
  const other = str(req.data?.friendId, 128);
  const allow = req.data?.allow === true;
  const ref = friendshipRef(uid, other);
  await db.runTransaction(async (tx) => {
    const f = (await tx.get(ref)).data() as Friendship | undefined;
    if (!f || f.status !== "accepted") throw new RuleError("permission-denied", "You two aren't friends yet.");
    if (allow && req.data?.choseApps !== true) throw new RuleError("invalid-argument", "Pick at least one app first.");
    tx.update(ref, { [`allow.${uid}`]: { agreed: allow, choseApps: allow } });
  });
  const name = await nameOf(uid);
  if (allow) {
    await notify(other, "You can lock them", `${name} said you can lock them.`, { type: "permission" });
  } else {
    // Taking it back ends any lock they have on me, right now, and tells them.
    const live = await db.collection("blocks").where("toId", "==", uid).where("fromId", "==", other).where("status", "==", "active").get();
    for (const d of live.docs) {
      if (d.data().groupId) continue;   // group locks are governed by the group's own setting
      await db.runTransaction(async (tx) => {
        if ((await tx.get(d.ref)).data()?.status === "active") endBlockTx(tx, d.ref, uid, "withdrawn");
      });
    }
    await addActivity("withdrew", uid, other);
    await notify(other, "Permission taken back", `${name} took back permission to lock them.`, { type: "activity" });
  }
  return { ok: true };
}));

// ---------- groups ----------

export const createGroup = onCall((req) => guard(async () => {
  const uid = uidOf(req);
  const name = str(req.data?.name, GROUP_NAME_MAX).trim();
  const invite: string[] = Array.isArray(req.data?.inviteIds) ? req.data.inviteIds.filter((x: unknown) => typeof x === "string") : [];
  if (invite.length + 1 > GROUP_MAX_MEMBERS) throw new RuleError("invalid-argument", "That's too many people.");
  for (const id of invite) {
    const f = (await friendshipRef(uid, id).get()).data() as Friendship | undefined;
    if (f?.status !== "accepted") throw new RuleError("permission-denied", "You can only add friends.");
  }
  const ref = db.collection("groups").doc();
  await ref.set({ name, createdBy: uid, members: [uid], invited: invite, involved: [uid, ...invite], allow: {}, choseApps: {}, createdAt: Timestamp.now() });
  const who = await nameOf(uid);
  for (const id of invite) await notify(id, "Group invite", `${who} asked you to join ${name}.`, { type: "groupInvite", groupId: ref.id });
  return { groupId: ref.id };
}));

export const respondGroupInvite = onCall((req) => guard(async () => {
  const uid = uidOf(req);
  const ref = db.collection("groups").doc(str(req.data?.groupId, 128));
  await db.runTransaction(async (tx) => {
    const g = (await tx.get(ref)).data() as Group | undefined;
    if (!g || !g.invited.includes(uid)) throw new RuleError("not-found", "No invite.");
    const invited = g.invited.filter((m) => m !== uid);
    if (req.data?.accept === true) {
      if (g.members.length >= GROUP_MAX_MEMBERS) throw new RuleError("failed-precondition", "That group is full.");
      tx.update(ref, { invited, members: [...g.members, uid], involved: [...g.members, uid, ...invited] });
    } else tx.update(ref, { invited, involved: [...g.members, ...invited] });
  });
  return { ok: true };
}));

export const leaveGroup = onCall((req) => guard(async () => {
  const uid = uidOf(req);
  const ref = db.collection("groups").doc(str(req.data?.groupId, 128));
  const live = await db.collection("blocks").where("groupId", "==", ref.id).where("status", "==", "active").get();
  for (const d of live.docs) {
    const b = d.data();
    if (b.fromId !== uid && b.toId !== uid) continue;
    await db.runTransaction(async (tx) => {
      if ((await tx.get(d.ref)).data()?.status === "active") endBlockTx(tx, d.ref, b.toId, "withdrawn");
    });
  }
  await db.runTransaction(async (tx) => {
    const g = (await tx.get(ref)).data() as Group | undefined;
    if (!g) return;
    const members = g.members.filter((m) => m !== uid);
    if (members.length === 0) { tx.delete(ref); return; }
    const allow: Record<string, string[]> = {};
    for (const [k, v] of Object.entries(g.allow ?? {})) if (k !== uid) allow[k] = v.filter((m) => m !== uid);
    tx.update(ref, { members, invited: g.invited.filter((m) => m !== uid), involved: [...members, ...g.invited.filter((m) => m !== uid)], allow });
  });
  return { ok: true };
}));

export const setGroupPermission = onCall((req) => guard(async () => {
  const uid = uidOf(req);
  const memberId = str(req.data?.memberId, 128);
  const allow = req.data?.allow === true;
  const ref = db.collection("groups").doc(str(req.data?.groupId, 128));
  if (allow && req.data?.choseApps !== true) throw new RuleError("invalid-argument", "Pick at least one app first.");
  await db.runTransaction(async (tx) => {
    const g = (await tx.get(ref)).data() as Group | undefined;
    if (!g || !g.members.includes(uid) || !g.members.includes(memberId) || memberId === uid) throw new RuleError("permission-denied", "Not in this group.");
    const cur = new Set(g.allow?.[uid] ?? []);
    if (allow) cur.add(memberId); else cur.delete(memberId);
    tx.update(ref, { [`allow.${uid}`]: [...cur], [`choseApps.${uid}`]: allow ? true : (g.choseApps?.[uid] ?? false) });
  });
  const name = await nameOf(uid);
  if (allow) await notify(memberId, "You can lock them", `${name} said you can lock them in the group.`, { type: "permission" });
  else {
    const live = await db.collection("blocks").where("toId", "==", uid).where("fromId", "==", memberId).where("groupId", "==", ref.id).where("status", "==", "active").get();
    for (const d of live.docs) {
      await db.runTransaction(async (tx) => {
        if ((await tx.get(d.ref)).data()?.status === "active") endBlockTx(tx, d.ref, uid, "withdrawn");
      });
    }
    await addActivity("withdrew", uid, memberId);
    await notify(memberId, "Permission taken back", `${name} took back permission to lock them.`, { type: "activity" });
  }
  return { ok: true };
}));

export const requestUnblock = onCall((req) => guard(async () => {
  const uid = uidOf(req);
  const blockRef = db.collection("blocks").doc(str(req.data?.blockId, 128));
  const ask = req.data?.ask as { kind?: string; minutes?: number } | undefined;
  if (!ask || (ask.kind === "minutes" ? !ALLOWED_MINUTES.includes(ask.minutes ?? -1) : ask.kind !== "indefinitely"))
    throw new RuleError("invalid-argument", "Bad request.");
  const reqRef = db.collection("unblockRequests").doc();
  let fromId = "";
  await db.runTransaction(async (tx) => {
    const b = (await tx.get(blockRef)).data();
    if (!b || b.toId !== uid || b.status !== "active") throw new RuleError("permission-denied", "Nothing to ask about.");
    const open = await tx.get(db.collection("unblockRequests").where("members", "array-contains", uid).where("blockId", "==", blockRef.id).where("status", "==", "pending"));
    if (!open.empty) return;
    fromId = b.fromId;
    tx.set(reqRef, { members: [uid, b.fromId], blockId: blockRef.id, fromId: uid, toId: b.fromId, ask, status: "pending", createdAt: Timestamp.now() });
  });
  if (fromId) await notify(fromId, "Wants out", `${await nameOf(uid)} asked you to unlock.`, { type: "unblockRequest", requestId: reqRef.id });
  return { ok: true };
}));

export const respondUnblock = onCall((req) => guard(async () => {
  const uid = uidOf(req);
  const rRef = db.collection("unblockRequests").doc(str(req.data?.requestId, 128));
  const approve = req.data?.approve === true;
  let asker = ""; let paused = 0;
  await db.runTransaction(async (tx) => {
    const r = (await tx.get(rRef)).data();
    if (!r || r.toId !== uid || r.status !== "pending") throw new RuleError("not-found", "No request.");
    const bRef = db.collection("blocks").doc(r.blockId);
    const b = (await tx.get(bRef)).data();
    asker = r.fromId;
    tx.update(rRef, { status: approve ? "approved" : "declined" });
    if (approve && b && b.status === "active") {
      if (r.ask.kind === "indefinitely") endBlockTx(tx, bRef, b.toId, "requestApproved");
      else { paused = r.ask.minutes; tx.update(bRef, { pausedUntil: Timestamp.fromMillis(Date.now() + paused * 60_000) }); }
    }
  });
  const name = await nameOf(uid);
  await notify(asker, approve ? "Unlocked" : "Not now", approve ? `${name} said yes.` : `${name} said not now.`, { type: "unblockAnswer" });
  return { ok: true };
}));
