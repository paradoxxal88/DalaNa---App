import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../auth/login_screen.dart';
import '../auth/welcome_screen.dart';
import '../services/cloud_backup_coordinator_service.dart';
import '../services/cloud_backup_uploader_service.dart';
import '../services/firebase_service.dart';
import '../theme/app_colors.dart';
import 'reminder_settings_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    FirebaseService? firebaseService,
    CloudBackupCoordinatorService? cloudBackupCoordinatorService,
    CloudBackupUploaderService? cloudBackupUploaderService,
  })  : _firebaseServiceOverride = firebaseService,
        _cloudBackupCoordinatorServiceOverride = cloudBackupCoordinatorService,
        _cloudBackupUploaderServiceOverride = cloudBackupUploaderService;

  final FirebaseService? _firebaseServiceOverride;
  final CloudBackupCoordinatorService? _cloudBackupCoordinatorServiceOverride;
  final CloudBackupUploaderService? _cloudBackupUploaderServiceOverride;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  FirebaseService? _firebaseService;
  CloudBackupCoordinatorService? _coordinator;
  CloudBackupUploaderService? _uploader;
  late final Stream<User?> _authStateChanges;
  bool _isLoggingOut = false;

  String? _backupStatusUid;
  CloudBackupCheckResult? _backupCheck;
  CloudBackupUploadProgress? _uploadProgress;
  CloudBackupUploadResult? _lastUploadResult;
  String? _backupErrorMessage;
  bool _isCheckingBackup = false;
  bool _isUploadingBackup = false;

  @override
  void initState() {
    super.initState();
    try {
      _firebaseService = widget._firebaseServiceOverride ?? FirebaseService();
      _authStateChanges = _firebaseService!.authStateChanges();
    } catch (_) {
      _firebaseService = widget._firebaseServiceOverride;
      _authStateChanges = Stream<User?>.value(null);
    }

    _coordinator = widget._cloudBackupCoordinatorServiceOverride;
    _uploader = widget._cloudBackupUploaderServiceOverride;
    if (_uploader != null) {
      _coordinator = _uploader!.coordinator;
    } else if (_coordinator != null) {
      _uploader = CloudBackupUploaderService(
        coordinator: _coordinator,
        firebaseService: _firebaseService,
      );
    } else if (_firebaseService != null) {
      try {
        _coordinator = CloudBackupCoordinatorService(firebaseService: _firebaseService);
        _uploader = CloudBackupUploaderService(
          coordinator: _coordinator,
          firebaseService: _firebaseService,
        );
      } catch (_) {
        // Backup UI will fail closed when services are unavailable.
      }
    }

    final current = _firebaseService?.currentUser;
    if (current != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _refreshBackupState(current, force: true);
      });
    }
  }

  Color get _accent => AppColors.lightDarkPrimaryBlue;
  Color get _secondaryText => AppColors.lightSecondaryText;

  void _showComingSoon(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _logout() async {
    if (_isLoggingOut || _firebaseService == null) return;

    setState(() {
      _isLoggingOut = true;
    });

    try {
      await _firebaseService!.signOut();

      if (!mounted) return;

      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const WelcomeScreen()),
        (route) => false,
      );
    } catch (_) {
      if (!mounted) return;

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Could not log out. Please try again.'),
          ),
        );
    } finally {
      if (mounted) {
        setState(() {
          _isLoggingOut = false;
        });
      }
    }
  }

  void _resetBackupUi({String? uid}) {
    _backupStatusUid = uid;
    _backupCheck = null;
    _uploadProgress = null;
    _lastUploadResult = null;
    _backupErrorMessage = null;
    _isCheckingBackup = false;
    _isUploadingBackup = false;
  }

  Future<void> _refreshBackupState(User user, {bool force = false}) async {
    if (_isUploadingBackup) return;
    if (!force && _backupStatusUid == user.uid && (_backupCheck != null || _isCheckingBackup)) {
      return;
    }
    if (_coordinator == null) {
      setState(() {
        _backupStatusUid = user.uid;
        _backupErrorMessage = 'Backup is unavailable right now. Please try again later.';
      });
      return;
    }

    setState(() {
      _backupStatusUid = user.uid;
      _isCheckingBackup = true;
      _backupErrorMessage = null;
    });

    try {
      final check = await _coordinator!.checkCloudBackupState();
      if (!mounted || _backupStatusUid != user.uid) return;
      setState(() {
        _backupCheck = check;
        _isCheckingBackup = false;
      });
    } catch (_) {
      if (!mounted || _backupStatusUid != user.uid) return;
      setState(() {
        _backupCheck = null;
        _isCheckingBackup = false;
        _backupErrorMessage =
            'Could not safely determine backup eligibility right now. No backup was started.';
      });
    }
  }

  Future<void> _confirmAndStartBackup(User user) async {
    if (_isUploadingBackup) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Back up local data?'),
          content: const Text(
            'This copies the current guest-local data on this device into the signed-in Firebase account. '
            'It does not delete local data, and it does not restore or merge cloud data.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Start backup'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted || _isUploadingBackup) return;
    await _startBackup(user);
  }

  Future<void> _startBackup(User user) async {
    if (_isUploadingBackup) return;
    if (_uploader == null || _coordinator == null) {
      setState(() {
        _backupErrorMessage = 'Backup is unavailable right now. Please try again later.';
      });
      return;
    }

    setState(() {
      _backupStatusUid = user.uid;
      _isUploadingBackup = true;
      _backupErrorMessage = null;
      _lastUploadResult = null;
      _uploadProgress = null;
    });

    try {
      final result = await _uploader!.uploadGuestLocalBackup(
        onProgress: (progress) {
          if (!mounted || _backupStatusUid != user.uid) return;
          setState(() {
            _uploadProgress = progress;
          });
        },
      );
      if (!mounted || _backupStatusUid != user.uid) return;
      final refreshed = await _coordinator!.checkCloudBackupState();
      if (!mounted || _backupStatusUid != user.uid) return;
      setState(() {
        _lastUploadResult = result;
        _backupCheck = refreshed;
        _uploadProgress = CloudBackupUploadProgress(
          selectedCounts: result.selectedCounts,
          uploadedCounts: result.uploadedCounts,
          failedCounts: result.failedCounts,
          totalSelected: result.totalSelected,
          totalUploaded: result.totalUploaded,
          totalFailed: result.totalFailed,
        );
        _isUploadingBackup = false;
      });
    } catch (_) {
      if (!mounted || _backupStatusUid != user.uid) return;
      CloudBackupCheckResult? refreshed;
      try {
        refreshed = await _coordinator!.checkCloudBackupState();
      } catch (_) {
        refreshed = null;
      }
      if (!mounted || _backupStatusUid != user.uid) return;
      setState(() {
        _backupCheck = refreshed;
        _isUploadingBackup = false;
        _backupErrorMessage = refreshed == null
            ? 'Backup did not complete and eligibility could not be confirmed. No local data was changed.'
            : 'Backup did not complete. Your local data is unchanged.';
      });
    }
  }

  String _backupStatusText(User user) {
    if (_isUploadingBackup) {
      final p = _uploadProgress;
      if (p == null) return 'Starting backup...';
      return 'Uploading backup: ${p.totalUploaded} of ${p.totalSelected} records uploaded.';
    }
    if (_isCheckingBackup) return 'Checking backup status...';
    if (_backupErrorMessage != null) return _backupErrorMessage!;

    final check = _backupCheck;
    final result = _lastUploadResult;
    if (result != null && result.status == CloudBackupStatus.completed && result.totalUploaded == result.totalSelected) {
      return 'Backup completed successfully. ${result.totalUploaded} of ${result.totalSelected} records uploaded.';
    }
    if (check == null) {
      return 'Check whether this signed-in account can receive a manual copy of the local data on this device.';
    }
    if (check.canProceed) {
      if (check.isResume) {
        final meta = check.existingMetadata;
        final uploaded = meta?.totalUploaded ?? 0;
        final total = meta?.totalSelected ?? 0;
        return 'A backup is in progress and can be resumed. $uploaded of $total records uploaded so far.';
      }
      if (check.isRetry) {
        return 'The previous backup failed. You can retry safely. Your local data was not changed.';
      }
      return 'This signed-in account is eligible for a one-time manual copy of the local data on this device.';
    }

    switch (check.reason) {
      case CloudBackupBlockReason.existingCloudData:
        return 'Existing cloud data was found for this account. Manual copy is blocked to avoid overwriting cloud data.';
      case CloudBackupBlockReason.alreadyCompleted:
        return 'This account already has a completed backup. It cannot be restarted or overwritten.';
      case CloudBackupBlockReason.cloudStateCheckFailed:
      case CloudBackupBlockReason.unknownMetadataStatus:
        return 'Could not safely determine backup eligibility. No backup was started.';
      case CloudBackupBlockReason.unauthenticated:
        return 'Sign in to back up your local data.';
      case null:
        return check.message;
    }
  }

  bool _canShowBackupAction(User user) {
    if (_isUploadingBackup || _isCheckingBackup) return false;
    final check = _backupCheck;
    if (check == null) return false;
    return check.canProceed; // eligible includes initial, resume, retry
  }

  String _backupActionLabel(User user) {
    final check = _backupCheck;
    if (check?.isRetry == true) return 'Retry backup';
    if (check?.isResume == true) return 'Resume backup';
    return 'Back up local data now';
  }

  Widget _buildBackupSection(User? user) {
    final theme = Theme.of(context);
    final isSignedIn = user != null;
    if (isSignedIn && _backupStatusUid != user.uid) {
      // Account changed/signed-in: clear stale state and schedule a fresh check.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_backupStatusUid == user.uid) return;
        setState(() {
          _resetBackupUi(uid: user.uid);
        });
        _refreshBackupState(user, force: true);
      });
    } else if (!isSignedIn && _backupStatusUid != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_backupStatusUid == null) return;
        setState(() {
          _resetBackupUi(uid: null);
        });
      });
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionLabel('CLOUD BACKUP'),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.backup_outlined, color: _accent),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Manual local backup',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Copies current guest-local data from this device into the signed-in Firebase account. Local data stays on this device.',
                  style: TextStyle(color: _secondaryText, fontSize: 13),
                ),
                const SizedBox(height: 10),
                Text(
                  isSignedIn
                      ? _backupStatusText(user)
                      : 'Sign in to manually copy your local data to your Firebase account. No automatic backup will run.',
                  style: TextStyle(color: _secondaryText, fontSize: 13),
                ),
                if (isSignedIn && _isUploadingBackup) ...[
                  const SizedBox(height: 12),
                  LinearProgressIndicator(
                    value: (_uploadProgress != null && _uploadProgress!.totalSelected > 0)
                        ? (_uploadProgress!.totalUploaded / _uploadProgress!.totalSelected).clamp(0.0, 1.0)
                        : null,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _uploadProgress == null
                        ? 'Preparing backup...'
                        : '${_uploadProgress!.totalUploaded} / ${_uploadProgress!.totalSelected} records uploaded',
                    style: TextStyle(color: _secondaryText, fontSize: 12),
                  ),
                ],
                if (isSignedIn && !_isUploadingBackup && _backupCheck == null && !_isCheckingBackup) ...[
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    onPressed: () => _refreshBackupState(user, force: true),
                    icon: const Icon(Icons.refresh),
                    label: const Text('Check backup status'),
                  ),
                ],
                if (isSignedIn && _canShowBackupAction(user)) ...[
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: _isUploadingBackup ? null : () => _confirmAndStartBackup(user),
                    icon: const Icon(Icons.cloud_upload_outlined),
                    label: Text(_backupActionLabel(user)),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.lightPrimaryBlue,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                ],
                if (isSignedIn && !_isUploadingBackup && _backupCheck != null && !_backupCheck!.canProceed && _backupCheck!.reason == CloudBackupBlockReason.cloudStateCheckFailed) ...[
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    onPressed: () => _refreshBackupState(user, force: true),
                    icon: const Icon(Icons.refresh),
                    label: const Text('Check again'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            _sectionLabel('ACCOUNT'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: StreamBuilder<User?>(
                  stream: _authStateChanges,
                  builder: (context, snapshot) {
                    final user = snapshot.data;
                    final isSignedIn = user != null;

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              isSignedIn
                                  ? Icons.account_circle_outlined
                                  : Icons.cloud_outlined,
                              color: _accent,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                isSignedIn
                                    ? (user.email ?? 'Signed in account')
                                    : 'Sign in to back up your lists',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: theme.colorScheme.onSurface,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          isSignedIn
                              ? 'You are signed in. Your lists remain stored locally on this device.'
                              : 'Cloud backup is coming soon. You will eventually be able to back up your lists and access them across devices.',
                          style: TextStyle(color: _secondaryText, fontSize: 13),
                        ),
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          onPressed: _isLoggingOut
                              ? null
                              : () {
                                  if (isSignedIn) {
                                    _logout();
                                  } else {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => const LoginScreen(),
                                      ),
                                    );
                                  }
                                },
                          icon: _isLoggingOut
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Icon(isSignedIn ? Icons.logout : Icons.login),
                          label: Text(isSignedIn ? 'Log Out' : 'Sign In'),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.lightPrimaryBlue,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
            StreamBuilder<User?>(
              stream: _authStateChanges,
              builder: (context, snapshot) {
                final user = snapshot.data;
                if (user == null) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 22),
                  child: _buildBackupSection(user),
                );
              },
            ),
            const SizedBox(height: 22),
            _sectionLabel('PREFERENCES'),
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(Icons.alarm_outlined, color: _accent),
                    title: const Text('Reminder Settings'),
                    subtitle: const Text(
                      'Choose when and how you are reminded.',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const ReminderSettingsScreen(),
                        ),
                      );
                    },
                  ),
                  Divider(
                    height: 1,
                    indent: 56,
                    color: theme.dividerColor.withValues(alpha: 0.7),
                  ),
                  ListTile(
                    leading: Icon(Icons.widgets_outlined, color: _accent),
                    title: const Text('Home-Screen Widget'),
                    subtitle: const Text(
                      "Add the DalaNa widget to your Android home screen to see tomorrow's checklist and remaining items.",
                    ),
                    onTap: () => _showComingSoon(
                      context,
                      "Add the DalaNa widget from your Android home screen's widget picker.",
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionLabel(String label) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.1,
          color: _secondaryText,
        ),
      ),
    );
  }
}





