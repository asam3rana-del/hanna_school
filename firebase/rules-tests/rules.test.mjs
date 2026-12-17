import { readFile } from 'node:fs/promises';
import { after, before, test } from 'node:test';
import assert from 'node:assert/strict';
import {
  initializeTestEnvironment,
  assertFails,
  assertSucceeds,
} from '@firebase/rules-unit-testing';
import {
  deleteDoc,
  doc,
  getDoc,
  setDoc,
  updateDoc,
} from 'firebase/firestore';

const projectId = 'demo-hanna-school';
let env;

before(async () => {
  const rules = await readFile(new URL('../firestore.rules', import.meta.url), 'utf8');
  env = await initializeTestEnvironment({ projectId, firestore: { rules } });
  await env.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    await setDoc(doc(db, 'gym_members/owner-device'), { gym: 'SCH-A', owner: true, access: 'admin' });
    await setDoc(doc(db, 'gym_members/manager-device'), { gym: 'SCH-A', access: 'manager' });
    await setDoc(doc(db, 'gym_members/reception-device'), { gym: 'SCH-A', access: 'reception' });
    await setDoc(doc(db, 'gyms/SCH-A/students/student-1'), { id: 'student-1', name: 'Sample Student', deleted: 0 });
    await setDoc(doc(db, 'gyms/SCH-A/expenses/expense-1'), { id: 'expense-1', amount: 500, deleted: 0 });
    await setDoc(doc(db, 'gyms/SCH-A/payments/pay-1'), { id: 'pay-1', amount: 1500, kind: 'payment', deleted: 0 });
  });
});

after(async () => {
  if (env) await env.cleanup();
});

test('unapproved and unauthenticated devices cannot read school data', async () => {
  const unauth = env.unauthenticatedContext().firestore();
  const unapproved = env.authenticatedContext('unknown-device').firestore();
  await assertFails(getDoc(doc(unauth, 'gyms/SCH-A/students/student-1')));
  await assertFails(getDoc(doc(unapproved, 'gyms/SCH-A/students/student-1')));
});

test('reception can read students but not expenses', async () => {
  const db = env.authenticatedContext('reception-device').firestore();
  await assertSucceeds(getDoc(doc(db, 'gyms/SCH-A/students/student-1')));
  await assertFails(getDoc(doc(db, 'gyms/SCH-A/expenses/expense-1')));
});

test('reception may admit a student and receive fee, but not refund or change settings', async () => {
  const db = env.authenticatedContext('reception-device').firestore();
  await assertSucceeds(setDoc(doc(db, 'gyms/SCH-A/students/student-2'), { id: 'student-2', name: 'New Student', deleted: 0 }));
  await assertSucceeds(setDoc(doc(db, 'gyms/SCH-A/payments/pay-2'), { id: 'pay-2', amount: 1000, kind: 'payment', deleted: 0 }));
  await assertFails(setDoc(doc(db, 'gyms/SCH-A/payments/pay-3'), { id: 'pay-3', amount: -1000, kind: 'refund', deleted: 0 }));
  await assertFails(setDoc(doc(db, 'gyms/SCH-A/settings/gym_name'), { value: 'Changed' }));
  await assertFails(setDoc(doc(db, 'gyms/SCH-A/classes/class-x'), { id: 'class-x', name: 'X', monthly_fee: 1 }));
});

test('reception cannot edit or delete a payment', async () => {
  const db = env.authenticatedContext('reception-device').firestore();
  await assertFails(updateDoc(doc(db, 'gyms/SCH-A/payments/pay-1'), { amount: 1 }));
  await assertFails(deleteDoc(doc(db, 'gyms/SCH-A/payments/pay-1')));
});

test('manager cannot modify user accounts or settings', async () => {
  const db = env.authenticatedContext('manager-device').firestore();
  await assertFails(setDoc(doc(db, 'gyms/SCH-A/users/user-2'), { id: 'user-2', username: 'new-user' }));
  await assertFails(setDoc(doc(db, 'gyms/SCH-A/settings/gym_name'), { value: 'Changed' }));
  await assertSucceeds(setDoc(doc(db, 'gyms/SCH-A/classes/class-1'), { id: 'class-1', name: 'Class 1', monthly_fee: 2000 }));
});

test('owner can manage settings', async () => {
  const db = env.authenticatedContext('owner-device').firestore();
  await assertSucceeds(setDoc(doc(db, 'gyms/SCH-A/settings/gym_name'), { value: 'Hanna School' }));
});

test('reception defaults safely when access field is missing', async () => {
  await env.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), 'gym_members/legacy-device'), { gym: 'SCH-A' });
  });
  const db = env.authenticatedContext('legacy-device').firestore();
  await assertSucceeds(getDoc(doc(db, 'gyms/SCH-A/students/student-1')));
  await assertFails(getDoc(doc(db, 'gyms/SCH-A/expenses/expense-1')));
});

test('teacher device may mark attendance but not read salaries', async () => {
  const db = env.authenticatedContext('reception-device').firestore();
  await assertSucceeds(setDoc(doc(db, 'gyms/SCH-A/attendance/att-1'), { id: 'att-1', student_id: 'student-1', status: 'P', deleted: 0 }));
  await assertFails(getDoc(doc(db, 'gyms/SCH-A/salaries/sal-1')));
  await assertFails(setDoc(doc(db, 'gyms/SCH-A/salaries/sal-2'), { id: 'sal-2', net: 1000, deleted: 0 }));
});
