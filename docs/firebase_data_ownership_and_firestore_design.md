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

### 5.3 Limitations of SQLite autoincrement IDs (explicit)

- **SQLite autoincrement IDs are stable only within the same database lineage** (the same `dalana.db` file/history).
- **Reinstall/database recreation may produce different IDs** for the same logical record (e.g., after uninstall/reinstall, DB deletion, DB recreation, import/restore from another DB file, or reseeding/rebuild scenarios).
- Existing `cloud_id` fields are present in SQLite/models but are **currently unused**; they remain unused in this design.
- **No migration or `cloud_id` generation should be implemented in this design step.** (Future-only option: generate/persist UUID `cloud_id` before upload to improve cross-reinstall identity.)
- Therefore local-ID-based deterministic IDs guarantee idempotency for **the same local DB instance/snapshot lineage**, not universal cross-reinstall identity.
- Natural-key IDs are used where strong local natural keys exist (`weekday` for checklists; `date+source_item_id` for most daily entries). For categories/templates/items without natural global keys in the current schema, local ID is the least risky existing stable key.
## 6. Existing-cloud-data detection & backup state

### 6.1 Authoritative metadata document

- **Path:** `users/{uid}/backups/guest_local_copy_v1`
- **Purpose:** authoritative gate/progress marker for the initial guest-local COPY. It is required for state tracking and concurrency control, but **it is not the only existing-data signal**.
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
| `selectedCounts` | map | yes | eligible records selected: `categories`, `checklists`, `checklistItems`, `templates`, `templateItems`, `dailyEntries` (demo excluded) |
| `uploadedCounts` | map | yes | successfully committed records per type |
| `failedCounts` | map | yes | failed/uncommitted records per type for the last attempt (0 on success) |
| `totalSelected` | int | yes | sum of selected counts |
| `totalUploaded` | int | yes | sum of uploaded counts |
| `totalFailed` | int | yes | sum of failed counts |
| `lastErrorCode` | string/null | no | sanitized error code/category |
| `lastErrorMessage` | string/null | no | user-safe/debug-limited message (no sensitive data) |

### 6.2 Reliable existing-cloud-data detection (do not rely on metadata alone)

Before allowing the first COPY, the app must determine whether the account already contains DalaNa cloud data.

**Required checks (in order):**
1. **Read backup metadata** `users/{uid}/backups/guest_local_copy_v1`.
2. **Check relevant DalaNa collections for existing data** (lightweight existence queries, e.g. `limit(1)`): `users/{uid}/categories`, `users/{uid}/checklists`, `users/{uid}/templates`, `users/{uid}/daily_entries`.
3. **Nested checklist/template items coverage:** top-level checklist/template docs are the expected parents for normal backups. Item docs live in nested subcollections (`checklists/{id}/items`, `templates/{id}/items`) and cannot be discovered by a single top-level collection query. Coverage is provided by: (a) checking parent `checklists` and `templates` collections (a normal backup writes parents before/with children), and (b) if metadata exists, requiring consistent selected/uploaded counts. **Limitation:** a highly inconsistent partial state containing only orphaned nested item docs with no parent docs and no metadata is not reliably detectable by client-side collection checks alone; this is handled by fail-closed behavior on any detected inconsistency and by creating metadata before data upload (§6.4/§7). The app must never assume "no data" unless the checks it can perform all return empty and metadata is absent.
4. **Decision must be fail-closed** when any check errors (permission/network/timeout/unknown), when results are inconsistent, or when existing records are found without backup metadata.

**Decision table:**

