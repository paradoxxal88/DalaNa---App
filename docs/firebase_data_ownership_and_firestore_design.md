# DalaNa Firebase — Data Ownership Contract & Firestore Design

**Status:** Design only (Stage 3, Step 2). No production code, schema, dependency, Firestore database, or Security Rules changes were made.

**Based on:** Stage 3 Step 1 read-only architecture inspection and the approved product decisions below.

## 1. Approved product decisions (final)

1. **Guest Mode:** If a Firebase session is active and the user chooses Continue as Guest, sign out of Firebase before entering Guest Mode.
2. **Existing cloud data:** If the authenticated account already contains DalaNa cloud data, block the initial guest-data COPY. Do not merge or replace existing cloud data.
3. **Demo history:** Exclude `daily_checklist_entries` records where `is_demo = 1` from backup.
4. **Reminder settings:** Keep reminder settings device-local. Do not include SharedPreferences reminder settings in cloud backup.
5. **Backup trigger:** Manual backup only. Never automatically copy guest data on sign-in.
6. **Platform:** Android first.
7. **Account switching:** SQLite remains the single local guest/device dataset under `user_id = 'local'`. Signing out or switching accounts must not delete or automatically restore cloud data into SQLite.
8. **Duplicate prevention:** Use deterministic Firestore document IDs and an idempotent COPY strategy.

## 2. Current architecture facts to preserve (existing)

- SQLite DB: `dalana.db`, schema version 3 (`DatabaseService.databaseVersion == 3`).
- Local owner constant: `DatabaseService.localUserId == 'local'`. All existing services query by this value.
- User-owned SQLite tables (all include `user_id TEXT NOT NULL DEFAULT 'local'` and nullable `cloud_id` currently unused): `categories`, `checklists`, `checklist_items`, `templates`, `template_items`, `daily_checklist_entries`.
- Local relationships:
  - `checklists` 1—N `checklist_items` (`checklist_items.checklist_id` FK -> `checklists.id` ON DELETE CASCADE).
  - `templates` 1—N `template_items` (`template_items.template_id` FK -> `templates.id` ON DELETE CASCADE).
  - `daily_checklist_entries` is date-specific history/snapshot; it references checklist items by `source_item_id` (nullable, no FK) and stores denormalized `category/name/position` snapshot fields.
  - `categories` are canonical by `name_normalized`; live checklist/template items store category as denormalized text. Category rename updates live tables; historical daily entries keep historical category/name snapshot.
- Local uniqueness/indexes relevant to backup:
  - `categories`: UNIQUE(`user_id`, `name_normalized`), index (`user_id`,`position`,`id`).
  - `checklists`: UNIQUE(`user_id`,`weekday`).
  - `checklist_items`: index (`checklist_id`,`category`,`position`) and (`checklist_id`,`position`).
  - `templates`: UNIQUE(`user_id`,`name`).
  - `template_items`: index (`template_id`,`category`,`position`).
  - `daily_checklist_entries`: UNIQUE(`user_id`,`checklist_date`,`source_item_id`) WHERE `source_item_id IS NOT NULL`; indexes by (`user_id`,`checklist_date`) and (`user_id`,`checklist_date`,`category`).
- Firebase Auth is implemented (email/password, guest access, logout). Firebase init failure is handled safely; app remains local-first.
- No Firestore collections/database/rules/backup/restore/sync implementation exists.
- Reminder settings are stored in SharedPreferences (`reminder_settings_v1`), device-local/global, not in SQLite and not user-scoped.
- Demo data exists only as `daily_checklist_entries.is_demo = 1` (local demo seeding/clear). Real user rows are `is_demo = 0`.
- `cloud_id` columns exist but are always null/unused today.

## 3. Data ownership contract

### 3.1 Ownership scopes

| Scope | Owner key | Source of truth (current/future) | Notes |
|---|---|---|---|
| **Guest/local device dataset (existing)** | `DatabaseService.localUserId = 'local'` (SQLite `user_id`) | SQLite on device | The only local dataset. Must remain intact after backup, logout, account switching, and failed backup. No schema change. Do **not** repurpose `local` to mean a Firebase UID. |
| **Authenticated cloud backup (proposed)** | Firebase Auth UID (`request.auth.uid` / `users/{uid}`) | Firestore under `users/{uid}/...` | Cloud copy is account-owned. A copy is a snapshot export of eligible guest/local records into the UID’s cloud namespace. |

