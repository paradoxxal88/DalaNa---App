import 'package:dalana_app/services/cloud_backup_coordinator_service.dart';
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
  // ignore: prefer_initializing_formals
  _FakeFirebaseService({User? currentUser}) : _currentUser = currentUser;
  User? _currentUser;

  @override
  User? get currentUser => _currentUser;

  @override
  Stream<User?> authStateChanges() => Stream<User?>.value(_currentUser);

  @override
  Future<UserCredential> createAccountWithEmail({
    required String email,
    required String password,
  }) => throw UnimplementedError();

  @override
  Future<UserCredential> signInWithEmail({
    required String email,
    required String password,
  }) => throw UnimplementedError();

  @override
  Future<void> signOut() async {
    _currentUser = null;
  }
}

class _FakeBackupStore implements CloudBackupStore {
  BackupMetadataRecord? metadata;
  final Map<String, bool> collectionHasDocs = <String, bool>{
    'categories': false,
    'checklists': false,
    'templates': false,
    'daily_entries': false,
  };

  Object? getMetadataError;
  Object? hasAnyDocumentsError;
  Object? createError;
  Object? retryError;
  Object? markFailedError;

  int createCalls = 0;
  int retryCalls = 0;
  int markFailedCalls = 0;
  Map<String, int>? lastSelectedCounts;
  int? lastTotalSelected;
  String? lastAppVersion;
  String? lastErrorCode;
  String? lastErrorMessage;

  /// If set, getBackupMetadata returns this value once, then [metadata].
  BackupMetadataRecord? metadataOnFirstGet;
  int _getCalls = 0;

  /// Simulates metadata changing between check and transaction.
  BackupMetadataRecord? metadataAtCreateTime;

  @override
  Future<BackupMetadataRecord?> getBackupMetadata(String uid) async {
    _getCalls++;
    if (getMetadataError != null) throw getMetadataError!;
    if (_getCalls == 1 && metadataOnFirstGet != null) return metadataOnFirstGet;
    return metadata;
  }

  @override
  Future<bool> hasAnyDocuments({required String uid, required String collection}) async {
    if (hasAnyDocumentsError != null) throw hasAnyDocumentsError!;
    return collectionHasDocs[collection] ?? false;
  }

  @override
  Future<void> createInitialBackupMetadata({
    required String uid,
    required String backupId,
    required Map<String, int> selectedCounts,
    required int totalSelected,
    String? appVersion,
  }) async {
    createCalls++;
    lastSelectedCounts = selectedCounts;
    lastTotalSelected = totalSelected;
    lastAppVersion = appVersion;
    if (createError != null) throw createError!;
    final existing = metadataAtCreateTime ?? metadata;
    if (existing != null) {
      if (existing.status == CloudBackupStatus.completed) {
        throw CloudBackupException('Backup metadata is already completed and cannot be restarted.');
      }
      throw CloudBackupException('Backup metadata already exists; use resume/retry flow instead of initial create.');
    }
    metadata = BackupMetadataRecord(
      ownerUid: uid,
      backupId: backupId,
      sourceProfile: 'local',
      mode: 'copy',
      status: CloudBackupStatus.inProgress,
      schemaVersion: 3,
      startedAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
      completedAt: null,
      selectedCounts: selectedCounts,
      uploadedCounts: CloudBackupCoordinatorService.zeroCounts(),
      failedCounts: CloudBackupCoordinatorService.zeroCounts(),
      totalSelected: totalSelected,
      totalUploaded: 0,
      totalFailed: 0,
      lastErrorCode: null,
      lastErrorMessage: null,
      appVersion: appVersion,
    );
  }

