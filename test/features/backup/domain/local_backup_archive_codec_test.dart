import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:y300/core/config/technical_storage_keys.dart';
import 'package:y300/core/persistence/app_database.dart';
import 'package:y300/core/preferences/preference_key_names.dart';
import 'package:y300/features/backup/domain/models/local_backup_models.dart';
import 'package:y300/features/backup/domain/services/local_backup_archive_codec.dart';
import 'package:y300/features/history/data/local/history_local_db.dart';

void main() {
  const codec = LocalBackupArchiveCodec();

  LocalBackupPayload buildSamplePayload({
    Map<String, List<Map<String, Object?>>>? extraTables,
    Map<String, LocalBackupPreferenceEntry>? preferences,
  }) {
    final now = DateTime.utc(2026, 11, 26, 12, 0, 0);
    return LocalBackupPayload(
      manifest: LocalBackupManifest(
        format: LocalBackupFormat.formatId,
        formatVersion: LocalBackupFormat.formatVersion,
        appVersion: '1.3.6+89',
        exportedAt: now,
        appDbVersion: AppDatabase.dbVersion,
        historyDbVersion: HistoryLocalDb.dbVersion,
        summary: const LocalBackupSummary(
          comics: 1,
          novels: 0,
          favorites: 0,
          bookmarks: 0,
          historyEntries: 1,
          preferences: 1,
        ),
        checksums: const <String, String>{},
      ),
      libraryTables: <String, List<Map<String, Object?>>>{
        AppDatabase.comicsTable: <Map<String, Object?>>[
          <String, Object?>{
            'comic_id': 'c1',
            'source_tid': '100',
            'source_fid': '30',
            'title': 'Comic One',
            'cover_image_url': 'https://example.com/cover.jpg',
            'cover_local_path': '/data/user/0/old_phone/cover.jpg',
            'custom_cover_local_path': '/data/user/0/old_phone/custom.jpg',
            'created_at': 1000,
            'updated_at': 2000,
          },
        ],
        AppDatabase.libraryEpisodeStateTable: <Map<String, Object?>>[
          <String, Object?>{
            'content_type': 'comic',
            'episode_id': 'e1',
            'work_id': 'c1',
            'is_read': 1,
            'is_downloaded': 1,
            'downloaded_at': 123456,
            'is_bookmarked': 1,
          },
        ],
        ...?extraTables,
      },
      historyRows: <Map<String, Object?>>[
        <String, Object?>{
          'target_type': 'thread',
          'target_id': '100',
          'title': 'Thread 100',
          'context_label': 'Forum',
          'thumbnail_local_path': '/data/user/0/old_phone/thumb.jpg',
          'thumbnail_remote_url': 'https://example.com/thumb.jpg',
          'last_surface': 'thread',
          'first_visited_at': 1000,
          'last_visited_at': 2000,
          'visit_count': 2,
        },
      ],
      preferences:
          preferences ??
          const <String, LocalBackupPreferenceEntry>{
            PreferenceKeyNames.appThemePreference: LocalBackupPreferenceEntry(
              type: LocalBackupPreferenceType.string,
              value: 'dark',
            ),
            TechnicalStorageKeys.networkCookiesV1: LocalBackupPreferenceEntry(
              type: LocalBackupPreferenceType.string,
              value: 'secret_cookie=xyz',
            ),
            PreferenceKeyNames.downloadStorageDirectory:
                LocalBackupPreferenceEntry(
                  type: LocalBackupPreferenceType.string,
                  value: '/storage/emulated/0/Y300',
                ),
            '${PreferenceKeyNames.dailyAutoSignInEnabledV1Prefix}42':
                LocalBackupPreferenceEntry(
                  type: LocalBackupPreferenceType.boolean,
                  value: true,
                ),
          },
    );
  }

  test(
    'encodes, verifies, sanitizes paths, and excludes secrets and caches',
    () {
      final payload = buildSamplePayload(
        extraTables: <String, List<Map<String, Object?>>>{
          AppDatabase.cachedImagesTable: <Map<String, Object?>>[
            <String, Object?>{'cache_key': 'img1', 'local_path': '/tmp/img1'},
          ],
        },
      );

      final bytes = codec.encode(payload);
      final decoded = codec.decode(
        bytes,
        maxAppDbVersion: AppDatabase.dbVersion,
        maxHistoryDbVersion: HistoryLocalDb.dbVersion,
      );

      final comic = decoded.libraryTables[AppDatabase.comicsTable]!.single;
      expect(comic['title'], 'Comic One');
      expect(comic['cover_image_url'], 'https://example.com/cover.jpg');
      expect(comic['cover_local_path'], isNull);
      expect(comic['custom_cover_local_path'], isNull);

      final episodeState =
          decoded.libraryTables[AppDatabase.libraryEpisodeStateTable]!.single;
      expect(episodeState['is_read'], 1);
      expect(episodeState['is_bookmarked'], 1);
      expect(episodeState['is_downloaded'], 0);
      expect(episodeState['downloaded_at'], isNull);

      final history = decoded.historyRows.single;
      expect(history['thumbnail_local_path'], isNull);
      expect(history['thumbnail_remote_url'], 'https://example.com/thumb.jpg');

      // Reproducible caches are never included in archive payload.
      expect(
        decoded.libraryTables.containsKey(AppDatabase.cachedImagesTable),
        isFalse,
      );

      // Only allowlisted preferences survive; cookies, paths, account keys are excluded.
      expect(
        decoded.preferences.keys,
        equals(<String>[PreferenceKeyNames.appThemePreference]),
      );
      expect(
        decoded.preferences[PreferenceKeyNames.appThemePreference]!.value,
        'dark',
      );

      // Raw archive entries must never contain the secret cookie value.
      final archive = ZipDecoder().decodeBytes(bytes);
      for (final file in archive.files) {
        final text = utf8.decode(file.content as List<int>);
        expect(text, isNot(contains('secret_cookie')));
        expect(text, isNot(contains('/storage/emulated/0/Y300')));
        expect(text, isNot(contains('cached_images')));
      }
    },
  );

  test('rejects tampered section with checksumMismatch', () {
    final bytes = codec.encode(buildSamplePayload());
    final archive = ZipDecoder().decodeBytes(bytes);
    final tampered = Archive();
    for (final file in archive.files) {
      if (file.name == LocalBackupFormat.preferencesEntryName) {
        final modified = utf8.encode('{"entries":{},"tampered":true}');
        tampered.addFile(ArchiveFile(file.name, modified.length, modified));
      } else {
        tampered.addFile(file);
      }
    }
    final tamperedBytes = Uint8List.fromList(ZipEncoder().encode(tampered));

    expect(
      () => codec.decode(
        tamperedBytes,
        maxAppDbVersion: AppDatabase.dbVersion,
        maxHistoryDbVersion: HistoryLocalDb.dbVersion,
      ),
      throwsA(
        isA<LocalBackupException>().having(
          (e) => e.code,
          'code',
          LocalBackupFailureCode.checksumMismatch,
        ),
      ),
    );
  });

  test('rejects newer schema or format versions with unsupportedVersion', () {
    final bytes = codec.encode(buildSamplePayload());

    expect(
      () => codec.decode(
        bytes,
        maxAppDbVersion: AppDatabase.dbVersion - 1,
        maxHistoryDbVersion: HistoryLocalDb.dbVersion,
      ),
      throwsA(
        isA<LocalBackupException>().having(
          (e) => e.code,
          'code',
          LocalBackupFailureCode.unsupportedVersion,
        ),
      ),
    );
  });

  test('rejects invalid ZIP bytes and non-Y300 ZIP archives', () {
    expect(
      () => codec.decode(
        Uint8List.fromList(<int>[1, 2, 3, 4]),
        maxAppDbVersion: AppDatabase.dbVersion,
        maxHistoryDbVersion: HistoryLocalDb.dbVersion,
      ),
      throwsA(
        isA<LocalBackupException>().having(
          (e) => e.code,
          'code',
          LocalBackupFailureCode.invalidArchive,
        ),
      ),
    );

    final foreignArchive = Archive()
      ..addFile(ArchiveFile('hello.txt', 2, utf8.encode('hi')));
    final foreignBytes = Uint8List.fromList(
      ZipEncoder().encode(foreignArchive),
    );
    expect(
      () => codec.decode(
        foreignBytes,
        maxAppDbVersion: AppDatabase.dbVersion,
        maxHistoryDbVersion: HistoryLocalDb.dbVersion,
      ),
      throwsA(
        isA<LocalBackupException>().having(
          (e) => e.code,
          'code',
          LocalBackupFailureCode.unsupportedFormat,
        ),
      ),
    );
  });

  test('rejects archive path traversal entries', () {
    final traversalArchive = Archive()
      ..addFile(ArchiveFile('../escape.json', 2, utf8.encode('{}')));
    final bytes = Uint8List.fromList(ZipEncoder().encode(traversalArchive));
    expect(
      () => codec.decode(
        bytes,
        maxAppDbVersion: AppDatabase.dbVersion,
        maxHistoryDbVersion: HistoryLocalDb.dbVersion,
      ),
      throwsA(
        isA<LocalBackupException>().having(
          (e) => e.code,
          'code',
          LocalBackupFailureCode.invalidArchive,
        ),
      ),
    );
  });

  test(
    'sanitizes local-only cover revisions while keeping remote custom covers',
    () {
      final payload = buildSamplePayload(
        extraTables: <String, List<Map<String, Object?>>>{
          AppDatabase.comicsTable: <Map<String, Object?>>[
            <String, Object?>{
              'comic_id': 'c-local-only',
              'source_tid': '101',
              'source_fid': '30',
              'title': 'Local Custom Cover Comic',
              'cover_image_url': '',
              'cover_revision': 3,
              'custom_cover_image_url': null,
              'custom_cover_source_image_url': null,
              'custom_cover_local_path': '/device/custom.jpg',
              'custom_cover_revision': 5,
              'custom_cover_focus_x': 0.25,
              'custom_cover_focus_y': 0.75,
              'created_at': 1000,
              'updated_at': 2000,
            },
            <String, Object?>{
              'comic_id': 'c-remote-custom',
              'source_tid': '102',
              'source_fid': '30',
              'title': 'Remote Custom Cover Comic',
              'cover_image_url': 'https://example.com/c2.jpg',
              'cover_revision': 2,
              'custom_cover_image_url': 'https://example.com/custom.jpg',
              'custom_cover_local_path': '/device/remote_custom.jpg',
              'custom_cover_revision': 4,
              'custom_cover_focus_x': 0.4,
              'custom_cover_focus_y': 0.6,
              'created_at': 1000,
              'updated_at': 2000,
            },
          ],
          AppDatabase.worksTable: <Map<String, Object?>>[
            <String, Object?>{
              'work_id': 'n1',
              'content_type': 'novel',
              'source_tid': '201',
              'source_fid': '49',
              'title': 'Novel With Local Custom Cover',
              'cover_image_url': 'https://example.com/n1.jpg',
              'cover_revision': 2,
              'custom_cover_local_path': '/device/novel_custom.jpg',
              'custom_cover_revision': 6,
              'custom_cover_focus_x': 0.1,
              'custom_cover_focus_y': 0.9,
              'updated_at': 2000,
            },
          ],
        },
      );

      final bytes = codec.encode(payload);
      final decoded = codec.decode(
        bytes,
        maxAppDbVersion: AppDatabase.dbVersion,
        maxHistoryDbVersion: HistoryLocalDb.dbVersion,
      );

      final comics = decoded.libraryTables[AppDatabase.comicsTable]!;
      final localOnly = comics.firstWhere(
        (row) => row['comic_id'] == 'c-local-only',
      );
      expect(localOnly['cover_revision'], 0);
      expect(localOnly['custom_cover_local_path'], isNull);
      expect(localOnly['custom_cover_revision'], 0);
      expect(localOnly['custom_cover_focus_x'], isNull);
      expect(localOnly['custom_cover_focus_y'], isNull);

      final remoteCustom = comics.firstWhere(
        (row) => row['comic_id'] == 'c-remote-custom',
      );
      expect(remoteCustom['cover_revision'], 2);
      expect(remoteCustom['custom_cover_local_path'], isNull);
      expect(remoteCustom['custom_cover_revision'], 4);
      expect(remoteCustom['custom_cover_focus_x'], 0.4);
      expect(remoteCustom['custom_cover_focus_y'], 0.6);

      final novel = decoded.libraryTables[AppDatabase.worksTable]!.single;
      expect(novel['cover_revision'], 2);
      expect(novel['custom_cover_local_path'], isNull);
      expect(novel['custom_cover_revision'], 0);
      expect(novel['custom_cover_focus_x'], isNull);
      expect(novel['custom_cover_focus_y'], isNull);
    },
  );

  test('rejects archive exceeding maximum entry count', () {
    final crowded = Archive();
    for (var i = 0; i <= LocalBackupFormat.maxEntryCount; i++) {
      final data = utf8.encode('{}');
      crowded.addFile(ArchiveFile('entry_$i.json', data.length, data));
    }
    final bytes = Uint8List.fromList(ZipEncoder().encode(crowded));
    expect(
      () => codec.decode(
        bytes,
        maxAppDbVersion: AppDatabase.dbVersion,
        maxHistoryDbVersion: HistoryLocalDb.dbVersion,
      ),
      throwsA(
        isA<LocalBackupException>().having(
          (e) => e.code,
          'code',
          LocalBackupFailureCode.invalidArchive,
        ),
      ),
    );
  });

  test(
    'recomputes summary from verified payload instead of manifest claims',
    () {
      final encoded = codec.encode(buildSamplePayload());
      final archive = ZipDecoder().decodeBytes(encoded);
      final spoofed = Archive();
      for (final file in archive.files) {
        if (file.name == LocalBackupFormat.manifestEntryName) {
          final manifestJson =
              jsonDecode(utf8.decode(file.content)) as Map<String, Object?>;
          manifestJson['summary'] = <String, Object?>{
            'comics': 999,
            'novels': 888,
            'favorites': 777,
            'bookmarks': 666,
            'historyEntries': 555,
            'preferences': 444,
          };
          final rewritten = utf8.encode(jsonEncode(manifestJson));
          spoofed.addFile(ArchiveFile(file.name, rewritten.length, rewritten));
        } else {
          spoofed.addFile(file);
        }
      }
      final spoofedBytes = Uint8List.fromList(ZipEncoder().encode(spoofed));

      final decoded = codec.decode(
        spoofedBytes,
        maxAppDbVersion: AppDatabase.dbVersion,
        maxHistoryDbVersion: HistoryLocalDb.dbVersion,
      );
      expect(decoded.manifest.summary.comics, 1);
      expect(decoded.manifest.summary.novels, 0);
      expect(decoded.manifest.summary.favorites, 0);
      expect(decoded.manifest.summary.bookmarks, 0);
      expect(decoded.manifest.summary.historyEntries, 1);
      expect(decoded.manifest.summary.preferences, 1);
    },
  );

  test('rejects archive with duplicate entry names', () {
    final duplicate = Archive()
      ..addFile(ArchiveFile('manifest.json', 2, utf8.encode('{}')))
      ..addFile(ArchiveFile(' manifest.json ', 2, utf8.encode('{}')));
    final bytes = Uint8List.fromList(ZipEncoder().encode(duplicate));

    expect(
      () => codec.decode(
        bytes,
        maxAppDbVersion: AppDatabase.dbVersion,
        maxHistoryDbVersion: HistoryLocalDb.dbVersion,
      ),
      throwsA(
        isA<LocalBackupException>().having(
          (e) => e.code,
          'code',
          LocalBackupFailureCode.invalidArchive,
        ),
      ),
    );
  });

  test('rejects manifest with non-positive schema versions', () {
    final encoded = codec.encode(buildSamplePayload());
    final archive = ZipDecoder().decodeBytes(encoded);
    final mutated = Archive();
    for (final file in archive.files) {
      if (file.name == LocalBackupFormat.manifestEntryName) {
        final manifestJson =
            jsonDecode(utf8.decode(file.content)) as Map<String, Object?>;
        manifestJson['appDbVersion'] = 0;
        final rewritten = utf8.encode(jsonEncode(manifestJson));
        mutated.addFile(ArchiveFile(file.name, rewritten.length, rewritten));
      } else {
        mutated.addFile(file);
      }
    }
    final bytes = Uint8List.fromList(ZipEncoder().encode(mutated));

    expect(
      () => codec.decode(
        bytes,
        maxAppDbVersion: AppDatabase.dbVersion,
        maxHistoryDbVersion: HistoryLocalDb.dbVersion,
      ),
      throwsA(
        isA<LocalBackupException>().having(
          (e) => e.code,
          'code',
          LocalBackupFailureCode.corruptedPayload,
        ),
      ),
    );
  });
}