### 3.2 When COPY is permitted (precise)

A manual COPY is permitted only when **all** are true:

1. User is authenticated with a non-null Firebase UID (`FirebaseAuth.currentUser.uid`).
2. User explicitly initiated backup (manual UI action; confirmation required by UI in implementation). No sign-in trigger, no startup trigger, no background trigger.
3. Cloud account state check confirms **no existing DalaNa cloud data / no completed backup** for that UID (see §6).
4. A local snapshot read completed successfully.
5. Target backup metadata document can be created/transitioned to `in_progress` according to the state machine (§6).

A COPY is **not** permitted when:
- user is not authenticated;
- action is not explicit/manual;
- account already contains DalaNa cloud data or a completed backup metadata marker;
- backup metadata state is `completed` (already copied) for the same backup scope/version policy;
- account state cannot be determined safely (network/read failure) — fail closed, show retryable error.

### 3.3 Guest behavior (approved)

- Guest mode remains available without Firebase.
- If a Firebase session is active and user chooses Continue as Guest, the app must **sign out of Firebase before entering Guest Mode** (approved decision; implementation in a future stage).
- Entering Guest Mode must not delete, mutate, or replace SQLite local data.
- Guest mode uses the existing local dataset (`user_id='local'`).

### 3.4 Logout and account switching

- **Logout:** signs out Firebase Auth session only. Does not delete/restore/migrate SQLite data. User returns to Welcome/guest-capable flow; local dataset remains the same `local` dataset.
- **Account switching:** signing into a different Firebase account does not switch the SQLite dataset. SQLite remains the single local guest/device dataset under `user_id='local'`.
- No automatic restore from Firestore into SQLite.
- No automatic merge of local guest data into any cloud account.
- A different UID means a different Firestore path (`users/{otherUid}/...`), so cloud data is isolated by UID.

### 3.5 Existing-cloud-data behavior (approved)

- Before COPY, check account cloud state.
- If account already contains DalaNa cloud data (or completed backup marker): **block initial guest-data COPY**. Show a clear message; do not merge; do not replace; do not partially copy.
- This preserves the “no auto-merge into existing account cloud data” rule.

### 3.6 Local data remains untouched

The COPY operation is read-only against SQLite business tables:
- Read only `categories`, `checklists`, `checklist_items`, `templates`, `template_items`, `daily_checklist_entries` (filtered).
- No `DELETE`, no `UPDATE`, no migration, no `user_id` rewrite, no `cloud_id` requirement.
- Optional future local metadata table for backup state is **not implemented now** (would be a schema migration and requires approval). Stage 3 implementation should prefer Firestore-side backup metadata as the authoritative gate; any local status cache is optional and non-authoritative.

## 4. Firestore structure (proposed, UID-rooted)

All paths are under `users/{uid}/...` (Android first; same structure works later cross-platform).

### 4.1 Collection overview

| Path | Purpose | Backup scope |
|---|---|---|
| `users/{uid}` | Account root/profile marker (optional, minimal) | Proposed metadata only |
| `users/{uid}/backups/{backupId}` | Backup run/status metadata | Proposed |
| `users/{uid}/categories/{categoryDocId}` | Category backup records | **Included** |
| `users/{uid}/checklists/{checklistDocId}` | Weekday checklist headers | **Included** |
| `users/{uid}/checklists/{checklistDocId}/items/{itemDocId}` | Checklist items | **Included** |
| `users/{uid}/templates/{templateDocId}` | Template headers | **Included** |
| `users/{uid}/templates/{templateDocId}/items/{itemDocId}` | Template items | **Included** |
| `users/{uid}/daily_entries/{entryDocId}` | Daily checklist history (non-demo) | **Included, filtered** (`is_demo == 0`) |
| *(none for reminders)* | Reminder settings remain device-local | **Excluded** |

No public collections. No shared collections across users.

### 4.2 Common fields (proposed for all backup data docs)

| Field | Type | Required | Meaning |
|---|---|---|---|
| `ownerUid` | string | yes | Firebase UID; must equal path `{uid}`. |
| `sourceProfile` | string | yes | Always `"local"` for this COPY design. |
| `sourceLocalId` | integer | yes (except root metadata docs) | SQLite row `id` at copy time. |
| `schemaVersion` | integer | yes | Local SQLite schema version at copy time (currently `3`). |
| `createdAtLocal` | string (ISO-8601 UTC) | yes | Copied from SQLite `created_at`. |
| `updatedAtLocal` | string (ISO-8601 UTC) | yes | Copied from SQLite `updated_at`. |
| `backedUpAt` | timestamp (server timestamp) or string | yes | Backup write time. |
| `backupId` | string | yes | Backup run ID (`guest_local_v1` for initial scope; see §6). |