| Condition | Result |
|---|---|
| Metadata missing AND no docs detected in checked collections (`categories`, `checklists`, `templates`, `daily_entries`) | No known DalaNa cloud data for this scope -> **allow first COPY** (subject to metadata-create concurrency guard) |
| Metadata status `completed` | Existing cloud backup present -> **block COPY** (not a new initial backup) |
| Metadata status `in_progress` or `failed` | Prior backup incomplete/interrupted -> **do not treat as completed**; allow only explicit manual **resume/retry** of the same idempotent COPY |
| Metadata missing BUT any existing records found in checked collections | Existing/inconsistent cloud data without metadata -> **fail closed and block initial COPY**. Do not merge, do not overwrite, do not silently repair. |
| Metadata exists but collection presence/counts are inconsistent with completed state | Inconsistent state -> **fail closed/block automatic COPY**; require explicit retry only when safe (in_progress/failed) or manual reconciliation |
| Any detection/read fails (permission/network/unknown) | **Fail closed**; no COPY |

**No silent overwrite/merge:** the app must not create/overwrite business data docs when existing cloud data is detected or state is uncertain.

### 6.3 Backup state transitions (explicit)

**Allowed transitions:**
- `missing -> in_progress` (initial backup start; metadata created first)
- `in_progress -> completed` (only after all required records are successfully committed)
- `in_progress -> failed` (error/abort/cancel/timeout/partial failure)
- `failed -> in_progress` (explicit manual retry of same backup)
- `completed -> (none)` (terminal for this scope)

**Disallowed:** `missing -> completed`, `failed -> completed` without passing through `in_progress` retry flow, `completed -> in_progress/failed`, any transition that treats completed as a new initial backup.

**Clarifications:**
- **Metadata must be created before uploading data.** The first write is the backup metadata doc in `in_progress` (via transaction/concurrency guard below). No category/checklist/template/daily data doc may be uploaded before metadata exists.
- **An interrupted upload must never be marked `completed`.** If the app crashes, loses network, times out, or cannot prove all selected records were committed, status remains `in_progress` or is set to `failed`.
- **Retry must reuse the same backup ID and deterministic document IDs.** Resume/retry uses `guest_local_copy_v1` and the same deterministic doc IDs from §5.
- **A completed backup must not be treated as a new initial backup.** It blocks initial COPY.
- **Progress counters must distinguish selected, successfully committed, and failed records.** `selectedCounts/totalSelected` = eligible local records chosen from snapshot. `uploadedCounts/totalUploaded` = records confirmed committed by successful batch commits. `failedCounts/totalFailed` = records not confirmed committed in the last attempt (or batch failure count mapped to affected records). `completed` is allowed only when `totalUploaded == totalSelected` and `totalFailed == 0`.

### 6.4 Concurrency guard (prevent two devices starting same initial COPY)

Client-side checks alone have a race window (two devices can both observe "no data"). The backup metadata document prevents concurrent initial starts:

- Use a **Firestore transaction** to create/start `users/{uid}/backups/guest_local_copy_v1`.
- Transaction rule: read metadata doc; if missing, create as `in_progress` with selected counts initialized and uploaded/failed zeroed. If present with `failed`, allow transition to `in_progress` for explicit retry. If present with `in_progress`, reject new start (another device/run is active or previous run was interrupted; user may retry only after stale-state handling policy marks failed or explicit resume is confirmed). If `completed`, reject.
- Because the transaction is atomic on that doc, only one client can win the initial create/start transition.
- Optionally include a `leaseOwner`/`attemptId`/`leaseExpiresAt` (proposed metadata field) for stale `in_progress` recovery; if added, only the lease owner may mark completed, and expired leases may be resumed by a new explicit retry transaction. (Proposed addition, not in SQLite.)

**Client-side collection check limitations:** client queries are permission-scoped, limited to visible collections, and not atomic across multiple collections/subcollections. They cannot prove absence of orphaned nested items in every case, and they race with concurrent writers. Therefore collection checks are a defensive precondition, but the metadata transaction is the concurrency control gate, and all uncertainty fails closed.
## 7. Manual COPY backup algorithm (proposed)

