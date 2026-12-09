import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dalana_app/models/cloud_backup_snapshot.dart';
import 'package:dalana_app/services/cloud_backup_coordinator_service.dart';
import 'package:dalana_app/services/cloud_backup_export_service.dart';
import 'package:dalana_app/services/cloud_backup_uploader_service.dart';
import 'package:dalana_app/services/firebase_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeUser extends Fake implements User {
  _FakeUser(this._uid);
  final String _uid;
  @override
  String get uid => _uid;
}

class _FakeFirebaseService implements FirebaseService {
  _FakeFirebaseService({User? currentUser}) : _currentUser = currentUser; // ignore: prefer_initializing_formals
  User? _currentUser;
  @override
  User? get currentUser => _currentUser;
  @override
  Stream<User?> authStateChanges() => Stream<User?>.value(_currentUser);
  @override
  Future<UserCredential> createAccountWithEmail({required String email, required String password}) => throw UnimplementedError();
  @override
  Future<UserCredential> signInWithEmail({required String email, required String password}) => throw UnimplementedError();
  @override
  Future<void> signOut() async => _currentUser = null;
}

class _FakeExportService implements CloudBackupExportService {
  _FakeExportService(this.snapshot);
  final CloudBackupSnapshot snapshot;
  int calls = 0;
  @override
  Future<CloudBackupSnapshot> buildSnapshot() async {
    calls++;
    return snapshot;
  }
  @override
  void validateSnapshotForTesting(CloudBackupSnapshot snapshot) {}
}

class _MemoryStore implements CloudBackupStore {
  BackupMetadataRecord? metadata;
  final Set<String> existingCollections = <String>{};
  Object? markFailedError;
  Object? updateProgressError;
  Object? completeError;
  int createCalls = 0;
  int retryCalls = 0;
  int markFailedCalls = 0;
  int updateProgressCalls = 0;
  int completeCalls = 0;
  String? lastErrorCode;
  String? lastErrorMessage;

  @override
  Future<BackupMetadataRecord?> getBackupMetadata(String uid) async => metadata;
  @override
  Future<bool> hasAnyDocuments({required String uid, required String collection}) async => existingCollections.contains(collection);

  @override
  Future<void> createInitialBackupMetadata({required String uid, required String backupId, required Map<String, int> selectedCounts, required int totalSelected, String? appVersion}) async {
    createCalls++;
    if (metadata != null) throw CloudBackupException('Backup metadata already exists; creation must be one-time.');
    metadata = BackupMetadataRecord(ownerUid: uid, backupId: backupId, sourceProfile: 'local', mode: 'copy', status: CloudBackupStatus.inProgress, schemaVersion: 3, startedAt: DateTime.utc(2026, 1, 1), updatedAt: DateTime.utc(2026, 1, 1), completedAt: null, selectedCounts: selectedCounts, uploadedCounts: CloudBackupCoordinatorService.zeroCounts(), failedCounts: CloudBackupCoordinatorService.zeroCounts(), totalSelected: totalSelected, totalUploaded: 0, totalFailed: 0, lastErrorCode: null, lastErrorMessage: null, appVersion: appVersion);
  }

  @override
  Future<void> retryFailedBackupMetadata({required String uid, required String backupId, String? appVersion}) async {
    retryCalls++;
    final existing = metadata;
    if (existing == null || existing.status != CloudBackupStatus.failed) throw CloudBackupException('Only failed backup metadata can transition to in_progress retry.');
    metadata = BackupMetadataRecord(ownerUid: existing.ownerUid, backupId: existing.backupId, sourceProfile: existing.sourceProfile, mode: existing.mode, status: CloudBackupStatus.inProgress, schemaVersion: existing.schemaVersion, startedAt: existing.startedAt, updatedAt: DateTime.utc(2026, 1, 2), completedAt: null, selectedCounts: existing.selectedCounts, uploadedCounts: existing.uploadedCounts, failedCounts: CloudBackupCoordinatorService.zeroCounts(), totalSelected: existing.totalSelected, totalUploaded: existing.totalUploaded, totalFailed: 0, lastErrorCode: null, lastErrorMessage: null, appVersion: appVersion ?? existing.appVersion);
  }

