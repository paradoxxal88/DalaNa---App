import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../models/cloud_backup_snapshot.dart';
import 'cloud_backup_coordinator_service.dart';
import 'cloud_backup_export_service.dart';
import 'firebase_service.dart';
import 'firestore_service.dart';

class CloudBackupUploadException implements Exception {
  CloudBackupUploadException(this.message);
  final String message;
  @override
  String toString() => 'CloudBackupUploadException: $message';
}

class CloudBackupUploadResult {
  const CloudBackupUploadResult({
    required this.status,
    required this.message,
    required this.selectedCounts,
    required this.uploadedCounts,
    required this.failedCounts,
    required this.totalSelected,
    required this.totalUploaded,
    required this.totalFailed,
  });

  final CloudBackupStatus status;
  final String message;
  final Map<String, int> selectedCounts;
  final Map<String, int> uploadedCounts;
  final Map<String, int> failedCounts;
  final int totalSelected;
  final int totalUploaded;
  final int totalFailed;
}

class CloudBackupUploadProgress {
  const CloudBackupUploadProgress({
    required this.selectedCounts,
    required this.uploadedCounts,
    required this.failedCounts,
    required this.totalSelected,
    required this.totalUploaded,
    required this.totalFailed,
  });

  final Map<String, int> selectedCounts;
  final Map<String, int> uploadedCounts;
  final Map<String, int> failedCounts;
  final int totalSelected;
  final int totalUploaded;
  final int totalFailed;
}

class CloudBackupDocWrite {
  const CloudBackupDocWrite({
    required this.pathSegments,
    required this.data,
  });

  final List<String> pathSegments;
  final Map<String, Object?> data;
}

class CloudBackupPlannedDoc {
  const CloudBackupPlannedDoc({
    required this.collectionKey,
    required this.pathSegments,
    required this.data,
  });

  final String collectionKey;
  final List<String> pathSegments;
  final Map<String, Object?> data;
}

abstract class CloudBackupDataStore {
  Future<Map<String, Object?>?> getExistingDocData(List<String> pathSegments);
  Future<void> commitWriteBatch(List<CloudBackupDocWrite> writes);
}

class FirestoreCloudBackupDataStore implements CloudBackupDataStore {
  FirestoreCloudBackupDataStore(this._firestore);

  final FirebaseFirestore _firestore;

  DocumentReference<Map<String, dynamic>> _doc(List<String> pathSegments) {
    if (pathSegments.length < 2 || pathSegments.length.isOdd) {
      throw CloudBackupUploadException('Invalid Firestore document path.');
    }
    DocumentReference<Map<String, dynamic>> ref =
        _firestore.collection(pathSegments[0]).doc(pathSegments[1]);
    for (var i = 2; i < pathSegments.length; i += 2) {
      ref = ref.collection(pathSegments[i]).doc(pathSegments[i + 1]);
    }
    return ref;
  }

  @override
  Future<Map<String, Object?>?> getExistingDocData(List<String> pathSegments) async {
    final snap = await _doc(pathSegments).get();
    if (!snap.exists) return null;
    final data = snap.data();
    if (data == null) return <String, Object?>{};
    return Map<String, Object?>.from(data);
  }

  @override
  Future<void> commitWriteBatch(List<CloudBackupDocWrite> writes) async {
    final batch = _firestore.batch();
    for (final write in writes) {
      batch.set(_doc(write.pathSegments), write.data, SetOptions(merge: false));
    }
    await batch.commit();
  }
}

class CloudBackupUploaderService {
  CloudBackupUploaderService({
    CloudBackupCoordinatorService? coordinator,
    CloudBackupExportService? exportService,
    FirestoreService? firestoreService,
    FirebaseFirestore? firestore,
    FirebaseService? firebaseService,
    CloudBackupDataStore? dataStore,
  })  : _coordinator = coordinator ??
            CloudBackupCoordinatorService(
              firestoreService: firestoreService,
              firestore: firestore,
              firebaseService: firebaseService,
            ),
        _exportService = exportService ?? CloudBackupExportService.instance,
        _firebaseService = firebaseService,
        _dataStore = dataStore ??
            FirestoreCloudBackupDataStore(
              firestore ?? firestoreService?.firestore ?? FirebaseFirestore.instance,
            );

  static const int maxBatchWrites = 450;

  final CloudBackupCoordinatorService _coordinator;
  final CloudBackupExportService _exportService;
  final FirebaseService? _firebaseService;
  final CloudBackupDataStore _dataStore;

  CloudBackupCoordinatorService get coordinator => _coordinator;

