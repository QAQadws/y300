import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:y300/features/backup/domain/models/local_backup_models.dart';
import 'package:y300/features/backup/domain/services/local_backup_file_gateway.dart';

typedef SaveBackupFileCall = Future<Uri?> Function({
  required String fileName,
  required Uint8List bytes,
});
typedef PickBackupFileCall = Future<PlatformFile?> Function();

final class FilePickerLocalBackupFileGateway implements LocalBackupFileGateway {
  FilePickerLocalBackupFileGateway({
    SaveBackupFileCall? saveFile,
    PickBackupFileCall? pickFile,
  }) : _saveFile = saveFile ?? _defaultSaveFile,
       _pickFile = pickFile ?? _defaultPickFile;

  final SaveBackupFileCall _saveFile;
  final PickBackupFileCall _pickFile;

  @override
  Future<LocalBackupSavedFile?> saveBackupFile({
    required String suggestedFileName,
    required Uint8List bytes,
  }) async {
    try {
      final uri = await _saveFile(fileName: suggestedFileName, bytes: bytes);
      if (uri == null) {
        return null;
      }
      final String displayPath;
      final String savedFileName;
      // On desktop platforms FilePicker.saveFile returns a file:// URI without
      // writing bytes; on Android/iOS SAF writes bytes directly and may return
      // a content:// URI or an already-written file URI.
      if (uri.isScheme('file')) {
        var target = File.fromUri(uri);
        const expectedSuffix = '.${LocalBackupFormat.fileExtension}';
        if (!target.path.toLowerCase().endsWith(expectedSuffix) &&
            !target.existsSync()) {
          target = File('${target.path}$expectedSuffix');
        }
        var alreadyWritten = false;
        if (target.existsSync() && target.lengthSync() == bytes.length) {
          final existing = await target.readAsBytes();
          alreadyWritten = _bytesEqual(existing, bytes);
        }
        if (!alreadyWritten) {
          await _writeAtomically(target, bytes);
        }
        displayPath = target.path;
        savedFileName = _basename(target.path) ?? suggestedFileName;
      } else {
        displayPath = uri.toString();
        savedFileName = suggestedFileName;
      }
      return LocalBackupSavedFile(fileName: savedFileName, path: displayPath);
    } on LocalBackupException {
      rethrow;
    } catch (error) {
      throw LocalBackupException(LocalBackupFailureCode.storageIo, '$error');
    }
  }

  @override
  Future<LocalBackupPickedFile?> pickBackupFile() async {
    try {
      final file = await _pickFile();
      if (file == null) return null;
      final knownLength = file.lengthSync();
      if (knownLength != null &&
          knownLength > LocalBackupFormat.maxArchiveBytes) {
        throw const LocalBackupException(LocalBackupFailureCode.fileTooLarge);
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in file.readAsByteStream()) {
        if (chunk.length > LocalBackupFormat.maxArchiveBytes - builder.length) {
          throw const LocalBackupException(LocalBackupFailureCode.fileTooLarge);
        }
        builder.add(chunk);
      }
      return LocalBackupPickedFile(
        fileName: file.name,
        bytes: builder.takeBytes(),
      );
    } on LocalBackupException {
      rethrow;
    } catch (error) {
      throw LocalBackupException(LocalBackupFailureCode.storageIo, '$error');
    }
  }

  Future<void> _writeAtomically(File target, Uint8List bytes) async {
    final parent = target.parent;
    if (!parent.existsSync()) {
      await parent.create(recursive: true);
    }
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final temp = File('${target.path}.$stamp.tmp');
    final backup = File('${target.path}.$stamp.bak');
    var movedOriginalToBackup = false;
    try {
      await temp.writeAsBytes(bytes, flush: true);
      if (target.existsSync()) {
        await target.rename(backup.path);
        movedOriginalToBackup = true;
      }
      await temp.rename(target.path);
      if (movedOriginalToBackup && backup.existsSync()) {
        try {
          await backup.delete();
        } catch (_) {}
      }
    } catch (_) {
      if (movedOriginalToBackup &&
          !target.existsSync() &&
          backup.existsSync()) {
        try {
          await backup.rename(target.path);
        } catch (_) {}
      }
      if (temp.existsSync()) {
        try {
          await temp.delete();
        } catch (_) {}
      }
      rethrow;
    }
  }

  static bool _bytesEqual(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static String? _basename(String path) {
    final normalized = path.replaceAll('\\', '/');
    final slash = normalized.lastIndexOf('/');
    final name = slash >= 0 ? normalized.substring(slash + 1) : normalized;
    return name.isEmpty ? null : name;
  }

  // Use FileType.any for both saving and picking because Android SAF providers
  // frequently reject or rewrite unknown custom extensions (.y300backup).
  static Future<Uri?> _defaultSaveFile({
    required String fileName,
    required Uint8List bytes,
  }) =>
      FilePicker.saveFile(fileName: fileName, type: FileType.any, bytes: bytes);

  static Future<PlatformFile?> _defaultPickFile() =>
      FilePicker.pickFile(type: FileType.any);
}
