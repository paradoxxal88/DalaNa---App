// ignore_for_file: prefer_initializing_formals

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import 'firebase_service.dart';
import 'firestore_service.dart';

enum CloudBackupStatus { inProgress, failed, completed }

enum CloudBackupBlockReason {
  unauthenticated,
  existingCloudData,
  alreadyCompleted,
  unknownMetadataStatus,
  cloudStateCheckFailed,
}

class CloudBackupException implements Exception {
  CloudBackupException(this.message, {this.cause});

  final String message;
  final Object? cause;

  @override
  String toString() => 'CloudBackupException: $message';
}

class BackupMetadataRecord {
  const BackupMetadataRecord({
    required this.ownerUid,
    required this.backupId,
    required this.sourceProfile,
    required this.mode,
    required this.status,
    required this.schemaVersion,
    required this.startedAt,
    required this.updatedAt,
    required this.completedAt,
    required this.selectedCounts,
    required this.uploadedCounts,
    required this.failedCounts,
    required this.totalSelected,
    required this.totalUploaded,
    required this.totalFailed,
    required this.lastErrorCode,
    required this.lastErrorMessage,
    required this.appVersion,
  });

  final String ownerUid;
  final String backupId;
  final String sourceProfile;
  final String mode;
  final CloudBackupStatus status;
  final int schemaVersion;
  final DateTime? startedAt;
  final DateTime? updatedAt;
  final DateTime? completedAt;
  final Map<String, int> selectedCounts;
  final Map<String, int> uploadedCounts;
  final Map<String, int> failedCounts;
  final int totalSelected;
  final int totalUploaded;
  final int totalFailed;
  final String? lastErrorCode;
  final String? lastErrorMessage;
  final String? appVersion;
}

class CloudBackupCheckResult {
  const CloudBackupCheckResult._({
    required this.canProceed,
    required this.isResume,
    required this.isRetry,
    required this.reason,
    required this.message,
    required this.existingMetadata,
  });

  final bool canProceed;
  final bool isResume;
  final bool isRetry;
  final CloudBackupBlockReason? reason;
  final String message;
  final BackupMetadataRecord? existingMetadata;

  const CloudBackupCheckResult.readyInitial({required String message})
    : this._(
        canProceed: true,
        isResume: false,
        isRetry: false,
        reason: null,
        message: message,
        existingMetadata: null,
      );

  const CloudBackupCheckResult.resumeInProgress({
    required String message,
    required BackupMetadataRecord metadata,
  }) : this._(
         canProceed: true,
         isResume: true,
         isRetry: false,
         reason: null,
         message: message,
         existingMetadata: metadata,
       );

  const CloudBackupCheckResult.retryFailed({
    required String message,
    required BackupMetadataRecord metadata,
  }) : this._(
         canProceed: true,
         isResume: false,
         isRetry: true,
         reason: null,
         message: message,
         existingMetadata: metadata,
       );

  const CloudBackupCheckResult.blocked({
    required CloudBackupBlockReason reason,
    required String message,
    BackupMetadataRecord? existingMetadata,
  }) : this._(
         canProceed: false,
         isResume: false,
         isRetry: false,
         reason: reason,
         message: message,
         existingMetadata: existingMetadata,
       );
}

abstract class CloudBackupStore {
  Future<BackupMetadataRecord?> getBackupMetadata(String uid);
  Future<bool> hasAnyDocuments({
    required String uid,
    required String collection,
  });
  Future<void> createInitialBackupMetadata({
    required String uid,
    required String backupId,
    required Map<String, int> selectedCounts,
    required int totalSelected,
    String? appVersion,
  });
  Future<void> retryFailedBackupMetadata({
    required String uid,
    required String backupId,
    String? appVersion,
  });
  Future<void> markBackupFailed({
    required String uid,
    required String backupId,
    String? errorCode,
    String? errorMessage,
  });
  Future<void> updateBackupProgress({
    required String uid,
    required String backupId,
    required Map<String, int> selectedCounts,
    required Map<String, int> uploadedCounts,
    required Map<String, int> failedCounts,
    required int totalSelected,
    required int totalUploaded,
    required int totalFailed,
  });
  Future<void> completeBackup({
    required String uid,
    required String backupId,
    required Map<String, int> selectedCounts,
    required Map<String, int> uploadedCounts,
    required Map<String, int> failedCounts,
    required int totalSelected,
    required int totalUploaded,
    required int totalFailed,
  });
}