  @visibleForTesting
  static List<List<T>> chunk<T>(List<T> items, int size) {
    final chunks = <List<T>>[];
    for (var i = 0; i < items.length; i += size) {
      final end = (i + size < items.length) ? i + size : items.length;
      chunks.add(items.sublist(i, end));
    }
    return chunks;
  }

  Future<CloudBackupUploadResult> uploadGuestLocalBackup({
    String? appVersion,
    void Function(CloudBackupUploadProgress progress)? onProgress,
  }) async {
    final uid = _resolveUid();

    final snapshot = await _exportService.buildSnapshot();
    final plan = _buildPlan(uid: uid, snapshot: snapshot);
    final selectedCounts = _countsFromSnapshot(snapshot);
    final totalSelected = snapshot.totalSelectedRecordCount;

    final check = await _coordinator.checkCloudBackupState();
    if (!check.canProceed) {
      return CloudBackupUploadResult(
        status: check.existingMetadata?.status ?? CloudBackupStatus.failed,
        message: check.message,
        selectedCounts: check.existingMetadata?.selectedCounts ?? selectedCounts,
        uploadedCounts: check.existingMetadata?.uploadedCounts ?? _zeroCounts(),
        failedCounts: check.existingMetadata?.failedCounts ?? _zeroCounts(),
        totalSelected: check.existingMetadata?.totalSelected ?? totalSelected,
        totalUploaded: check.existingMetadata?.totalUploaded ?? 0,
        totalFailed: check.existingMetadata?.totalFailed ?? 0,
      );
    }

    if (check.isRetry) {
      await _coordinator.retryFailedBackup(appVersion: appVersion);
    } else if (!check.isResume) {
      await _coordinator.startInitialBackup(
        selectedCounts: selectedCounts,
        totalSelected: totalSelected,
        appVersion: appVersion,
      );
    }

    try {
      // Reconcile by deterministic path + identity fields to handle interrupted runs / metadata-update-after-commit uncertainty.
      final uploadedCounts = await _reconcileUploadedCounts(plan);
      var totalUploaded = _sum(uploadedCounts);
      final failedCounts = _zeroCounts();

      await _coordinator.updateBackupProgress(
        selectedCounts: selectedCounts,
        uploadedCounts: uploadedCounts,
        failedCounts: failedCounts,
        totalSelected: totalSelected,
        totalUploaded: totalUploaded,
        totalFailed: 0,
      );
      onProgress?.call(CloudBackupUploadProgress(
        selectedCounts: Map<String, int>.from(selectedCounts),
        uploadedCounts: Map<String, int>.from(uploadedCounts),
        failedCounts: Map<String, int>.from(failedCounts),
        totalSelected: totalSelected,
        totalUploaded: totalUploaded,
        totalFailed: 0,
      ));

      final pending = <CloudBackupPlannedDoc>[];
      for (final doc in plan) {
        final existing = await _dataStore.getExistingDocData(doc.pathSegments);
        if (!_isExpectedUploadedDoc(existing: existing, expected: doc.data, uid: uid)) {
          pending.add(doc);
        }
      }

      // Upload in deterministic order; parents are before children in plan.
      for (final batchDocs in chunk(pending, maxBatchWrites)) {
        final writes = batchDocs
            .map((d) => CloudBackupDocWrite(pathSegments: d.pathSegments, data: d.data))
            .toList(growable: false);

        await _dataStore.commitWriteBatch(writes);

        for (final doc in batchDocs) {
          uploadedCounts[doc.collectionKey] = (uploadedCounts[doc.collectionKey] ?? 0) + 1;
        }
        totalUploaded = _sum(uploadedCounts);

        _validateProgressCounts(
          selectedCounts: selectedCounts,
          uploadedCounts: uploadedCounts,
          failedCounts: failedCounts,
          totalSelected: totalSelected,
          totalUploaded: totalUploaded,
          totalFailed: 0,
        );

        await _coordinator.updateBackupProgress(
          selectedCounts: selectedCounts,
          uploadedCounts: uploadedCounts,
          failedCounts: failedCounts,
          totalSelected: totalSelected,
          totalUploaded: totalUploaded,
          totalFailed: 0,
        );
        onProgress?.call(CloudBackupUploadProgress(
          selectedCounts: Map<String, int>.from(selectedCounts),
          uploadedCounts: Map<String, int>.from(uploadedCounts),
          failedCounts: Map<String, int>.from(failedCounts),
          totalSelected: totalSelected,
          totalUploaded: totalUploaded,
          totalFailed: 0,
        ));
      }

      // Final verification.
      final verifiedCounts = await _reconcileUploadedCounts(plan);
      final verifiedTotal = _sum(verifiedCounts);
      _validateCompletion(
        selectedCounts: selectedCounts,
        uploadedCounts: verifiedCounts,
        failedCounts: failedCounts,
        totalSelected: totalSelected,
        totalUploaded: verifiedTotal,
        totalFailed: 0,
      );

      await _coordinator.completeBackup(
        selectedCounts: selectedCounts,
        uploadedCounts: verifiedCounts,
        failedCounts: failedCounts,
        totalSelected: totalSelected,
        totalUploaded: verifiedTotal,
        totalFailed: 0,
      );

      return CloudBackupUploadResult(
        status: CloudBackupStatus.completed,
        message: 'Guest-local backup completed successfully.',
        selectedCounts: selectedCounts,
        uploadedCounts: verifiedCounts,
        failedCounts: failedCounts,
        totalSelected: totalSelected,
        totalUploaded: verifiedTotal,
        totalFailed: 0,
      );
    } catch (e) {
      await _safeMarkFailed();
      rethrow;
    }
  }

