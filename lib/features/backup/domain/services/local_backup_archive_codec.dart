import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:y300/features/backup/domain/models/local_backup_models.dart';
import 'package:y300/features/backup/domain/policies/local_backup_policy.dart';

/// Encodes and verifies portable `.y300backup` ZIP archives.
final class LocalBackupArchiveCodec {
  const LocalBackupArchiveCodec();

  Uint8List encode(LocalBackupPayload payload) {
    final libraryBytes = _encodeUtf8Json(<String, Object?>{
      'schemaVersion': payload.manifest.appDbVersion,
      'tables': <String, Object?>{
        for (final table in LocalBackupPolicy.appDatabaseBackupTables)
          table:
              (payload.libraryTables[table] ?? const <Map<String, Object?>>[])
                  .map((row) => LocalBackupPolicy.sanitizeRow(table, row))
                  .toList(growable: false),
      },
    });
    final historyBytes = _encodeUtf8Json(<String, Object?>{
      'schemaVersion': payload.manifest.historyDbVersion,
      'tables': <String, Object?>{
        LocalBackupPolicy.historyEntriesTable: payload.historyRows
            .map(
              (row) => LocalBackupPolicy.sanitizeRow(
                LocalBackupPolicy.historyEntriesTable,
                row,
              ),
            )
            .toList(growable: false),
      },
    });
    final filteredPreferences = <String, Object?>{};
    for (final entry in payload.preferences.entries) {
      if (LocalBackupPolicy.isAllowedPreference(entry.key, entry.value.type)) {
        filteredPreferences[entry.key] = entry.value.toJson();
      }
    }
    final preferencesBytes = _encodeUtf8Json(<String, Object?>{
      'entries': filteredPreferences,
    });

    final checksums = <String, String>{
      LocalBackupFormat.libraryEntryName: _sha256Hex(libraryBytes),
      LocalBackupFormat.historyEntryName: _sha256Hex(historyBytes),
      LocalBackupFormat.preferencesEntryName: _sha256Hex(preferencesBytes),
    };
    final manifest = LocalBackupManifest(
      format: LocalBackupFormat.formatId,
      formatVersion: LocalBackupFormat.formatVersion,
      appVersion: payload.manifest.appVersion,
      exportedAt: payload.manifest.exportedAt.toUtc(),
      appDbVersion: payload.manifest.appDbVersion,
      historyDbVersion: payload.manifest.historyDbVersion,
      summary: payload.manifest.summary,
      checksums: checksums,
    );
    final manifestBytes = _encodeUtf8Json(manifest.toJson());

    final archive = Archive()
      ..addFile(
        _archiveFile(LocalBackupFormat.manifestEntryName, manifestBytes),
      )
      ..addFile(_archiveFile(LocalBackupFormat.libraryEntryName, libraryBytes))
      ..addFile(_archiveFile(LocalBackupFormat.historyEntryName, historyBytes))
      ..addFile(
        _archiveFile(LocalBackupFormat.preferencesEntryName, preferencesBytes),
      );
    final encoded = ZipEncoder().encode(archive);
    return Uint8List.fromList(encoded);
  }