*Proposed additions (not in SQLite):* `ownerUid`, `sourceProfile`, `schemaVersion`, `backedUpAt`, `backupId`, and relationship source IDs for subcollection docs. Existing SQLite fields are copied as mapped below.

### 4.3 Categories

- **Path:** `users/{uid}/categories/{categoryDocId}`
- **Doc ID:** `cat_{sourceLocalId}` (deterministic; see §5)
- **Fields:**

| Field | Type | Required | Source (existing) |
|---|---|---|---|
| `ownerUid` | string | yes | proposed |
| `sourceProfile` | string | yes | proposed (`"local"`) |
| `sourceLocalId` | int | yes | `categories.id` |
| `name` | string | yes | `categories.name` |
| `nameNormalized` | string | yes | `categories.name_normalized` |
| `position` | int | yes | `categories.position` |
| `createdAtLocal` | string | yes | `categories.created_at` |
| `updatedAtLocal` | string | yes | `categories.updated_at` |
| `schemaVersion` | int | yes | proposed (3) |
| `backupId` | string | yes | proposed |
| `backedUpAt` | timestamp/string | yes | proposed |

- **Relationships:** referenced conceptually by name/nameNormalized; checklist/template/daily records keep denormalized category text as in SQLite.
- **Indexes:** none required beyond default for this small collection; optional composite not needed for COPY.

### 4.4 Weekday checklists

- **Path:** `users/{uid}/checklists/{checklistDocId}`
- **Doc ID:** `weekday_{weekday}` (deterministic natural key; see §5)
- **Fields:**

| Field | Type | Required | Source (existing) |
|---|---|---|---|
| `ownerUid` | string | yes | proposed |
| `sourceProfile` | string | yes | proposed |
| `sourceLocalId` | int | yes | `checklists.id` |
| `name` | string | yes | `checklists.name` |
| `weekday` | int | yes | `checklists.weekday` (1-6) |
| `createdAtLocal` | string | yes | `checklists.created_at` |
| `updatedAtLocal` | string | yes | `checklists.updated_at` |
| `schemaVersion` | int | yes | proposed |
| `backupId` | string | yes | proposed |
| `backedUpAt` | timestamp/string | yes | proposed |

- **Parent-child:** parent of `items` subcollection.
- **Indexes:** none required.

### 4.5 Checklist items

- **Path:** `users/{uid}/checklists/{checklistDocId}/items/{itemDocId}`
- **Doc ID:** `item_{sourceLocalId}` (deterministic)
- **Fields:**

| Field | Type | Required | Source (existing) |
|---|---|---|---|
| `ownerUid` | string | yes | proposed |
| `sourceProfile` | string | yes | proposed |
| `sourceLocalId` | int | yes | `checklist_items.id` |
| `sourceChecklistLocalId` | int | yes | `checklist_items.checklist_id` |
| `checklistWeekday` | int | yes | derived from parent checklist (proposed for readability/validation) |
| `category` | string | yes | `checklist_items.category` |
| `name` | string | yes | `checklist_items.name` |
| `position` | int | yes | `checklist_items.position` |
| `createdAtLocal` | string | yes | `checklist_items.created_at` |
| `updatedAtLocal` | string | yes | `checklist_items.updated_at` |
| `schemaVersion` | int | yes | proposed |
| `backupId` | string | yes | proposed |
| `backedUpAt` | timestamp/string | yes | proposed |

- **Relationships:** child of checklist (`checklistDocId` must be `weekday_{checklistWeekday}` for that item).
- **Indexes:** default; no custom index required for COPY.

### 4.6 Templates

- **Path:** `users/{uid}/templates/{templateDocId}`
- **Doc ID:** `tpl_{sourceLocalId}` (deterministic)
- **Fields:**

