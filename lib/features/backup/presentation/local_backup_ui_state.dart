import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:y300/features/backup/domain/models/local_backup_models.dart';

enum LocalBackupBusyPhase { exporting, inspecting, restoring }

enum LocalBackupStatusKind { exportSuccess, restoreSuccess, failure }

final class LocalBackupStatus {
  const LocalBackupStatus.exportSuccess(this.fileName)
    : kind = LocalBackupStatusKind.exportSuccess,
      failureCode = null;

  const LocalBackupStatus.restoreSuccess()
    : kind = LocalBackupStatusKind.restoreSuccess,
      fileName = null,
      failureCode = null;

  const LocalBackupStatus.failure(this.failureCode)
    : kind = LocalBackupStatusKind.failure,
      fileName = null;

  final LocalBackupStatusKind kind;
  final String? fileName;
  final LocalBackupFailureCode? failureCode;
}

final class LocalBackupUiState {
  const LocalBackupUiState({this.busyPhase, this.status});

  final LocalBackupBusyPhase? busyPhase;
  final LocalBackupStatus? status;

  bool get isBusy => busyPhase != null;
}

/// Retains in-flight backup/restore busy state across bottom-sheet dismissals
/// so reopening the sheet continues reflecting active work without duplicate
/// submissions.
final localBackupUiStateProvider =
    NotifierProvider<LocalBackupUiStateController, LocalBackupUiState>(
      LocalBackupUiStateController.new,
    );

class LocalBackupUiStateController extends Notifier<LocalBackupUiState> {
  @override
  LocalBackupUiState build() => const LocalBackupUiState();

  void setBusy(LocalBackupBusyPhase phase) {
    state = LocalBackupUiState(busyPhase: phase);
  }

  void setIdle([LocalBackupStatus? status]) {
    state = LocalBackupUiState(status: status);
  }
}
