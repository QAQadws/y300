import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:y300/features/backup/data/services/file_picker_local_backup_file_gateway.dart';
import 'package:y300/features/backup/domain/models/local_backup_models.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('y300_backup_gateway_');
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'appends .y300backup suffix on desktop file:// URI when missing',
    () async {
      final rawPath = '${tempDir.path}${Platform.pathSeparator}my_export';
      final bytes = Uint8List.fromList(<int>[0x50, 0x4B, 1, 2, 3]);
      final gateway = FilePickerLocalBackupFileGateway(
        saveFile: ({required fileName, required bytes}) async =>
            Uri.file(rawPath),
      );

      final saved = await gateway.saveBackupFile(
        suggestedFileName: 'y300_backup_default.y300backup',
        bytes: bytes,
      );

      expect(saved, isNotNull);
      final expectedPath = '$rawPath.${LocalBackupFormat.fileExtension}';
      expect(saved!.path, expectedPath);
      expect(saved.fileName, 'my_export.${LocalBackupFormat.fileExtension}');
      expect(File(expectedPath).existsSync(), isTrue);
      expect(File(expectedPath).readAsBytesSync(), bytes);
    },
  );

  test('overwrites existing file even when new payload has the exact same length', () async {
    final targetPath =
        '${tempDir.path}${Platform.pathSeparator}same_len.${LocalBackupFormat.fileExtension}';
    final targetFile = File(targetPath);
    await targetFile.writeAsBytes(<int>[1, 2, 3, 4], flush: true);

    final newBytes = Uint8List.fromList(<int>[9, 8, 7, 6]);
    final gateway = FilePickerLocalBackupFileGateway(
      saveFile: ({required fileName, required bytes}) async =>
          Uri.file(targetPath),
    );

    final saved = await gateway.saveBackupFile(
      suggestedFileName: 'suggested.y300backup',
      bytes: newBytes,
    );

    expect(saved, isNotNull);
    expect(saved!.fileName, 'same_len.${LocalBackupFormat.fileExtension}');
    expect(targetFile.readAsBytesSync(), newBytes);
  });

  test('overwrites existing file atomically without leaving .tmp or .bak files', () async {
    final targetPath =
        '${tempDir.path}${Platform.pathSeparator}existing.${LocalBackupFormat.fileExtension}';
    final targetFile = File(targetPath);
    await targetFile.writeAsBytes(<int>[1, 2, 3, 4], flush: true);

    final newBytes = Uint8List.fromList(<int>[9, 8, 7, 6, 5, 4]);
    final gateway = FilePickerLocalBackupFileGateway(
      saveFile: ({required fileName, required bytes}) async =>
          Uri.file(targetPath),
    );

    final saved = await gateway.saveBackupFile(
      suggestedFileName: 'existing.y300backup',
      bytes: newBytes,
    );

    expect(saved, isNotNull);
    expect(saved!.path, targetPath);
    expect(targetFile.readAsBytesSync(), newBytes);
    final entries = tempDir.listSync();
    expect(entries, hasLength(1));
  });

  test('returns content:// URI directly without filesystem writes', () async {
    final contentUri = Uri.parse(
      'content://com.android.externalstorage.documents/document/primary%3Abackup.y300backup',
    );
    final gateway = FilePickerLocalBackupFileGateway(
      saveFile: ({required fileName, required bytes}) async => contentUri,
    );

    final saved = await gateway.saveBackupFile(
      suggestedFileName: 'backup.y300backup',
      bytes: Uint8List.fromList(<int>[1, 2, 3]),
    );

    expect(saved, isNotNull);
    expect(saved!.path, contentUri.toString());
    expect(tempDir.listSync(), isEmpty);
  });
}
