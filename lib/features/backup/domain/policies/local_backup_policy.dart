import 'package:y300/core/persistence/app_database.dart';
import 'package:y300/core/preferences/preference_key_names.dart';
import 'package:y300/features/backup/domain/models/local_backup_models.dart';
import 'package:y300/features/history/data/local/history_local_db.dart';

/// Explicit allowlist and sanitization rules for local backup & restore.
///
/// Reproducible caches, download queues, drafts, device-specific directories,
/// and authentication credentials/cookies are intentionally excluded.
abstract final class LocalBackupPolicy {
  /// Ordered parent-before-child so inserts satisfy foreign-key constraints.
  static const List<String> appDatabaseBackupTables = <String>[
    // Comic shelf, chapters, metadata & reading progress.
    AppDatabase.comicsTable,
    AppDatabase.episodesTable,
    AppDatabase.episodeImagesTable,
    AppDatabase.categoriesTable,
    AppDatabase.shelfItemsTable,
    AppDatabase.settingsTable,
    AppDatabase.readingProgressTable,

    // Novel shelf, chapters, content, bookmarks & reading progress.
    AppDatabase.worksTable,
    AppDatabase.workEpisodesTable,
    AppDatabase.novelSourceStateTable,
    AppDatabase.novelEpisodeContentTable,
    AppDatabase.readerPreferencesTable,
    AppDatabase.novelReadingProgressTable,
    AppDatabase.readerBookmarksTable,
    AppDatabase.novelCategoriesTable,
    AppDatabase.novelShelfItemsTable,

    // Shared library reading state, tags & display settings.
    AppDatabase.libraryWorkStateTable,
    AppDatabase.libraryEpisodeStateTable,
    AppDatabase.libraryTagsTable,
    AppDatabase.libraryWorkTagsTable,
    AppDatabase.libraryDisplaySettingsTable,

    // Favorites directory & custom categories.
    AppDatabase.favoriteSyncStateTable,
    AppDatabase.favoriteThreadsTable,
    AppDatabase.favoriteCategoriesTable,
    AppDatabase.favoriteThreadCategoryTable,
  ];

  /// Runtime queues and staging tables cleared during restore so stale tasks
  /// cannot reference replaced works or episodes.
  static const List<String> appDatabaseRuntimeTablesToClearOnRestore = <String>[
    AppDatabase.comicDownloadQueueTable,
    AppDatabase.comicSearchRefreshQueueTable,
    AppDatabase.favoriteParseJobsTable,
    AppDatabase.novelEpisodeSyncStagingTable,
    AppDatabase.comicCoverMergeAssetsTable,
    AppDatabase.comicCoverMergeMembersTable,
    AppDatabase.comicCoverMergeOperationsTable,
    AppDatabase.libraryCoverMigrationsTable,
  ];

  /// Reproducible cache tables that are never exported and never touched.
  static const Set<String> excludedCacheTables = <String>{
    AppDatabase.cachedImagesTable,
    AppDatabase.cachedDocumentsTable,
    AppDatabase.cachedSnapshotsTable,
  };

  static const String historyEntriesTable = HistoryLocalDb.entriesTable;

  /// One-time SharedPreferences migration markers that must remain marked
  /// completed after restore so legacy SQLite settings tables cannot re-run
  /// and overwrite restored default preferences.
  static const Map<String, int> completedPreferenceMigrationVersions =
      <String, int>{
        PreferenceKeyNames.forumHtmlReaderMigrationVersion: 1,
        PreferenceKeyNames.novelReaderMigrationVersion: 1,
        PreferenceKeyNames.novelChapterOpenModeMigrationVersion: 1,
        PreferenceKeyNames.libraryShelfComicMigrationVersion: 1,
        PreferenceKeyNames.libraryShelfNovelMigrationVersion: 1,
        PreferenceKeyNames.libraryShelfFavoriteMigrationVersion: 1,
      };