class FirestoreCloudBackupStore implements CloudBackupStore {
  FirestoreCloudBackupStore(this._firestore);

  final FirebaseFirestore _firestore;

  DocumentReference<Map<String, dynamic>> _metadataRef(String uid, String backupId) {
    return _firestore
        .collection('users')
        .doc(uid)
        .collection('backups')
        .doc(backupId);
  }

  CollectionReference<Map<String, dynamic>> _userCollection(
    String uid,
    String collection,
  ) {
    return _firestore.collection('users').doc(uid).collection(collection);
  }

  @override
  Future<BackupMetadataRecord?> getBackupMetadata(String uid) async {
    final snap = await _metadataRef(uid, CloudBackupCoordinatorService.backupId).get();
    if (!snap.exists) return null;
    final data = snap.data();
    if (data == null) {
      throw CloudBackupException('Backup metadata document is empty.');
    }
    return _parseMetadata(data);
  }

  @override
  Future<bool> hasAnyDocuments({
    required String uid,
    required String collection,
  }) async {
    final query = await _userCollection(uid, collection).limit(1).get();
    return query.docs.isNotEmpty;
  }

  @override
  Future<void> createInitialBackupMetadata({
    required String uid,
    required String backupId,
    required Map<String, int> selectedCounts,
    required int totalSelected,
    String? appVersion,
  }) async {
    final ref = _metadataRef(uid, backupId);
    await _firestore.runTransaction((transaction) async {
      final existing = await transaction.get(ref);
      if (existing.exists) {
        final data = existing.data();
        final status = data?['status'];
        if (status == 'completed') {
          throw CloudBackupException(
            'Backup metadata is already completed and cannot be restarted.',
          );
        }
        if (status == 'in_progress' || status == 'failed') {
          throw CloudBackupException(
            'Backup metadata already exists; use resume/retry flow instead of initial create.',
          );
        }
        throw CloudBackupException('Backup metadata exists with unknown status.');
      }

      transaction.set(ref, _metadataPayload(
        uid: uid,
        backupId: backupId,
        status: 'in_progress',
        selectedCounts: selectedCounts,
        totalSelected: totalSelected,
        startedAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
        completedAt: null,
        uploadedCounts: _zeroCounts(),
        failedCounts: _zeroCounts(),
        totalUploaded: 0,
        totalFailed: 0,
        lastErrorCode: null,
        lastErrorMessage: null,
        appVersion: appVersion,
      ));
    });
  }

  @override
  Future<void> retryFailedBackupMetadata({
    required String uid,
    required String backupId,
    String? appVersion,
  }) async {
    final ref = _metadataRef(uid, backupId);
    await _firestore.runTransaction((transaction) async {
      final existing = await transaction.get(ref);
      if (!existing.exists) {
        throw CloudBackupException('Cannot retry backup because metadata is missing.');
      }
      final data = existing.data();
      if (data == null) {
        throw CloudBackupException('Backup metadata document is empty.');
      }
      final status = data['status'];
      if (status == 'completed') {
        throw CloudBackupException('Completed backup metadata cannot be restarted.');
      }
      if (status != 'failed') {
        throw CloudBackupException(
          'Only failed backup metadata can transition to retry/in_progress.',
        );
      }

      final updateData = <String, Object?>{
        'status': 'in_progress',
        'updatedAt': FieldValue.serverTimestamp(),
        'completedAt': null,
        'lastErrorCode': null,
        'lastErrorMessage': null,
      };
      if (appVersion != null) {
        updateData['appVersion'] = appVersion;
      }
      transaction.update(ref, updateData);
    });
  }

