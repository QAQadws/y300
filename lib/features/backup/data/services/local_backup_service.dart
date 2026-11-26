import 'dart:async';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:y300/core/persistence/app_database.dart';
import 'package:y300/features/backup/domain/models/local_backup_models.dart';
import 'package:y300/features/backup/domain/policies/local_backup_policy.dart';
import 'package:y300/features/backup/domain/services/local_backup_archive_codec.dart';
import 'package:y300/features/backup/domain/services/local_backup_file_gateway.dart';
import 'package:y300/features/backup/domain/services/local_backup_operations.dart';
import 'package:y300/features/backup/domain/services/local_backup_restore_guard.dart';
import 'package:y300/features/history/data/local/history_local_db.dart';

typedef DatabaseOpener = Future<Database> Function();
typedef SharedPreferencesLoader = Future<SharedPreferences> Function();
typedef AppVersionLoader = Future<String> Function();

/// Pure-local export, verification, and transactional restore service.
///
/// Operates inside SQLite transactions on existing database handles so active
/// repositories never encounter closed-database exceptions. Reproducible cache
/// tables, drafts, device paths, and authentication credentials are excluded.
final class LocalBackupService implements LocalBackupOperations {
  LocalBackupService({
    required DatabaseOpener openAppDatabase,
    required DatabaseOpener openHistoryDatabase,
    required LocalBackupFileGateway fileGateway,
    SharedPreferencesLoader? loadPreferences,
    AppVersionLoader? loadAppVersion,
    LocalBackupRestoreGuard? restoreGuard,
    LocalBackupArchiveCodec codec = const LocalBackupArchiveCodec(),
    DateTime Function()? clock,
  }) : _openAppDatabase = openAppDatabase,
       _openHistoryDatabase = openHistoryDatabase,
       _fileGateway = fileGateway,
       _loadPreferences = loadPreferences ?? SharedPreferences.getInstance,
       _loadAppVersion = loadAppVersion ?? _defaultAppVersion,
       _restoreGuard = restoreGuard,
       _codec = codec,
       _clock = clock ?? DateTime.now;

  final DatabaseOpener _openAppDatabase;
  final DatabaseOpener _openHistoryDatabase;
  final LocalBackupFileGateway _fileGateway;
  final SharedPreferencesLoader _loadPreferences;
  final AppVersionLoader _loadAppVersion;
  final LocalBackupRestoreGuard? _restoreGuard;
  final LocalBackupArchiveCodec _codec;
  final DateTime Function() _clock;

  Future<void>? _activeOperation;

  Future<T> _runExclusive<T>(Future<T> Function() action) async {
    while (_activeOperation != null) {
      await _activeOperation;
    }
    final completer = Completer<void>();
    _activeOperation = completer.future;
    try {
      return await action();
    } finally {
      _activeOperation = null;
      completer.complete();
    }
  }

  /// Captures the current allowlisted local state and encodes it into archive
  /// bytes without mutating any local store.
  Future<({Uint8List bytes, LocalBackupManifest manifest})>
  createBackupArchive() => _runExclusive(() async {
    final payload = await _captureCurrentPayload();
    final bytes = _codec.encode(payload);
    final verified = _codec.decode(
      bytes,
      maxAppDbVersion: AppDatabase.dbVersion,
      maxHistoryDbVersion: HistoryLocalDb.dbVersion,
    );
    return (bytes: bytes, manifest: verified.manifest);
  });

  /// Exports a portable `.y300backup` file via the configured file gateway.
  /// Returns `null` when the user cancels the save dialog.
  @override
  Future<LocalBackupExportResult?> exportToFile() async {
    final created = await createBackupArchive();
    final fileName = suggestedFileName(created.manifest.exportedAt.toLocal());
    final saved = await _fileGateway.saveBackupFile(
      suggestedFileName: fileName,
      bytes: created.bytes,
    );
    if (saved == null) return null;
    return LocalBackupExportResult(
      fileName: saved.fileName,
      savedPath: saved.path,
      archiveBytes: created.bytes.length,
      manifest: created.manifest,
    );
  }

