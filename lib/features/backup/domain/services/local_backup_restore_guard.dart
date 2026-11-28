/// Pre-restore guard that checks whether conflicting background mutations
/// (such as downloads, comic search refresh, or favorite sync) are active.
abstract interface class LocalBackupRestoreGuard {
  Future<bool> hasActiveBackgroundTasks();
}