  @override
  Future<void> markBackupFailed({
    required String uid,
    required String backupId,
    String? errorCode,
    String? errorMessage,
  }) async {
    final ref = _metadataRef(uid, backupId);
    await _firestore.runTransaction((transaction) async {
      final existing = await transaction.get(ref);
      if (!existing.exists) {
        throw CloudBackupException('Cannot mark backup failed because metadata is missing.');
      }
      final data = existing.data();
      if (data == null) {
        throw CloudBackupException('Backup metadata document is empty.');
      }
      final status = data['status'];
      if (status == 'completed') {
        throw CloudBackupException('Completed backup metadata cannot be marked as failed.');
      }
      if (status != 'in_progress' && status != 'failed') {
        throw CloudBackupException('Backup metadata has unknown status.');
      }

      transaction.update(ref, <String, Object?>{
        'status': 'failed',
        'updatedAt': FieldValue.serverTimestamp(),
        'completedAt': null,
        'lastErrorCode': errorCode,
        'lastErrorMessage': errorMessage,
      });
    });
  }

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
    final ref = _metadataRef(uid, backupId);
    await _firestore.runTransaction((transaction) async {
      final existing = await transaction.get(ref);
      if (!existing.exists) {
        throw CloudBackupException('Cannot update backup progress because metadata is missing.');
      }
      final data = existing.data();
      if (data == null) {
        throw CloudBackupException('Backup metadata document is empty.');
      }
      final status = data['status'];
      if (status == 'completed') {
        throw CloudBackupException('Completed backup metadata cannot be updated.');
      }
      if (status != 'in_progress') {
        throw CloudBackupException('Backup progress can only be updated while in_progress.');
      }

      transaction.update(ref, <String, Object?>{
        'status': 'in_progress',
        'updatedAt': FieldValue.serverTimestamp(),
        'completedAt': null,
        'selectedCounts': selectedCounts,
        'uploadedCounts': uploadedCounts,
        'failedCounts': failedCounts,
        'totalSelected': totalSelected,
        'totalUploaded': totalUploaded,
        'totalFailed': totalFailed,
        'lastErrorCode': null,
        'lastErrorMessage': null,
      });
    });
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
    if (totalFailed != 0) {
      throw CloudBackupException('Cannot complete backup while failed count is non-zero.');
    }
    if (totalUploaded != totalSelected) {
      throw CloudBackupException('Cannot complete backup before all selected records are uploaded.');
    }
    for (final key in selectedCounts.keys) {
      if ((uploadedCounts[key] ?? -1) != selectedCounts[key] ||
          (failedCounts[key] ?? -1) != 0) {
        throw CloudBackupException('Cannot complete backup with inconsistent counts for .');
      }
    }