  /// Opens a file picker and verifies the selected archive without writing
  /// anything to local storage. Returns `null` when cancelled.
  @override
  Future<LocalBackupInspection?> pickAndInspectBackup() async {
    final picked = await _fileGateway.pickBackupFile();
    if (picked == null) return null;
    return inspectArchiveBytes(picked.bytes, fileName: picked.fileName);
  }

  /// Parses and verifies an archive in memory without modifying local data.
  @override
  LocalBackupInspection inspectArchiveBytes(
    Uint8List bytes, {
    required String fileName,
  }) {
    final payload = _codec.decode(
      bytes,
      maxAppDbVersion: AppDatabase.dbVersion,
      maxHistoryDbVersion: HistoryLocalDb.dbVersion,
    );
    return LocalBackupInspection(
      fileName: fileName,
      archiveBytes: bytes.length,
      payload: payload,
    );
  }

  /// Restores a previously verified [payload] atomically across SQLite
  /// databases and allowlisted SharedPreferences, rolling back on any failure.
  @override
  Future<void> restoreBackup(LocalBackupPayload payload) =>
      _runExclusive(() async {
        final guard = _restoreGuard;
        if (guard != null && await guard.hasActiveBackgroundTasks()) {
          throw const LocalBackupException(
            LocalBackupFailureCode.backgroundTasksBusy,
          );
        }

        final rollback = await _captureCurrentPayload();
        // Only mark each store committed after its transaction completes;
        // a failed SQLite transaction has already rolled back automatically.
        var appCommitted = false;
        var historyCommitted = false;

        try {
          await _applyAppDatabase(payload.libraryTables);
          appCommitted = true;
          await _applyHistoryDatabase(payload.historyRows);
          historyCommitted = true;
          await _applyPreferences(payload.preferences);
        } catch (error) {
          final failureCode = error is LocalBackupException
              ? error.code
              : LocalBackupFailureCode.restoreFailedRolledBack;
          try {
            if (historyCommitted) {
              await _applyHistoryDatabase(rollback.historyRows);
            }
            if (appCommitted) {
              await _applyAppDatabase(
                rollback.libraryTables,
                verifyForeignKeys: false,
              );
            }
            if (historyCommitted || appCommitted) {
              await _applyPreferences(rollback.preferences);
            }
          } catch (rollbackError) {
            throw LocalBackupException(
              LocalBackupFailureCode.restoreFailedRollbackError,
              'original=$error, rollback=$rollbackError',
            );
          }
          if (failureCode == LocalBackupFailureCode.integrityViolation) {
            throw LocalBackupException(
              LocalBackupFailureCode.integrityViolation,
              '$error',
            );
          }
          throw LocalBackupException(
            LocalBackupFailureCode.restoreFailedRolledBack,
            '$error',
          );
        }
      });

  static String suggestedFileName(DateTime localTime) {
    String two(int n) => n.toString().padLeft(2, '0');
    final stamp =
        '${localTime.year}${two(localTime.month)}${two(localTime.day)}_'
        '${two(localTime.hour)}${two(localTime.minute)}${two(localTime.second)}';
    return 'y300_backup_$stamp.${LocalBackupFormat.fileExtension}';
  }

