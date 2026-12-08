import { readFileSync } from 'node:fs';
import { after, afterEach, before, describe, it } from 'node:test';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  Timestamp,
  deleteDoc,
  doc,
  getDoc,
  serverTimestamp,
  setDoc,
  updateDoc,
} from 'firebase/firestore';

const PROJECT_ID = 'demo-dalana-app';
const RULES_PATH = new URL('../firestore.rules', import.meta.url);

let testEnv;

function authedDb(uid) {
  return testEnv.authenticatedContext(uid).firestore();
}

function unauthDb() {
  return testEnv.unauthenticatedContext().firestore();
}

function backupMetadata(overrides = {}) {
  return {
    ownerUid: 'userA',
    backupId: 'guest_local_copy_v1',
    sourceProfile: 'local',
    mode: 'copy',
    status: 'in_progress',
    schemaVersion: 3,
    startedAt: Timestamp.fromMillis(1_700_000_000_000),
    updatedAt: Timestamp.fromMillis(1_700_000_000_000),
    completedAt: null,
    selectedCounts: {
      categories: 1,
      checklists: 1,
      checklistItems: 1,
      templates: 1,
      templateItems: 1,
      dailyEntries: 1,
    },
    uploadedCounts: {
      categories: 0,
      checklists: 0,
      checklistItems: 0,
      templates: 0,
      templateItems: 0,
      dailyEntries: 0,
    },
    failedCounts: {
      categories: 0,
      checklists: 0,
      checklistItems: 0,
      templates: 0,
      templateItems: 0,
      dailyEntries: 0,
    },
    totalSelected: 6,
    totalUploaded: 0,
    totalFailed: 0,
    lastErrorCode: null,
    lastErrorMessage: null,
    ...overrides,
  };
}

function categoryDoc(overrides = {}) {
  return {
    ownerUid: 'userA',
    sourceProfile: 'local',
    sourceLocalId: 1,
    name: 'Pantry',
    nameNormalized: 'pantry',
    position: 0,
    createdAtLocal: '2026-04-12T10:00:00.000Z',
    updatedAtLocal: '2026-04-12T10:00:00.000Z',
    schemaVersion: 3,
    backupId: 'guest_local_copy_v1',
    backedUpAt: Timestamp.fromMillis(1_700_000_000_000),
    ...overrides,
  };
}

function checklistDoc(overrides = {}) {
  return {
    ownerUid: 'userA',
    sourceProfile: 'local',
    sourceLocalId: 11,
    name: 'Monday',
    weekday: 1,
    createdAtLocal: '2026-04-12T10:00:00.000Z',
    updatedAtLocal: '2026-04-12T10:00:00.000Z',
    schemaVersion: 3,
    backupId: 'guest_local_copy_v1',
    backedUpAt: Timestamp.fromMillis(1_700_000_000_000),
    ...overrides,
  };
}

function checklistItemDoc(overrides = {}) {
  return {
    ownerUid: 'userA',
    sourceProfile: 'local',
    sourceLocalId: 101,
    sourceChecklistLocalId: 11,
    checklistWeekday: 1,
    category: 'Pantry',
    name: 'Rice',
    position: 0,
    createdAtLocal: '2026-04-12T10:00:00.000Z',
    updatedAtLocal: '2026-04-12T10:00:00.000Z',
    schemaVersion: 3,
    backupId: 'guest_local_copy_v1',
    backedUpAt: Timestamp.fromMillis(1_700_000_000_000),
    ...overrides,
  };
}

function templateDoc(overrides = {}) {
  return {
    ownerUid: 'userA',
    sourceProfile: 'local',
    sourceLocalId: 21,
    name: 'Weekly basics',
    createdAtLocal: '2026-04-12T10:00:00.000Z',
    updatedAtLocal: '2026-04-12T10:00:00.000Z',
    schemaVersion: 3,
    backupId: 'guest_local_copy_v1',
    backedUpAt: Timestamp.fromMillis(1_700_000_000_000),
    ...overrides,
  };
}