  @override
  Future<void> markBackupFailed({required String uid, required String backupId, String? errorCode, String? errorMessage}) async {
    markFailedCalls++;
    lastErrorCode = errorCode;
    lastErrorMessage = errorMessage;
    if (markFailedError != null) throw markFailedError!;
    final existing = metadata;
    if (existing == null) throw CloudBackupException('Cannot mark backup failed because metadata is missing.');
    if (existing.status == CloudBackupStatus.completed) throw CloudBackupException('Completed backup metadata cannot be marked as failed.');
    metadata = BackupMetadataRecord(ownerUid: existing.ownerUid, backupId: existing.backupId, sourceProfile: existing.sourceProfile, mode: existing.mode, status: CloudBackupStatus.failed, schemaVersion: existing.schemaVersion, startedAt: existing.startedAt, updatedAt: DateTime.utc(2026, 1, 2), completedAt: null, selectedCounts: existing.selectedCounts, uploadedCounts: existing.uploadedCounts, failedCounts: existing.failedCounts, totalSelected: existing.totalSelected, totalUploaded: existing.totalUploaded, totalFailed: existing.totalFailed, lastErrorCode: errorCode, lastErrorMessage: errorMessage, appVersion: existing.appVersion);
  }

  @override
  Future<void> updateBackupProgress({required String uid, required String backupId, required Map<String, int> selectedCounts, required Map<String, int> uploadedCounts, required Map<String, int> failedCounts, required int totalSelected, required int totalUploaded, required int totalFailed}) async {
    updateProgressCalls++;
    if (updateProgressError != null) throw updateProgressError!;
    final existing = metadata;
    if (existing == null) throw CloudBackupException('Cannot update backup progress because metadata is missing.');
    if (existing.status != CloudBackupStatus.inProgress) throw CloudBackupException('Backup progress can only be updated while in_progress.');
    metadata = BackupMetadataRecord(ownerUid: existing.ownerUid, backupId: existing.backupId, sourceProfile: existing.sourceProfile, mode: existing.mode, status: CloudBackupStatus.inProgress, schemaVersion: existing.schemaVersion, startedAt: existing.startedAt, updatedAt: DateTime.utc(2026, 1, 2), completedAt: null, selectedCounts: selectedCounts, uploadedCounts: uploadedCounts, failedCounts: failedCounts, totalSelected: totalSelected, totalUploaded: totalUploaded, totalFailed: totalFailed, lastErrorCode: null, lastErrorMessage: null, appVersion: existing.appVersion);
  }

  @override
  Future<void> completeBackup({required String uid, required String backupId, required Map<String, int> selectedCounts, required Map<String, int> uploadedCounts, required Map<String, int> failedCounts, required int totalSelected, required int totalUploaded, required int totalFailed}) async {
    completeCalls++;
    if (completeError != null) throw completeError!;
    final existing = metadata;
    if (existing == null) throw CloudBackupException('Cannot complete backup because metadata is missing.');
    if (existing.status == CloudBackupStatus.completed) throw CloudBackupException('Backup metadata is already completed.');
    if (existing.status != CloudBackupStatus.inProgress) throw CloudBackupException('Only in_progress backup metadata can be completed.');
    if (totalFailed != 0 || totalUploaded != totalSelected) throw CloudBackupException('Cannot complete backup with inconsistent totals.');
    metadata = BackupMetadataRecord(ownerUid: existing.ownerUid, backupId: existing.backupId, sourceProfile: existing.sourceProfile, mode: existing.mode, status: CloudBackupStatus.completed, schemaVersion: existing.schemaVersion, startedAt: existing.startedAt, updatedAt: DateTime.utc(2026, 1, 3), completedAt: DateTime.utc(2026, 1, 3), selectedCounts: selectedCounts, uploadedCounts: uploadedCounts, failedCounts: failedCounts, totalSelected: totalSelected, totalUploaded: totalUploaded, totalFailed: totalFailed, lastErrorCode: null, lastErrorMessage: null, appVersion: existing.appVersion);
  }
}