  Future<LocalBackupPayload> _captureCurrentPayload() async {
    final appDb = await _openAppDatabase();
    final historyDb = await _openHistoryDatabase();
    final prefs = await _loadPreferences();
    final appVersion = await _loadAppVersion();

    final libraryTables = await appDb.transaction((txn) async {
      final result = <String, List<Map<String, Object?>>>{};
      for (final table in LocalBackupPolicy.appDatabaseBackupTables) {
        if (!await _tableExists(txn, table)) {
          result[table] = const <Map<String, Object?>>[];
          continue;
        }
        final rows = await txn.query(table);
        result[table] = rows
            .map((row) => LocalBackupPolicy.sanitizeRow(table, row))
            .toList(growable: false);
      }
      return result;
    });

    final historyRows = await historyDb.transaction((txn) async {
      if (!await _tableExists(txn, LocalBackupPolicy.historyEntriesTable)) {
        return const <Map<String, Object?>>[];
      }
      final rows = await txn.query(LocalBackupPolicy.historyEntriesTable);
      return rows
          .map(
            (row) => LocalBackupPolicy.sanitizeRow(
              LocalBackupPolicy.historyEntriesTable,
              row,
            ),
          )
          .toList(growable: false);
    });

    final preferences = _capturePreferences(prefs);
    final summary = LocalBackupPolicy.computeSummary(
      libraryTables: libraryTables,
      historyRows: historyRows,
      preferences: preferences,
    );

    final manifest = LocalBackupManifest(
      format: LocalBackupFormat.formatId,
      formatVersion: LocalBackupFormat.formatVersion,
      appVersion: appVersion,
      exportedAt: _clock().toUtc(),
      appDbVersion: AppDatabase.dbVersion,
      historyDbVersion: HistoryLocalDb.dbVersion,
      summary: summary,
      checksums: const <String, String>{},
    );

    return LocalBackupPayload(
      manifest: manifest,
      libraryTables: libraryTables,
      historyRows: historyRows,
      preferences: preferences,
    );
  }

  Map<String, LocalBackupPreferenceEntry> _capturePreferences(
    SharedPreferences prefs,
  ) {
    final result = <String, LocalBackupPreferenceEntry>{};
    for (final entry in LocalBackupPolicy.preferenceAllowlist.entries) {
      final key = entry.key;
      final type = entry.value;
      if (!prefs.containsKey(key)) continue;
      final Object? value = switch (type) {
        LocalBackupPreferenceType.string => prefs.getString(key),
        LocalBackupPreferenceType.integer => prefs.getInt(key),
        LocalBackupPreferenceType.doubleValue => prefs.getDouble(key),
        LocalBackupPreferenceType.boolean => prefs.getBool(key),
        LocalBackupPreferenceType.stringList => prefs.getStringList(key),
      };
      if (value == null) continue;
      result[key] = LocalBackupPreferenceEntry(type: type, value: value);
    }
    return result;
  }

