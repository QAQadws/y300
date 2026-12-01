import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:y300/core/config/technical_storage_keys.dart';
import 'package:y300/core/persistence/app_database.dart';
import 'package:y300/core/preferences/preference_key_names.dart';
import 'package:y300/features/backup/data/services/local_backup_service.dart';
import 'package:y300/features/backup/domain/models/local_backup_models.dart';
import 'package:y300/features/backup/domain/policies/local_backup_policy.dart';
import 'package:y300/features/backup/domain/services/local_backup_archive_codec.dart';
import 'package:y300/features/backup/domain/services/local_backup_file_gateway.dart';
import 'package:y300/features/backup/domain/services/local_backup_restore_guard.dart';
import 'package:y300/features/history/data/local/history_local_db.dart';

class _StubRestoreGuard implements LocalBackupRestoreGuard {
  _StubRestoreGuard({required this.busy});

  bool busy;

  @override
  Future<bool> hasActiveBackgroundTasks() async => busy;
}

class _InMemoryFileGateway implements LocalBackupFileGateway {
  Uint8List? savedBytes;
  String? savedFileName;
  LocalBackupPickedFile? nextPick;

  @override
  Future<LocalBackupSavedFile?> saveBackupFile({
    required String suggestedFileName,
    required Uint8List bytes,
  }) async {
    savedFileName = suggestedFileName;
    savedBytes = bytes;
    return LocalBackupSavedFile(
      fileName: suggestedFileName,
      path: '/tmp/$suggestedFileName',
    );
  }

  @override
  Future<LocalBackupPickedFile?> pickBackupFile() async => nextPick;
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database appDb;
  late Database historyDb;
  late _InMemoryFileGateway gateway;
  late LocalBackupService service;
  var dbCounter = 0;

  setUp(() async {
    dbCounter += 1;
    SharedPreferences.setMockInitialValues(<String, Object>{});
    appDb = await AppDatabase.open(
      databaseName: 'backup_test_app_$dbCounter.db',
    );
    historyDb = await HistoryLocalDb.open(
      databaseName: 'backup_test_history_$dbCounter.db',
    );
    gateway = _InMemoryFileGateway();
    service = LocalBackupService(
      openAppDatabase: () async => appDb,
      openHistoryDatabase: () async => historyDb,
      fileGateway: gateway,
      loadAppVersion: () async => '1.3.6+89',
      clock: () => DateTime.utc(2026, 11, 26, 10, 30, 0),
    );
  });

  tearDown(() async {
    final appPath = appDb.path;
    final historyPath = historyDb.path;
    await appDb.close();
    await historyDb.close();
    await deleteDatabase(appPath);
    await deleteDatabase(historyPath);
  });

