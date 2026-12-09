import 'package:dalana_app/auth/post_auth_backup_flow.dart';
import 'package:dalana_app/models/cloud_backup_snapshot.dart';
import 'package:dalana_app/services/cloud_backup_coordinator_service.dart';
import 'package:dalana_app/services/cloud_backup_export_service.dart';
import 'package:dalana_app/services/cloud_backup_uploader_service.dart';
import 'package:dalana_app/services/firebase_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeStore implements CloudBackupStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoopDataStore implements CloudBackupDataStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFirebaseService extends FirebaseService {
  _FakeFirebaseService() : super(auth: null);
  @override
  User? get currentUser => null;
}

class _FakeCoordinator extends CloudBackupCoordinatorService {
  _FakeCoordinator(this._result)
      : super(store: _FakeStore(), firebaseService: _FakeFirebaseService());
  final CloudBackupCheckResult _result;
  int checkCalls = 0;

  @override
  Future<CloudBackupCheckResult> checkCloudBackupState({DateTime? now}) async {
    checkCalls++;
    return _result;
  }
}

class _ThrowingCoordinator extends CloudBackupCoordinatorService {
  _ThrowingCoordinator()
      : super(store: _FakeStore(), firebaseService: _FakeFirebaseService());
  @override
  Future<CloudBackupCheckResult> checkCloudBackupState({DateTime? now}) async {
    throw Exception('network');
  }
}

class _FakeExportService implements CloudBackupExportService {
  _FakeExportService(this._snapshot);
  final CloudBackupSnapshot _snapshot;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
  @override
  Future<CloudBackupSnapshot> buildSnapshot() async => _snapshot;
}

class _FakeUploader extends CloudBackupUploaderService {
  _FakeUploader()
      : super(
          coordinator: _FakeCoordinator(const CloudBackupCheckResult.readyInitial(message: 'x')),
          exportService: _FakeExportService(_emptySnapshot()),
          firebaseService: _FakeFirebaseService(),
          dataStore: _NoopDataStore(),
        );
  int calls = 0;
  CloudBackupUploadProgress? lastProgress;
  CloudBackupUploadResult result = const CloudBackupUploadResult(
    status: CloudBackupStatus.completed,
    selectedCounts: {'settings': 1},
    uploadedCounts: {'settings': 1},
    failedCounts: {'settings': 0},
    totalSelected: 1,
    totalUploaded: 1,
    totalFailed: 0,
    message: 'ok',
  );

  @override
  Future<CloudBackupUploadResult> uploadGuestLocalBackup({
    String? appVersion,
    void Function(CloudBackupUploadProgress progress)? onProgress,
  }) async {
    calls++;
    final p = CloudBackupUploadProgress(
      selectedCounts: result.selectedCounts,
      uploadedCounts: result.uploadedCounts,
      failedCounts: result.failedCounts,
      totalSelected: result.totalSelected,
      totalUploaded: result.totalUploaded,
      totalFailed: result.totalFailed,
    );
    onProgress?.call(p);
    lastProgress = p;
    return result;
  }
}

CloudBackupSnapshot _snapshotWithData() {
  return CloudBackupSnapshot(
    backupId: CloudBackupSnapshot.expectedBackupId,
    sourceProfile: CloudBackupSnapshot.expectedSourceProfile,
    schemaVersion: CloudBackupSnapshot.expectedSchemaVersion,
    mode: CloudBackupSnapshot.expectedMode,
    categories: const [
      CategoryExportRecord(
        firestoreDocId: 'cat_1',
        sourceLocalId: 1,
        name: 'School',
        nameNormalized: 'school',
        position: 0,
        createdAtLocal: '2026-01-01T00:00:00.000',
        updatedAtLocal: '2026-01-01T00:00:00.000',
      ),
    ],
    checklists: const [],
    checklistItems: const [],
    templates: const [],
    templateItems: const [],
    dailyEntries: const [],
  );
}

CloudBackupSnapshot _emptySnapshot() {
  return const CloudBackupSnapshot(
    backupId: CloudBackupSnapshot.expectedBackupId,
    sourceProfile: CloudBackupSnapshot.expectedSourceProfile,
    schemaVersion: CloudBackupSnapshot.expectedSchemaVersion,
    mode: CloudBackupSnapshot.expectedMode,
    categories: [],
    checklists: [],
    checklistItems: [],
    templates: [],
    templateItems: [],
    dailyEntries: [],
  );
}

