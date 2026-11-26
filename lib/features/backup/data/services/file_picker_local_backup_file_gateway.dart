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
      // On desktop platforms FilePicker.saveFile returns a file:// URI without
      // writing bytes; on Android/iOS SAF writes bytes directly and may return
      // a content:// URI or an already-written file URI.
      if (uri.isScheme('file')) {
        final target = File.fromUri(uri);
        final alreadyWritten =
            target.existsSync() && target.lengthSync() == bytes.length;
        if (!alreadyWritten) {
          await _writeAtomically(target, bytes);
        }
        displayPath = target.path;
      } else {
        displayPath = uri.toString();
      }
      return LocalBackupSavedFile(
        fileName: suggestedFileName,
        path: displayPath,
      );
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
    final temp = File(
      '${target.path}.${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    try {
      await temp.writeAsBytes(bytes, flush: true);
      if (target.existsSync()) {
        await target.delete();
      }
      await temp.rename(target.path);
    } catch (_) {
      if (temp.existsSync()) {
        try {
          await temp.delete();
        } catch (_) {}
      }
      rethrow;
    }
  }

  static Future<Uri?> _defaultSaveFile({
    required String fileName,
    required Uint8List bytes,
  }) => FilePicker.saveFile(
    fileName: fileName,
    type: FileType.custom,
    allowedExtensions: const <String>[LocalBackupFormat.fileExtension],
    bytes: bytes,
  );

  // Use FileType.any because Android SAF frequently does not recognize custom
  // extensions such as .y300backup; archive structure and checksums are
  // strictly validated after reading.
  static Future<PlatformFile?> _defaultPickFile() =>
      FilePicker.pickFile(type: FileType.any);
}