  /// Deprecated SharedPreferences keys whose fallback migration readers would
  /// otherwise resurrect old local values when a restored backup leaves the
  /// modern v1 key at its default (unset).
  static const List<String> legacyPreferenceKeysToClearOnRestore = <String>[
    PreferenceKeyNames.imageCacheMaxBytes,
    PreferenceKeyNames.legacyImageReaderMode,
    PreferenceKeyNames.legacyImageReaderPageFit,
    PreferenceKeyNames.legacyImageReaderBackground,
    PreferenceKeyNames.legacyImageReaderPageSpacing,
    PreferenceKeyNames.legacyImageReaderShowPageIndicator,
    PreferenceKeyNames.legacyThreadTextFontScale,
    PreferenceKeyNames.legacyThreadTextLineHeightScale,
  ];

  /// Explicit SharedPreferences allowlist mapped to expected value types.
  ///
  /// Strictly excludes TechnicalStorageKeys (cookies, WAF, account owners,
  /// rate limits), account-bound auto-sign-in flags, and device paths.
  static const Map<String, LocalBackupPreferenceType>
  preferenceAllowlist = <String, LocalBackupPreferenceType>{
    // Appearance & navigation.
    PreferenceKeyNames.appThemeFamily: LocalBackupPreferenceType.string,
    PreferenceKeyNames.appThemePreference: LocalBackupPreferenceType.string,
    PreferenceKeyNames.appLanguagePreference: LocalBackupPreferenceType.string,
    PreferenceKeyNames.appUiStyle: LocalBackupPreferenceType.string,
    PreferenceKeyNames.appNavigationSnapshotV1:
        LocalBackupPreferenceType.string,

    // Forum / thread reader preferences.
    PreferenceKeyNames.threadQuickScrollDockSide:
        LocalBackupPreferenceType.string,
    PreferenceKeyNames.forumHtmlReaderFontScale:
        LocalBackupPreferenceType.doubleValue,
    PreferenceKeyNames.forumHtmlReaderFontFamily:
        LocalBackupPreferenceType.string,
    PreferenceKeyNames.forumHtmlReaderLineHeightScale:
        LocalBackupPreferenceType.doubleValue,
    PreferenceKeyNames.forumHtmlReaderConversionMode:
        LocalBackupPreferenceType.string,
    PreferenceKeyNames.forumHtmlReaderPreserveAuthorFontSize:
        LocalBackupPreferenceType.boolean,

    // Image / comic reader preferences.
    PreferenceKeyNames.imageReaderSnapshotV1: LocalBackupPreferenceType.string,

    // Novel reader preferences.
    PreferenceKeyNames.novelReaderSnapshotV1: LocalBackupPreferenceType.string,
    PreferenceKeyNames.novelChapterInteractionsDockV1:
        LocalBackupPreferenceType.string,
    PreferenceKeyNames.novelChapterOpenModeV1: LocalBackupPreferenceType.string,

    // Library shelf view preferences.
    PreferenceKeyNames.libraryShelfComicSnapshotV1:
        LocalBackupPreferenceType.string,
    PreferenceKeyNames.libraryShelfNovelSnapshotV1:
        LocalBackupPreferenceType.string,
    PreferenceKeyNames.libraryShelfFavoriteSnapshotV1:
        LocalBackupPreferenceType.string,

    // Composer defaults & cache budget limit.
    PreferenceKeyNames.composerDefaultsSnapshotV1:
        LocalBackupPreferenceType.string,
    PreferenceKeyNames.cacheMaxBytesV1: LocalBackupPreferenceType.integer,
  };

  static final Set<String> _appTableSet = appDatabaseBackupTables.toSet();

  static bool isAllowedAppTable(String table) => _appTableSet.contains(table);

  static bool isAllowedPreference(String key, LocalBackupPreferenceType type) =>
      preferenceAllowlist[key] == type;

