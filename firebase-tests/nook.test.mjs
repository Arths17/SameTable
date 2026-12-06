import { test, before, after, beforeEach } from 'node:test';
import { readFileSync } from 'node:fs';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { doc, getDoc, setDoc, updateDoc, deleteDoc, writeBatch, runTransaction, serverTimestamp, Timestamp } from 'firebase/firestore';
let env;
const G = 'groups/crew', C = `${G}/commitments/read`, R = `${G}/nook/main`;
const as = uid => env.authenticatedContext(uid).firestore();
const day = () => Math.floor(Date.now() / 86400000);
const style = (extra = {}) => ({ theme: 'library', accessory: 'none', rug: false, fern: false, bookshelf: false, window: false, pennant: false, ...extra });
const room = (extra = {}) => ({ keptPromises: 0, legacyDays: 0, legacyUserID: '', lastAwardID: '', style: style(), updatedAt: serverTimestamp(), ...extra });
before(async () => { env = await initializeTestEnvironment({ projectId: 'demo-offlimits-rulestest', firestore: { rules: readFileSync('../firestore.rules', 'utf8'), host: '127.0.0.1', port: 8180 } }); });
after(() => env.cleanup());
beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async c => {
    await setDoc(doc(c.firestore(), G), { name: 'Crew', createdBy: 'alice', members: ['alice', 'bob'], invited: [], createdAt: Timestamp.now() });
  });
  await setDoc(doc(as('alice'), C), { title: 'Read together', activity: 'Reading', cadence: 'Every day', target: 1, ownerID: 'alice', audience: ['alice', 'bob'], archived: false, createdAt: serverTimestamp() });
  await setDoc(doc(as('bob'), `${C}/participants/bob`), { userID: 'bob', joinedAt: serverTimestamp() });
});
async function contribute(db, source, at = Date.now()) {
  const p = Math.floor(at / 86400000), id = `bob_${source}`, awardID = `read_bob_${p}`;
  const entryRef = doc(db, `${C}/entries/${id}`), periodRef = doc(db, `${C}/periods/bob_${p}`), awardRef = doc(db, `${G}/roomAwards/${awardID}`), roomRef = doc(db, R);
  await runTransaction(db, async tx => {
    if ((await tx.get(entryRef)).exists()) return;
    const old = (await tx.get(periodRef)).data() ?? { done: 0, partly: 0, notToday: 0 };
    const promise = (await tx.get(doc(db, C))).data();
    const hasAward = (await tx.get(awardRef)).exists();
    let next;
    if (old.done + 1 >= promise.target && !hasAward) {
      const previous = (await tx.get(roomRef)).data();
      next = room({ ...(previous ?? {}), keptPromises: (previous?.keptPromises ?? 0) + 1, lastAwardID: awardID, updatedAt: serverTimestamp() });
      if (next.keptPromises === 1) next.style = style({ ...(previous?.style ?? {}), rug: true });
    }
    tx.set(entryRef, { userID: 'bob', sourceID: source, outcome: 'done', occurredAt: Timestamp.fromMillis(at), period: p, minutes: 25, at: serverTimestamp() });
    tx.set(periodRef, { userID: 'bob', period: p, done: old.done + 1, partly: old.partly, notToday: old.notToday, lastEntryID: id });
    if (next) {
      tx.set(awardRef, { userID: 'bob', commitmentID: 'read', period: p, at: serverTimestamp() });
      tx.set(roomRef, next);
    }
  });
}
test('nook: private group members can arrange a basic room; outsiders cannot read or write', async () => {
  await assertSucceeds(setDoc(doc(as('alice'), R), room()));
  await assertSucceeds(getDoc(doc(as('bob'), R)));
  await assertFails(getDoc(doc(as('carol'), R)));
  await assertFails(setDoc(doc(as('carol'), R), room()));
  await assertFails(setDoc(doc(as('bob'), `${G}/nook/other`), room()));
  await assertFails(deleteDoc(doc(as('alice'), R)));
});
test('nook: a real kept promise atomically advances the permanent room once', async () => {
  await assertSucceeds(contribute(as('bob'), 'first'));
  if ((await getDoc(doc(as('bob'), R))).data().keptPromises !== 1) throw new Error('Missing kept-promise award');
  await contribute(as('bob'), 'first');
  await contribute(as('bob'), 'another-goal');
  if ((await getDoc(doc(as('bob'), R))).data().keptPromises !== 1) throw new Error('Same promise period awarded twice');
  await contribute(as('bob'), 'yesterday', Date.now() - 86400000);
  if ((await getDoc(doc(as('bob'), R))).data().keptPromises !== 2) throw new Error('Offline prior-period award lost');
});
test('nook: forged counters, awards without proof and counter decreases are refused', async () => {
  await assertFails(setDoc(doc(as('bob'), R), room({ keptPromises: 30, style: style({ pennant: true }) })));
  const db = as('bob');
  const award = doc(db, `${G}/roomAwards/read_bob_${day()}`);
  const batch = writeBatch(db);
  batch.set(award, { userID: 'bob', commitmentID: 'read', period: day(), at: serverTimestamp() });
  batch.set(doc(db, R), room({ keptPromises: 1, lastAwardID: `read_bob_${day()}` }));
  await assertFails(batch.commit());
  await contribute(as('bob'), 'earned');
  await assertFails(updateDoc(doc(as('bob'), R), { keptPromises: 0, updatedAt: serverTimestamp() }));
  await assertFails(updateDoc(doc(as('bob'), R), { premium: true, updatedAt: serverTimestamp() }));
  await assertFails(deleteDoc(award));
});
test('nook: reward gating is enforced by rules, not client-selected style fields', async () => {
  await assertFails(setDoc(doc(as('alice'), R), room({ style: style({ rug: true }) })));
  await assertFails(setDoc(doc(as('alice'), R), room({ style: style({ theme: 'garden' }) })));
  await contribute(as('bob'), 'earned');
  await assertSucceeds(updateDoc(doc(as('alice'), R), { style: style({ rug: true }), updatedAt: serverTimestamp() }));
  await assertFails(updateDoc(doc(as('alice'), R), { style: style({ fern: true }), updatedAt: serverTimestamp() }));
  await assertFails(updateDoc(doc(as('alice'), R), { style: style({ accessory: 'flower' }), updatedAt: serverTimestamp() }));
});
test('nook: archived promises, quiet days and removed entries never remove earned decoration', async () => {
  await contribute(as('bob'), 'earned');
  await updateDoc(doc(as('alice'), C), { archived: true });
  await deleteDoc(doc(as('bob'), `${C}/entries/bob_earned`));
  await deleteDoc(doc(as('bob'), `${C}/periods/bob_${day()}`));
  if ((await getDoc(doc(as('alice'), R))).data().keptPromises !== 1) throw new Error('Earned room progress decayed');
  await updateDoc(doc(as('alice'), C), { archived: false });
  await contribute(as('bob'), 'after-history-removal');
  if ((await getDoc(doc(as('alice'), R))).data().keptPromises !== 1) throw new Error('Deleted history bypassed award replay protection');
});
test('nook: earlier study achievements need a real current-member streak proof and never decrease', async () => {
  await assertFails(setDoc(doc(as('alice'), R), room({ legacyDays: 30, legacyUserID: 'alice', style: style({ window: true }) })));
  await env.withSecurityRulesDisabled(async c => {
    await setDoc(doc(c.firestore(), `${G}/streaks/alice`), { days: 30, lastDay: day() - 30, weekNo: 0, weekMinutes: 0, lastSessionId: 'old' });
    await setDoc(doc(c.firestore(), `${G}/streaks/carol`), { days: 99 });
  });
  await assertFails(setDoc(doc(as('alice'), R), room({ legacyDays: 99, legacyUserID: 'carol' })));
  await assertSucceeds(setDoc(doc(as('bob'), R), room({ legacyDays: 30, legacyUserID: 'alice', style: style({ window: true, bookshelf: true }) })));
  await assertFails(updateDoc(doc(as('bob'), R), { legacyDays: 0, legacyUserID: '', updatedAt: serverTimestamp() }));
  await assertSucceeds(updateDoc(doc(as('bob'), R), { style: style({ theme: 'garden', accessory: 'glasses', rug: true }), updatedAt: serverTimestamp() }));
});
test('nook: another member cannot claim an award in someone else’s name', async () => {
  await contribute(as('bob'), 'earned');
  await assertFails(getDoc(doc(as('alice'), `${G}/roomAwards/read_bob_${day()}`)));
  await assertFails(updateDoc(doc(as('bob'), `${G}/roomAwards/read_bob_${day()}`), { period: day() + 1 }));
  await assertFails(updateDoc(doc(as('bob'), G), { members: ['bob'] }));
  await assertSucceeds(updateDoc(doc(as('bob'), G), { members: ['alice'] }));
  await assertFails(updateDoc(doc(as('bob'), R), { style: style(), updatedAt: serverTimestamp() }));
});