  Future<void> seedSampleData() async {
    await appDb.insert(AppDatabase.comicsTable, <String, Object?>{
      'comic_id': 'comic-1',
      'source_tid': '1001',
      'source_fid': '30',
      'title': 'Original Comic',
      'cover_image_url': 'https://example.com/c1.jpg',
      'cover_local_path': '/old-device/c1.jpg',
      'created_at': 1000,
      'updated_at': 2000,
    });
    await appDb.insert(AppDatabase.episodesTable, <String, Object?>{
      'episode_id': 'ep-1',
      'comic_id': 'comic-1',
      'episode_title': 'Chapter 1',
      'source_tid': '1001',
      'source_url': 'https://bbs.yamibo.com/thread-1001-1-1.html',
      'order_index': 0,
    });
    await appDb.insert(AppDatabase.readingProgressTable, <String, Object?>{
      'comic_id': 'comic-1',
      'episode_id': 'ep-1',
      'image_index': 7,
      'scroll_offset': 420.5,
      'updated_at': 3000,
    });
    await appDb.insert(AppDatabase.worksTable, <String, Object?>{
      'work_id': 'novel-1',
      'content_type': 'novel',
      'source_tid': '2001',
      'source_fid': '49',
      'title': 'Original Novel',
      'updated_at': 2000,
    });
    await appDb.insert(AppDatabase.workEpisodesTable, <String, Object?>{
      'episode_id': 'nep-1',
      'work_id': 'novel-1',
      'content_type': 'novel',
      'source_tid': '2001',
      'source_pid': '9001',
      'episode_title': 'Prologue',
      'order_index': 0,
    });
    await appDb.insert(AppDatabase.readerBookmarksTable, <String, Object?>{
      'bookmark_id': 'bm-1',
      'novel_id': 'novel-1',
      'episode_id': 'nep-1',
      'title': 'Favorite quote',
      'snippet': 'Hello world',
      'created_at': 1000,
      'updated_at': 1000,
    });
    await appDb.insert(AppDatabase.favoriteThreadsTable, <String, Object?>{
      'tid': '3001',
      'title': 'Fav Thread',
      'first_seen_at': 1000,
      'last_seen_at': 2000,
    });
    await appDb.insert(AppDatabase.libraryEpisodeStateTable, <String, Object?>{
      'content_type': 'comic',
      'episode_id': 'ep-1',
      'work_id': 'comic-1',
      'is_read': 1,
      'is_downloaded': 1,
      'downloaded_at': 5000,
      'is_bookmarked': 1,
    });
    // Cache table & download queue (must be excluded from export).
    await appDb.insert(AppDatabase.cachedImagesTable, <String, Object?>{
      'cache_key': 'local-cache-key',
      'owner_type': 'comic',
      'owner_id': 'comic-1',
      'role': 'cover',
      'local_path': '/device/cache/img.jpg',
      'created_at': 1000,
      'updated_at': 1000,
    });
    await appDb.insert(AppDatabase.comicDownloadQueueTable, <String, Object?>{
      'comic_id': 'comic-1',
      'episode_id': 'ep-1',
      'comic_title': 'Original Comic',
      'episode_title': 'Chapter 1',
      'status': 'pending',
      'created_at': 1000,
      'updated_at': 1000,
    });

    await historyDb.insert(HistoryLocalDb.entriesTable, <String, Object?>{
      'target_type': 'thread',
      'target_id': '5001',
      'title': 'Visited Thread',
      'context_label': 'Board',
      'thumbnail_local_path': '/old-device/thumb.jpg',
      'thumbnail_remote_url': 'https://example.com/t.jpg',
      'last_surface': 'thread',
      'first_visited_at': 1000,
      'last_visited_at': 2000,
      'visit_count': 3,
    });

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(PreferenceKeyNames.appThemePreference, 'dark');
    await prefs.setDouble(PreferenceKeyNames.forumHtmlReaderFontScale, 1.25);
    await prefs.setString(
      TechnicalStorageKeys.networkCookiesV1,
      'auth_token=keep_me_private',
    );
    await prefs.setString(
      TechnicalStorageKeys.clipboardLastHandledTargetV1,
      'source-device-fingerprint',
    );
    await prefs.setString(
      PreferenceKeyNames.downloadStorageDirectory,
      '/current-device/downloads',
    );
  }

