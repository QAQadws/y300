import 'dart:typed_data';

import 'package:y300/features/backup/domain/models/local_backup_models.dart';

/// Domain contract consumed by presentation layers for local backup workflows.
abstract interface class LocalBackupOperations {
  Future<LocalBackupExportResult?> exportToFile();

  Future<LocalBackupInspection?> pickAndInspectBackup();

  LocalBackupInspection inspectArchiveBytes(
    Uint8List bytes, {
    required String fileName,
  });

  Future<void> restoreBackup(LocalBackupPayload payload);
}