  Future<void> _safeMarkFailed() async {
    try {
      await _coordinator.markBackupAsFailed(
        errorCode: 'upload_failed',
        errorMessage: 'Backup upload did not complete. You can retry safely.',
      );
    } catch (_) {
      // Fail closed: do not mask original error or claim completion.
    }
  }

  String _resolveUid() {
    final uid = _coordinator.firebaseService?.currentUser?.uid ?? _firebaseService?.currentUser?.uid;
    if (uid == null || uid.trim().isEmpty) {
      throw CloudBackupUploadException('An authenticated Firebase user is required.');
    }
    return uid;
  }

  List<CloudBackupPlannedDoc> _buildPlan({
    required String uid,
    required CloudBackupSnapshot snapshot,
  }) {
    final docs = <CloudBackupPlannedDoc>[];

    Map<String, Object?> withCommon(
      Map<String, Object?> base,
    ) {
      return <String, Object?>{
        ...base,
        'ownerUid': uid,
        'backedUpAt': FieldValue.serverTimestamp(),
      };
    }

    for (final record in snapshot.categories) {
      docs.add(CloudBackupPlannedDoc(
        collectionKey: 'categories',
        pathSegments: ['users', uid, 'categories', record.firestoreDocId],
        data: withCommon(record.toFirestoreMap(
          backupId: snapshot.backupId,
          sourceProfile: snapshot.sourceProfile,
          schemaVersion: snapshot.schemaVersion,
        )),
      ));
    }

    for (final record in snapshot.checklists) {
      docs.add(CloudBackupPlannedDoc(
        collectionKey: 'checklists',
        pathSegments: ['users', uid, 'checklists', record.firestoreDocId],
        data: withCommon(record.toFirestoreMap(
          backupId: snapshot.backupId,
          sourceProfile: snapshot.sourceProfile,
          schemaVersion: snapshot.schemaVersion,
        )),
      ));
    }

    for (final record in snapshot.checklistItems) {
      docs.add(CloudBackupPlannedDoc(
        collectionKey: 'checklistItems',
        pathSegments: [
          'users',
          uid,
          'checklists',
          record.parentChecklistFirestoreDocId,
          'items',
          record.firestoreDocId,
        ],
        data: withCommon(record.toFirestoreMap(
          backupId: snapshot.backupId,
          sourceProfile: snapshot.sourceProfile,
          schemaVersion: snapshot.schemaVersion,
        )),
      ));
    }

    for (final record in snapshot.templates) {
      docs.add(CloudBackupPlannedDoc(
        collectionKey: 'templates',
        pathSegments: ['users', uid, 'templates', record.firestoreDocId],
        data: withCommon(record.toFirestoreMap(
          backupId: snapshot.backupId,
          sourceProfile: snapshot.sourceProfile,
          schemaVersion: snapshot.schemaVersion,
        )),
      ));
    }

    for (final record in snapshot.templateItems) {
      docs.add(CloudBackupPlannedDoc(
        collectionKey: 'templateItems',
        pathSegments: [
          'users',
          uid,
          'templates',
          record.parentTemplateFirestoreDocId,
          'items',
          record.firestoreDocId,
        ],
        data: withCommon(record.toFirestoreMap(
          backupId: snapshot.backupId,
          sourceProfile: snapshot.sourceProfile,
          schemaVersion: snapshot.schemaVersion,
        )),
      ));
    }

    for (final record in snapshot.dailyEntries) {
      docs.add(CloudBackupPlannedDoc(
        collectionKey: 'dailyEntries',
        pathSegments: ['users', uid, 'daily_entries', record.firestoreDocId],
        data: withCommon(record.toFirestoreMap(
          backupId: snapshot.backupId,
          sourceProfile: snapshot.sourceProfile,
          schemaVersion: snapshot.schemaVersion,
        )),
      ));
    }

    return docs;
  }