| Field | Type | Required | Source (existing) |
|---|---|---|---|
| `ownerUid` | string | yes | proposed |
| `sourceProfile` | string | yes | proposed |
| `sourceLocalId` | int | yes | `templates.id` |
| `name` | string | yes | `templates.name` |
| `createdAtLocal` | string | yes | `templates.created_at` |
| `updatedAtLocal` | string | yes | `templates.updated_at` |
| `schemaVersion` | int | yes | proposed |
| `backupId` | string | yes | proposed |
| `backedUpAt` | timestamp/string | yes | proposed |

- **Parent-child:** parent of `items` subcollection.

### 4.7 Template items

- **Path:** `users/{uid}/templates/{templateDocId}/items/{itemDocId}`
- **Doc ID:** `titem_{sourceLocalId}` (deterministic)
- **Fields:**

| Field | Type | Required | Source (existing) |
|---|---|---|---|
| `ownerUid` | string | yes | proposed |
| `sourceProfile` | string | yes | proposed |
| `sourceLocalId` | int | yes | `template_items.id` |
| `sourceTemplateLocalId` | int | yes | `template_items.template_id` |
| `category` | string | yes | `template_items.category` |
| `name` | string | yes | `template_items.name` |
| `position` | int | yes | `template_items.position` |
| `createdAtLocal` | string | yes | `template_items.created_at` |
| `updatedAtLocal` | string | yes | `template_items.updated_at` |
| `schemaVersion` | int | yes | proposed |
| `backupId` | string | yes | proposed |
| `backedUpAt` | timestamp/string | yes | proposed |

### 4.8 Daily checklist history (non-demo only)

- **Path:** `users/{uid}/daily_entries/{entryDocId}`
- **Doc ID:** deterministic (see §5): `day_{YYYYMMDD}_src_{sourceItemLocalId}` when `source_item_id` is not null; `day_{YYYYMMDD}_local_{sourceLocalId}` when `source_item_id` is null.
- **Backup filter:** include only rows where `is_demo == 0` (approved). Exclude all `is_demo == 1` rows.
- **Fields:**

| Field | Type | Required | Source (existing) |
|---|---|---|---|
| `ownerUid` | string | yes | proposed |
| `sourceProfile` | string | yes | proposed |
| `sourceLocalId` | int | yes | `daily_checklist_entries.id` |
| `checklistDate` | string (`YYYY-MM-DD`) | yes | `daily_checklist_entries.checklist_date` |
| `sourceItemLocalId` | int or null | yes (nullable) | `daily_checklist_entries.source_item_id` |
| `category` | string | yes | `daily_checklist_entries.category` |
| `name` | string | yes | `daily_checklist_entries.name` |
| `position` | int | yes | `daily_checklist_entries.position` |
| `isCompleted` | bool | yes | `daily_checklist_entries.is_completed` |
| `completedAtLocal` | string or null | yes (nullable) | `daily_checklist_entries.completed_at` |
| `isDemo` | bool | yes | `daily_checklist_entries.is_demo` (must be `false` in backup) |
| `createdAtLocal` | string | yes | `daily_checklist_entries.created_at` |
| `updatedAtLocal` | string | yes | `daily_checklist_entries.updated_at` |
| `schemaVersion` | int | yes | proposed |
| `backupId` | string | yes | proposed |
| `backedUpAt` | timestamp/string | yes | proposed |

- **Relationship:** history snapshot; may reference a checklist item by `sourceItemLocalId` but remains valid even if source item was later deleted/changed (denormalized snapshot preserved, matching SQLite behavior).
- **Indexes (recommended if queried later):** single-field indexes are automatic. If future UI queries by date range, add composite index on (`checklistDate` ASC, `updatedAtLocal` ASC) or (`checklistDate` DESC). Not required for one-way COPY.

### 4.9 Excluded from backup

- `daily_checklist_entries` rows with `is_demo = 1`.
- SharedPreferences reminder settings (`reminder_settings_v1`).
- Local notifications / scheduled notification IDs.
- Home widget cache.
- Firebase Auth session state.
- Any local-only DB rows outside the six user-owned tables (none currently).

## 5. Deterministic document IDs

### 5.1 ID table (proposed)