class _FakeDataStore implements CloudBackupDataStore {
  final Map<String, Map<String, Object?>> existing = <String, Map<String, Object?>>{};
  final List<List<CloudBackupDocWrite>> committedBatches = <List<CloudBackupDocWrite>>[];
  int failCommitAtBatch = -1;
  Object commitError = StateError('batch failed');
  bool failExists = false;

  static String key(List<String> segs) => segs.join('/');

  @override
  Future<Map<String, Object?>?> getExistingDocData(List<String> pathSegments) async {
    if (failExists) throw StateError('network');
    return existing[key(pathSegments)];
  }

  @override
  Future<void> commitWriteBatch(List<CloudBackupDocWrite> writes) async {
    final nextIndex = committedBatches.length;
    if (failCommitAtBatch == nextIndex) throw commitError;
    committedBatches.add(writes);
    for (final w in writes) {
      existing[key(w.pathSegments)] = Map<String, Object?>.from(w.data);
    }
  }
}

class _DroppingDataStore implements CloudBackupDataStore {
  _DroppingDataStore({required this.dropKey});
  final String dropKey;
  final Map<String, Map<String, Object?>> _existing = <String, Map<String, Object?>>{};
  @override
  Future<Map<String, Object?>?> getExistingDocData(List<String> pathSegments) async {
    final k = _FakeDataStore.key(pathSegments);
    if (k == dropKey) return null;
    return _existing[k];
  }
  @override
  Future<void> commitWriteBatch(List<CloudBackupDocWrite> writes) async {
    for (final w in writes) {
      final k = _FakeDataStore.key(w.pathSegments);
      if (k == dropKey) continue;
      _existing[k] = Map<String, Object?>.from(w.data);
    }
  }
}

CloudBackupSnapshot _sampleSnapshot({int dailyCount = 1}) {
  return CloudBackupSnapshot(
    backupId: CloudBackupSnapshot.expectedBackupId,
    sourceProfile: CloudBackupSnapshot.expectedSourceProfile,
    schemaVersion: CloudBackupSnapshot.expectedSchemaVersion,
    mode: CloudBackupSnapshot.expectedMode,
    categories: const [
      CategoryExportRecord(firestoreDocId: 'cat_1', sourceLocalId: 1, name: 'Work', nameNormalized: 'work', position: 0, createdAtLocal: '2026-01-01T00:00:00.000', updatedAtLocal: '2026-01-01T00:00:00.000'),
    ],
    checklists: const [
      ChecklistExportRecord(firestoreDocId: 'weekday_1', sourceLocalId: 10, name: 'Mon', weekday: 1, createdAtLocal: '2026-01-01T00:00:00.000', updatedAtLocal: '2026-01-01T00:00:00.000'),
    ],
    checklistItems: const [
      ChecklistItemExportRecord(firestoreDocId: 'item_100', parentChecklistFirestoreDocId: 'weekday_1', sourceLocalId: 100, sourceChecklistLocalId: 10, checklistWeekday: 1, category: 'Work', name: 'Task', position: 0, createdAtLocal: '2026-01-01T00:00:00.000', updatedAtLocal: '2026-01-01T00:00:00.000'),
    ],
    templates: const [
      TemplateExportRecord(firestoreDocId: 'tpl_20', sourceLocalId: 20, name: 'Routine', createdAtLocal: '2026-01-01T00:00:00.000', updatedAtLocal: '2026-01-01T00:00:00.000'),
    ],
    templateItems: const [
      TemplateItemExportRecord(firestoreDocId: 'titem_200', parentTemplateFirestoreDocId: 'tpl_20', sourceLocalId: 200, sourceTemplateLocalId: 20, category: 'Work', name: 'Step', position: 0, createdAtLocal: '2026-01-01T00:00:00.000', updatedAtLocal: '2026-01-01T00:00:00.000'),
    ],
    dailyEntries: List.generate(dailyCount, (i) {
      final day = (i + 1).toString().padLeft(2, '0');
      return DailyEntryExportRecord(firestoreDocId: 'de_2026-01-${day}_10_100', sourceLocalId: 300 + i, checklistDate: '2026-01-$day', sourceItemLocalId: 100, category: 'Work', name: 'Task', position: 0, isCompleted: i.isEven, completedAtLocal: i.isEven ? '2026-01-$day' : null, isDemo: false, createdAtLocal: '2026-01-01T00:00:00.000', updatedAtLocal: '2026-01-01T00:00:00.000');
    }),
  );
}