  test('exports and restores shelves, progress, bookmarks, history, and allowlisted preferences while preserving local cache and cookies', () async {
    await seedSampleData();

    final exportResult = await service.exportToFile();
    expect(exportResult, isNotNull);
    expect(exportResult!.manifest.summary.comics, 1);
    expect(exportResult.manifest.summary.novels, 1);
    expect(exportResult.manifest.summary.favorites, 1);
    expect(exportResult.manifest.summary.bookmarks, 1);
    expect(exportResult.manifest.summary.historyEntries, 1);
    expect(exportResult.manifest.summary.preferences, 2);

    // Mutate current device state to simulate a different/new device.
    await appDb.delete(AppDatabase.comicsTable);
    await appDb.delete(AppDatabase.worksTable);
    await appDb.delete(AppDatabase.favoriteThreadsTable);
    await historyDb.delete(HistoryLocalDb.entriesTable);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(PreferenceKeyNames.appThemePreference, 'light');
    await prefs.remove(PreferenceKeyNames.forumHtmlReaderFontScale);
    await prefs.setString(
      TechnicalStorageKeys.networkCookiesV1,
      'new_device_cookie=must_survive',
    );
    await prefs.setString(
      TechnicalStorageKeys.clipboardLastHandledTargetV1,
      'current-device-fingerprint',
    );
    await prefs.setString(
      PreferenceKeyNames.downloadStorageDirectory,
      '/new-device/downloads',
    );

    // Inspect & restore via file gateway.
    gateway.nextPick = LocalBackupPickedFile(
      fileName: gateway.savedFileName!,
      bytes: gateway.savedBytes!,
    );
    final inspection = await service.pickAndInspectBackup();
    expect(inspection, isNotNull);

    await service.restoreBackup(inspection!.payload);

    // Verify restored business records & sanitized device paths.
    final comics = await appDb.query(AppDatabase.comicsTable);
    expect(comics, hasLength(1));
    expect(comics.single['title'], 'Original Comic');
    expect(comics.single['cover_local_path'], isNull);

    final progress = await appDb.query(AppDatabase.readingProgressTable);
    expect(progress.single['image_index'], 7);
    expect(progress.single['scroll_offset'], 420.5);

    final bookmarks = await appDb.query(AppDatabase.readerBookmarksTable);
    expect(bookmarks.single['title'], 'Favorite quote');

    final episodeState = await appDb.query(
      AppDatabase.libraryEpisodeStateTable,
    );
    expect(episodeState.single['is_read'], 1);
    expect(episodeState.single['is_bookmarked'], 1);
    expect(episodeState.single['is_downloaded'], 0);

    final history = await historyDb.query(HistoryLocalDb.entriesTable);
    expect(history, hasLength(1));
    expect(history.single['title'], 'Visited Thread');
    expect(history.single['thumbnail_local_path'], isNull);
    expect(history.single['thumbnail_remote_url'], 'https://example.com/t.jpg');

    // Runtime queue was cleared, while local cache table was untouched.
    expect(await appDb.query(AppDatabase.comicDownloadQueueTable), isEmpty);
    final cachedImages = await appDb.query(AppDatabase.cachedImagesTable);
    expect(cachedImages, hasLength(1));
    expect(cachedImages.single['cache_key'], 'local-cache-key');

    // Allowlisted preferences restored; credentials and device path untouched.
    expect(prefs.getString(PreferenceKeyNames.appThemePreference), 'dark');
    expect(prefs.getDouble(PreferenceKeyNames.forumHtmlReaderFontScale), 1.25);
    expect(
      prefs.getString(TechnicalStorageKeys.networkCookiesV1),
      'new_device_cookie=must_survive',
    );
    expect(
      prefs.getString(TechnicalStorageKeys.clipboardLastHandledTargetV1),
      'current-device-fingerprint',
    );
    expect(
      prefs.getString(PreferenceKeyNames.downloadStorageDirectory),
      '/new-device/downloads',
    );
  });