| Record type | Firestore doc ID | Deterministic source |
|---|---|---|
| Backup metadata | `guest_local_copy_v1` | fixed scope ID (one initial guest-local COPY scope per account) |
| Category | `cat_{sourceLocalId}` | SQLite `categories.id` |
| Checklist | `weekday_{weekday}` | SQLite `checklists.weekday` (natural unique key 1-6) |
| Checklist item | `item_{sourceLocalId}` | SQLite `checklist_items.id` |
| Template | `tpl_{sourceLocalId}` | SQLite `templates.id` |
| Template item | `titem_{sourceLocalId}` | SQLite `template_items.id` |
| Daily entry (has source item) | `day_{YYYYMMDD}_src_{sourceItemLocalId}` | `checklist_date` + `source_item_id` (matches local unique constraint) |
| Daily entry (no source item) | `day_{YYYYMMDD}_local_{sourceLocalId}` | `checklist_date` + local row id (fallback; null `source_item_id` has no local uniqueness guarantee besides row id) |

Where `YYYYMMDD` is the checklist date with no separators (e.g., `20260412`).

### 5.2 Why deterministic

- Repeated backup writes target the same document path/ID, so reruns are idempotent (same doc overwritten with same content) instead of creating duplicate docs.
- Parent-child relationships remain valid because checklist/template parents use deterministic IDs and children are stored under the same parent path.
- Different Firebase accounts are isolated by root path `users/{uid}/...`; identical local IDs in different accounts do not collide.
- Same local dataset copied to another account cannot collide across accounts because the UID path differs.

### 5.3 Limitations of SQLite autoincrement IDs

- SQLite `INTEGER PRIMARY KEY AUTOINCREMENT` IDs are stable only within the same local database file/history.
- After app reinstall, DB deletion, DB recreation, or manual restore from a different DB file, the same logical record may receive a different local ID.
- Therefore local-ID-based deterministic IDs guarantee idempotency for **the same local DB instance/snapshot lineage**, not universal cross-reinstall identity.
- Natural-key IDs are used where strong local natural keys exist (`weekday` for checklists; date+source_item_id for most daily entries).
- For categories/templates/items without natural global keys in the current schema, local ID is the least risky existing stable key. Future enhancement (optional, not now): generate and persist UUID `cloud_id` locally before first upload to improve cross-reinstall stability.

## 6. Existing-cloud-data detection & backup state

### 6.1 Authoritative metadata document

- **Path:** `users/{uid}/backups/guest_local_copy_v1`
- **Purpose:** authoritative gate and progress marker for the initial guest-local COPY.
- **Doc ID fixed:** `guest_local_copy_v1` (one scope for "copy current local guest dataset to this account" v1).

**Fields (proposed):**

| Field | Type | Required | Meaning |
|---|---|---|---|
| `ownerUid` | string | yes | UID owner |
| `backupId` | string | yes | `guest_local_copy_v1` |
| `sourceProfile` | string | yes | `local` |
| `mode` | string | yes | `copy` |
| `status` | string | yes | `in_progress` \| `completed` \| `failed` |
| `schemaVersion` | int | yes | local schema version (3) |
| `appVersion` | string | no | app version/build (proposed) |
| `startedAt` | timestamp | yes | first start |
| `updatedAt` | timestamp | yes | last progress update |
| `completedAt` | timestamp/null | no | set only on completion |
| `selectedCounts` | map | yes | counts of eligible records selected for copy: `categories`, `checklists`, `checklistItems`, `templates`, `templateItems`, `dailyEntries` (demo excluded) |
| `uploadedCounts` | map | yes | counts successfully uploaded/confirmed per type |
| `totalSelected` | int | yes | sum of selected counts |
| `totalUploaded` | int | yes | sum of uploaded counts |
| `lastErrorCode` | string/null | no | sanitized error code/category |
| `lastErrorMessage` | string/null | no | user-safe/debug-limited message (no sensitive data) |

### 6.2 State machine

- `in_progress`: backup started; not all required records confirmed.
- `completed`: all required records uploaded successfully and final metadata write succeeded.
- `failed`: last attempt ended with error; safe to retry only with same idempotent algorithm.

**Allowed transitions:**
- none/missing -> `in_progress` (start first COPY)
- `in_progress` -> `completed` (all records confirmed)
- `in_progress` -> `failed` (error/abort)
- `failed` -> `in_progress` (manual retry)
- `completed` -> (no transition; blocked)

### 6.3 Existing-cloud-data detection rule

Before COPY, read `users/{uid}/backups/guest_local_copy_v1` and also perform a lightweight existence check (defensive) for actual data collections.

Decision table:

