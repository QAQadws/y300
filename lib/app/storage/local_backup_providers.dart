import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:y300/app/navigation/main_navigation_settings_controller.dart';
import 'package:y300/app/settings/app_appearance_controller.dart';
import 'package:y300/app/settings/app_ui_style_controller.dart';
import 'package:y300/core/persistence/app_database.dart';
import 'package:y300/features/backup/data/services/file_picker_local_backup_file_gateway.dart';
import 'package:y300/features/backup/data/services/local_backup_service.dart';
import 'package:y300/features/backup/domain/services/local_backup_file_gateway.dart';
import 'package:y300/features/backup/domain/services/local_backup_operations.dart';
import 'package:y300/features/backup/domain/services/local_backup_post_restore_refresher.dart';
import 'package:y300/features/content_rendering_shared/content_rendering.dart';
import 'package:y300/features/history/data/providers/history_providers.dart';
import 'package:y300/features/history/presentation/controllers/history_controller.dart';
import 'package:y300/features/library_shared/domain/models/library_models.dart';
import 'package:y300/features/library_shared/domain/services/library_shelf_refresh_bus.dart';
import 'package:y300/features/novel/presentation/controllers/novel_chapter_interactions_dock_controller.dart';
import 'package:y300/features/novel/presentation/controllers/novel_chapter_open_mode_controller.dart';
import 'package:y300/features/reader_shared/presentation/reader_preferences/reader_preferences_provider.dart';

final localBackupFileGatewayProvider = Provider<LocalBackupFileGateway>((ref) {
  return FilePickerLocalBackupFileGateway();
});

final localBackupServiceProvider = Provider<LocalBackupOperations>((ref) {
  final historyManager = ref.watch(historyDatabaseManagerProvider);
  final fileGateway = ref.watch(localBackupFileGatewayProvider);
  return LocalBackupService(
    openAppDatabase: AppDatabase.open,
    openHistoryDatabase: historyManager.open,
    fileGateway: fileGateway,
    loadAppVersion: _loadAppVersionSafe,
  );
});

final localBackupPostRestoreRefresherProvider =
    Provider<LocalBackupPostRestoreRefresher>((ref) {
      return _AppLocalBackupPostRestoreRefresher(ref);
    });

Future<String> _loadAppVersionSafe() async {
  try {
    final info = await PackageInfo.fromPlatform();
    final build = info.buildNumber.trim();
    return build.isEmpty ? info.version : '${info.version}+$build';
  } catch (_) {
    return 'unknown';
  }
}

final class _AppLocalBackupPostRestoreRefresher
    implements LocalBackupPostRestoreRefresher {
  const _AppLocalBackupPostRestoreRefresher(this._ref);

  final Ref _ref;

  @override
  Future<void> refreshAfterRestore() async {
    _ref
        .read(libraryShelfRefreshBusProvider)
        .notify(
          modules: const <LibraryModuleKey>{
            LibraryModuleKey.comic,
            LibraryModuleKey.novel,
            LibraryModuleKey.favorite,
          },
          reason: 'local_backup_restore',
          source: LibraryMutationSource.localBackupRestore,
        );

    try {
      await _ref.read(historyControllerProvider).refresh();
    } catch (_) {
      // History page may not be initialized yet; next open reads restored rows.
    }

    _ref.invalidate(appAppearanceControllerProvider);
    _ref.invalidate(appUiStyleControllerProvider);
    _ref.invalidate(mainNavigationSettingsControllerProvider);
    _ref.invalidate(forumHtmlReaderPreferencesControllerProvider);
    _ref.invalidate(readerPreferencesControllerProvider);
    _ref.invalidate(novelChapterOpenModeControllerProvider);
    _ref.invalidate(novelChapterInteractionsDockControllerProvider);
  }
}
