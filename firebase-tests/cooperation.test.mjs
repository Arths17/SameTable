import { test, before, after, beforeEach } from 'node:test';
import { readFileSync } from 'node:fs';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { doc, getDoc, getDocs, collection, query, where, orderBy, documentId, limit, startAfter, setDoc, updateDoc, deleteDoc, writeBatch, runTransaction, serverTimestamp, Timestamp } from 'firebase/firestore';
let env;
const G = 'groups/crew', C = `${G}/commitments/read`;
const as = uid => env.authenticatedContext(uid).firestore();
const period = (at, cadence = 'Every day') => cadence === 'One commitment' ? 0 : cadence === 'Every day' ? Math.floor(at / 86400000) : Math.floor((Math.floor(at / 86400000) + 3) / 7);
before(async () => {
  env = await initializeTestEnvironment({ projectId: 'demo-offlimits-rulestest', firestore: { rules: readFileSync('../firestore.rules', 'utf8'), host: '127.0.0.1', port: 8180 } });
});
after(() => env.cleanup());
beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async c => {
    await setDoc(doc(c.firestore(), G), { name: 'Crew', createdBy: 'alice', members: ['alice', 'bob', 'carol'], invited: ['dave'], createdAt: Timestamp.now() });
  });
});
const promise = (db, changes = {}) => setDoc(doc(db, C), { title: 'Read a chapter', activity: 'Reading', cadence: 'Every day', target: 1, ownerID: 'alice', audience: ['alice', 'bob'], archived: false, createdAt: serverTimestamp(), ...changes });
const join = (db, uid) => setDoc(doc(db, `${C}/participants/${uid}`), { userID: uid, joinedAt: serverTimestamp() });
function entryBatch(db, { user = 'bob', source = 'one', at = Date.now(), cadence = 'Every day', outcome = 'done', minutes = 25, n = 0, changes = {} } = {}) {
  const p = period(at, cadence), id = `${user}_${source}`, b = writeBatch(db);
  b.set(doc(db, `${C}/entries/${id}`), { userID: user, sourceID: source, outcome, occurredAt: Timestamp.fromMillis(at), period: p, minutes, at: serverTimestamp(), ...changes });
  b.set(doc(db, `${C}/periods/${user}_${p}`), { userID: user, period: p, done: n + (outcome === 'done' ? 1 : 0), partly: outcome === 'partly' ? 1 : 0, notToday: outcome === 'no' ? 1 : 0, lastEntryID: id });
  return b;
}
async function contribution(db, source = 'session', at = Date.now()) {
  const p = period(at), item = doc(db, `${C}/entries/bob_${source}`), total = doc(db, `${C}/periods/bob_${p}`);
  await runTransaction(db, async tx => {
    if ((await tx.get(item)).exists()) return;
    const old = (await tx.get(total)).data() ?? { done: 0, partly: 0, notToday: 0 };
    tx.set(item, { userID: 'bob', sourceID: source, outcome: 'done', occurredAt: Timestamp.fromMillis(at), period: p, minutes: 25, at: serverTimestamp() });
    tx.set(total, { userID: 'bob', period: p, done: old.done + 1, partly: old.partly, notToday: old.notToday, lastEntryID: `bob_${source}` });
  });
}
async function ready(changes = {}) { await promise(as('alice'), changes); await join(as('bob'), 'bob'); }