    final ref = _metadataRef(uid, backupId);
    await _firestore.runTransaction((transaction) async {
      final existing = await transaction.get(ref);
      if (!existing.exists) {
        throw CloudBackupException('Cannot complete backup because metadata is missing.');
      }
      final data = existing.data();
      if (data == null) {
        throw CloudBackupException('Backup metadata document is empty.');
      }
      final status = data['status'];
      if (status == 'completed') {
        throw CloudBackupException('Backup metadata is already completed.');
      }
      if (status != 'in_progress') {
        throw CloudBackupException('Only in_progress backup metadata can be completed.');
      }

      transaction.update(ref, <String, Object?>{
        'status': 'completed',
        'updatedAt': FieldValue.serverTimestamp(),
        'completedAt': FieldValue.serverTimestamp(),
        'selectedCounts': selectedCounts,
        'uploadedCounts': uploadedCounts,
        'failedCounts': failedCounts,
        'totalSelected': totalSelected,
        'totalUploaded': totalUploaded,
        'totalFailed': totalFailed,
        'lastErrorCode': null,
        'lastErrorMessage': null,
      });
    });
  }

  Map<String, Object?> _metadataPayload({
    required String uid,
    required String backupId,
    required String status,
    required Map<String, int> selectedCounts,
    required int totalSelected,
    required Object startedAt,
    required Object updatedAt,
    required Object? completedAt,
    required Map<String, int> uploadedCounts,
    required Map<String, int> failedCounts,
    required int totalUploaded,
    required int totalFailed,
    required String? lastErrorCode,
    required String? lastErrorMessage,
    required String? appVersion,
  }) {
    final payload = <String, Object?>{
      'ownerUid': uid,
      'backupId': backupId,
      'sourceProfile': 'local',
      'mode': 'copy',
      'status': status,
      'schemaVersion': 3,
      'startedAt': startedAt,
      'updatedAt': updatedAt,
      'completedAt': completedAt,
      'selectedCounts': selectedCounts,
      'uploadedCounts': uploadedCounts,
      'failedCounts': failedCounts,
      'totalSelected': totalSelected,
      'totalUploaded': totalUploaded,
      'totalFailed': totalFailed,
      'lastErrorCode': lastErrorCode,
      'lastErrorMessage': lastErrorMessage,
    };
    if (appVersion != null) {
      payload['appVersion'] = appVersion;
    }
    return payload;
  }

  static Map<String, int> _zeroCounts() => <String, int>{
    'categories': 0,
    'checklists': 0,
    'checklistItems': 0,
    'templates': 0,
    'templateItems': 0,
    'dailyEntries': 0,
  };

  BackupMetadataRecord _parseMetadata(Map<String, dynamic> data) {
    final statusRaw = data['status'];
    final status = switch (statusRaw) {
      'in_progress' => CloudBackupStatus.inProgress,
      'failed' => CloudBackupStatus.failed,
      'completed' => CloudBackupStatus.completed,
      _ => throw CloudBackupException('Unknown backup metadata status: $statusRaw'),
    };

    DateTime? ts(Object? value) {
      if (value == null) return null;
      if (value is Timestamp) return value.toDate();
      throw CloudBackupException('Invalid timestamp field type: ${value.runtimeType}');
    }

    int readInt(String key) {
      final value = data[key];
      if (value is int) return value;
      if (value is num) return value.toInt();
      throw CloudBackupException('Invalid int field "$key": ${value.runtimeType}');
    }

    String readString(String key) {
      final value = data[key];
      if (value is String) return value;
      throw CloudBackupException('Invalid string field "$key": ${value.runtimeType}');
    }

    String? readNullableString(String key) {
      final value = data[key];
      if (value == null || value is String) return value as String?;
      throw CloudBackupException('Invalid nullable string field "$key": ${value.runtimeType}');
    }

    Map<String, int> readCounts(String key) {
      final value = data[key];
      if (value is! Map) {
        throw CloudBackupException('Invalid map field "$key": ${value.runtimeType}');
      }
      return value.map((k, v) {
        if (k is! String) {
          throw CloudBackupException('Invalid count key type in "$key"');
        }
        if (v is! num) {
          throw CloudBackupException('Invalid count value type in "$key.$k"');
        }
        return MapEntry(k, v.toInt());
      });
    }

    return BackupMetadataRecord(
      ownerUid: readString('ownerUid'),
      backupId: readString('backupId'),
      sourceProfile: readString('sourceProfile'),
      mode: readString('mode'),
      status: status,
      schemaVersion: readInt('schemaVersion'),
      startedAt: ts(data['startedAt']),
      updatedAt: ts(data['updatedAt']),
      completedAt: ts(data['completedAt']),
      selectedCounts: readCounts('selectedCounts'),
      uploadedCounts: readCounts('uploadedCounts'),
      failedCounts: readCounts('failedCounts'),
      totalSelected: readInt('totalSelected'),
      totalUploaded: readInt('totalUploaded'),
      totalFailed: readInt('totalFailed'),
      lastErrorCode: readNullableString('lastErrorCode'),
      lastErrorMessage: readNullableString('lastErrorMessage'),
      appVersion: readNullableString('appVersion'),
    );
  }
}

class CloudBackupCoordinatorService {
  CloudBackupCoordinatorService({
    FirestoreService? firestoreService,
    FirebaseFirestore? firestore,
    this.firebaseService,
    this.uidProvider,
    CloudBackupStore? store,
  }) : _store =
           store ??
           FirestoreCloudBackupStore(
             firestore ?? firestoreService?.firestore ?? FirebaseFirestore.instance,
           );

  static const String backupId = 'guest_local_copy_v1';
  static const List<String> dataCollections = <String>[
    'categories',
    'checklists',
    'templates',
    'daily_entries',
  ];

  final FirebaseService? firebaseService;
  final String? Function()? uidProvider;
  final CloudBackupStore _store;

  @visibleForTesting
  static Map<String, int> zeroCounts() => FirestoreCloudBackupStore._zeroCounts();