1. **Verify authenticated Firebase user.** Require current Firebase user with UID; if absent, abort.
2. **Confirm explicit user action.** Manual button/tap + confirmation dialog in UI (future implementation). No auto-run on sign-in/startup.
3. **Check cloud account state.** Read `users/{uid}/backups/guest_local_copy_v1` **and** perform defensive existence checks on relevant DalaNa collections (`categories`, `checklists`, `templates`, `daily_entries`; nested item coverage per §6.2). Apply §6.2 decision table. Fail closed on uncertainty/inconsistency.
4. **Read consistent local snapshot.** Read all eligible local records from SQLite in one logical snapshot (transaction/read batch). Collect: categories, checklists, checklist_items, templates, template_items, daily_checklist_entries where `is_demo == 0`. Record `selectedCounts`/`totalSelected`.
5. **Exclude demo history.** Filter out any `daily_checklist_entries.is_demo == 1` rows. Do not upload reminder settings.
6. **Map local records to deterministic document IDs.** Build full write plan (doc path + payload) before/while uploading. Validate parent references (checklist/template IDs exist for items).
7. **Create/update backup metadata before uploading data (required).** Use a Firestore transaction to create or transition `users/{uid}/backups/guest_local_copy_v1` to `in_progress` per §6.3/§6.4. Only after this succeeds may data docs be uploaded.
8. **Upload in safe batches.** Use Firestore batched writes in chunks <= 450 operations (safety margin under Firestore 500 writes/request limit). Recommended order: categories -> checklists -> checklist items -> templates -> template items -> daily entries -> final metadata(`completed`). Use `set()` with deterministic IDs.
9. **Track progress and failures.** After each successful batch commit, update `uploadedCounts`/`totalUploaded` (and `updatedAt`) in metadata. On failure, record `failedCounts`/`totalFailed`, sanitized error, and set status to `failed` when possible. Never mark completed on partial/uncertain outcome.
10. **Mark backup complete only after all required records succeed.** Set `status='completed'`, `completedAt`, final counts only when every selected record has been committed and `totalUploaded == totalSelected && totalFailed == 0`.
11. **Preserve all SQLite data.** No local deletes/updates/migrations. Local guest dataset remains usable offline regardless of backup outcome.

### 7.1 Partial failures / resume

- Firestore batch commits are atomic per batch. A failure may leave some previous batches committed and current batch uncommitted.
- Because IDs are deterministic, resuming replays the same writes safely.
- Do not mark `completed` unless all selected records were committed.
- If app crashes mid-backup, metadata remains `in_progress` (or `failed` if failure was recorded); next manual attempt detects incomplete state and resumes/retries idempotently using the same backup ID and deterministic IDs.
- For large datasets, batches should be bounded and ordered; daily entries may require multiple batches.
- A completed backup is terminal for this scope and must not be restarted as a new initial COPY.
## 8. Security Rules design (proposed, not deployed)