CloudBackupSnapshot _emptySnapshot() => const CloudBackupSnapshot(backupId: CloudBackupSnapshot.expectedBackupId, sourceProfile: CloudBackupSnapshot.expectedSourceProfile, schemaVersion: CloudBackupSnapshot.expectedSchemaVersion, mode: CloudBackupSnapshot.expectedMode, categories: [], checklists: [], checklistItems: [], templates: [], templateItems: [], dailyEntries: []);

void main() {
  group('CloudBackupUploaderService', () {
    test('unauthenticated upload is blocked', () async {
      final store = _MemoryStore();
      final coordinator = CloudBackupCoordinatorService(store: store, firebaseService: _FakeFirebaseService(currentUser: null));
      final uploader = CloudBackupUploaderService(coordinator: coordinator, exportService: _FakeExportService(_sampleSnapshot()), firebaseService: _FakeFirebaseService(currentUser: null), dataStore: _FakeDataStore());
      expect(() => uploader.uploadGuestLocalBackup(), throwsA(isA<CloudBackupUploadException>()));
      expect(store.createCalls, 0);
    });

    test('empty snapshot creates metadata and completes with zero counts', () async {
      final store = _MemoryStore();
      final coordinator = CloudBackupCoordinatorService(store: store, firebaseService: _FakeFirebaseService(currentUser: _FakeUser('u1')));
      final dataStore = _FakeDataStore();
      final uploader = CloudBackupUploaderService(coordinator: coordinator, exportService: _FakeExportService(_emptySnapshot()), firebaseService: _FakeFirebaseService(currentUser: _FakeUser('u1')), dataStore: dataStore);
      final result = await uploader.uploadGuestLocalBackup();
      expect(result.status, CloudBackupStatus.completed);
      expect(result.totalSelected, 0);
      expect(result.totalUploaded, 0);
      expect(store.metadata?.status, CloudBackupStatus.completed);
      expect(dataStore.committedBatches, isEmpty);
    });

    test('uploads all six groups to exact approved paths/IDs with ownerUid and server timestamp; excludes non-snapshot data', () async {
      final store = _MemoryStore();
      final coordinator = CloudBackupCoordinatorService(store: store, firebaseService: _FakeFirebaseService(currentUser: _FakeUser('u1')));
      final dataStore = _FakeDataStore();
      final uploader = CloudBackupUploaderService(coordinator: coordinator, exportService: _FakeExportService(_sampleSnapshot()), firebaseService: _FakeFirebaseService(currentUser: _FakeUser('u1')), dataStore: dataStore);
      final result = await uploader.uploadGuestLocalBackup();
      expect(result.status, CloudBackupStatus.completed);
      final allWrites = dataStore.committedBatches.expand((b) => b).toList();
      final paths = allWrites.map((w) => _FakeDataStore.key(w.pathSegments)).toSet();
      expect(paths, containsAll(<String>{
        'users/u1/categories/cat_1',
        'users/u1/checklists/weekday_1',
        'users/u1/checklists/weekday_1/items/item_100',
        'users/u1/templates/tpl_20',
        'users/u1/templates/tpl_20/items/titem_200',
        'users/u1/daily_entries/de_2026-01-01_10_100',
      }));
      expect(allWrites, hasLength(6));
      for (final w in allWrites) {
        expect(w.data['ownerUid'], 'u1');
        expect(w.data['backupId'], CloudBackupSnapshot.expectedBackupId);
        expect(w.data['sourceProfile'], 'local');
        expect(w.data['schemaVersion'], 3);
        expect(w.data['backedUpAt'], isA<FieldValue>());
      }
      expect(paths.any((p) => p.contains('reminder') || p.contains('widget') || p.contains('settings')), isFalse);
    });

    test('parent documents are committed before nested children', () async {
      final store = _MemoryStore();
      final coordinator = CloudBackupCoordinatorService(store: store, firebaseService: _FakeFirebaseService(currentUser: _FakeUser('u1')));
      final dataStore = _FakeDataStore();
      final uploader = CloudBackupUploaderService(coordinator: coordinator, exportService: _FakeExportService(_sampleSnapshot()), firebaseService: _FakeFirebaseService(currentUser: _FakeUser('u1')), dataStore: dataStore);
      await uploader.uploadGuestLocalBackup();
      final paths = dataStore.committedBatches.expand((b) => b).map((w) => _FakeDataStore.key(w.pathSegments)).toList();
      expect(paths.indexOf('users/u1/checklists/weekday_1') < paths.indexOf('users/u1/checklists/weekday_1/items/item_100'), isTrue);
      expect(paths.indexOf('users/u1/templates/tpl_20') < paths.indexOf('users/u1/templates/tpl_20/items/titem_200'), isTrue);
    });

    test('splits writes into safe batches (>450) and updates progress accurately', () async {
      final store = _MemoryStore();
      final coordinator = CloudBackupCoordinatorService(store: store, firebaseService: _FakeFirebaseService(currentUser: _FakeUser('u1')));
      final dataStore = _FakeDataStore();
      final snapshot = _sampleSnapshot(dailyCount: 451); // 456 total
      final uploader = CloudBackupUploaderService(coordinator: coordinator, exportService: _FakeExportService(snapshot), firebaseService: _FakeFirebaseService(currentUser: _FakeUser('u1')), dataStore: dataStore);
      final result = await uploader.uploadGuestLocalBackup();
      expect(result.status, CloudBackupStatus.completed);
      expect(dataStore.committedBatches.length, 2);
      expect(dataStore.committedBatches[0].length, 450);
      expect(dataStore.committedBatches[1].length, 6);
      expect(result.totalSelected, 456);
      expect(result.totalUploaded, 456);
      expect(store.updateProgressCalls, greaterThanOrEqualTo(3));
      expect(store.metadata?.uploadedCounts['dailyEntries'], 451);
    });

    test('failed batch does not increase uploaded counters and leaves recoverable failed metadata', () async {
      final store = _MemoryStore();
      final coordinator = CloudBackupCoordinatorService(store: store, firebaseService: _FakeFirebaseService(currentUser: _FakeUser('u1')));
      final dataStore = _FakeDataStore()..failCommitAtBatch = 0;
      final uploader = CloudBackupUploaderService(coordinator: coordinator, exportService: _FakeExportService(_sampleSnapshot()), firebaseService: _FakeFirebaseService(currentUser: _FakeUser('u1')), dataStore: dataStore);
      await expectLater(uploader.uploadGuestLocalBackup(), throwsA(isA<StateError>()));
      expect(store.metadata?.status, CloudBackupStatus.failed);
      expect(store.metadata?.totalUploaded, 0);
      expect(store.metadata?.uploadedCounts['categories'], 0);
      expect(store.markFailedCalls, 1);
      expect(dataStore.existing, isEmpty);
    });

    test('partial upload resumes with same deterministic IDs and does not duplicate logical records; failed retry transition used', () async {
      final snapshot = _sampleSnapshot(dailyCount: 451); // 2 batches
      final store = _MemoryStore();
      final coordinator = CloudBackupCoordinatorService(store: store, firebaseService: _FakeFirebaseService(currentUser: _FakeUser('u1')));
      final dataStore = _FakeDataStore()..failCommitAtBatch = 1;
      final uploader = CloudBackupUploaderService(coordinator: coordinator, exportService: _FakeExportService(snapshot), firebaseService: _FakeFirebaseService(currentUser: _FakeUser('u1')), dataStore: dataStore);

      await expectLater(uploader.uploadGuestLocalBackup(), throwsA(isA<StateError>()));
      expect(store.metadata?.status, CloudBackupStatus.failed);
      expect(store.metadata?.totalUploaded, 450);
      expect(dataStore.existing.length, 450);

      dataStore.failCommitAtBatch = -1;
      final result = await uploader.uploadGuestLocalBackup();
      expect(result.status, CloudBackupStatus.completed);
      expect(store.retryCalls, 1);
      expect(store.createCalls, 1);
      expect(store.metadata?.totalUploaded, 456);
      expect(dataStore.existing.length, 456); // no duplicates
      expect(dataStore.committedBatches.last.length, 6);
    });

    test('completed backup cannot be restarted or overwritten', () async {
      final store = _MemoryStore();
      final coordinator = CloudBackupCoordinatorService(store: store, firebaseService: _FakeFirebaseService(currentUser: _FakeUser('u1')));
      final dataStore = _FakeDataStore();
      final uploader = CloudBackupUploaderService(coordinator: coordinator, exportService: _FakeExportService(_sampleSnapshot()), firebaseService: _FakeFirebaseService(currentUser: _FakeUser('u1')), dataStore: dataStore);
      final result = await uploader.uploadGuestLocalBackup();
      expect(result.status, CloudBackupStatus.completed);
      final completedAt = store.metadata?.completedAt;
      final result2 = await uploader.uploadGuestLocalBackup();
      expect(result2.status, CloudBackupStatus.completed);
      expect(result2.message.toLowerCase(), contains('completed'));
      expect(result2.message.toLowerCase(), contains('not be restarted'));
      expect(store.metadata?.completedAt, completedAt);
      expect(store.createCalls, 1);
      expect(store.retryCalls, 0);
      expect(dataStore.committedBatches.length, 1);
    });

    test('completion is blocked when verification finds an unuploaded record', () async {
      final dropping = _DroppingDataStore(dropKey: 'users/u1/daily_entries/de_2026-01-01_10_100');
      final store = _MemoryStore();
      final uploader = CloudBackupUploaderService(coordinator: CloudBackupCoordinatorService(store: store, firebaseService: _FakeFirebaseService(currentUser: _FakeUser('u1'))), exportService: _FakeExportService(_sampleSnapshot()), firebaseService: _FakeFirebaseService(currentUser: _FakeUser('u1')), dataStore: dropping);
      await expectLater(uploader.uploadGuestLocalBackup(), throwsA(isA<CloudBackupUploadException>()));
      expect(store.metadata?.status, CloudBackupStatus.failed);
      expect(store.completeCalls, 0);
    });

    test('network/permission failure leaves recoverable truthful failed metadata (not completed)', () async {
      final store = _MemoryStore();
      final coordinator = CloudBackupCoordinatorService(store: store, firebaseService: _FakeFirebaseService(currentUser: _FakeUser('u1')));
      final dataStore = _FakeDataStore()..failExists = true;
      final uploader = CloudBackupUploaderService(coordinator: coordinator, exportService: _FakeExportService(_sampleSnapshot()), firebaseService: _FakeFirebaseService(currentUser: _FakeUser('u1')), dataStore: dataStore);
      await expectLater(uploader.uploadGuestLocalBackup(), throwsA(isA<StateError>()));
      expect(store.metadata?.status, CloudBackupStatus.failed);
      expect(store.metadata?.completedAt, isNull);
      expect(store.completeCalls, 0);
    });

    test('coordinator completion guard blocks incomplete or failed-count completion', () async {
      final store = _MemoryStore();
      final coordinator = CloudBackupCoordinatorService(store: store, firebaseService: _FakeFirebaseService(currentUser: _FakeUser('u1')));
      await coordinator.startInitialBackup(selectedCounts: const {'categories':1,'checklists':0,'checklistItems':0,'templates':0,'templateItems':0,'dailyEntries':0}, totalSelected: 1);
      expect(() => coordinator.completeBackup(selectedCounts: const {'categories':1,'checklists':0,'checklistItems':0,'templates':0,'templateItems':0,'dailyEntries':0}, uploadedCounts: const {'categories':0,'checklists':0,'checklistItems':0,'templates':0,'templateItems':0,'dailyEntries':0}, failedCounts: const {'categories':0,'checklists':0,'checklistItems':0,'templates':0,'templateItems':0,'dailyEntries':0}, totalSelected: 1, totalUploaded: 0, totalFailed: 0), throwsA(isA<CloudBackupException>()));
      expect(() => coordinator.completeBackup(selectedCounts: const {'categories':1,'checklists':0,'checklistItems':0,'templates':0,'templateItems':0,'dailyEntries':0}, uploadedCounts: const {'categories':1,'checklists':0,'checklistItems':0,'templates':0,'templateItems':0,'dailyEntries':0}, failedCounts: const {'categories':1,'checklists':0,'checklistItems':0,'templates':0,'templateItems':0,'dailyEntries':0}, totalSelected: 1, totalUploaded: 1, totalFailed: 1), throwsA(isA<CloudBackupException>()));
      expect(store.metadata?.status, CloudBackupStatus.inProgress);
    });

    test('existing deterministic doc with mismatched identity fields is not counted as uploaded', () async {
      final store = _MemoryStore();
      final coordinator = CloudBackupCoordinatorService(store: store, firebaseService: _FakeFirebaseService(currentUser: _FakeUser('u1')));
      final dataStore = _FakeDataStore();
      // Pre-seed a doc at the right path but wrong backup identity/content.
      dataStore.existing['users/u1/categories/cat_1'] = <String, Object?>{
        'ownerUid': 'u1',
        'backupId': 'wrong_backup',
        'sourceProfile': 'local',
        'schemaVersion': 3,
        'sourceLocalId': 1,
      };
      final uploader = CloudBackupUploaderService(coordinator: coordinator, exportService: _FakeExportService(_sampleSnapshot()), firebaseService: _FakeFirebaseService(currentUser: _FakeUser('u1')), dataStore: dataStore);
      final result = await uploader.uploadGuestLocalBackup();
      expect(result.status, CloudBackupStatus.completed);
      // Category was rewritten (not counted as already-uploaded mismatch).
      final writes = dataStore.committedBatches.expand((b) => b).where((w) => _FakeDataStore.key(w.pathSegments) == 'users/u1/categories/cat_1').toList();
      expect(writes.length, 1);
      expect(writes.single.data['backupId'], CloudBackupSnapshot.expectedBackupId);
    });

    test('export is read once and uploader does not touch local DB / only approved paths', () async {
      final store = _MemoryStore();
      final coordinator = CloudBackupCoordinatorService(store: store, firebaseService: _FakeFirebaseService(currentUser: _FakeUser('u1')));
      final export = _FakeExportService(_sampleSnapshot());
      final dataStore = _FakeDataStore();
      final uploader = CloudBackupUploaderService(coordinator: coordinator, exportService: export, firebaseService: _FakeFirebaseService(currentUser: _FakeUser('u1')), dataStore: dataStore);
      await uploader.uploadGuestLocalBackup();
      expect(export.calls, 1);
      final paths = dataStore.committedBatches.expand((b) => b).map((w) => _FakeDataStore.key(w.pathSegments)).toList();
      expect(paths.every((p) => p.startsWith('users/u1/')), isTrue);
      expect(paths.any((p) => p.contains('reminder_settings') || p.contains('widget') || p.contains('auth')), isFalse);
    });
  });
}