| Condition | Result |
|---|---|
| Metadata doc missing AND no data docs detected in known backup collections | Account has no DalaNa cloud backup for this scope -> **allow first COPY** |
| Metadata status `completed` | Existing cloud backup present -> **block COPY** |
| Metadata status `in_progress` or `failed` | Prior backup incomplete/interrupted -> **do not treat as completed backup**; allow only explicit manual **resume/retry** of same idempotent COPY (not a new merge) |
| Metadata missing BUT data docs exist (inconsistent/legacy/partial) | Treat as existing cloud data / inconsistent state -> **block automatic COPY** and require safe reconciliation (manual support/developer decision). Do not blindly overwrite. |
| State check fails (permission/network/unknown) | **Fail closed**; no COPY |

This satisfies: existing cloud data blocks automatic guest-data COPY; no-cloud-data account may receive first COPY; partial/interrupted backup is not mistaken for completed backup.

### 6.4 Retry behavior

- Retry is manual and uses the same `backupId` (`guest_local_copy_v1`) and same deterministic doc IDs.
- Retry re-reads local snapshot and re-writes deterministic docs (idempotent set/merge). Already-uploaded docs are overwritten with equivalent data, not duplicated.
- Completion is marked only when selected counts == uploaded counts and final metadata commit succeeds.
- If counts cannot be proven, keep status `failed`/`in_progress` (not `completed`).

## 7. Manual COPY backup algorithm (proposed)

1. **Verify authenticated Firebase user.** Require current Firebase user with UID; if absent, abort.
2. **Confirm explicit user action.** Manual button/tap + confirmation dialog in UI (future implementation). No auto-run on sign-in/startup.
3. **Check cloud account state.** Read `users/{uid}/backups/guest_local_copy_v1` and apply §6.3 decision table. Fail closed on uncertainty.
4. **Read consistent local snapshot.** Read all eligible local records from SQLite in one logical snapshot (transaction/read batch). Collect: categories, checklists, checklist_items, templates, template_items, daily_checklist_entries where `is_demo == 0`. Record selected counts.
5. **Exclude demo history.** Filter out any `daily_checklist_entries.is_demo == 1` rows. Do not upload reminder settings.
6. **Map local records to deterministic document IDs.** Build full write plan (doc path + payload) before/while uploading. Validate parent references (checklist/template IDs exist for items).
7. **Upload in safe batches.** Use Firestore batched writes/transactions in chunks <= 450 operations (safety margin under Firestore 500 writes/request limit). Recommended order: metadata(`in_progress`) -> categories -> checklists -> checklist items -> templates -> template items -> daily entries -> metadata(`completed`). Use `set()` with deterministic IDs.
8. **Track progress and failures.** Update `uploadedCounts`/`updatedAt` after successful batch commits (or track locally in memory and persist final state). On failure, write `status='failed'` with sanitized error when possible.
9. **Mark backup complete only after all required records succeed.** Set `status='completed'`, `completedAt`, final counts only when every selected record has been written/confirmed.
10. **Preserve all SQLite data.** No local deletes/updates/migrations. Local guest dataset remains usable offline regardless of backup outcome.

### 7.1 Partial failures / resume

- Firestore batch commits are atomic per batch. A failure may leave some previous batches committed and current batch uncommitted.
- Because IDs are deterministic, resuming replays the same writes safely.
- Do not mark `completed` unless all selected records were committed.
- If app crashes mid-backup, metadata remains `in_progress`; next manual attempt detects incomplete state and resumes/retries idempotently.
- For large datasets, batches should be bounded and ordered; daily entries may require multiple batches.

## 8. Security Rules design (proposed, not deployed)

