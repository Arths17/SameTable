import { test } from "node:test";
import assert from "node:assert/strict";
import { validateSend, validateEmergency, cleanUsername, dayKey, RuleError } from "./rules";

const base = { senderId: "a", targetId: "b", areFriendsOrGroupmates: true, isAllowed: true, minutes: 30,
  targetHasLiveBlock: false, targetAcceptsBlocks: true };

test("30 min between friends is fine", () => assert.equal(validateSend(base).expiresInMs, 30 * 60_000));
test("45 min is rejected", () => assert.throws(() => validateSend({ ...base, minutes: 45 }), RuleError));
test("120 min rejected", () => assert.throws(() => validateSend({ ...base, minutes: 120 }), RuleError));
test("non-friends can't block", () => assert.throws(() => validateSend({ ...base, areFriendsOrGroupmates: false }), /friends/));
test("nothing without the target's yes", () => {
  assert.throws(() => validateSend({ ...base, isAllowed: false }), /said you can/);
  assert.throws(() => validateSend({ ...base, isAllowed: false, minutes: undefined, untilUnlocked: true }), /said you can/);
});
test("until-unlocked expires in 12h", () =>
  assert.equal(validateSend({ ...base, minutes: undefined, untilUnlocked: true }).expiresInMs, 12 * 3600_000));
test("one active block per person", () => assert.throws(() => validateSend({ ...base, targetHasLiveBlock: true }), /already/));
test("blocking turned off", () => assert.throws(() => validateSend({ ...base, targetAcceptsBlocks: false }), /not taking/));
test("message cap", () => assert.throws(() => validateSend({ ...base, message: "x".repeat(81) }), /under/));
test("2 emergencies a day", () => { validateEmergency(1); assert.throws(() => validateEmergency(2), RuleError); });
test("usernames", () => { assert.equal(cleanUsername(" Maya_J "), "maya_j"); assert.equal(cleanUsername("a"), null); });
test("day key respects time zone", () => {
  const t = new Date("2026-12-06T02:00:00Z");
  assert.equal(dayKey(t, "America/Los_Angeles"), "2026-12-05");
  assert.equal(dayKey(t, "UTC"), "2026-12-06");
});