### 8.1 Rules proposal (COPY-only stage)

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

    function isValidBackupStatus(status) {
      return status in ['in_progress', 'completed', 'failed'];
    }

    function validBackupTransition(oldStatus, newStatus) {
      return (oldStatus == 'in_progress' && (newStatus == 'completed' || newStatus == 'failed'))
          || (oldStatus == 'failed' && newStatus == 'in_progress')
          || (oldStatus == 'in_progress' && newStatus == 'in_progress');
    }

    function isString(v) { return v is string; }
    function isInt(v) { return v is int; }
    function isBool(v) { return v is bool; }
    function isTimestamp(v) { return v is timestamp; }
    function isStringOrNull(v) { return v == null || v is string; }

    function ownsDoc(uid) {
      return request.resource.data.ownerUid == uid;
    }

    function unchangedOwner() {
      return !('ownerUid' in resource.data) || request.resource.data.ownerUid == resource.data.ownerUid;
    }

    function validCommonBackupDoc(uid) {
      return ownsDoc(uid)
        && request.resource.data.sourceProfile == 'local'
        && isInt(request.resource.data.sourceLocalId)
        && isInt(request.resource.data.schemaVersion)
        && isString(request.resource.data.backupId)
        && isString(request.resource.data.createdAtLocal)
        && isString(request.resource.data.updatedAtLocal)
        && (isString(request.resource.data.backedUpAt) || isTimestamp(request.resource.data.backedUpAt));
    }

    match /users/{uid} {
      allow read, write: if isOwner(uid);

      match /backups/{backupId} {
        allow read: if isOwner(uid);

        allow create: if isOwner(uid)
          && backupId == 'guest_local_copy_v1'
          && ownsDoc(uid)
          && request.resource.data.backupId == backupId
          && request.resource.data.sourceProfile == 'local'
          && request.resource.data.mode == 'copy'
          && request.resource.data.status == 'in_progress'
          && isInt(request.resource.data.schemaVersion)
          && isInt(request.resource.data.totalSelected)
          && isInt(request.resource.data.totalUploaded)
          && isInt(request.resource.data.totalFailed)
          && request.resource.data.selectedCounts is map
          && request.resource.data.uploadedCounts is map
          && request.resource.data.failedCounts is map;

        allow update: if isOwner(uid)
          && backupId == 'guest_local_copy_v1'
          && ownsDoc(uid)
          && unchangedOwner()
          && request.resource.data.backupId == resource.data.backupId
          && request.resource.data.sourceProfile == resource.data.sourceProfile
          && request.resource.data.mode == resource.data.mode
          && request.resource.data.schemaVersion == resource.data.schemaVersion
          && isValidBackupStatus(request.resource.data.status)
          && validBackupTransition(resource.data.status, request.resource.data.status)
          && isInt(request.resource.data.totalSelected)
          && isInt(request.resource.data.totalUploaded)
          && isInt(request.resource.data.totalFailed)
          && request.resource.data.selectedCounts is map
          && request.resource.data.uploadedCounts is map
          && request.resource.data.failedCounts is map;

        allow delete: if false; // COPY-only stage: no backup metadata deletion
      }

      match /categories/{categoryDocId} {
        allow read: if isOwner(uid);
        allow create: if isOwner(uid)
          && validCommonBackupDoc(uid)
          && isString(request.resource.data.name)
          && isString(request.resource.data.nameNormalized)
          && isInt(request.resource.data.position);
        allow update: if isOwner(uid)
          && validCommonBackupDoc(uid)
          && unchangedOwner()
          && request.resource.data.sourceLocalId == resource.data.sourceLocalId
          && request.resource.data.sourceProfile == resource.data.sourceProfile
          && isString(request.resource.data.name)
          && isString(request.resource.data.nameNormalized)
          && isInt(request.resource.data.position);
        allow delete: if false; // COPY-only stage
      }

      match /checklists/{checklistDocId} {
        allow read: if isOwner(uid);
        allow create: if isOwner(uid)
          && validCommonBackupDoc(uid)
          && isString(request.resource.data.name)
          && isInt(request.resource.data.weekday);
        allow update: if isOwner(uid)
          && validCommonBackupDoc(uid)
          && unchangedOwner()
          && request.resource.data.sourceLocalId == resource.data.sourceLocalId
          && request.resource.data.sourceProfile == resource.data.sourceProfile
          && isString(request.resource.data.name)
          && isInt(request.resource.data.weekday);
        allow delete: if false;

        match /items/{itemDocId} {
          allow read: if isOwner(uid);
          allow create: if isOwner(uid)
            && validCommonBackupDoc(uid)
            && isInt(request.resource.data.sourceChecklistLocalId)
            && isInt(request.resource.data.checklistWeekday)
            && isString(request.resource.data.category)
            && isString(request.resource.data.name)
            && isInt(request.resource.data.position);
          allow update: if isOwner(uid)
            && validCommonBackupDoc(uid)
            && unchangedOwner()
            && request.resource.data.sourceLocalId == resource.data.sourceLocalId
            && request.resource.data.sourceProfile == resource.data.sourceProfile
            && request.resource.data.sourceChecklistLocalId == resource.data.sourceChecklistLocalId
            && isString(request.resource.data.category)
            && isString(request.resource.data.name)
            && isInt(request.resource.data.position);
          allow delete: if false;
        }
      }

      match /templates/{templateDocId} {
        allow read: if isOwner(uid);
        allow create: if isOwner(uid)
          && validCommonBackupDoc(uid)
          && isString(request.resource.data.name);
        allow update: if isOwner(uid)
          && validCommonBackupDoc(uid)
          && unchangedOwner()
          && request.resource.data.sourceLocalId == resource.data.sourceLocalId
          && request.resource.data.sourceProfile == resource.data.sourceProfile
          && isString(request.resource.data.name);
        allow delete: if false;

        match /items/{itemDocId} {
          allow read: if isOwner(uid);
          allow create: if isOwner(uid)
            && validCommonBackupDoc(uid)
            && isInt(request.resource.data.sourceTemplateLocalId)
            && isString(request.resource.data.category)
            && isString(request.resource.data.name)
            && isInt(request.resource.data.position);
          allow update: if isOwner(uid)
            && validCommonBackupDoc(uid)
            && unchangedOwner()
            && request.resource.data.sourceLocalId == resource.data.sourceLocalId
            && request.resource.data.sourceProfile == resource.data.sourceProfile
            && request.resource.data.sourceTemplateLocalId == resource.data.sourceTemplateLocalId
            && isString(request.resource.data.category)
            && isString(request.resource.data.name)
            && isInt(request.resource.data.position);
          allow delete: if false;
        }
      }

      match /daily_entries/{entryDocId} {
        allow read: if isOwner(uid);
        allow create: if isOwner(uid)
          && validCommonBackupDoc(uid)
          && isString(request.resource.data.checklistDate)
          && (request.resource.data.sourceItemLocalId == null || isInt(request.resource.data.sourceItemLocalId))
          && isString(request.resource.data.category)
          && isString(request.resource.data.name)
          && isInt(request.resource.data.position)
          && isBool(request.resource.data.isCompleted)
          && isStringOrNull(request.resource.data.completedAtLocal)
          && request.resource.data.isDemo == false; // demo exclusion
        allow update: if isOwner(uid)
          && validCommonBackupDoc(uid)
          && unchangedOwner()
          && request.resource.data.sourceLocalId == resource.data.sourceLocalId
          && request.resource.data.sourceProfile == resource.data.sourceProfile
          && request.resource.data.isDemo == false
          && isBool(request.resource.data.isCompleted);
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

### 8.2 What rules can enforce vs. what the app must enforce

**Rules can enforce (server-side):**
- Authentication and UID path ownership (`request.auth.uid == uid`).
- `ownerUid` must match path UID on create/update; ownership metadata cannot be changed on update (`unchangedOwner()`).
- Required fields/types for known doc shapes (basic validation shown above).
- Valid backup status enum and allowed status transitions for backup metadata updates.
- Deletion denied for backup records and user data during COPY-only stage.
- Daily history demo exclusion (`isDemo == false`).
- No public reads/writes.

**Rules cannot fully enforce (application responsibility):**
- That "existing cloud data" was exhaustively searched across collections/subcollections before a first COPY (rules cannot query collections; client performs detection per §6.2).
- That `totalSelected/totalUploaded/totalFailed` are mathematically truthful to the local snapshot (rules can require types/presence, not cross-document/global counting truth).
- That a partial upload is never marked completed (rules allow `in_progress -> completed` transition shape; app must only perform it after all commits succeed).
- That deterministic IDs map to the intended local records (rules can partially validate fields, not local DB lineage).
- That nested item parent exists for every uploaded item unless rules add `get()`/`exists()` checks (see 8.3 access limits).
- Stale-lease recovery policy decisions (if `leaseOwner/attemptId/leaseExpiresAt` is added later).

### 8.3 Firestore Rules access-call limits and rule structure

- Firestore Security Rules have limits for document access calls (`get()`/`exists()`): max **10** per single-document request, **20** per multi-document/batched-write request (current Firestore limits; verify before implementation). Each call also counts toward request latency/cost.
- The proposed structure **avoids `get()`/`exists()` entirely** for normal create/update checks by using path ownership (`uid`), document-local field validation, and status-transition checks on the same backup metadata doc. This keeps access-call usage at **0** for standard operations and safely below batch limits.
- If future rules add parent-existence checks (e.g., checklist item requires checklist doc), keep them minimal: at most 1 `exists()` per item write, and ensure batched writes remain under 20 access calls total. Do not add multi-hop existence checks in COPY-only stage.
- App-side detection uses normal reads/queries (not rules `get()` calls) and is subject to client permissions and fail-closed behavior.

### 8.4 Rule testing before implementation (proposed)

- Use Firebase Emulator Suite (Firestore emulator + Auth emulator) only; no production deploy.
- Test cases:
  - unauthenticated read/write denied for all `users/{uid}/...` paths.
  - authenticated user A can read/write own `users/A/...` docs.
  - authenticated user A denied reading/writing `users/B/...`.
  - create/update denied when `ownerUid` does not match `uid`.
  - update denied when client attempts to change `ownerUid`, `sourceProfile`, `sourceLocalId`, or backup identity fields.
  - daily entry with `isDemo == true` write denied.
  - backup metadata status outside allowed enum denied.
  - disallowed backup transitions denied (e.g., `missing -> completed`, `failed -> completed`, `completed -> in_progress`); allowed transitions accepted.
  - delete denied for backup metadata and all COPY data docs.
  - batch write with validated docs succeeds and remains within access-call limits (no `get()`/`exists()` in baseline rules).
- Run rules unit tests in CI/local before any real Firestore enablement.
## 9. Technical risks and unresolved questions

1. **Local ID stability after reinstall (risk):** autoincrement IDs are stable only within the same DB lineage; reinstall/DB recreation may produce different IDs. Deterministic IDs based on local IDs are idempotent for the same DB instance but not globally stable across reinstalls. Existing `cloud_id` fields are unused; no migration/`cloud_id` generation in this design step.
2. **Guest-session ambiguity is currently implemented opposite to approved decision (known current behavior):** code currently keeps Firebase session when guest is chosen. Approved decision requires sign-out before entering Guest Mode; this is a future implementation change (not done now).
3. **No local backup-state table (by constraint):** authoritative state is in Firestore metadata. Offline/failed reads mean fail-closed.
4. **Client-side existing-data detection limits:** metadata is not the only signal, but collection checks are not atomic across collections/subcollections and cannot reliably detect every orphaned-nested-item inconsistency. Rules cannot query collections. Detection therefore fails closed; metadata transaction is the concurrency gate.
5. **Null `source_item_id` daily entries:** rare but schema allows; local uniqueness is only guaranteed for non-null source_item_id. Fallback doc ID uses local row id (`day_{YYYYMMDD}_local_{id}`).
6. **Category identity is name-based in local data:** items store category text, not FK. Backup preserves denormalized text to match current behavior.
7. **Large history volume:** many daily entries may exceed one batch; chunking and progress tracking are required.
8. **Existing-cloud-data but missing metadata (inconsistent state):** defensive check blocks initial COPY; may require admin/dev reconciliation tool later.
9. **Security Rules scope/access limits:** rules are design-only and avoid `get()`/`exists()` (0 access calls) to stay under Firestore access-call limits (10 per single-doc request, 20 per multi-doc/batch request; verify before implementation). Rules enforce auth/ownership/shape/status transitions/demo exclusion/delete denial, but app must enforce truthful counts, exhaustive pre-copy detection, and "never mark completed on partial/uncertain upload".
10. **Clock/timestamp format:** local timestamps are ISO-8601 UTC strings; keep as strings in cloud for fidelity (plus Firestore `backedUpAt` timestamp).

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