  Future<void> _applyAppDatabase(
    Map<String, List<Map<String, Object?>>> tables, {
    bool verifyForeignKeys = true,
  }) async {
    final db = await _openAppDatabase();
    final tableColumns = <String, Set<String>>{};
    for (final table in LocalBackupPolicy.appDatabaseBackupTables) {
      if (await _tableExists(db, table)) {
        tableColumns[table] = await _columnNames(db, table);
      }
    }

    // PRAGMA foreign_keys only takes effect outside a transaction in SQLite.
    await db.execute('PRAGMA foreign_keys = OFF');
    try {
      await db.transaction((txn) async {
        for (final runtimeTable
            in LocalBackupPolicy.appDatabaseRuntimeTablesToClearOnRestore) {
          if (await _tableExists(txn, runtimeTable)) {
            await txn.delete(runtimeTable);
          }
        }
        for (final table
            in LocalBackupPolicy.appDatabaseBackupTables.reversed) {
          if (tableColumns.containsKey(table)) {
            await txn.delete(table);
          }
        }
        for (final table in LocalBackupPolicy.appDatabaseBackupTables) {
          final allowedColumns = tableColumns[table];
          if (allowedColumns == null || allowedColumns.isEmpty) continue;
          final rows = tables[table] ?? const <Map<String, Object?>>[];
          final batch = txn.batch();
          for (final rawRow in rows) {
            final sanitized = LocalBackupPolicy.sanitizeRow(table, rawRow);
            final filtered = <String, Object?>{};
            for (final entry in sanitized.entries) {
              if (allowedColumns.contains(entry.key)) {
                filtered[entry.key] = entry.value;
              }
            }
            if (filtered.isEmpty) continue;
            batch.insert(
              table,
              filtered,
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          }
          await batch.commit(noResult: true);
        }

        // Ensure default shelf categories always exist after restore.
        final nowMs = _clock().millisecondsSinceEpoch;
        for (final categoryTable in const <String>[
          AppDatabase.categoriesTable,
          AppDatabase.novelCategoriesTable,
        ]) {
          if (!tableColumns.containsKey(categoryTable)) continue;
          final existing = await txn.query(
            categoryTable,
            columns: const <String>['category_id'],
            limit: 1,
          );
          if (existing.isEmpty) {
            await txn.insert(categoryTable, <String, Object?>{
              'category_id': 'default',
              'name': '默认',
              'sort_order': 0,
              'created_at': nowMs,
            }, conflictAlgorithm: ConflictAlgorithm.ignore);
          }
        }

        if (verifyForeignKeys) {
          // Verify foreign-key integrity inside the same transaction so any
          // violation rolls back atomically before commit.
          final violations = await txn.rawQuery('PRAGMA foreign_key_check');
          if (violations.isNotEmpty) {
            throw LocalBackupException(
              LocalBackupFailureCode.integrityViolation,
              'Foreign key violations detected: ${violations.length}',
            );
          }
        }
      });
    } finally {
      await db.execute('PRAGMA foreign_keys = ON');
    }
  }

  Future<void> _applyHistoryDatabase(List<Map<String, Object?>> rows) async {
    final db = await _openHistoryDatabase();
    const table = LocalBackupPolicy.historyEntriesTable;
    if (!await _tableExists(db, table)) return;
    final allowedColumns = await _columnNames(db, table);
    await db.transaction((txn) async {
      await txn.delete(table);
      final batch = txn.batch();
      for (final rawRow in rows) {
        final sanitized = LocalBackupPolicy.sanitizeRow(table, rawRow);
        final filtered = <String, Object?>{};
        for (final entry in sanitized.entries) {
          if (allowedColumns.contains(entry.key)) {
            filtered[entry.key] = entry.value;
          }
        }
        if (filtered.isEmpty) continue;
        batch.insert(
          table,
          filtered,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> _applyPreferences(
    Map<String, LocalBackupPreferenceEntry> incoming,
  ) async {
    final prefs = await _loadPreferences();
    for (final allowEntry in LocalBackupPolicy.preferenceAllowlist.entries) {
      final key = allowEntry.key;
      final expectedType = allowEntry.value;
      final item = incoming[key];
      if (item == null || item.type != expectedType) {
        if (prefs.containsKey(key)) {
          await prefs.remove(key);
        }
        continue;
      }
      switch (expectedType) {
        case LocalBackupPreferenceType.string:
          await prefs.setString(key, item.value as String);
        case LocalBackupPreferenceType.integer:
          await prefs.setInt(key, item.value as int);
        case LocalBackupPreferenceType.doubleValue:
          await prefs.setDouble(key, (item.value as num).toDouble());
        case LocalBackupPreferenceType.boolean:
          await prefs.setBool(key, item.value as bool);
        case LocalBackupPreferenceType.stringList:
          await prefs.setStringList(key, (item.value as List<String>).toList());
      }
    }
    // Keep one-time migration markers completed and clear deprecated fallback
    // keys so legacy values on this device cannot overwrite restored defaults.
    for (final legacyKey
        in LocalBackupPolicy.legacyPreferenceKeysToClearOnRestore) {
      if (prefs.containsKey(legacyKey)) {
        await prefs.remove(legacyKey);
      }
    }
    for (final marker
        in LocalBackupPolicy.completedPreferenceMigrationVersions.entries) {
      await prefs.setInt(marker.key, marker.value);
    }
  }

  Future<bool> _tableExists(DatabaseExecutor db, String table) async {
    final rows = await db.rawQuery(
      'SELECT 1 FROM sqlite_master WHERE type = ? AND name = ? LIMIT 1',
      <Object>['table', table],
    );
    return rows.isNotEmpty;
  }

  Future<Set<String>> _columnNames(DatabaseExecutor db, String table) async {
    final rows = await db.rawQuery('PRAGMA table_info($table)');
    return rows.map((row) => row['name']).whereType<String>().toSet();
  }

  static Future<String> _defaultAppVersion() async => 'unknown';
}