  @override
  Future<void> retryFailedBackupMetadata({
    required String uid,
    required String backupId,
    String? appVersion,
  }) async {
    retryCalls++;
    lastAppVersion = appVersion;
    if (retryError != null) throw retryError!;
    final existing = metadata;
    if (existing == null) {
      throw CloudBackupException('Cannot retry backup because metadata is missing.');
    }
    if (existing.status == CloudBackupStatus.completed) {
      throw CloudBackupException('Completed backup metadata cannot be restarted.');
    }
    if (existing.status != CloudBackupStatus.failed) {
      throw CloudBackupException('Only failed backup metadata can transition to retry/in_progress.');
    }
    metadata = BackupMetadataRecord(
      ownerUid: existing.ownerUid,
      backupId: existing.backupId,
      sourceProfile: existing.sourceProfile,
      mode: existing.mode,
      status: CloudBackupStatus.inProgress,
      schemaVersion: existing.schemaVersion,
      startedAt: existing.startedAt,
      updatedAt: DateTime.utc(2026, 1, 2),
      completedAt: null,
      selectedCounts: existing.selectedCounts,
      uploadedCounts: existing.uploadedCounts,
      failedCounts: existing.failedCounts,
      totalSelected: existing.totalSelected,
      totalUploaded: existing.totalUploaded,
      totalFailed: existing.totalFailed,
      lastErrorCode: null,
      lastErrorMessage: null,
      appVersion: appVersion ?? existing.appVersion,
    );
  }

  @override
  Future<void> markBackupFailed({
    required String uid,
    required String backupId,
    String? errorCode,
    String? errorMessage,
  }) async {
    markFailedCalls++;
    lastErrorCode = errorCode;
    lastErrorMessage = errorMessage;
    if (markFailedError != null) throw markFailedError!;
    final existing = metadata;
    if (existing == null) {
      throw CloudBackupException('Cannot mark backup failed because metadata is missing.');
    }
    if (existing.status == CloudBackupStatus.completed) {
      throw CloudBackupException('Completed backup metadata cannot be marked as failed.');
    }
    metadata = BackupMetadataRecord(
      ownerUid: existing.ownerUid,
      backupId: existing.backupId,
      sourceProfile: existing.sourceProfile,
      mode: existing.mode,
      status: CloudBackupStatus.failed,
      schemaVersion: existing.schemaVersion,
      startedAt: existing.startedAt,
      updatedAt: DateTime.utc(2026, 1, 2),
      completedAt: null,
      selectedCounts: existing.selectedCounts,
      uploadedCounts: existing.uploadedCounts,
      failedCounts: existing.failedCounts,
      totalSelected: existing.totalSelected,
      totalUploaded: existing.totalUploaded,
      totalFailed: existing.totalFailed,
      lastErrorCode: errorCode,
      lastErrorMessage: errorMessage,
      appVersion: existing.appVersion,
    );
  }

  int updateProgressCalls = 0;
  int completeCalls = 0;

  @override
  Future<void> updateBackupProgress({
    required String uid,
    required String backupId,
    required Map<String, int> selectedCounts,
    required Map<String, int> uploadedCounts,
    required Map<String, int> failedCounts,
    required int totalSelected,
    required int totalUploaded,
    required int totalFailed,
  }) async {
    updateProgressCalls++;
    final existing = metadata;
    if (existing == null) throw CloudBackupException('Cannot update backup progress because metadata is missing.');
    if (existing.status == CloudBackupStatus.completed) throw CloudBackupException('Completed backup metadata cannot be updated.');
    if (existing.status != CloudBackupStatus.inProgress) throw CloudBackupException('Backup progress can only be updated while in_progress.');
    metadata = BackupMetadataRecord(
      ownerUid: existing.ownerUid,
      backupId: existing.backupId,
      sourceProfile: existing.sourceProfile,
      mode: existing.mode,
      status: CloudBackupStatus.inProgress,
      schemaVersion: existing.schemaVersion,
      startedAt: existing.startedAt,
      updatedAt: DateTime.utc(2026, 1, 2),
      completedAt: null,
      selectedCounts: selectedCounts,
      uploadedCounts: uploadedCounts,
      failedCounts: failedCounts,
      totalSelected: totalSelected,
      totalUploaded: totalUploaded,
      totalFailed: totalFailed,
      lastErrorCode: null,
      lastErrorMessage: null,
      appVersion: existing.appVersion,
    );
  }