  @visibleForTesting
  static Map<String, int> normalizeSelectedCounts(
    Map<String, int>? selectedCounts,
  ) {
    final base = zeroCounts();
    if (selectedCounts == null) return base;
    for (final entry in selectedCounts.entries) {
      if (!base.containsKey(entry.key)) {
        throw CloudBackupException('Unknown selectedCounts key: ${entry.key}');
      }
      if (entry.value < 0) {
        throw CloudBackupException('Negative selected count for ${entry.key}');
      }
      base[entry.key] = entry.value;
    }
    return base;
  }

  String _requireUid() {
    final uid = uidProvider?.call() ?? firebaseService?.currentUser?.uid;
    if (uid == null || uid.trim().isEmpty) {
      throw CloudBackupException('An authenticated Firebase user is required.');
    }
    return uid;
  }

  /// Fail-closed preflight check. No data is uploaded.
  Future<CloudBackupCheckResult> checkCloudBackupState() async {
    final String uid;
    try {
      uid = _requireUid();
    } catch (e) {
      return CloudBackupCheckResult.blocked(
        reason: CloudBackupBlockReason.unauthenticated,
        message: 'Sign in is required before checking cloud backup state.',
      );
    }

    final BackupMetadataRecord? metadata;
    try {
      metadata = await _store.getBackupMetadata(uid);
    } catch (e) {
      return CloudBackupCheckResult.blocked(
        reason: CloudBackupBlockReason.cloudStateCheckFailed,
        message:
            'Could not safely check existing cloud backup metadata. Backup was not started.',
      );
    }

    final Map<String, bool> collectionPresence;
    try {
      collectionPresence = <String, bool>{};
      for (final collection in dataCollections) {
        collectionPresence[collection] = await _store.hasAnyDocuments(
          uid: uid,
          collection: collection,
        );
      }
    } catch (e) {
      return CloudBackupCheckResult.blocked(
        reason: CloudBackupBlockReason.cloudStateCheckFailed,
        message:
            'Could not safely check existing cloud data. Backup was not started.',
        existingMetadata: metadata,
      );
    }

    final hasExistingData = collectionPresence.values.any((v) => v);

    if (metadata == null) {
      if (hasExistingData) {
        return const CloudBackupCheckResult.blocked(
          reason: CloudBackupBlockReason.existingCloudData,
          message:
              'Existing cloud data was detected for this account. Automatic merging or replacement is not supported, so the guest-local copy backup was blocked.',
        );
      }
      return const CloudBackupCheckResult.readyInitial(
        message:
            'No existing cloud backup metadata or data was detected. Initial guest-local copy backup can start.',
      );
    }

    // Metadata exists. Validate it belongs to expected backup identity.
    if (metadata.backupId != backupId ||
        metadata.ownerUid != uid ||
        metadata.sourceProfile != 'local' ||
        metadata.mode != 'copy') {
      return CloudBackupCheckResult.blocked(
        reason: CloudBackupBlockReason.cloudStateCheckFailed,
        message:
            'Existing backup metadata is inconsistent. Backup was blocked for safety.',
        existingMetadata: metadata,
      );
    }

    switch (metadata.status) {
      case CloudBackupStatus.completed:
        return CloudBackupCheckResult.blocked(
          reason: CloudBackupBlockReason.alreadyCompleted,
          message:
              'This account already has a completed guest-local copy backup. It will not be restarted or overwritten.',
          existingMetadata: metadata,
        );
      case CloudBackupStatus.inProgress:
        // Allow resume of same backup ID only. Existing data is expected.
        return CloudBackupCheckResult.resumeInProgress(
          message:
              'An in-progress guest-local copy backup was found. It can be resumed using the same backup ID.',
          metadata: metadata,
        );
      case CloudBackupStatus.failed:
        // Allow retry of same backup ID only.
        return CloudBackupCheckResult.retryFailed(
          message:
              'A failed guest-local copy backup was found. It can be retried using the same backup ID.',
          metadata: metadata,
        );
    }
  }

  /// Creates initial metadata (missing -> in_progress) after a fail-closed check.
  /// This does NOT upload data documents.
  Future<void> startInitialBackup({
    Map<String, int>? selectedCounts,
    int totalSelected = 0,
    String? appVersion,
  }) async {
    final uid = _requireUid();
    final check = await checkCloudBackupState();
    if (!check.canProceed || check.isResume || check.isRetry) {
      throw CloudBackupException(check.message);
    }

    await _store.createInitialBackupMetadata(
      uid: uid,
      backupId: backupId,
      selectedCounts: normalizeSelectedCounts(selectedCounts),
      totalSelected: totalSelected,
      appVersion: appVersion,
    );
  }