  /// Computes a canonical summary directly from verified payload data.
  static LocalBackupSummary computeSummary({
    required Map<String, List<Map<String, Object?>>> libraryTables,
    required List<Map<String, Object?>> historyRows,
    required Map<String, LocalBackupPreferenceEntry> preferences,
  }) {
    final comics = libraryTables[AppDatabase.comicsTable]?.length ?? 0;
    final novels =
        (libraryTables[AppDatabase.worksTable] ??
                const <Map<String, Object?>>[])
            .where((row) => row['content_type'] == 'novel')
            .length;
    final favorites =
        (libraryTables[AppDatabase.favoriteThreadsTable] ??
                const <Map<String, Object?>>[])
            .where((row) => row['removed_at'] == null)
            .length;
    final bookmarks =
        libraryTables[AppDatabase.readerBookmarksTable]?.length ?? 0;
    return LocalBackupSummary(
      comics: comics,
      novels: novels,
      favorites: favorites,
      bookmarks: bookmarks,
      historyEntries: historyRows.length,
      preferences: preferences.length,
    );
  }

  /// Strips device-local file paths, orphaned local-only cover revisions, and
  /// offline download flags that cannot remain valid across devices or clean
  /// reinstalls.
  static Map<String, Object?> sanitizeRow(
    String table,
    Map<String, Object?> row,
  ) {
    final copy = Map<String, Object?>.from(row);
    switch (table) {
      case AppDatabase.comicsTable:
        if (copy.containsKey('cover_local_path')) {
          copy['cover_local_path'] = null;
        }
        if (copy.containsKey('custom_cover_local_path')) {
          copy['custom_cover_local_path'] = null;
        }
        if (!_hasNonEmptyString(copy['cover_image_url']) &&
            copy.containsKey('cover_revision')) {
          copy['cover_revision'] = 0;
        }
        final hasRemoteCustomCover =
            _hasNonEmptyString(copy['custom_cover_image_url']) ||
            _hasNonEmptyString(copy['custom_cover_source_image_url']);
        if (!hasRemoteCustomCover) {
          // A local-only custom cover file is not bundled; clear its revision
          // so LibraryCoverAssetFactory falls back to cover_image_url instead
          // of looking up a missing local asset on the new device.
          if (copy.containsKey('custom_cover_revision')) {
            copy['custom_cover_revision'] = 0;
          }
          if (copy.containsKey('custom_cover_focus_x')) {
            copy['custom_cover_focus_x'] = null;
          }
          if (copy.containsKey('custom_cover_focus_y')) {
            copy['custom_cover_focus_y'] = null;
          }
        }
      case AppDatabase.worksTable:
        if (copy.containsKey('cover_local_path')) {
          copy['cover_local_path'] = null;
        }
        if (copy.containsKey('custom_cover_local_path')) {
          copy['custom_cover_local_path'] = null;
        }
        if (!_hasNonEmptyString(copy['cover_image_url']) &&
            copy.containsKey('cover_revision')) {
          copy['cover_revision'] = 0;
        }
        // Novel custom covers are local-only image files not stored in backup.
        if (copy.containsKey('custom_cover_revision')) {
          copy['custom_cover_revision'] = 0;
        }
        if (copy.containsKey('custom_cover_focus_x')) {
          copy['custom_cover_focus_x'] = null;
        }
        if (copy.containsKey('custom_cover_focus_y')) {
          copy['custom_cover_focus_y'] = null;
        }
      case AppDatabase.episodeImagesTable:
        if (copy.containsKey('local_path')) copy['local_path'] = null;
        if (copy.containsKey('cache_local_path')) {
          copy['cache_local_path'] = null;
        }
        if (copy.containsKey('cache_status')) copy['cache_status'] = 'none';
        if (copy.containsKey('bytes')) copy['bytes'] = 0;
        if (copy.containsKey('last_accessed_at')) {
          copy['last_accessed_at'] = null;
        }
      case AppDatabase.libraryEpisodeStateTable:
        if (copy.containsKey('is_downloaded')) copy['is_downloaded'] = 0;
        if (copy.containsKey('downloaded_at')) copy['downloaded_at'] = null;
      case HistoryLocalDb.entriesTable:
        if (copy.containsKey('thumbnail_local_path')) {
          copy['thumbnail_local_path'] = null;
        }
    }
    return copy;
  }

  static bool _hasNonEmptyString(Object? value) =>
      value is String && value.trim().isNotEmpty;
}