function templateItemDoc(overrides = {}) {
  return {
    ownerUid: 'userA',
    sourceProfile: 'local',
    sourceLocalId: 201,
    sourceTemplateLocalId: 21,
    category: 'Pantry',
    name: 'Eggs',
    position: 0,
    createdAtLocal: '2026-04-12T10:00:00.000Z',
    updatedAtLocal: '2026-04-12T10:00:00.000Z',
    schemaVersion: 3,
    backupId: 'guest_local_copy_v1',
    backedUpAt: Timestamp.fromMillis(1_700_000_000_000),
    ...overrides,
  };
}

function dailyEntryDoc(overrides = {}) {
  return {
    ownerUid: 'userA',
    sourceProfile: 'local',
    sourceLocalId: 301,
    checklistDate: '2026-04-12',
    sourceItemLocalId: 101,
    category: 'Pantry',
    name: 'Rice',
    position: 0,
    isCompleted: true,
    completedAtLocal: '2026-04-12T11:00:00.000Z',
    isDemo: false,
    createdAtLocal: '2026-04-12T10:00:00.000Z',
    updatedAtLocal: '2026-04-12T11:00:00.000Z',
    schemaVersion: 3,
    backupId: 'guest_local_copy_v1',
    backedUpAt: Timestamp.fromMillis(1_700_000_000_000),
    ...overrides,
  };
}

async function seedAsAdmin(path, data) {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), path), data);
  });
}