  test(
    'rolls back cleanly when restored payload violates foreign key integrity',
    () async {
      await seedSampleData();

      // Build an archive with a dangling episode referencing a missing comic.
      final brokenPayload = LocalBackupPayload(
        manifest: LocalBackupManifest(
          format: LocalBackupFormat.formatId,
          formatVersion: LocalBackupFormat.formatVersion,
          appVersion: '1.3.6+89',
          exportedAt: DateTime.utc(2026, 11, 26),
          appDbVersion: AppDatabase.dbVersion,
          historyDbVersion: HistoryLocalDb.dbVersion,
          summary: const LocalBackupSummary(
            comics: 0,
            novels: 0,
            favorites: 0,
            bookmarks: 0,
            historyEntries: 0,
            preferences: 0,
          ),
          checksums: const <String, String>{},
        ),
        libraryTables: const <String, List<Map<String, Object?>>>{
          AppDatabase.episodesTable: <Map<String, Object?>>[
            <String, Object?>{
              'episode_id': 'orphan-ep',
              'comic_id': 'missing-comic',
              'source_tid': '999',
              'source_url': 'https://bbs.yamibo.com/thread-999-1-1.html',
              'order_index': 0,
            },
          ],
        },
        historyRows: const <Map<String, Object?>>[],
        preferences: const <String, LocalBackupPreferenceEntry>{},
      );
      const codec = LocalBackupArchiveCodec();
      final bytes = codec.encode(brokenPayload);
      final inspection = service.inspectArchiveBytes(
        bytes,
        fileName: 'broken.y300backup',
      );

      await expectLater(
        service.restoreBackup(inspection.payload),
        throwsA(
          isA<LocalBackupException>().having(
            (e) => e.code,
            'code',
            LocalBackupFailureCode.integrityViolation,
          ),
        ),
      );

      // Existing local data must have been rolled back intact.
      final comics = await appDb.query(AppDatabase.comicsTable);
      expect(comics, hasLength(1));
      expect(comics.single['comic_id'], 'comic-1');

      final history = await historyDb.query(HistoryLocalDb.entriesTable);
      expect(history, hasLength(1));
      expect(history.single['target_id'], '5001');

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(PreferenceKeyNames.appThemePreference), 'dark');
    },
  );

  test(
    'rejects restore with backgroundTasksBusy without modifying any store',
    () async {
      await seedSampleData();
      final created = await service.createBackupArchive();
      final inspection = service.inspectArchiveBytes(
        created.bytes,
        fileName: 'valid.y300backup',
      );

      final guardedService = LocalBackupService(
        openAppDatabase: () async => appDb,
        openHistoryDatabase: () async => historyDb,
        fileGateway: gateway,
        restoreGuard: _StubRestoreGuard(busy: true),
      );

      // Mutate theme so we can verify restore never ran.
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(PreferenceKeyNames.appThemePreference, 'light');

      await expectLater(
        guardedService.restoreBackup(inspection.payload),
        throwsA(
          isA<LocalBackupException>().having(
            (e) => e.code,
            'code',
            LocalBackupFailureCode.backgroundTasksBusy,
          ),
        ),
      );

      expect(prefs.getString(PreferenceKeyNames.appThemePreference), 'light');
      expect(
        await appDb.query(AppDatabase.comicDownloadQueueTable),
        hasLength(1),
      );
    },
  );

  test(
    'keeps legacy preference migration markers completed after restore',
    () async {
      await seedSampleData();
      final prefsBefore = await SharedPreferences.getInstance();
      await prefsBefore.setInt(
        PreferenceKeyNames.imageCacheMaxBytes,
        1024 * 1024 * 1024,
      );
      await prefsBefore.setString(
        PreferenceKeyNames.legacyImageReaderMode,
        'vertical',
      );

      final emptyPayload = LocalBackupPayload(
        manifest: LocalBackupManifest(
          format: LocalBackupFormat.formatId,
          formatVersion: LocalBackupFormat.formatVersion,
          appVersion: '1.3.6+89',
          exportedAt: DateTime.utc(2026, 11, 26),
          appDbVersion: AppDatabase.dbVersion,
          historyDbVersion: HistoryLocalDb.dbVersion,
          summary: const LocalBackupSummary(
            comics: 0,
            novels: 0,
            favorites: 0,
            bookmarks: 0,
            historyEntries: 0,
            preferences: 0,
          ),
          checksums: const <String, String>{},
        ),
        libraryTables: const <String, List<Map<String, Object?>>>{},
        historyRows: const <Map<String, Object?>>[],
        preferences: const <String, LocalBackupPreferenceEntry>{},
      );

      await service.restoreBackup(emptyPayload);

      final prefs = await SharedPreferences.getInstance();
      for (final entry
          in LocalBackupPolicy.completedPreferenceMigrationVersions.entries) {
        expect(prefs.getInt(entry.key), entry.value);
      }
      // Deprecated fallback keys are cleared so old local values do not resurrect.
      expect(prefs.containsKey(PreferenceKeyNames.imageCacheMaxBytes), isFalse);
      expect(
        prefs.containsKey(PreferenceKeyNames.legacyImageReaderMode),
        isFalse,
      );
      // Allowlisted user preference absent in backup is reset to default.
      expect(prefs.getString(PreferenceKeyNames.appThemePreference), isNull);
    },
  );

  test(
    'rolls back committed appDb cleanly when history restore stage fails',
    () async {
      await seedSampleData();
      // Introduce a legacy orphan row in current appDb before restore to verify
      // rollback succeeds with verifyForeignKeys: false.
      await appDb.execute('PRAGMA foreign_keys = OFF');
      await appDb.insert(AppDatabase.episodesTable, <String, Object?>{
        'episode_id': 'legacy-orphan',
        'comic_id': 'deleted-comic',
        'source_tid': '9999',
        'source_url': 'https://bbs.yamibo.com/thread-9999-1-1.html',
        'order_index': 0,
      });
      await appDb.execute('PRAGMA foreign_keys = ON');

      var historyOpenCount = 0;
      final flakyService = LocalBackupService(
        openAppDatabase: () async => appDb,
        openHistoryDatabase: () async {
          historyOpenCount += 1;
          // 1st call: capture rollback snapshot. 2nd call: apply history stage.
          if (historyOpenCount == 2) {
            throw StateError('simulated history write failure');
          }
          return historyDb;
        },
        fileGateway: gateway,
      );

      final replacementPayload = LocalBackupPayload(
        manifest: LocalBackupManifest(
          format: LocalBackupFormat.formatId,
          formatVersion: LocalBackupFormat.formatVersion,
          appVersion: '1.3.6+89',
          exportedAt: DateTime.utc(2026, 11, 26),
          appDbVersion: AppDatabase.dbVersion,
          historyDbVersion: HistoryLocalDb.dbVersion,
          summary: const LocalBackupSummary(
            comics: 1,
            novels: 0,
            favorites: 0,
            bookmarks: 0,
            historyEntries: 0,
            preferences: 0,
          ),
          checksums: const <String, String>{},
        ),
        libraryTables: <String, List<Map<String, Object?>>>{
          AppDatabase.comicsTable: <Map<String, Object?>>[
            <String, Object?>{
              'comic_id': 'new-comic',
              'source_tid': '2002',
              'source_fid': '30',
              'title': 'Replacement Comic',
              'created_at': 1000,
              'updated_at': 2000,
            },
          ],
        },
        historyRows: const <Map<String, Object?>>[],
        preferences: const <String, LocalBackupPreferenceEntry>{},
      );

      await expectLater(
        flakyService.restoreBackup(replacementPayload),
        throwsA(
          isA<LocalBackupException>().having(
            (e) => e.code,
            'code',
            LocalBackupFailureCode.restoreFailedRolledBack,
          ),
        ),
      );

      // Original appDb data (including legacy row) and preferences must be intact.
      final comics = await appDb.query(AppDatabase.comicsTable);
      expect(comics, hasLength(1));
      expect(comics.single['comic_id'], 'comic-1');

      final episodes = await appDb.query(AppDatabase.episodesTable);
      expect(
        episodes.map((row) => row['episode_id']).toSet(),
        containsAll(<String>['ep-1', 'legacy-orphan']),
      );

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(PreferenceKeyNames.appThemePreference), 'dark');
    },
  );
}