```rules
rules_version = '2';
service cloud.firestore {
  match /databases/{database}/documents {

    function isSignedIn() {
      return request.auth != null;
    }

    function isOwner(uid) {
      return isSignedIn() && request.auth.uid == uid;
    }

    // Optional schema guards for COPY (proposed)
    function isValidBackupStatus(status) {
      return status in ['in_progress', 'completed', 'failed'];
    }

    match /users/{uid} {
      allow read, write: if isOwner(uid);

      match /backups/{backupId} {
        allow read: if isOwner(uid);
        allow create, update: if isOwner(uid)
          && request.resource.data.ownerUid == uid
          && request.resource.data.backupId == backupId
          && isValidBackupStatus(request.resource.data.status);
        allow delete: if false; // keep audit/guard metadata
      }

      match /categories/{categoryDocId} {
        allow read: if isOwner(uid);
        allow create, update: if isOwner(uid)
          && request.resource.data.ownerUid == uid;
        allow delete: if false; // COPY design does not need delete
      }

      match /checklists/{checklistDocId} {
        allow read: if isOwner(uid);
        allow create, update: if isOwner(uid)
          && request.resource.data.ownerUid == uid;
        allow delete: if false;

        match /items/{itemDocId} {
          allow read: if isOwner(uid);
          allow create, update: if isOwner(uid)
            && request.resource.data.ownerUid == uid;
          allow delete: if false;
        }
      }

      match /templates/{templateDocId} {
        allow read: if isOwner(uid);
        allow create, update: if isOwner(uid)
          && request.resource.data.ownerUid == uid;
        allow delete: if false;

        match /items/{itemDocId} {
          allow read: if isOwner(uid);
          allow create, update: if isOwner(uid)
            && request.resource.data.ownerUid == uid;
          allow delete: if false;
        }
      }

      match /daily_entries/{entryDocId} {
        allow read: if isOwner(uid);
        allow create, update: if isOwner(uid)
          && request.resource.data.ownerUid == uid
          && request.resource.data.isDemo == false;
        allow delete: if false;
      }
    }

    // Default deny
    match /{document=**} {
      allow read, write: if false;
    }
  }
}
```

### 8.1 Rule intent

- Authentication required for all user data.
- Access restricted to `request.auth.uid == uid` path owner.
- No cross-user reads/writes.
- No public reads/writes.
- Backup metadata protected under same owner path; delete denied.
- Daily entry writes reject demo rows (`isDemo == false`).

### 8.2 Rule testing before implementation (proposed)

- Use Firebase Emulator Suite (Firestore emulator + Auth emulator) only; no production deploy.
- Test cases:
  - unauthenticated read/write denied for all `users/{uid}/...` paths.
  - authenticated user A can read/write own `users/A/...` docs.
  - authenticated user A denied reading/writing `users/B/...`.
  - create/update denied when `ownerUid` does not match `uid`.
  - daily entry with `isDemo == true` write denied.
  - backup metadata status outside allowed enum denied.
  - delete denied for backup/data docs.
- Run rules unit tests in CI/local before any real Firestore enablement.

## 9. Technical risks and unresolved questions

1. **Local ID stability after reinstall (risk):** autoincrement IDs can change after DB recreation/reinstall. Deterministic IDs based on local IDs are idempotent for the same DB instance but not globally stable across reinstalls. Future mitigation: persist UUID `cloud_id` (existing unused column) before backup.
2. **Guest-session ambiguity is currently implemented opposite to approved decision (known current behavior):** code currently keeps Firebase session when guest is chosen. Approved decision requires sign-out before entering Guest Mode; this is a future implementation change (not done now).
3. **No local backup-state table (by constraint):** authoritative state is in Firestore metadata. Offline/failed reads mean fail-closed.
4. **Null `source_item_id` daily entries:** rare but schema allows; local uniqueness is only guaranteed for non-null source_item_id. Fallback doc ID uses local row id (`day_{date}_local_{id}`).
5. **Category identity is name-based in local data:** items store category text, not FK. Backup preserves denormalized text to match current behavior.
6. **Large history volume:** many daily entries may exceed one batch; chunking and progress tracking are required.
7. **Existing-cloud-data but missing metadata (inconsistent state):** defensive check should block auto-copy; may require admin/dev reconciliation tool later.
8. **Clock/timestamp format:** local timestamps are ISO-8601 UTC strings; keep as strings in cloud for fidelity (plus Firestore `backedUpAt` timestamp).
9. **Security Rules scope:** rules above are design-only; field-level validation can be tightened further during implementation (e.g., weekday range, required keys, schemaVersion == 3).

## 10. Confirmation

- Design only. No production Dart/Kotlin files modified.
- No dependencies added.
- No Firestore database created.
- No Security Rules deployed.
- No backup/restore/synchronization implemented.
- No SQLite schema modified.
- `user_id = 'local'` not repurposed.
- No local data deleted or mutated.
- Unrelated working-tree changes were not modified.

**Recommended next step (after approval):** Stage 3 Step 3 implementation planning — minimal manual "Copy local guest data to cloud" flow, starting with guest-session sign-out decision implementation and Firestore rules/emulator tests, then idempotent copy service. No auto-merge, no restore, no sync listeners.