  /// Resumes an in_progress backup. No metadata mutation required by rules;
  /// this only validates state fail-closed.
  Future<BackupMetadataRecord> resumeInProgressBackup() async {
    final uid = _requireUid();
    final check = await checkCloudBackupState();
    if (!check.canProceed || !check.isResume || check.existingMetadata == null) {
      throw CloudBackupException(check.message);
    }
    if (check.existingMetadata!.ownerUid != uid) {
      throw CloudBackupException('Backup metadata owner mismatch.');
    }
    return check.existingMetadata!;
  }

  /// Retries a failed backup by transitioning metadata failed -> in_progress.
  /// No data is uploaded.
  Future<void> retryFailedBackup({String? appVersion}) async {
    _requireUid();
    final check = await checkCloudBackupState();
    if (!check.canProceed || !check.isRetry) {
      throw CloudBackupException(check.message);
    }
    final uid = _requireUid();
    await _store.retryFailedBackupMetadata(
      uid: uid,
      backupId: backupId,
      appVersion: appVersion,
    );
  }

  /// Records a failure for an in-progress/failed backup (no completion).
  Future<void> markBackupAsFailed({
    String? errorCode,
    String? errorMessage,
  }) async {
    final uid = requireAuthenticatedUid();
    // Fail-closed: ensure metadata exists and is not completed.
    final metadata = await _store.getBackupMetadata(uid);
    if (metadata == null) {
      throw CloudBackupException('Cannot mark backup failed because metadata is missing.');
    }
    if (metadata.status == CloudBackupStatus.completed) {
      throw CloudBackupException('Completed backup metadata cannot be marked as failed.');
    }
    if (metadata.status != CloudBackupStatus.inProgress &&
        metadata.status != CloudBackupStatus.failed) {
      throw CloudBackupException('Backup metadata has unknown status.');
    }
    await _store.markBackupFailed(
      uid: uid,
      backupId: backupId,
      errorCode: errorCode,
      errorMessage: errorMessage,
    );
  }

  String requireAuthenticatedUid() => _requireUid();

  Future<BackupMetadataRecord?> getCurrentBackupMetadata() async {
    final uid = requireAuthenticatedUid();
    return _store.getBackupMetadata(uid);
  }

  Future<void> updateBackupProgress({
    required Map<String, int> selectedCounts,
    required Map<String, int> uploadedCounts,
    required Map<String, int> failedCounts,
    required int totalSelected,
    required int totalUploaded,
    required int totalFailed,
  }) async {
    final uid = requireAuthenticatedUid();
    await _store.updateBackupProgress(
      uid: uid,
      backupId: backupId,
      selectedCounts: CloudBackupCoordinatorService.normalizeSelectedCounts(selectedCounts),
      uploadedCounts: CloudBackupCoordinatorService.normalizeSelectedCounts(uploadedCounts),
      failedCounts: CloudBackupCoordinatorService.normalizeSelectedCounts(failedCounts),
      totalSelected: totalSelected,
      totalUploaded: totalUploaded,
      totalFailed: totalFailed,
    );
  }

  Future<void> completeBackup({
    required Map<String, int> selectedCounts,
    required Map<String, int> uploadedCounts,
    required Map<String, int> failedCounts,
    required int totalSelected,
    required int totalUploaded,
    required int totalFailed,
  }) async {
    final uid = requireAuthenticatedUid();
    await _store.completeBackup(
      uid: uid,
      backupId: backupId,
      selectedCounts: CloudBackupCoordinatorService.normalizeSelectedCounts(selectedCounts),
      uploadedCounts: CloudBackupCoordinatorService.normalizeSelectedCounts(uploadedCounts),
      failedCounts: CloudBackupCoordinatorService.normalizeSelectedCounts(failedCounts),
      totalSelected: totalSelected,
      totalUploaded: totalUploaded,
      totalFailed: totalFailed,
    );
  }
}






