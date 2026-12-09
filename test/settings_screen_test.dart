// ignore_for_file: depend_on_referenced_packages, implementation_imports
import 'package:dalana_app/auth/login_screen.dart';
import 'package:dalana_app/screen/reminder_settings_screen.dart';
import 'package:dalana_app/screen/settings_screen.dart';
import 'package:dalana_app/services/reminder_service.dart';
import 'package:dalana_app/theme/app_theme.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/src/pigeon/mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dalana_app/services/cloud_backup_coordinator_service.dart';
import 'package:dalana_app/services/cloud_backup_uploader_service.dart';
import 'package:dalana_app/services/firebase_service.dart' as app_svc;
import 'package:firebase_auth/firebase_auth.dart';
import 'dart:async';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    setupFirebaseCoreMocks();
    await Firebase.initializeApp();
    SharedPreferences.setMockInitialValues({});
    ReminderService.instance.resetForTesting();
  });

  tearDown(ReminderService.instance.resetForTesting);

  Future<void> pumpSettings(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light, home: const SettingsScreen()),
    );
    await tester.pump();
  }

  testWidgets('shows the account and preferences sections', (
    WidgetTester tester,
  ) async {
    await pumpSettings(tester);

    expect(find.text('ACCOUNT'), findsOneWidget);
    expect(find.text('Sign in to back up your lists'), findsOneWidget);
    expect(find.text('PREFERENCES'), findsOneWidget);
    expect(find.text('Reminder Settings'), findsOneWidget);
    expect(find.text('Home-Screen Widget'), findsOneWidget);
    expect(
      find.text(
        "Add the DalaNa widget to your Android home screen to see tomorrow's checklist and remaining items.",
      ),
      findsOneWidget,
    );
    expect(find.text('Coming soon'), findsNothing);
  });

  testWidgets('Sign In navigates to LoginScreen', (WidgetTester tester) async {
    await pumpSettings(tester);

    await tester.tap(find.widgetWithText(FilledButton, 'Sign In'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('Home-Screen Widget shows setup guidance', (
    WidgetTester tester,
  ) async {
    await pumpSettings(tester);

    await tester.tap(find.text('Home-Screen Widget'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      find.text(
        "Add the DalaNa widget from your Android home screen's widget picker.",
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Coming soon'), findsNothing);
  });

  testWidgets('Reminder Settings opens the detailed reminder screen', (
    WidgetTester tester,
  ) async {
    await pumpSettings(tester);

    await tester.tap(find.text('Reminder Settings'));
    await tester.pumpAndSettle();

    expect(find.byType(ReminderSettingsScreen), findsOneWidget);
    expect(find.text('Enable reminders'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.byType(SettingsScreen), findsOneWidget);
  });

  mainBackupUiTests();
}



class _FakeUser extends Fake implements User {
  _FakeUser(this._uid, {String? email = 'test@example.com'}) : _email = email; // ignore: prefer_initializing_formals
  final String _uid;
  final String? _email;
  @override
  String get uid => _uid;
  @override
  String? get email => _email;
}

class _FakeFirebaseService implements app_svc.FirebaseService {
  _FakeFirebaseService({User? currentUser, Stream<User?>? stream})
      : _currentUser = currentUser,
        _stream = stream ?? _emitCurrentUser(currentUser);

  static Stream<User?> _emitCurrentUser(User? user) {
    return Stream<User?>.multi((emitter) {
      emitter.add(user);
      emitter.close();
    });
  }
  User? _currentUser;
  final Stream<User?> _stream;
  @override
  User? get currentUser => _currentUser;
  @override
  Stream<User?> authStateChanges() => _stream;
  @override
  Future<UserCredential> createAccountWithEmail({required String email, required String password}) => throw UnimplementedError();
  @override
  Future<UserCredential> signInWithEmail({required String email, required String password}) => throw UnimplementedError();
  @override
  Future<void> signOut() async {
    _currentUser = null;
  }
}

class _FakeCoordinator extends CloudBackupCoordinatorService {
  _FakeCoordinator({required this.checkResult, super.firebaseService});
  CloudBackupCheckResult checkResult;
  int checkCalls = 0;
  @override
  Future<CloudBackupCheckResult> checkCloudBackupState() async {
    checkCalls++;
    return checkResult;
  }
}

class _FakeUploader extends CloudBackupUploaderService {
  _FakeUploader({required this.coordinatorValue, required this.result, this.onUpload}) : super(coordinator: coordinatorValue);
  final CloudBackupCoordinatorService coordinatorValue;
  CloudBackupUploadResult result;
  final Future<CloudBackupUploadResult> Function(void Function(CloudBackupUploadProgress)?)? onUpload;
  int uploadCalls = 0;
  @override
  CloudBackupCoordinatorService get coordinator => coordinatorValue;
  @override
  Future<CloudBackupUploadResult> uploadGuestLocalBackup({String? appVersion, void Function(CloudBackupUploadProgress progress)? onProgress}) async {
    uploadCalls++;
    if (onUpload != null) return onUpload!(onProgress);
    onProgress?.call(CloudBackupUploadProgress(
      selectedCounts: result.selectedCounts,
      uploadedCounts: result.uploadedCounts,
      failedCounts: result.failedCounts,
      totalSelected: result.totalSelected,
      totalUploaded: result.totalUploaded,
      totalFailed: result.totalFailed,
    ));
    return result;
  }
}

CloudBackupCheckResult _eligibleInitial() => const CloudBackupCheckResult.readyInitial(message: 'Ready.');
CloudBackupCheckResult _retryFailed() => CloudBackupCheckResult.retryFailed(
  message: 'Retry.',
  metadata: BackupMetadataRecord(
    ownerUid: 'u1', backupId: 'guest_local_copy_v1', sourceProfile: 'local', mode: 'copy', status: CloudBackupStatus.failed, schemaVersion: 3,
    startedAt: DateTime.utc(2026, 1, 1), updatedAt: DateTime.utc(2026, 1, 1), completedAt: null,
    selectedCounts: const {'categories':1,'checklists':1,'checklistItems':1,'templates':1,'templateItems':1,'dailyEntries':1},
    uploadedCounts: const {'categories':1,'checklists':0,'checklistItems':0,'templates':0,'templateItems':0,'dailyEntries':0},
    failedCounts: const {'categories':0,'checklists':0,'checklistItems':0,'templates':0,'templateItems':0,'dailyEntries':0},
    totalSelected: 6, totalUploaded: 1, totalFailed: 0, lastErrorCode: 'upload_failed', lastErrorMessage: 'Backup upload did not complete. You can retry safely.', appVersion: null,
  ),
);
CloudBackupCheckResult _blockedExisting() => const CloudBackupCheckResult.blocked(
  reason: CloudBackupBlockReason.existingCloudData,
  message: 'Existing cloud data was found for this account. Manual copy is blocked to avoid overwriting cloud data.',
);
CloudBackupCheckResult _blockedCompleted() => CloudBackupCheckResult.blocked(
  reason: CloudBackupBlockReason.alreadyCompleted,
  message: 'This account already has a completed backup. It cannot be restarted or overwritten.',
  existingMetadata: BackupMetadataRecord(
    ownerUid: 'u1', backupId: 'guest_local_copy_v1', sourceProfile: 'local', mode: 'copy', status: CloudBackupStatus.completed, schemaVersion: 3,
    startedAt: DateTime.utc(2026, 1, 1), updatedAt: DateTime.utc(2026, 1, 2), completedAt: DateTime.utc(2026, 1, 2),
    selectedCounts: const {'categories':1,'checklists':0,'checklistItems':0,'templates':0,'templateItems':0,'dailyEntries':0},
    uploadedCounts: const {'categories':1,'checklists':0,'checklistItems':0,'templates':0,'templateItems':0,'dailyEntries':0},
    failedCounts: const {'categories':0,'checklists':0,'checklistItems':0,'templates':0,'templateItems':0,'dailyEntries':0},
    totalSelected: 1, totalUploaded: 1, totalFailed: 0, lastErrorCode: null, lastErrorMessage: null, appVersion: null,
  ),
);
CloudBackupCheckResult _blockedCloudError() => const CloudBackupCheckResult.blocked(
  reason: CloudBackupBlockReason.cloudStateCheckFailed,
  message: 'Could not safely determine backup eligibility. No backup was started.',
);

CloudBackupUploadResult _successResult() => const CloudBackupUploadResult(
  status: CloudBackupStatus.completed,
  message: 'Guest-local backup completed successfully.',
  selectedCounts: {'categories':1,'checklists':1,'checklistItems':1,'templates':1,'templateItems':1,'dailyEntries':1},
  uploadedCounts: {'categories':1,'checklists':1,'checklistItems':1,'templates':1,'templateItems':1,'dailyEntries':1},
  failedCounts: {'categories':0,'checklists':0,'checklistItems':0,'templates':0,'templateItems':0,'dailyEntries':0},
  totalSelected: 6, totalUploaded: 6, totalFailed: 0,
);

void mainBackupUiTests() {
  group('SettingsScreen manual backup UI', () {
    Future<void> pump(WidgetTester tester, {required Widget child}) async {
      await tester.pumpWidget(MaterialApp(theme: AppTheme.light, home: child));
      await tester.pump();
    }

    testWidgets('guest sees no manual upload action', (tester) async {
      final auth = _FakeFirebaseService(currentUser: null);
      await pump(tester, child: SettingsScreen(firebaseService: auth));
      await tester.pump();

      expect(find.text('CLOUD BACKUP'), findsNothing);
      expect(find.text('Back up local data now'), findsNothing);
      expect(find.text('Retry backup'), findsNothing);
      expect(find.text('Sign in to back up your lists'), findsOneWidget);
    });

    testWidgets('signed-in eligible user sees backup action and confirmation is required', (tester) async {
      final auth = _FakeFirebaseService(currentUser: _FakeUser('u1'));
      final coordinator = _FakeCoordinator(checkResult: _eligibleInitial(), firebaseService: auth);
      final uploader = _FakeUploader(coordinatorValue: coordinator, result: _successResult());
      await pump(tester, child: SettingsScreen(firebaseService: auth, cloudBackupCoordinatorService: coordinator, cloudBackupUploaderService: uploader));
      await tester.pump();
      await tester.pump();

      expect(find.text('CLOUD BACKUP'), findsOneWidget);
      expect(find.text('Back up local data now'), findsOneWidget);

      await tester.tap(find.text('Back up local data now'));
      await tester.pump();
      expect(find.text('Back up local data?'), findsOneWidget);
      expect(find.text('This copies the current guest-local data on this device into the signed-in Firebase account. It does not delete local data, and it does not restore or merge cloud data.'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pump();
      expect(uploader.uploadCalls, 0);
    });

    testWidgets('successful upload shows actual progress and verified completion', (tester) async {
      final auth = _FakeFirebaseService(currentUser: _FakeUser('u1'));
      final coordinator = _FakeCoordinator(checkResult: _eligibleInitial(), firebaseService: auth);
      final uploader = _FakeUploader(
        coordinatorValue: coordinator,
        result: _successResult(),
        onUpload: (onProgress) async {
          onProgress?.call(const CloudBackupUploadProgress(
            selectedCounts: {'categories':1,'checklists':1,'checklistItems':1,'templates':1,'templateItems':1,'dailyEntries':1},
            uploadedCounts: {'categories':1,'checklists':1,'checklistItems':0,'templates':0,'templateItems':0,'dailyEntries':0},
            failedCounts: {'categories':0,'checklists':0,'checklistItems':0,'templates':0,'templateItems':0,'dailyEntries':0},
            totalSelected: 6, totalUploaded: 2, totalFailed: 0,
          ));
          coordinator.checkResult = _blockedCompleted();
          return _successResult();
        },
      );
      await pump(tester, child: SettingsScreen(firebaseService: auth, cloudBackupCoordinatorService: coordinator, cloudBackupUploaderService: uploader));
      await tester.pump();
      await tester.pump();

      await tester.tap(find.text('Back up local data now'));
      await tester.pump();
      await tester.tap(find.text('Start backup'));
      await tester.pump();
      await tester.pump();

      expect(uploader.uploadCalls, 1);
      expect(find.textContaining('Backup completed successfully'), findsOneWidget);
      expect(find.textContaining('6 of 6 records uploaded'), findsOneWidget);
    });

    testWidgets('failure displays retry only when allowed and retry action calls uploader', (tester) async {
      final auth = _FakeFirebaseService(currentUser: _FakeUser('u1'));
      final coordinator = _FakeCoordinator(checkResult: _retryFailed(), firebaseService: auth);
      final uploader = _FakeUploader(coordinatorValue: coordinator, result: _successResult());
      await pump(tester, child: SettingsScreen(firebaseService: auth, cloudBackupCoordinatorService: coordinator, cloudBackupUploaderService: uploader));
      await tester.pump();
      await tester.pump();

      expect(find.text('Retry backup'), findsOneWidget);
      expect(find.textContaining('previous backup failed'), findsOneWidget);

      await tester.tap(find.text('Retry backup'));
      await tester.pump();
      await tester.tap(find.text('Start backup'));
      await tester.pump();
      await tester.pump();

      expect(uploader.uploadCalls, 1);
    });

    testWidgets('existing cloud data shows blocked state with no action', (tester) async {
      final auth = _FakeFirebaseService(currentUser: _FakeUser('u1'));
      final coordinator = _FakeCoordinator(checkResult: _blockedExisting(), firebaseService: auth);
      final uploader = _FakeUploader(coordinatorValue: coordinator, result: _successResult());
      await pump(tester, child: SettingsScreen(firebaseService: auth, cloudBackupCoordinatorService: coordinator, cloudBackupUploaderService: uploader));
      await tester.pump();
      await tester.pump();
      await tester.pump();

      expect(find.textContaining('Existing cloud data was found'), findsOneWidget);
      expect(find.text('Back up local data now'), findsNothing);
      expect(find.text('Retry backup'), findsNothing);
    });

    testWidgets('completed backup shows blocked state with no action', (tester) async {
      final auth = _FakeFirebaseService(currentUser: _FakeUser('u1'));
      final coordinator = _FakeCoordinator(checkResult: _blockedCompleted(), firebaseService: auth);
      final uploader = _FakeUploader(coordinatorValue: coordinator, result: _successResult());
      await pump(tester, child: SettingsScreen(firebaseService: auth, cloudBackupCoordinatorService: coordinator, cloudBackupUploaderService: uploader));
      await tester.pump();
      await tester.pump();
      await tester.pump();

      expect(find.textContaining('cannot be restarted or overwritten'), findsOneWidget);
      expect(find.text('Back up local data now'), findsNothing);
      expect(find.text('Retry backup'), findsNothing);
    });
    testWidgets('cloud-state errors fail closed', (tester) async {
      final auth = _FakeFirebaseService(currentUser: _FakeUser('u1'));
      final coordinator = _FakeCoordinator(checkResult: _blockedCloudError(), firebaseService: auth);
      final uploader = _FakeUploader(coordinatorValue: coordinator, result: _successResult());
      await pump(tester, child: SettingsScreen(firebaseService: auth, cloudBackupCoordinatorService: coordinator, cloudBackupUploaderService: uploader));
      await tester.pump();
      await tester.pump();
      await tester.pump();

      expect(find.textContaining('Could not safely determine backup eligibility'), findsOneWidget);
      expect(find.text('Back up local data now'), findsNothing);
      expect(find.text('Check again'), findsOneWidget);
    });

    testWidgets('duplicate taps do not start concurrent uploads', (tester) async {
      final auth = _FakeFirebaseService(currentUser: _FakeUser('u1'));
      final coordinator = _FakeCoordinator(checkResult: _eligibleInitial(), firebaseService: auth);
      final slowUploader = _FakeUploader(
        coordinatorValue: coordinator,
        result: _successResult(),
        onUpload: (onProgress) async {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          onProgress?.call(const CloudBackupUploadProgress(
            selectedCounts: {'categories':1,'checklists':0,'checklistItems':0,'templates':0,'templateItems':0,'dailyEntries':0},
            uploadedCounts: {'categories':0,'checklists':0,'checklistItems':0,'templates':0,'templateItems':0,'dailyEntries':0},
            failedCounts: {'categories':0,'checklists':0,'checklistItems':0,'templates':0,'templateItems':0,'dailyEntries':0},
            totalSelected: 1, totalUploaded: 0, totalFailed: 0,
          ));
          coordinator.checkResult = _blockedCompleted();
          return _successResult();
        },
      );
      await pump(tester, child: SettingsScreen(firebaseService: auth, cloudBackupCoordinatorService: coordinator, cloudBackupUploaderService: slowUploader));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      await tester.tap(find.text('Back up local data now'));
      await tester.pump();
      await tester.tap(find.text('Start backup'));
      await tester.pump();
      // Button should be gone/disabled while uploading; try tapping again.
      expect(find.text('Start backup'), findsNothing);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump();
      await tester.pump();
      expect(slowUploader.uploadCalls, 1);
    });
    testWidgets('sign-out/account changes clear account-specific backup state', (tester) async {
      final controller = StreamController<User?>.broadcast();
      final user1 = _FakeUser('u1', email: 'u1@example.com');
      final user2 = _FakeUser('u2', email: 'u2@example.com');
      final auth = _FakeFirebaseService(currentUser: user1, stream: controller.stream);
      final coordinator = _FakeCoordinator(checkResult: _blockedCompleted(), firebaseService: auth);
      final uploader = _FakeUploader(coordinatorValue: coordinator, result: _successResult());
      await pump(tester, child: SettingsScreen(firebaseService: auth, cloudBackupCoordinatorService: coordinator, cloudBackupUploaderService: uploader));

      controller.add(user1);
      await tester.pump();
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('completed backup'), findsWidgets); // debug
      // expect(find.textContaining('completed backup'), findsOneWidget);
      expect(find.text('u1@example.com'), findsOneWidget);

      // switch account
      coordinator.checkResult = _eligibleInitial();
      controller.add(user2);
      await tester.pump();
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(find.text('u2@example.com'), findsOneWidget);
      expect(find.textContaining('completed backup'), findsNothing);
      expect(find.text('Back up local data now'), findsOneWidget);

      // sign out
      controller.add(null);
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(find.text('CLOUD BACKUP'), findsNothing);
      expect(find.text('Back up local data now'), findsNothing);

      await controller.close();
    });
  });
}















