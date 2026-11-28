import 'dart:typed_data';

abstract final class LocalBackupFormat {
  static const String formatId = 'y300.local_backup';
  static const int formatVersion = 1;
  static const String fileExtension = 'y300backup';

  static const String manifestEntryName = 'manifest.json';
  static const String libraryEntryName = 'library.json';
  static const String historyEntryName = 'history.json';
  static const String preferencesEntryName = 'preferences.json';

  static const int maxArchiveBytes = 64 * 1024 * 1024;
  static const int maxEntryUncompressedBytes = 128 * 1024 * 1024;
  static const int maxTotalUncompressedBytes = 128 * 1024 * 1024;
  static const int maxEntryCount = 16;
}

enum LocalBackupFailureCode {
  fileTooLarge,
  invalidArchive,
  unsupportedFormat,
  unsupportedVersion,
  checksumMismatch,
  corruptedPayload,
  integrityViolation,
  storageIo,
  backgroundTasksBusy,
  restoreFailedRolledBack,
  restoreFailedRollbackError,
}

final class LocalBackupException implements Exception {
  const LocalBackupException(this.code, [this.detail]);

  final LocalBackupFailureCode code;
  final String? detail;

  @override
  String toString() => detail == null
      ? 'LocalBackupException($code)'
      : 'LocalBackupException($code: $detail)';
}

final class LocalBackupSummary {
  const LocalBackupSummary({
    required this.comics,
    required this.novels,
    required this.favorites,
    required this.bookmarks,
    required this.historyEntries,
    required this.preferences,
  });

  final int comics;
  final int novels;
  final int favorites;
  final int bookmarks;
  final int historyEntries;
  final int preferences;

  Map<String, Object?> toJson() => <String, Object?>{
    'comics': comics,
    'novels': novels,
    'favorites': favorites,
    'bookmarks': bookmarks,
    'historyEntries': historyEntries,
    'preferences': preferences,
  };

  factory LocalBackupSummary.fromJson(Map<String, Object?> json) {
    int readCount(String key) {
      final raw = json[key];
      if (raw is int && raw >= 0) return raw;
      throw LocalBackupException(
        LocalBackupFailureCode.corruptedPayload,
        'Invalid summary count for $key',
      );
    }

    return LocalBackupSummary(
      comics: readCount('comics'),
      novels: readCount('novels'),
      favorites: readCount('favorites'),
      bookmarks: readCount('bookmarks'),
      historyEntries: readCount('historyEntries'),
      preferences: readCount('preferences'),
    );
  }
}

final class LocalBackupManifest {
  const LocalBackupManifest({
    required this.format,
    required this.formatVersion,
    required this.appVersion,
    required this.exportedAt,
    required this.appDbVersion,
    required this.historyDbVersion,
    required this.summary,
    required this.checksums,
  });

  final String format;
  final int formatVersion;
  final String appVersion;
  final DateTime exportedAt;
  final int appDbVersion;
  final int historyDbVersion;
  final LocalBackupSummary summary;
  final Map<String, String> checksums;

  Map<String, Object?> toJson() => <String, Object?>{
    'format': format,
    'formatVersion': formatVersion,
    'appVersion': appVersion,
    'exportedAt': exportedAt.toUtc().toIso8601String(),
    'appDbVersion': appDbVersion,
    'historyDbVersion': historyDbVersion,
    'summary': summary.toJson(),
    'checksums': checksums,
  };

