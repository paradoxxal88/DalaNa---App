import 'package:flutter/material.dart';

import '../services/cloud_backup_coordinator_service.dart';
import '../services/cloud_backup_export_service.dart';
import '../services/cloud_backup_uploader_service.dart';
import '../services/firebase_service.dart';

typedef PostAuthBackupRunner = Future<void> Function(
  BuildContext context, {
  FirebaseService? firebaseService,
  CloudBackupCoordinatorService? coordinator,
  CloudBackupUploaderService? uploader,
  CloudBackupExportService? exportService,
});

class PostAuthBackupFlow {
  static Future<void> run(
    BuildContext context, {
    FirebaseService? firebaseService,
    CloudBackupCoordinatorService? coordinator,
    CloudBackupUploaderService? uploader,
    CloudBackupExportService? exportService,
  }) async {
    try {
      await _run(
        context,
        firebaseService: firebaseService,
        coordinator: coordinator,
        uploader: uploader,
        exportService: exportService,
      );
    } catch (_) {
      // Fail safe: never block post-auth navigation; never upload without confirmation.
    }
  }

  static Future<void> _run(
    BuildContext context, {
    FirebaseService? firebaseService,
    CloudBackupCoordinatorService? coordinator,
    CloudBackupUploaderService? uploader,
    CloudBackupExportService? exportService,
  }) async {
    final export = exportService ?? CloudBackupExportService.instance;
    final coord = coordinator ??
        CloudBackupCoordinatorService(firebaseService: firebaseService);
    final up = uploader ??
        CloudBackupUploaderService(
          coordinator: coord,
          exportService: export,
          firebaseService: firebaseService,
        );

    CloudBackupCheckResult check;
    try {
      check = await coord.checkCloudBackupState();
    } catch (_) {
      if (context.mounted) {
        await _showInfoDialog(
          context,
          title: 'Continue locally for now',
          message:
              'DalaNa could not safely check cloud backup eligibility right now. You can continue using the app locally and try backup later from Settings.',
        );
      }
      return;
    }

    // No eligible cloud state for initial copy prompt.
    if (!check.canProceed || check.isResume || check.isRetry) {
      if (context.mounted) {
        if (check.reason == CloudBackupBlockReason.alreadyCompleted) {
          await _showInfoDialog(
            context,
            title: 'Account backup already exists',
            message:
                'This Firebase account already has a completed DalaNa backup. No new backup was started. Your local data remains on this device.',
          );
        } else if (check.reason == CloudBackupBlockReason.existingCloudData) {
          await _showInfoDialog(
            context,
            title: 'Cloud data already exists',
            message:
                'This Firebase account already contains DalaNa cloud data. DalaNa will not overwrite it. Your local data remains on this device.',
          );
        } else if (check.reason == CloudBackupBlockReason.cloudStateCheckFailed ||
            check.reason == CloudBackupBlockReason.unknownMetadataStatus) {
          await _showInfoDialog(
            context,
            title: 'Continue locally for now',
            message:
                'DalaNa could not safely determine cloud backup eligibility. No backup was started. You can continue locally and try again from Settings.',
          );
        } else if (check.isResume || check.isRetry) {
          await _showInfoDialog(
            context,
            title: 'Backup needs attention',
            message:
                'A previous backup for this account is not complete. No new backup was started now. You can resume or retry safely from Settings.',
          );
        }
      }
      return;
    }

    // Eligible for initial copy only when there is eligible local data.
    try {
      final snapshot = await export.buildSnapshot();
      if (snapshot.totalSelectedRecordCount == 0) {
        return;
      }
    } catch (_) {
      // If local export check fails, fail safe: do not prompt/upload.
      if (context.mounted) {
        await _showInfoDialog(
          context,
          title: 'Continue locally for now',
          message:
              'DalaNa could not check your local data for backup right now. No backup was started. You can continue locally and try again from Settings.',
        );
      }
      return;
    }

    if (!context.mounted) return;
    final choice = await showDialog<_BackupChoice>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Back up your DalaNa data?'),
          content: const Text(
            'Your checklists are currently stored on this device. Would you like to copy them to your Firebase account, or keep using DalaNa locally?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(_BackupChoice.keepLocal),
              child: const Text('Keep it local'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(_BackupChoice.backup),
              child: const Text('Back up to my account'),
            ),
          ],
        );
      },
    );

    if (choice != _BackupChoice.backup || !context.mounted) {
      return; // Keep local: no Firestore writes.
    }

    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Confirm backup'),
          content: const Text(
            'DalaNa will copy your local data to the signed-in Firebase account. Your local data will remain on this device. No restore, merge, or sync will happen.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Continue'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !context.mounted) {
      return;
    }

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return _BackupProgressDialog(uploader: up);
      },
    );
  }

  static Future<void> _showInfoDialog(
    BuildContext context, {
    required String title,
    required String message,
  }) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('OK'),
            ),
          ],
        );
      },
    );
  }
}

enum _BackupChoice { backup, keepLocal }

class _BackupProgressDialog extends StatefulWidget {
  const _BackupProgressDialog({required this.uploader});
  final CloudBackupUploaderService uploader;

  @override
  State<_BackupProgressDialog> createState() => _BackupProgressDialogState();
}

class _BackupProgressDialogState extends State<_BackupProgressDialog> {
  CloudBackupUploadProgress? _progress;
  String? _error;
  CloudBackupUploadResult? _result;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    if (_started) return;
    _started = true;
    try {
      final result = await widget.uploader.uploadGuestLocalBackup(
        onProgress: (p) {
          if (!mounted) return;
          setState(() => _progress = p);
        },
      );
      if (!mounted) return;
      setState(() {
        _result = result;
        _progress = CloudBackupUploadProgress(
          selectedCounts: result.selectedCounts,
          uploadedCounts: result.uploadedCounts,
          failedCounts: result.failedCounts,
          totalSelected: result.totalSelected,
          totalUploaded: result.totalUploaded,
          totalFailed: result.totalFailed,
        );
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Backup did not complete. Your local data is unchanged. You can retry from Settings.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = _progress;
    final isDone = _result != null || _error != null;
    final total = progress?.totalSelected ?? 0;
    final uploaded = progress?.totalUploaded ?? 0;
    final value = total > 0 ? (uploaded / total).clamp(0.0, 1.0) : null;

    String message;
    if (_result != null) {
      if (_result!.status == CloudBackupStatus.completed) {
        message = 'Backup completed successfully. $uploaded of $total records uploaded.';
      } else {
        message = _result!.message.isNotEmpty
            ? _result!.message
            : 'Backup did not complete. Your local data is unchanged. You can retry from Settings.';
      }
    } else if (_error != null) {
      message = _error!;
    } else if (progress == null) {
      message = 'Preparing backup...';
    } else {
      message = 'Uploading backup: $uploaded of $total records uploaded.';
    }

    final title = _result != null
        ? (_result!.status == CloudBackupStatus.completed
            ? 'Backup complete'
            : 'Backup not completed')
        : (_error != null ? 'Backup failed' : 'Backing up data');

    return AlertDialog(
      title: Text(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(message),
          const SizedBox(height: 12),
          if (!isDone) LinearProgressIndicator(value: value),
          if (!isDone && progress != null) ...[
            const SizedBox(height: 8),
            Text('$uploaded / $total records uploaded'),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: isDone ? () => Navigator.of(context).pop() : null,
          child: const Text('Continue'),
        ),
      ],
    );
  }
}