  LocalBackupPayload decode(
    Uint8List bytes, {
    required int maxAppDbVersion,
    required int maxHistoryDbVersion,
  }) {
    if (bytes.isEmpty) {
      throw const LocalBackupException(LocalBackupFailureCode.invalidArchive);
    }
    if (bytes.length > LocalBackupFormat.maxArchiveBytes) {
      throw const LocalBackupException(LocalBackupFailureCode.fileTooLarge);
    }
    if (bytes.length < 4 || bytes[0] != 0x50 || bytes[1] != 0x4B) {
      throw const LocalBackupException(LocalBackupFailureCode.invalidArchive);
    }
    final Archive archive;
    try {
      // Keep verify: false so entry counts and declared uncompressed sizes are
      // validated before decompressing any entry payload; SHA-256 verification
      // below checks payload integrity.
      archive = ZipDecoder().decodeBytes(bytes, verify: false);
    } catch (_) {
      throw const LocalBackupException(LocalBackupFailureCode.invalidArchive);
    }
    if (archive.files.isEmpty) {
      throw const LocalBackupException(LocalBackupFailureCode.invalidArchive);
    }
    if (archive.files.length > LocalBackupFormat.maxEntryCount) {
      throw const LocalBackupException(LocalBackupFailureCode.invalidArchive);
    }

    final entries = <String, Uint8List>{};
    var totalDeclaredBytes = 0;
    var totalUncompressedBytes = 0;
    for (final file in archive.files) {
      if (!file.isFile) continue;
      final name = file.name.trim();
      if (name.isEmpty ||
          name.contains('..') ||
          name.startsWith('/') ||
          name.contains('\\') ||
          entries.containsKey(name)) {
        throw const LocalBackupException(LocalBackupFailureCode.invalidArchive);
      }
      if (file.size < 0 ||
          file.size > LocalBackupFormat.maxEntryUncompressedBytes) {
        throw const LocalBackupException(LocalBackupFailureCode.fileTooLarge);
      }
      totalDeclaredBytes += file.size;
      if (totalDeclaredBytes > LocalBackupFormat.maxTotalUncompressedBytes) {
        throw const LocalBackupException(LocalBackupFailureCode.fileTooLarge);
      }
      final data = file.content;
      if (data.length > LocalBackupFormat.maxEntryUncompressedBytes) {
        throw const LocalBackupException(LocalBackupFailureCode.fileTooLarge);
      }
      totalUncompressedBytes += data.length;
      if (totalUncompressedBytes >
          LocalBackupFormat.maxTotalUncompressedBytes) {
        throw const LocalBackupException(LocalBackupFailureCode.fileTooLarge);
      }
      entries[name] = data;
    }

    final manifestBytes = entries[LocalBackupFormat.manifestEntryName];
    if (manifestBytes == null) {
      throw const LocalBackupException(
        LocalBackupFailureCode.unsupportedFormat,
      );
    }
    final manifestJson = _decodeJsonMap(manifestBytes);
    final manifest = LocalBackupManifest.fromJson(manifestJson);

    if (manifest.format != LocalBackupFormat.formatId) {
      throw const LocalBackupException(
        LocalBackupFailureCode.unsupportedFormat,
      );
    }
    if (manifest.formatVersion > LocalBackupFormat.formatVersion ||
        manifest.appDbVersion > maxAppDbVersion ||
        manifest.historyDbVersion > maxHistoryDbVersion) {
      throw const LocalBackupException(
        LocalBackupFailureCode.unsupportedVersion,
      );
    }

    final libraryBytes = _requireVerifiedSection(
      entries,
      manifest,
      LocalBackupFormat.libraryEntryName,
    );
    final historyBytes = _requireVerifiedSection(
      entries,
      manifest,
      LocalBackupFormat.historyEntryName,
    );
    final preferencesBytes = _requireVerifiedSection(
      entries,
      manifest,
      LocalBackupFormat.preferencesEntryName,
    );

    final libraryTables = _parseLibraryTables(_decodeJsonMap(libraryBytes));
    final historyRows = _parseHistoryRows(_decodeJsonMap(historyBytes));
    final preferences = _parsePreferences(_decodeJsonMap(preferencesBytes));
    final verifiedSummary = LocalBackupPolicy.computeSummary(
      libraryTables: libraryTables,
      historyRows: historyRows,
      preferences: preferences,
    );
    final verifiedManifest = LocalBackupManifest(
      format: manifest.format,
      formatVersion: manifest.formatVersion,
      appVersion: manifest.appVersion,
      exportedAt: manifest.exportedAt,
      appDbVersion: manifest.appDbVersion,
      historyDbVersion: manifest.historyDbVersion,
      summary: verifiedSummary,
      checksums: manifest.checksums,
    );

    return LocalBackupPayload(
      manifest: verifiedManifest,
      libraryTables: libraryTables,
      historyRows: historyRows,
      preferences: preferences,
    );
  }

  Uint8List _requireVerifiedSection(
    Map<String, Uint8List> entries,
    LocalBackupManifest manifest,
    String entryName,
  ) {
    final data = entries[entryName];
    final expectedHash = manifest.checksums[entryName];
    if (data == null || expectedHash == null) {
      throw const LocalBackupException(LocalBackupFailureCode.corruptedPayload);
    }
    final actualHash = _sha256Hex(data);
    if (actualHash != expectedHash.toLowerCase()) {
      throw const LocalBackupException(LocalBackupFailureCode.checksumMismatch);
    }
    return data;
  }