Future<void> _openFlow(
  WidgetTester tester, {
  required CloudBackupCoordinatorService coordinator,
  required CloudBackupUploaderService uploader,
  required CloudBackupExportService exportService,
}) async {
  await tester.pumpWidget(MaterialApp(
    home: Builder(builder: (context) {
      return Scaffold(
        body: ElevatedButton(
          onPressed: () {
            PostAuthBackupFlow.run(
              context,
              coordinator: coordinator,
              uploader: uploader,
              exportService: exportService,
            );
          },
          child: const Text('run'),
        ),
      );
    }),
  ));
  await tester.tap(find.text('run'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  group('PostAuthBackupFlow', () {
    testWidgets('eligible local data shows optional prompt', (tester) async {
      final uploader = _FakeUploader();
      await _openFlow(
        tester,
        coordinator: _FakeCoordinator(const CloudBackupCheckResult.readyInitial(message: 'ready')),

        uploader: uploader,
        exportService: _FakeExportService(_snapshotWithData()),
      );

      expect(find.text('Back up your DalaNa data?'), findsOneWidget);
      expect(find.text('Back up to my account'), findsOneWidget);
      expect(find.text('Keep it local'), findsOneWidget);
      expect(uploader.calls, 0);
    });

    testWidgets('Keep it local closes dialog and performs no upload', (tester) async {
      final uploader = _FakeUploader();
      await _openFlow(
        tester,
        coordinator: _FakeCoordinator(const CloudBackupCheckResult.readyInitial(message: 'ready')),

        uploader: uploader,
        exportService: _FakeExportService(_snapshotWithData()),
      );

      await tester.tap(find.text('Keep it local'));
      await tester.pumpAndSettle();

      expect(find.text('Back up your DalaNa data?'), findsNothing);
      expect(uploader.calls, 0);
    });

    testWidgets('Back up to my account confirms then calls uploader once', (tester) async {
      final uploader = _FakeUploader();
      await _openFlow(
        tester,
        coordinator: _FakeCoordinator(const CloudBackupCheckResult.readyInitial(message: 'ready')),

        uploader: uploader,
        exportService: _FakeExportService(_snapshotWithData()),
      );

      await tester.tap(find.text('Back up to my account'));
      await tester.pumpAndSettle();
      expect(find.text('Confirm backup'), findsOneWidget);

      await tester.tap(find.text('Continue'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();

      expect(uploader.calls, 1);
      expect(find.text('Backup complete'), findsOneWidget);
      await tester.tap(find.text('Continue').last);
      await tester.pumpAndSettle();
    });

    testWidgets('completed cloud backup does not trigger another initial COPY', (tester) async {
      final uploader = _FakeUploader();
      await _openFlow(
        tester,
        coordinator: _FakeCoordinator(const CloudBackupCheckResult.blocked(
          reason: CloudBackupBlockReason.alreadyCompleted,
          message: 'completed',
        )),
        uploader: uploader,
        exportService: _FakeExportService(_snapshotWithData()),
      );

      expect(find.text('Back up your DalaNa data?'), findsNothing);
      expect(find.text('Account backup already exists'), findsOneWidget);
      expect(uploader.calls, 0);
    });

    testWidgets('existing cloud data blocks upload safely', (tester) async {
      final uploader = _FakeUploader();
      await _openFlow(
        tester,
        coordinator: _FakeCoordinator(const CloudBackupCheckResult.blocked(
          reason: CloudBackupBlockReason.existingCloudData,
          message: 'existing',
        )),
        uploader: uploader,
        exportService: _FakeExportService(_snapshotWithData()),
      );

      expect(find.text('Cloud data already exists'), findsOneWidget);
      expect(uploader.calls, 0);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
    });

    testWidgets('cloud-state errors do not prevent continuing locally', (tester) async {
      final uploader = _FakeUploader();
      await _openFlow(
        tester,
        coordinator: _ThrowingCoordinator(),
        uploader: uploader,
        exportService: _FakeExportService(_snapshotWithData()),
      );

      expect(find.text('Continue locally for now'), findsOneWidget);
      expect(uploader.calls, 0);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
    });

    testWidgets('no eligible local data shows no backup prompt', (tester) async {
      final uploader = _FakeUploader();
      await _openFlow(
        tester,
        coordinator: _FakeCoordinator(const CloudBackupCheckResult.readyInitial(message: 'ready')),

        uploader: uploader,
        exportService: _FakeExportService(_emptySnapshot()),
      );

      expect(find.text('Back up your DalaNa data?'), findsNothing);
      expect(find.text('Continue locally for now'), findsNothing);
      expect(uploader.calls, 0);
    });
  });
}