  factory LocalBackupManifest.fromJson(Map<String, Object?> json) {
    final format = json['format'];
    if (format is! String || format.isEmpty) {
      throw const LocalBackupException(
        LocalBackupFailureCode.unsupportedFormat,
      );
    }
    final formatVersion = json['formatVersion'];
    if (formatVersion is! int || formatVersion <= 0) {
      throw const LocalBackupException(LocalBackupFailureCode.corruptedPayload);
    }
    final appVersion = json['appVersion'];
    final exportedAtRaw = json['exportedAt'];
    final appDbVersion = json['appDbVersion'];
    final historyDbVersion = json['historyDbVersion'];
    final summaryRaw = json['summary'];
    final checksumsRaw = json['checksums'];
    if (appVersion is! String ||
        exportedAtRaw is! String ||
        appDbVersion is! int ||
        appDbVersion <= 0 ||
        historyDbVersion is! int ||
        historyDbVersion <= 0 ||
        summaryRaw is! Map ||
        checksumsRaw is! Map) {
      throw const LocalBackupException(LocalBackupFailureCode.corruptedPayload);
    }
    final exportedAt = DateTime.tryParse(exportedAtRaw);
    if (exportedAt == null) {
      throw const LocalBackupException(LocalBackupFailureCode.corruptedPayload);
    }
    final checksums = <String, String>{};
    for (final entry in checksumsRaw.entries) {
      final key = entry.key;
      final value = entry.value;
      if (key is! String || value is! String || value.isEmpty) {
        throw const LocalBackupException(
          LocalBackupFailureCode.corruptedPayload,
        );
      }
      checksums[key] = value;
    }
    return LocalBackupManifest(
      format: format,
      formatVersion: formatVersion,
      appVersion: appVersion,
      exportedAt: exportedAt.toUtc(),
      appDbVersion: appDbVersion,
      historyDbVersion: historyDbVersion,
      summary: LocalBackupSummary.fromJson(summaryRaw.cast<String, Object?>()),
      checksums: Map<String, String>.unmodifiable(checksums),
    );
  }
}

enum LocalBackupPreferenceType {
  string('string'),
  integer('int'),
  doubleValue('double'),
  boolean('bool'),
  stringList('stringList');

  const LocalBackupPreferenceType(this.wireName);

  final String wireName;

  static LocalBackupPreferenceType? tryParse(Object? raw) {
    if (raw is! String) return null;
    for (final value in values) {
      if (value.wireName == raw) return value;
    }
    return null;
  }
}

final class LocalBackupPreferenceEntry {
  const LocalBackupPreferenceEntry({required this.type, required this.value});

  final LocalBackupPreferenceType type;
  final Object value;

  Map<String, Object?> toJson() => <String, Object?>{
    'type': type.wireName,
    'value': value,
  };

  static LocalBackupPreferenceEntry? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final type = LocalBackupPreferenceType.tryParse(raw['type']);
    final value = raw['value'];
    if (type == null || value == null) return null;
    switch (type) {
      case LocalBackupPreferenceType.string:
        return value is String
            ? LocalBackupPreferenceEntry(type: type, value: value)
            : null;
      case LocalBackupPreferenceType.integer:
        return value is int
            ? LocalBackupPreferenceEntry(type: type, value: value)
            : null;
      case LocalBackupPreferenceType.doubleValue:
        return value is num
            ? LocalBackupPreferenceEntry(type: type, value: value.toDouble())
            : null;
      case LocalBackupPreferenceType.boolean:
        return value is bool
            ? LocalBackupPreferenceEntry(type: type, value: value)
            : null;
      case LocalBackupPreferenceType.stringList:
        if (value is! List || value.any((item) => item is! String)) return null;
        return LocalBackupPreferenceEntry(
          type: type,
          value: List<String>.unmodifiable(value.cast<String>()),
        );
    }
  }
}

final class LocalBackupPayload {
  const LocalBackupPayload({
    required this.manifest,
    required this.libraryTables,
    required this.historyRows,
    required this.preferences,
  });

  final LocalBackupManifest manifest;
  final Map<String, List<Map<String, Object?>>> libraryTables;
  final List<Map<String, Object?>> historyRows;
  final Map<String, LocalBackupPreferenceEntry> preferences;
}

final class LocalBackupInspection {
  const LocalBackupInspection({
    required this.fileName,
    required this.archiveBytes,
    required this.payload,
  });

  final String fileName;
  final int archiveBytes;
  final LocalBackupPayload payload;

  LocalBackupManifest get manifest => payload.manifest;
}

final class LocalBackupSavedFile {
  const LocalBackupSavedFile({required this.fileName, this.path});

  final String fileName;
  final String? path;
}

final class LocalBackupPickedFile {
  const LocalBackupPickedFile({required this.fileName, required this.bytes});

  final String fileName;
  final Uint8List bytes;
}

final class LocalBackupExportResult {
  const LocalBackupExportResult({
    required this.fileName,
    required this.savedPath,
    required this.archiveBytes,
    required this.manifest,
  });

  final String fileName;
  final String? savedPath;
  final int archiveBytes;
  final LocalBackupManifest manifest;
}