  Map<String, List<Map<String, Object?>>> _parseLibraryTables(
    Map<String, Object?> json,
  ) {
    final rawTables = json['tables'];
    if (rawTables is! Map) {
      throw const LocalBackupException(LocalBackupFailureCode.corruptedPayload);
    }
    final result = <String, List<Map<String, Object?>>>{};
    for (final table in LocalBackupPolicy.appDatabaseBackupTables) {
      final rawRows = rawTables[table];
      if (rawRows == null) {
        result[table] = const <Map<String, Object?>>[];
        continue;
      }
      if (rawRows is! List) {
        throw const LocalBackupException(
          LocalBackupFailureCode.corruptedPayload,
        );
      }
      final rows = <Map<String, Object?>>[];
      for (final rawRow in rawRows) {
        if (rawRow is! Map) {
          throw const LocalBackupException(
            LocalBackupFailureCode.corruptedPayload,
          );
        }
        rows.add(
          LocalBackupPolicy.sanitizeRow(table, _normalizeSqlRow(rawRow)),
        );
      }
      result[table] = List<Map<String, Object?>>.unmodifiable(rows);
    }
    return Map<String, List<Map<String, Object?>>>.unmodifiable(result);
  }

  List<Map<String, Object?>> _parseHistoryRows(Map<String, Object?> json) {
    final rawTables = json['tables'];
    if (rawTables is! Map) {
      throw const LocalBackupException(LocalBackupFailureCode.corruptedPayload);
    }
    final rawRows = rawTables[LocalBackupPolicy.historyEntriesTable];
    if (rawRows == null) return const <Map<String, Object?>>[];
    if (rawRows is! List) {
      throw const LocalBackupException(LocalBackupFailureCode.corruptedPayload);
    }
    final rows = <Map<String, Object?>>[];
    for (final rawRow in rawRows) {
      if (rawRow is! Map) {
        throw const LocalBackupException(
          LocalBackupFailureCode.corruptedPayload,
        );
      }
      rows.add(
        LocalBackupPolicy.sanitizeRow(
          LocalBackupPolicy.historyEntriesTable,
          _normalizeSqlRow(rawRow),
        ),
      );
    }
    return List<Map<String, Object?>>.unmodifiable(rows);
  }

  Map<String, LocalBackupPreferenceEntry> _parsePreferences(
    Map<String, Object?> json,
  ) {
    final rawEntries = json['entries'];
    if (rawEntries is! Map) {
      throw const LocalBackupException(LocalBackupFailureCode.corruptedPayload);
    }
    final result = <String, LocalBackupPreferenceEntry>{};
    for (final entry in rawEntries.entries) {
      final key = entry.key;
      if (key is! String) continue;
      final parsed = LocalBackupPreferenceEntry.tryFromJson(entry.value);
      if (parsed == null) continue;
      if (!LocalBackupPolicy.isAllowedPreference(key, parsed.type)) continue;
      result[key] = parsed;
    }
    return Map<String, LocalBackupPreferenceEntry>.unmodifiable(result);
  }

  Map<String, Object?> _normalizeSqlRow(Map<dynamic, dynamic> rawRow) {
    final normalized = <String, Object?>{};
    for (final entry in rawRow.entries) {
      final key = entry.key;
      if (key is! String) {
        throw const LocalBackupException(
          LocalBackupFailureCode.corruptedPayload,
        );
      }
      final value = entry.value;
      if (value != null &&
          value is! String &&
          value is! int &&
          value is! double &&
          value is! num) {
        throw const LocalBackupException(
          LocalBackupFailureCode.corruptedPayload,
        );
      }
      normalized[key] = value;
    }
    return normalized;
  }

  Map<String, Object?> _decodeJsonMap(Uint8List bytes) {
    try {
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map) {
        throw const LocalBackupException(
          LocalBackupFailureCode.corruptedPayload,
        );
      }
      return decoded.cast<String, Object?>();
    } on LocalBackupException {
      rethrow;
    } catch (_) {
      throw const LocalBackupException(LocalBackupFailureCode.corruptedPayload);
    }
  }

  Uint8List _encodeUtf8Json(Map<String, Object?> json) =>
      Uint8List.fromList(utf8.encode(jsonEncode(json)));

  String _sha256Hex(Uint8List bytes) => sha256.convert(bytes).toString();

  ArchiveFile _archiveFile(String name, Uint8List bytes) =>
      ArchiveFile(name, bytes.length, bytes);
}
