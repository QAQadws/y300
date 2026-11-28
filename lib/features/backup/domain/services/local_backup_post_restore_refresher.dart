/// Cross-feature hook invoked after a local backup restore succeeds so
/// mounted shelves, history, appearance, navigation, and reader settings
/// reload immediately from local storage.
abstract interface class LocalBackupPostRestoreRefresher {
  Future<void> refreshAfterRestore();
}