  Future<Map<String, int>> _reconcileUploadedCounts(
    List<CloudBackupPlannedDoc> plan,
  ) async {
    final counts = _zeroCounts();
    final uid = _resolveUid();
    for (final doc in plan) {
      final existing = await _dataStore.getExistingDocData(doc.pathSegments);
      if (_isExpectedUploadedDoc(existing: existing, expected: doc.data, uid: uid)) {
        counts[doc.collectionKey] = (counts[doc.collectionKey] ?? 0) + 1;
      }
    }
    return counts;
  }

  static bool _isExpectedUploadedDoc({
    required Map<String, Object?>? existing,
    required Map<String, Object?> expected,
    required String uid,
  }) {
    if (existing == null) return false;
    // Verify deterministic identity fields. backedUpAt is server-set and may be Timestamp after write.
    const keysToMatch = <String>[
      'ownerUid',
      'backupId',
      'sourceProfile',
      'schemaVersion',
      'sourceLocalId',
    ];
    for (final key in keysToMatch) {
      if (existing[key] != expected[key]) return false;
    }
    if (existing['ownerUid'] != uid) return false;
    // Collection-specific identity checks.
    if (expected.containsKey('weekday')) {
      if (existing['weekday'] != expected['weekday']) return false;
    }
    if (expected.containsKey('checklistWeekday')) {
      if (existing['checklistWeekday'] != expected['checklistWeekday']) return false;
      if (existing['sourceChecklistLocalId'] != expected['sourceChecklistLocalId']) return false;
    }
    if (expected.containsKey('sourceTemplateLocalId')) {
      if (existing['sourceTemplateLocalId'] != expected['sourceTemplateLocalId']) return false;
    }
    if (expected.containsKey('checklistDate')) {
      if (existing['checklistDate'] != expected['checklistDate']) return false;
      if (existing['sourceItemLocalId'] != expected['sourceItemLocalId']) return false;
      if (existing['isDemo'] != expected['isDemo']) return false;
    }
    return true;
  }

  static Map<String, int> _countsFromSnapshot(CloudBackupSnapshot snapshot) {
    return <String, int>{
      'categories': snapshot.categories.length,
      'checklists': snapshot.checklists.length,
      'checklistItems': snapshot.checklistItems.length,
      'templates': snapshot.templates.length,
      'templateItems': snapshot.templateItems.length,
      'dailyEntries': snapshot.dailyEntries.length,
    };
  }

  static Map<String, int> _zeroCounts() => <String, int>{
        'categories': 0,
        'checklists': 0,
        'checklistItems': 0,
        'templates': 0,
        'templateItems': 0,
        'dailyEntries': 0,
      };

  static int _sum(Map<String, int> counts) =>
      counts.values.fold<int>(0, (a, b) => a + b);

  static void _validateProgressCounts({
    required Map<String, int> selectedCounts,
    required Map<String, int> uploadedCounts,
    required Map<String, int> failedCounts,
    required int totalSelected,
    required int totalUploaded,
    required int totalFailed,
  }) {
    for (final key in selectedCounts.keys) {
      final selected = selectedCounts[key] ?? 0;
      final uploaded = uploadedCounts[key] ?? 0;
      final failed = failedCounts[key] ?? 0;
      if (uploaded < 0 || failed < 0 || uploaded > selected || failed != 0) {
        throw CloudBackupUploadException('Backup progress counters are inconsistent.');
      }
    }
    if (totalFailed != 0 || totalUploaded > totalSelected || totalUploaded != _sum(uploadedCounts)) {
      throw CloudBackupUploadException('Backup progress totals are inconsistent.');
    }
  }

  static void _validateCompletion({
    required Map<String, int> selectedCounts,
    required Map<String, int> uploadedCounts,
    required Map<String, int> failedCounts,
    required int totalSelected,
    required int totalUploaded,
    required int totalFailed,
  }) {
    _validateProgressCounts(
      selectedCounts: selectedCounts,
      uploadedCounts: uploadedCounts,
      failedCounts: failedCounts,
      totalSelected: totalSelected,
      totalUploaded: totalUploaded,
      totalFailed: totalFailed,
    );
    for (final key in selectedCounts.keys) {
      if ((uploadedCounts[key] ?? -1) != (selectedCounts[key] ?? -2)) {
        throw CloudBackupUploadException('Backup cannot complete because some records are not uploaded.');
      }
      if ((failedCounts[key] ?? -1) != 0) {
        throw CloudBackupUploadException('Backup cannot complete because some records failed.');
      }
    }
    if (totalUploaded != totalSelected || totalFailed != 0) {
      throw CloudBackupUploadException('Backup cannot complete because totals are incomplete.');
    }
  }
}