describe('DalaNa Firestore rules (COPY-only)', () => {
  before(async () => {
    const rules = readFileSync(RULES_PATH, 'utf8');
    const host = process.env.FIRESTORE_EMULATOR_HOST?.split(':')[0] ?? '127.0.0.1';
    const port = Number(process.env.FIRESTORE_EMULATOR_HOST?.split(':')[1] ?? 8080);
    testEnv = await initializeTestEnvironment({
      projectId: PROJECT_ID,
      firestore: { rules, host, port },
    });
  });

  afterEach(async () => {
    await testEnv.clearFirestore();
  });

  after(async () => {
    await testEnv.cleanup();
  });

  it('denies unauthenticated reads', async () => {
    await seedAsAdmin('users/userA/backups/guest_local_copy_v1', backupMetadata());
    const db = unauthDb();
    await assertFails(getDoc(doc(db, 'users/userA/backups/guest_local_copy_v1')));
    await assertFails(getDoc(doc(db, 'users/userA/categories/cat_1')));
  });

  it('denies unauthenticated writes', async () => {
    const db = unauthDb();
    await assertFails(
      setDoc(doc(db, 'users/userA/backups/guest_local_copy_v1'), backupMetadata()),
    );
    await assertFails(
      setDoc(doc(db, 'users/userA/categories/cat_1'), categoryDoc()),
    );
  });

  it('allows user A to access permitted documents belonging to user A', async () => {
    const db = authedDb('userA');
    await assertSucceeds(
      setDoc(doc(db, 'users/userA/backups/guest_local_copy_v1'), backupMetadata()),
    );
    await assertSucceeds(setDoc(doc(db, 'users/userA/categories/cat_1'), categoryDoc()));
    await assertSucceeds(setDoc(doc(db, 'users/userA/checklists/weekday_1'), checklistDoc()));
    await assertSucceeds(
      setDoc(doc(db, 'users/userA/checklists/weekday_1/items/item_101'), checklistItemDoc()),
    );
    await assertSucceeds(setDoc(doc(db, 'users/userA/templates/tpl_21'), templateDoc()));
    await assertSucceeds(
      setDoc(doc(db, 'users/userA/templates/tpl_21/items/titem_201'), templateItemDoc()),
    );
    await assertSucceeds(
      setDoc(doc(db, 'users/userA/daily_entries/day_20260412_src_101'), dailyEntryDoc()),
    );

    await assertSucceeds(getDoc(doc(db, 'users/userA/backups/guest_local_copy_v1')));
    await assertSucceeds(getDoc(doc(db, 'users/userA/categories/cat_1')));
    await assertSucceeds(getDoc(doc(db, 'users/userA/checklists/weekday_1/items/item_101')));
    await assertSucceeds(getDoc(doc(db, 'users/userA/templates/tpl_21/items/titem_201')));
    await assertSucceeds(getDoc(doc(db, 'users/userA/daily_entries/day_20260412_src_101')));
  });

  it("denies user A from reading or writing user B's documents", async () => {
    await seedAsAdmin('users/userB/backups/guest_local_copy_v1', backupMetadata({ ownerUid: 'userB' }));
    await seedAsAdmin('users/userB/categories/cat_1', categoryDoc({ ownerUid: 'userB' }));

    const db = authedDb('userA');
    await assertFails(getDoc(doc(db, 'users/userB/backups/guest_local_copy_v1')));
    await assertFails(getDoc(doc(db, 'users/userB/categories/cat_1')));
    await assertFails(
      setDoc(doc(db, 'users/userB/categories/cat_1'), categoryDoc({ ownerUid: 'userB' })),
    );
    await assertFails(
      setDoc(doc(db, 'users/userB/backups/guest_local_copy_v1'), backupMetadata({ ownerUid: 'userB' })),
    );
  });

  it('denies documents with incorrect owner UID', async () => {
    const db = authedDb('userA');
    await assertFails(
      setDoc(doc(db, 'users/userA/categories/cat_1'), categoryDoc({ ownerUid: 'userB' })),
    );
    await assertFails(
      setDoc(
        doc(db, 'users/userA/backups/guest_local_copy_v1'),
        backupMetadata({ ownerUid: 'userB' }),
      ),
    );
  });

  it('denies daily history with isDemo true and allows isDemo false when valid', async () => {
    const db = authedDb('userA');
    await assertFails(
      setDoc(doc(db, 'users/userA/daily_entries/day_20260412_src_101'), dailyEntryDoc({ isDemo: true })),
    );
    await assertSucceeds(
      setDoc(doc(db, 'users/userA/daily_entries/day_20260412_src_101'), dailyEntryDoc({ isDemo: false })),
    );
  });

  it('denies invalid backup status values', async () => {
    const db = authedDb('userA');
    await assertFails(
      setDoc(
        doc(db, 'users/userA/backups/guest_local_copy_v1'),
        backupMetadata({ status: 'complete' }),
      ),
    );
    await assertFails(
      setDoc(
        doc(db, 'users/userA/backups/guest_local_copy_v1'),
        backupMetadata({ status: 'done' }),
      ),
    );
  });

  it('allows valid backup status transitions', async () => {
    const db = authedDb('userA');
    const ref = doc(db, 'users/userA/backups/guest_local_copy_v1');

    // missing -> in_progress (create)
    await assertSucceeds(setDoc(ref, backupMetadata({ status: 'in_progress' })));

    // in_progress -> in_progress (progress update)
    await assertSucceeds(
      updateDoc(ref, {
        status: 'in_progress',
        updatedAt: Timestamp.fromMillis(1_700_000_100_000),
        totalUploaded: 1,
        uploadedCounts: {
          categories: 1,
          checklists: 0,
          checklistItems: 0,
          templates: 0,
          templateItems: 0,
          dailyEntries: 0,
        },
      }),
    );

    // in_progress -> failed
    await assertSucceeds(
      updateDoc(ref, {
        status: 'failed',
        updatedAt: Timestamp.fromMillis(1_700_000_200_000),
        totalFailed: 5,
        failedCounts: {
          categories: 0,
          checklists: 1,
          checklistItems: 1,
          templates: 1,
          templateItems: 1,
          dailyEntries: 1,
        },
        lastErrorCode: 'network',
        lastErrorMessage: 'upload interrupted',
      }),
    );

    // failed -> in_progress (retry same backup)
    await assertSucceeds(
      updateDoc(ref, {
        status: 'in_progress',
        updatedAt: Timestamp.fromMillis(1_700_000_300_000),
        totalFailed: 0,
        failedCounts: {
          categories: 0,
          checklists: 0,
          checklistItems: 0,
          templates: 0,
          templateItems: 0,
          dailyEntries: 0,
        },
        lastErrorCode: null,
        lastErrorMessage: null,
      }),
    );

    // in_progress -> completed
    await assertSucceeds(
      updateDoc(ref, {
        status: 'completed',
        updatedAt: Timestamp.fromMillis(1_700_000_400_000),
        completedAt: Timestamp.fromMillis(1_700_000_400_000),
        totalUploaded: 6,
        totalFailed: 0,
        uploadedCounts: {
          categories: 1,
          checklists: 1,
          checklistItems: 1,
          templates: 1,
          templateItems: 1,
          dailyEntries: 1,
        },
      }),
    );
  });

  it('enforces backup completion metadata conditions', async () => {
    const db = authedDb('userA');
    const ref = doc(db, 'users/userA/backups/guest_local_copy_v1');

    // Seed an in-progress backup that is ready to complete.
    await seedAsAdmin('users/userA/backups/guest_local_copy_v1', backupMetadata({
      status: 'in_progress',
      totalSelected: 6,
      totalUploaded: 6,
      totalFailed: 0,
      uploadedCounts: { categories: 1, checklists: 1, checklistItems: 1, templates: 1, templateItems: 1, dailyEntries: 1 },
    }));

    // Valid completion.
    await assertSucceeds(updateDoc(ref, {
      status: 'completed',
      updatedAt: Timestamp.fromMillis(1_700_000_400_000),
      completedAt: Timestamp.fromMillis(1_700_000_400_000),
      totalSelected: 6,
      totalUploaded: 6,
      totalFailed: 0,
    }));

    // Reset to in_progress for negative cases.
    await seedAsAdmin('users/userA/backups/guest_local_copy_v1', backupMetadata({
      status: 'in_progress',
      totalSelected: 6,
      totalUploaded: 6,
      totalFailed: 0,
      completedAt: null,
      uploadedCounts: { categories: 1, checklists: 1, checklistItems: 1, templates: 1, templateItems: 1, dailyEntries: 1 },
    }));

    // completed requires completedAt timestamp
    await assertFails(updateDoc(ref, {
      status: 'completed',
      updatedAt: Timestamp.fromMillis(1_700_000_400_000),
      completedAt: null,
      totalSelected: 6,
      totalUploaded: 6,
      totalFailed: 0,
    }));

    // completed requires totalFailed == 0
    await assertFails(updateDoc(ref, {
      status: 'completed',
      updatedAt: Timestamp.fromMillis(1_700_000_400_000),
      completedAt: Timestamp.fromMillis(1_700_000_400_000),
      totalSelected: 6,
      totalUploaded: 6,
      totalFailed: 1,
    }));

    // completed requires totalUploaded == totalSelected
    await assertFails(updateDoc(ref, {
      status: 'completed',
      updatedAt: Timestamp.fromMillis(1_700_000_400_000),
      completedAt: Timestamp.fromMillis(1_700_000_400_000),
      totalSelected: 6,
      totalUploaded: 5,
      totalFailed: 0,
    }));

    // failed must keep completedAt null
    await assertFails(updateDoc(ref, {
      status: 'failed',
      updatedAt: Timestamp.fromMillis(1_700_000_400_000),
      completedAt: Timestamp.fromMillis(1_700_000_400_000),
      totalSelected: 6,
      totalUploaded: 5,
      totalFailed: 1,
      lastErrorCode: 'network',
      lastErrorMessage: 'upload interrupted',
    }));

    // in_progress (progress/retry) must keep completedAt null
    await assertFails(updateDoc(ref, {
      status: 'in_progress',
      updatedAt: Timestamp.fromMillis(1_700_000_400_000),
      completedAt: Timestamp.fromMillis(1_700_000_400_000),
      totalSelected: 6,
      totalUploaded: 1,
      totalFailed: 0,
    }));
  });

  it('denies invalid backup status transitions', async () => {
    const db = authedDb('userA');
    const ref = doc(db, 'users/userA/backups/guest_local_copy_v1');

    // missing -> completed is denied (create must be in_progress)
    await assertFails(setDoc(ref, backupMetadata({ status: 'completed' })));

    // create valid in_progress then test disallowed transitions
    await assertSucceeds(setDoc(ref, backupMetadata({ status: 'in_progress' })));

    // in_progress -> bogus
    await assertFails(updateDoc(ref, { status: 'done' }));

    // in_progress -> failed then failed -> completed (disallowed)
    await seedAsAdmin('users/userA/backups/guest_local_copy_v1', backupMetadata({ status: 'failed' }));
    await assertFails(
      updateDoc(ref, {
        status: 'completed',
        updatedAt: Timestamp.fromMillis(1_700_000_500_000),
        completedAt: Timestamp.fromMillis(1_700_000_500_000),
      }),
    );

    // completed -> in_progress / failed denied (terminal)
    await seedAsAdmin(
      'users/userA/backups/guest_local_copy_v1',
      backupMetadata({
        status: 'completed',
        completedAt: Timestamp.fromMillis(1_700_000_400_000),
        totalUploaded: 6,
        totalFailed: 0,
      }),
    );
    await assertFails(updateDoc(ref, { status: 'in_progress' }));
    await assertFails(updateDoc(ref, { status: 'failed' }));
  });

  it('denies changing immutable ownership or identity fields', async () => {
    await seedAsAdmin('users/userA/backups/guest_local_copy_v1', backupMetadata());
    await seedAsAdmin('users/userA/categories/cat_1', categoryDoc());
    await seedAsAdmin('users/userA/daily_entries/day_20260412_src_101', dailyEntryDoc());

    const db = authedDb('userA');

    // backup metadata identity/ownership fields
    await assertFails(
      updateDoc(doc(db, 'users/userA/backups/guest_local_copy_v1'), {
        ownerUid: 'userB',
        status: 'in_progress',
        updatedAt: Timestamp.fromMillis(1_700_000_100_000),
      }),
    );
    await assertFails(
      updateDoc(doc(db, 'users/userA/backups/guest_local_copy_v1'), {
        backupId: 'other_backup',
        status: 'in_progress',
        updatedAt: Timestamp.fromMillis(1_700_000_100_000),
      }),
    );
    await assertFails(
      updateDoc(doc(db, 'users/userA/backups/guest_local_copy_v1'), {
        sourceProfile: 'cloud',
        status: 'in_progress',
        updatedAt: Timestamp.fromMillis(1_700_000_100_000),
      }),
    );
    await assertFails(
      updateDoc(doc(db, 'users/userA/backups/guest_local_copy_v1'), {
        mode: 'sync',
        status: 'in_progress',
        updatedAt: Timestamp.fromMillis(1_700_000_100_000),
      }),
    );

    // copied data identity/ownership fields
    await assertFails(updateDoc(doc(db, 'users/userA/categories/cat_1'), { ownerUid: 'userB' }));
    await assertFails(updateDoc(doc(db, 'users/userA/categories/cat_1'), { sourceProfile: 'cloud' }));
    await assertFails(updateDoc(doc(db, 'users/userA/categories/cat_1'), { sourceLocalId: 999 }));
    await assertFails(updateDoc(doc(db, 'users/userA/categories/cat_1'), { backupId: 'other' }));
    await assertFails(
      updateDoc(doc(db, 'users/userA/daily_entries/day_20260412_src_101'), { isDemo: true }),
    );
  });

  it('denies deletes for COPY data and backup metadata', async () => {
    await seedAsAdmin('users/userA/backups/guest_local_copy_v1', backupMetadata());
    await seedAsAdmin('users/userA/categories/cat_1', categoryDoc());
    await seedAsAdmin('users/userA/checklists/weekday_1', checklistDoc());
    await seedAsAdmin('users/userA/checklists/weekday_1/items/item_101', checklistItemDoc());
    await seedAsAdmin('users/userA/templates/tpl_21', templateDoc());
    await seedAsAdmin('users/userA/templates/tpl_21/items/titem_201', templateItemDoc());
    await seedAsAdmin('users/userA/daily_entries/day_20260412_src_101', dailyEntryDoc());

    const db = authedDb('userA');
    await assertFails(deleteDoc(doc(db, 'users/userA/backups/guest_local_copy_v1')));
    await assertFails(deleteDoc(doc(db, 'users/userA/categories/cat_1')));
    await assertFails(deleteDoc(doc(db, 'users/userA/checklists/weekday_1')));
    await assertFails(deleteDoc(doc(db, 'users/userA/checklists/weekday_1/items/item_101')));
    await assertFails(deleteDoc(doc(db, 'users/userA/templates/tpl_21')));
    await assertFails(deleteDoc(doc(db, 'users/userA/templates/tpl_21/items/titem_201')));
    await assertFails(deleteDoc(doc(db, 'users/userA/daily_entries/day_20260412_src_101')));
  });

  it('denies unapproved collection paths', async () => {
    const db = authedDb('userA');
    await assertFails(
      setDoc(doc(db, 'users/userA/settings/reminders'), {
        ownerUid: 'userA',
        enabled: true,
      }),
    );
    await assertFails(
      setDoc(doc(db, 'users/userA'), {
        ownerUid: 'userA',
        profile: 'oops',
      }),
    );
    await assertFails(setDoc(doc(db, 'public/data'), { ok: true }));
  });

  it('denies create with wrong backup metadata id/path contract', async () => {
    const db = authedDb('userA');
    // wrong doc id for the fixed backup metadata contract
    await assertFails(
      setDoc(doc(db, 'users/userA/backups/other_backup'), backupMetadata({ backupId: 'other_backup' })),
    );
  });

  it('allows null sourceItemLocalId and null completedAtLocal for valid daily entry', async () => {
    const db = authedDb('userA');
    await assertSucceeds(
      setDoc(
        doc(db, 'users/userA/daily_entries/day_20260412_local_999'),
        dailyEntryDoc({ sourceItemLocalId: null, completedAtLocal: null, isCompleted: false, sourceLocalId: 999 }),
      ),
    );
  });

  it('denies unexpected fields on create for all document types', async () => {
    const db = authedDb('userA');
    await assertFails(setDoc(doc(db, 'users/userA/backups/guest_local_copy_v1'), { ...backupMetadata(), unexpected: 'x' }));
    await assertFails(setDoc(doc(db, 'users/userA/categories/cat_1'), { ...categoryDoc(), unexpected: 'x' }));
    await assertFails(setDoc(doc(db, 'users/userA/checklists/weekday_1'), { ...checklistDoc(), unexpected: 'x' }));
    await assertFails(setDoc(doc(db, 'users/userA/checklists/weekday_1/items/item_101'), { ...checklistItemDoc(), unexpected: 'x' }));
    await assertFails(setDoc(doc(db, 'users/userA/templates/tpl_21'), { ...templateDoc(), unexpected: 'x' }));
    await assertFails(setDoc(doc(db, 'users/userA/templates/tpl_21/items/titem_201'), { ...templateItemDoc(), unexpected: 'x' }));
    await assertFails(setDoc(doc(db, 'users/userA/daily_entries/day_20260412_src_101'), { ...dailyEntryDoc(), unexpected: 'x' }));
  });

  it('denies unexpected fields on update', async () => {
    await seedAsAdmin('users/userA/backups/guest_local_copy_v1', backupMetadata());
    await seedAsAdmin('users/userA/categories/cat_1', categoryDoc());
    await seedAsAdmin('users/userA/checklists/weekday_1', checklistDoc());
    await seedAsAdmin('users/userA/checklists/weekday_1/items/item_101', checklistItemDoc());
    await seedAsAdmin('users/userA/templates/tpl_21', templateDoc());
    await seedAsAdmin('users/userA/templates/tpl_21/items/titem_201', templateItemDoc());
    await seedAsAdmin('users/userA/daily_entries/day_20260412_src_101', dailyEntryDoc());

    const db = authedDb('userA');
    await assertFails(updateDoc(doc(db, 'users/userA/backups/guest_local_copy_v1'), { status: 'in_progress', updatedAt: Timestamp.fromMillis(1_700_000_100_000), unexpected: 'x' }));
    await assertFails(updateDoc(doc(db, 'users/userA/categories/cat_1'), { name: 'Pantry 2', unexpected: 'x' }));
    await assertFails(updateDoc(doc(db, 'users/userA/checklists/weekday_1'), { name: 'Mon', unexpected: 'x' }));
    await assertFails(updateDoc(doc(db, 'users/userA/checklists/weekday_1/items/item_101'), { name: 'Beans', unexpected: 'x' }));
    await assertFails(updateDoc(doc(db, 'users/userA/templates/tpl_21'), { name: 'T2', unexpected: 'x' }));
    await assertFails(updateDoc(doc(db, 'users/userA/templates/tpl_21/items/titem_201'), { name: 'Milk', unexpected: 'x' }));
    await assertFails(updateDoc(doc(db, 'users/userA/daily_entries/day_20260412_src_101'), { name: 'Rice2', unexpected: 'x' }));
  });

  it('denies missing required fields', async () => {
    const db = authedDb('userA');
    const { mode, ...missingBackupMode } = backupMetadata();
    const { name: catName, ...missingCategoryName } = categoryDoc();
    const { weekday, ...missingChecklistWeekday } = checklistDoc();
    const { category: itemCategory, ...missingChecklistItemCategory } = checklistItemDoc();
    const { name: templateName, ...missingTemplateName } = templateDoc();
    const { position: templateItemPos, ...missingTemplateItemPosition } = templateItemDoc();
    const { checklistDate, ...missingDailyDate } = dailyEntryDoc();

    await assertFails(setDoc(doc(db, 'users/userA/backups/guest_local_copy_v1'), missingBackupMode));
    await assertFails(setDoc(doc(db, 'users/userA/categories/cat_1'), missingCategoryName));
    await assertFails(setDoc(doc(db, 'users/userA/checklists/weekday_1'), missingChecklistWeekday));
    await assertFails(setDoc(doc(db, 'users/userA/checklists/weekday_1/items/item_101'), missingChecklistItemCategory));
    await assertFails(setDoc(doc(db, 'users/userA/templates/tpl_21'), missingTemplateName));
    await assertFails(setDoc(doc(db, 'users/userA/templates/tpl_21/items/titem_201'), missingTemplateItemPosition));
    await assertFails(setDoc(doc(db, 'users/userA/daily_entries/day_20260412_src_101'), missingDailyDate));
  });

  it('denies invalid field types', async () => {
    const db = authedDb('userA');
    await assertFails(setDoc(doc(db, 'users/userA/backups/guest_local_copy_v1'), backupMetadata({ totalSelected: '6' })));
    await assertFails(setDoc(doc(db, 'users/userA/backups/guest_local_copy_v1'), backupMetadata({ startedAt: 'not-a-timestamp' })));
    await assertFails(setDoc(doc(db, 'users/userA/categories/cat_1'), categoryDoc({ position: '0' })));
    await assertFails(setDoc(doc(db, 'users/userA/checklists/weekday_1'), checklistDoc({ weekday: '1' })));
    await assertFails(setDoc(doc(db, 'users/userA/checklists/weekday_1/items/item_101'), checklistItemDoc({ sourceChecklistLocalId: '11' })));
    await assertFails(setDoc(doc(db, 'users/userA/templates/tpl_21'), templateDoc({ sourceLocalId: '21' })));
    await assertFails(setDoc(doc(db, 'users/userA/templates/tpl_21/items/titem_201'), templateItemDoc({ name: 123 })));
    await assertFails(setDoc(doc(db, 'users/userA/daily_entries/day_20260412_src_101'), dailyEntryDoc({ isCompleted: 'true' })));
    await assertFails(setDoc(doc(db, 'users/userA/daily_entries/day_20260412_src_101'), dailyEntryDoc({ sourceItemLocalId: '101' })));
  });

  it('denies invalid deterministic document ID patterns when safely enforceable', async () => {
    const db = authedDb('userA');
    await assertFails(setDoc(doc(db, 'users/userA/categories/wrong_1'), categoryDoc()));
    await assertFails(setDoc(doc(db, 'users/userA/categories/cat_999'), categoryDoc({ sourceLocalId: 1 })));
    await assertFails(setDoc(doc(db, 'users/userA/checklists/weekday_2'), checklistDoc({ weekday: 1 })));
    await assertFails(setDoc(doc(db, 'users/userA/checklists/monday'), checklistDoc({ weekday: 1 })));
    await assertFails(setDoc(doc(db, 'users/userA/checklists/weekday_1/items/item_999'), checklistItemDoc({ sourceLocalId: 101 })));
    await assertFails(setDoc(doc(db, 'users/userA/checklists/weekday_2/items/item_101'), checklistItemDoc({ checklistWeekday: 1 })));
    await assertFails(setDoc(doc(db, 'users/userA/templates/tpl_999'), templateDoc({ sourceLocalId: 21 })));
    await assertFails(setDoc(doc(db, 'users/userA/templates/tpl_22/items/titem_201'), templateItemDoc({ sourceTemplateLocalId: 21 })));
    await assertFails(setDoc(doc(db, 'users/userA/daily_entries/day_20260412_src_999'), dailyEntryDoc({ sourceItemLocalId: 101 })));
    await assertFails(setDoc(doc(db, 'users/userA/daily_entries/day_20260412_local_101'), dailyEntryDoc({ sourceItemLocalId: 101 })));
    await assertFails(setDoc(doc(db, 'users/userA/daily_entries/day_20260412_src_101'), dailyEntryDoc({ sourceItemLocalId: null })));
  });
});