  @override
  Future<void> completeBackup({
    required String uid,
    required String backupId,
    required Map<String, int> selectedCounts,
    required Map<String, int> uploadedCounts,
    required Map<String, int> failedCounts,
    required int totalSelected,
    required int totalUploaded,
    required int totalFailed,
  }) async {
    completeCalls++;
    final existing = metadata;
    if (existing == null) throw CloudBackupException('Cannot complete backup because metadata is missing.');
    if (existing.status == CloudBackupStatus.completed) throw CloudBackupException('Backup metadata is already completed.');
    if (existing.status != CloudBackupStatus.inProgress) throw CloudBackupException('Only in_progress backup metadata can be completed.');
    if (totalFailed != 0 || totalUploaded != totalSelected) {
      throw CloudBackupException('Cannot complete backup with inconsistent totals.');
    }
    metadata = BackupMetadataRecord(
      ownerUid: existing.ownerUid,
      backupId: existing.backupId,
      sourceProfile: existing.sourceProfile,
      mode: existing.mode,
      status: CloudBackupStatus.completed,
      schemaVersion: existing.schemaVersion,
      startedAt: existing.startedAt,
      updatedAt: DateTime.utc(2026, 1, 3),
      completedAt: DateTime.utc(2026, 1, 3),
      selectedCounts: selectedCounts,
      uploadedCounts: uploadedCounts,
      failedCounts: failedCounts,
      totalSelected: totalSelected,
      totalUploaded: totalUploaded,
      totalFailed: totalFailed,
      lastErrorCode: null,
      lastErrorMessage: null,
      appVersion: existing.appVersion,
    );
  }
}

BackupMetadataRecord _metadata({
  required CloudBackupStatus status,
  String ownerUid = 'uid-a',
  String backupId = 'guest_local_copy_v1',
  String sourceProfile = 'local',
  String mode = 'copy',
  int totalSelected = 6,
  int totalUploaded = 0,
  int totalFailed = 0,
  DateTime? completedAt,
}) {
  return BackupMetadataRecord(
    ownerUid: ownerUid,
    backupId: backupId,
    sourceProfile: sourceProfile,
    mode: mode,
    status: status,
    schemaVersion: 3,
    startedAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 1),
    completedAt: completedAt,
    selectedCounts: const {
      'categories': 1,
      'checklists': 1,
      'checklistItems': 1,
      'templates': 1,
      'templateItems': 1,
      'dailyEntries': 1,
    },
    uploadedCounts: const {
      'categories': 0,
      'checklists': 0,
      'checklistItems': 0,
      'templates': 0,
      'templateItems': 0,
      'dailyEntries': 0,
    },
    failedCounts: const {
      'categories': 0,
      'checklists': 0,
      'checklistItems': 0,
      'templates': 0,
      'templateItems': 0,
      'dailyEntries': 0,
    },
    totalSelected: totalSelected,
    totalUploaded: totalUploaded,
    totalFailed: totalFailed,
    lastErrorCode: null,
    lastErrorMessage: null,
    appVersion: null,
  );
}

