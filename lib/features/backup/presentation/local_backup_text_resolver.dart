import 'package:flutter/material.dart';
import 'package:y300/features/backup/domain/models/local_backup_models.dart';
import 'package:y300/l10n/app_localizations.dart';

abstract final class LocalBackupTextResolver {
  static String failure(AppLocalizations l10n, LocalBackupFailureCode code) {
    return switch (code) {
      LocalBackupFailureCode.fileTooLarge => l10n.backupErrorFileTooLarge,
      LocalBackupFailureCode.invalidArchive => l10n.backupErrorInvalidArchive,
      LocalBackupFailureCode.unsupportedFormat =>
        l10n.backupErrorUnsupportedFormat,
      LocalBackupFailureCode.unsupportedVersion =>
        l10n.backupErrorUnsupportedVersion,
      LocalBackupFailureCode.checksumMismatch =>
        l10n.backupErrorChecksumMismatch,
      LocalBackupFailureCode.corruptedPayload =>
        l10n.backupErrorCorruptedPayload,
      LocalBackupFailureCode.integrityViolation =>
        l10n.backupErrorIntegrityViolation,
      LocalBackupFailureCode.storageIo => l10n.backupErrorStorageIo,
      LocalBackupFailureCode.backgroundTasksBusy =>
        l10n.backupErrorBackgroundTasksBusy,
      LocalBackupFailureCode.restoreFailedRolledBack =>
        l10n.backupErrorRestoreRolledBack,
      LocalBackupFailureCode.restoreFailedRollbackError =>
        l10n.backupErrorRestoreRollbackFailed,
    };
  }

  static String formatExportedAt(BuildContext context, DateTime utcTime) {
    final local = utcTime.toLocal();
    final material = MaterialLocalizations.of(context);
    final date = material.formatMediumDate(local);
    final time = material.formatTimeOfDay(
      TimeOfDay.fromDateTime(local),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return '$date $time';
  }
}