test('shared promise: only members create, audience is explicit, unique and within the table', async () => {
  await assertFails(promise(as('dave'), { ownerID: 'dave', audience: ['dave'] }));
  await assertFails(promise(as('alice'), { audience: ['alice', 'dave'] }));
  await assertFails(promise(as('alice'), { audience: ['alice', 'bob', 'bob'] }));
  await assertFails(promise(as('alice'), { audience: ['bob'] }));
  await assertFails(promise(as('bob')));
  await assertSucceeds(promise(as('alice')));
});
test('shared promise: validate lengths, cadence, targets, server time and extra authorization fields', async () => {
  for (const changes of [{ title: '' }, { title: 'x'.repeat(81) }, { target: 0 }, { target: 8 }, { target: 1.5 }, { cadence: 'hourly' }, { premium: true }, { createdAt: Timestamp.fromMillis(1) }]) {
    await assertFails(promise(as('alice'), changes));
  }
});
test('visibility: non-audience table members and invitees cannot read or list promises', async () => {
  await ready();
  await assertSucceeds(getDoc(doc(as('bob'), C)));
  await assertSucceeds(getDoc(doc(as('alice'), `${G}/commitments/new-id`)));
  await assertFails(getDoc(doc(as('carol'), C)));
  await assertFails(getDoc(doc(as('dave'), C)));
  await assertFails(getDocs(collection(as('bob'), `${G}/commitments`)));
  await assertSucceeds(getDocs(query(collection(as('bob'), `${G}/commitments`), where('audience', 'array-contains', 'bob'), orderBy(documentId()), limit(21))));
  await assertSucceeds(getDocs(query(collection(as('bob'), `${G}/commitments`), where('audience', 'array-contains', 'bob'), orderBy(documentId()), startAfter('read'), limit(21))));
  await assertFails(getDocs(query(collection(as('carol'), `${G}/commitments`), where('audience', 'array-contains', 'bob'))));
});
test('privacy changes: creator controls audience and archiving; shrinking revokes history access', async () => {
  await ready(); await contribution(as('bob'));
  await assertFails(updateDoc(doc(as('bob'), C), { audience: ['bob'] }));
  await assertFails(updateDoc(doc(as('alice'), C), { target: 7 }));
  await assertFails(updateDoc(doc(as('alice'), C), { ownerID: 'bob' }));
  await assertSucceeds(updateDoc(doc(as('alice'), C), { audience: ['alice'] }));
  await assertFails(updateDoc(doc(as('alice'), C), { audience: ['alice', 'bob'] })); // no surprise audience expansion
  await assertFails(getDoc(doc(as('bob'), `${C}/entries/bob_session`)));
  await assertFails(getDocs(collection(as('bob'), `${C}/periods`)));
  await assertFails(contribution(as('bob'), 'after-removal'));
  await assertSucceeds(getDoc(doc(as('alice'), `${C}/entries/bob_session`)));
});
test('participation: explicitly opt in as yourself; no enrollment or check-ins on another person’s behalf', async () => {
  await promise(as('alice'));
  await assertFails(entryBatch(as('bob')).commit());
  await assertFails(join(as('alice'), 'bob'));
  await assertFails(join(as('carol'), 'carol'));
  await assertSucceeds(join(as('bob'), 'bob'));
  await assertFails(entryBatch(as('alice')).commit());
  await assertSucceeds(entryBatch(as('bob')).commit());
});
test('atomic accounting: no entry without totals, no forged counters, no replay increments', async () => {
  await ready();
  const p = period(Date.now());
  await assertFails(setDoc(doc(as('bob'), `${C}/periods/bob_${p}`), { userID: 'bob', period: p, done: 99, partly: 0, notToday: 0, lastEntryID: 'fake' }));
  await assertFails(entryBatch(as('bob'), { n: 99 }).commit());
  await assertSucceeds(entryBatch(as('bob')).commit());
  await assertFails(entryBatch(as('bob'), { n: 1 }).commit());
  await assertFails(updateDoc(doc(as('bob'), `${C}/entries/bob_one`), { outcome: 'no' }));
  await assertFails(updateDoc(doc(as('bob'), `${C}/periods/bob_${p}`), { done: 20 }));
});
test('offline replay: same source is idempotent after reconnect and concurrent retries', async () => {
  await ready();
  // A conflicting optimistic mobile transaction may be denied before SDK retry.
  // Replay the persisted intent after either transport result; never increment twice.
  await Promise.allSettled([contribution(as('bob'), 'offline'), contribution(as('bob'), 'offline')]);
  await contribution(as('bob'), 'offline');
  const total = (await getDoc(doc(as('bob'), `${C}/periods/bob_${period(Date.now())}`))).data();
  if (total.done !== 1) throw new Error('Replayed completion counted twice');
  await Promise.allSettled([contribution(as('bob'), 'second'), contribution(as('bob'), 'third')]);
  await contribution(as('bob'), 'second');
  await contribution(as('bob'), 'third');
  if ((await getDoc(doc(as('bob'), `${C}/periods/bob_${period(Date.now())}`))).data().done !== 3) throw new Error('Concurrent contributions were lost');
});
test('offline history: up to 14 days, bounded minutes, correct UTC period; no future or forged periods', async () => {
  await ready();
  for (const params of [{ at: Date.now() + 86400000 }, { at: Date.now() - 15 * 86400000 }, { minutes: 241 }, { minutes: -1 }, { changes: { period: 0 } }, { outcome: 'pending' }]) {
    await assertFails(entryBatch(as('bob'), params).commit());
  }
  await assertSucceeds(entryBatch(as('bob'), { at: Date.now() - 7 * 86400000, source: 'offline-week' }).commit());
});
test('one-off and weekly promises use separate, consistent accounting periods', async () => {
  await ready({ cadence: 'One commitment' });
  await assertSucceeds(entryBatch(as('bob'), { cadence: 'One commitment' }).commit());
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(c => setDoc(doc(c.firestore(), G), { name: 'Crew', createdBy: 'alice', members: ['alice', 'bob'], invited: [], createdAt: Timestamp.now() }));
  await ready({ cadence: 'Every week' });
  await assertSucceeds(entryBatch(as('bob'), { cadence: 'Every week' }).commit());
});
test('archive and membership revocation stop future participation while preserving earned records', async () => {
  await ready(); await contribution(as('bob'));
  await updateDoc(doc(as('alice'), C), { archived: true });
  await assertFails(contribution(as('bob'), 'archived'));
  await assertSucceeds(getDoc(doc(as('bob'), `${C}/entries/bob_session`)));
  await updateDoc(doc(as('alice'), C), { archived: false });
  await assertSucceeds(updateDoc(doc(as('bob'), G), { members: ['alice', 'carol'] }));
  await assertFails(getDoc(doc(as('bob'), C)));
  await assertFails(contribution(as('bob'), 'left'));
  await assertSucceeds(deleteDoc(doc(as('bob'), `${C}/participants/bob`)));
  await assertSucceeds(deleteDoc(doc(as('bob'), `${C}/entries/bob_session`)));
});