void main() {
  group('CloudBackupCoordinatorService', () {
    test('blocks unauthenticated user', () async {
      final service = CloudBackupCoordinatorService(
        firebaseService: _FakeFirebaseService(currentUser: null),
        store: _FakeBackupStore(),
      );

      final result = await service.checkCloudBackupState();

      expect(result.canProceed, isFalse);
      expect(result.reason, CloudBackupBlockReason.unauthenticated);
    });

    test('no metadata and empty collections allows initial backup', () async {
      final store = _FakeBackupStore();
      final service = CloudBackupCoordinatorService(
        firebaseService: _FakeFirebaseService(currentUser: _FakeUser('uid-a')),
        store: store,
      );

      final result = await service.checkCloudBackupState();

      expect(result.canProceed, isTrue);
      expect(result.isResume, isFalse);
      expect(result.isRetry, isFalse);
      expect(result.reason, isNull);
    });

    test('missing metadata with existing categories blocks', () async {
      final store = _FakeBackupStore()..collectionHasDocs['categories'] = true;
      final service = CloudBackupCoordinatorService(
        firebaseService: _FakeFirebaseService(currentUser: _FakeUser('uid-a')),
        store: store,
      );

      final result = await service.checkCloudBackupState();

      expect(result.canProceed, isFalse);
      expect(result.reason, CloudBackupBlockReason.existingCloudData);
    });

    test('missing metadata with existing checklists blocks', () async {
      final store = _FakeBackupStore()..collectionHasDocs['checklists'] = true;
      final service = CloudBackupCoordinatorService(
        firebaseService: _FakeFirebaseService(currentUser: _FakeUser('uid-a')),
        store: store,
      );

      final result = await service.checkCloudBackupState();

      expect(result.canProceed, isFalse);
      expect(result.reason, CloudBackupBlockReason.existingCloudData);
    });

    test('missing metadata with existing templates blocks', () async {
      final store = _FakeBackupStore()..collectionHasDocs['templates'] = true;
      final service = CloudBackupCoordinatorService(
        firebaseService: _FakeFirebaseService(currentUser: _FakeUser('uid-a')),
        store: store,
      );

      final result = await service.checkCloudBackupState();

      expect(result.canProceed, isFalse);
      expect(result.reason, CloudBackupBlockReason.existingCloudData);
    });

    test('missing metadata with existing daily entries blocks', () async {
      final store = _FakeBackupStore()..collectionHasDocs['daily_entries'] = true;
      final service = CloudBackupCoordinatorService(
        firebaseService: _FakeFirebaseService(currentUser: _FakeUser('uid-a')),
        store: store,
      );

      final result = await service.checkCloudBackupState();

      expect(result.canProceed, isFalse);
      expect(result.reason, CloudBackupBlockReason.existingCloudData);
    });

    test('existing completed metadata blocks restart', () async {
      final store = _FakeBackupStore()
        ..metadata = _metadata(
          status: CloudBackupStatus.completed,
          totalUploaded: 6,
          completedAt: DateTime.utc(2026, 1, 2),
        );
      final service = CloudBackupCoordinatorService(
        firebaseService: _FakeFirebaseService(currentUser: _FakeUser('uid-a')),
        store: store,
      );

      final result = await service.checkCloudBackupState();

      expect(result.canProceed, isFalse);
      expect(result.reason, CloudBackupBlockReason.alreadyCompleted);
    });

    test('existing in-progress metadata can resume', () async {
      final store = _FakeBackupStore()
        ..metadata = _metadata(status: CloudBackupStatus.inProgress);
      final service = CloudBackupCoordinatorService(
        firebaseService: _FakeFirebaseService(currentUser: _FakeUser('uid-a')),
        store: store,
      );

      final result = await service.checkCloudBackupState();

      expect(result.canProceed, isTrue);
      expect(result.isResume, isTrue);
      expect(result.isRetry, isFalse);
    });

    test('existing failed metadata can retry', () async {
      final store = _FakeBackupStore()
        ..metadata = _metadata(status: CloudBackupStatus.failed, totalFailed: 2);
      final service = CloudBackupCoordinatorService(
        firebaseService: _FakeFirebaseService(currentUser: _FakeUser('uid-a')),
        store: store,
      );

      final result = await service.checkCloudBackupState();

      expect(result.canProceed, isTrue);
      expect(result.isRetry, isTrue);
      expect(result.isResume, isFalse);
    });

    test('permission/read errors fail closed', () async {
      final store = _FakeBackupStore()..getMetadataError = Exception('permission-denied');
      final service = CloudBackupCoordinatorService(
        firebaseService: _FakeFirebaseService(currentUser: _FakeUser('uid-a')),
        store: store,
      );

      final result = await service.checkCloudBackupState();

      expect(result.canProceed, isFalse);
      expect(result.reason, CloudBackupBlockReason.cloudStateCheckFailed);
    });

    test('network/read errors fail closed', () async {
      final store = _FakeBackupStore()..hasAnyDocumentsError = Exception('network unavailable');
      final service = CloudBackupCoordinatorService(
        firebaseService: _FakeFirebaseService(currentUser: _FakeUser('uid-a')),
        store: store,
      );

      final result = await service.checkCloudBackupState();

      expect(result.canProceed, isFalse);
      expect(result.reason, CloudBackupBlockReason.cloudStateCheckFailed);
    });

    test('unknown metadata status fails closed', () async {
      final store = _FakeBackupStore()..getMetadataError = CloudBackupException('Unknown backup metadata status: paused');
      final service = CloudBackupCoordinatorService(
        firebaseService: _FakeFirebaseService(currentUser: _FakeUser('uid-a')),
        store: store,
      );

      final result = await service.checkCloudBackupState();

      expect(result.canProceed, isFalse);
      expect(result.reason, CloudBackupBlockReason.cloudStateCheckFailed);
    });

    test('completed metadata cannot be mutated by retry or failure', () async {
      final store = _FakeBackupStore()
        ..metadata = _metadata(
          status: CloudBackupStatus.completed,
          totalUploaded: 6,
          completedAt: DateTime.utc(2026, 1, 2),
        );
      final service = CloudBackupCoordinatorService(
        firebaseService: _FakeFirebaseService(currentUser: _FakeUser('uid-a')),
        store: store,
      );

      await expectLater(service.retryFailedBackup(), throwsA(isA<CloudBackupException>()));
      await expectLater(service.markBackupAsFailed(errorCode: 'x'), throwsA(isA<CloudBackupException>()));
      expect(store.retryCalls, 0);
      expect(store.markFailedCalls, 0);
    });

    test('concurrent create attempt cannot overwrite completed metadata', () async {
      // Preflight sees no metadata, but transaction-time store sees completed metadata.
      final store = _FakeBackupStore()
        ..metadata = null
        ..metadataAtCreateTime = _metadata(
          status: CloudBackupStatus.completed,
          totalUploaded: 6,
          completedAt: DateTime.utc(2026, 1, 2),
        );
      final service = CloudBackupCoordinatorService(
        firebaseService: _FakeFirebaseService(currentUser: _FakeUser('uid-a')),
        store: store,
      );

      await expectLater(
        service.startInitialBackup(totalSelected: 0),
        throwsA(isA<CloudBackupException>()),
      );
      expect(store.createCalls, 1);
      expect(store.metadata, isNull);
    });

    test('metadata uses authenticated UID and deterministic backup ID', () async {
      final store = _FakeBackupStore();
      final service = CloudBackupCoordinatorService(
        firebaseService: _FakeFirebaseService(currentUser: _FakeUser('uid-a')),
        store: store,
      );

      await service.startInitialBackup(
        selectedCounts: const {'categories': 2},
        totalSelected: 2,
        appVersion: '1.0.0+1',
      );

      expect(store.createCalls, 1);
      expect(store.metadata, isNotNull);
      expect(store.metadata!.ownerUid, 'uid-a');
      expect(store.metadata!.backupId, 'guest_local_copy_v1');
      expect(store.metadata!.sourceProfile, 'local');
      expect(store.metadata!.mode, 'copy');
      expect(store.metadata!.schemaVersion, 3);
      expect(store.metadata!.status, CloudBackupStatus.inProgress);
      expect(store.metadata!.completedAt, isNull);
      expect(store.metadata!.totalSelected, 2);
      expect(store.metadata!.selectedCounts['categories'], 2);
      expect(store.metadata!.selectedCounts['checklists'], 0);
      expect(store.lastAppVersion, '1.0.0+1');
    });

    test('retry transitions failed metadata to in_progress through the same backup ID', () async {
      final store = _FakeBackupStore()
        ..metadata = _metadata(status: CloudBackupStatus.failed, totalFailed: 1);
      final service = CloudBackupCoordinatorService(
        firebaseService: _FakeFirebaseService(currentUser: _FakeUser('uid-a')),
        store: store,
      );

      await service.retryFailedBackup(appVersion: '1.0.0+1');

      expect(store.retryCalls, 1);
      expect(store.metadata!.status, CloudBackupStatus.inProgress);
      expect(store.metadata!.backupId, 'guest_local_copy_v1');
      expect(store.metadata!.completedAt, isNull);
      expect(store.metadata!.lastErrorCode, isNull);
    });

    test('markBackupAsFailed records safe error summary without completing', () async {
      final store = _FakeBackupStore()
        ..metadata = _metadata(status: CloudBackupStatus.inProgress);
      final service = CloudBackupCoordinatorService(
        firebaseService: _FakeFirebaseService(currentUser: _FakeUser('uid-a')),
        store: store,
      );

      await service.markBackupAsFailed(
        errorCode: 'network',
        errorMessage: 'Upload interrupted.',
      );

      expect(store.markFailedCalls, 1);
      expect(store.metadata!.status, CloudBackupStatus.failed);
      expect(store.metadata!.completedAt, isNull);
      expect(store.metadata!.lastErrorCode, 'network');
      expect(store.metadata!.lastErrorMessage, 'Upload interrupted.');
    });
  });
}

