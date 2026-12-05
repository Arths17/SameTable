// Same numbers and checks as BestieLock/Domain/BlockRules.swift (the Offlimits app). Change both together.
export const ALLOWED_MINUTES = [15, 30, 60];
export const UNTIL_UNLOCKED_HOURS = 12;
export const EMERGENCY_PER_DAY = 2;
export const MESSAGE_MAX = 80;

export class RuleError extends Error {
  constructor(public code: "failed-precondition" | "invalid-argument" | "permission-denied" | "not-found" | "already-exists", message: string) {
    super(message);
  }
}

export const GROUP_NAME_MAX = 30;
export const GROUP_MAX_MEMBERS = 12;

export interface SendCheck {
  senderId: string; targetId: string;
  areFriendsOrGroupmates: boolean;
  /** The target said the sender may lock them (directly, or inside the group used). */
  isAllowed: boolean;
  minutes?: number; untilUnlocked?: boolean; message?: string;
  targetHasLiveBlock: boolean; targetAcceptsBlocks: boolean;
}

export function validateSend(c: SendCheck): { expiresInMs: number } {
  if (c.senderId === c.targetId) throw new RuleError("invalid-argument", "You can't lock yourself here.");
  if (!c.areFriendsOrGroupmates) throw new RuleError("permission-denied", "You two aren't friends yet.");
  if (!c.isAllowed) throw new RuleError("permission-denied", "They haven't said you can lock them.");
  let expiresInMs: number;
  if (c.untilUnlocked) {
    expiresInMs = UNTIL_UNLOCKED_HOURS * 3600_000;
  } else {
    if (c.minutes === undefined || !ALLOWED_MINUTES.includes(c.minutes)) throw new RuleError("invalid-argument", "Pick 15, 30 or 60 minutes.");
    expiresInMs = c.minutes * 60_000;
  }
  if (c.message !== undefined && c.message.length > MESSAGE_MAX) throw new RuleError("invalid-argument", `Keep it under ${MESSAGE_MAX} characters.`);
  if (!c.targetAcceptsBlocks) throw new RuleError("failed-precondition", "They're not taking locks right now.");
  if (c.targetHasLiveBlock) throw new RuleError("failed-precondition", "They're already locked.");
  return { expiresInMs };
}

export function validateEmergency(usedToday: number): void {
  if (usedToday >= EMERGENCY_PER_DAY) throw new RuleError("failed-precondition", `That's your ${EMERGENCY_PER_DAY} for today.`);
}

export function dayKey(now: Date, timeZone: string): string {
  try { return new Intl.DateTimeFormat("en-CA", { timeZone }).format(now); }
  catch { return new Intl.DateTimeFormat("en-CA", { timeZone: "UTC" }).format(now); }
}

export function cleanUsername(raw: string): string | null {
  const u = raw.trim().toLowerCase();
  return /^[a-z0-9_.]{3,20}$/.test(u) ? u : null;
}

export function pairId(a: string, b: string): string { return [a, b].sort().join("_"); }
