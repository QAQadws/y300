import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:y300/app/storage/local_backup_providers.dart';
import 'package:y300/core/persistence/app_database.dart';
import 'package:y300/features/backup/domain/models/local_backup_models.dart';
import 'package:y300/features/backup/domain/services/local_backup_operations.dart';
import 'package:y300/features/backup/domain/services/local_backup_post_restore_refresher.dart';
import 'package:y300/features/backup/presentation/local_backup_section.dart';
import 'package:y300/features/history/data/local/history_local_db.dart';
import 'package:y300/l10n/app_localizations.dart';

import '../../../test_support/localized_test_app.dart';

class _FakeLocalBackupOperations implements LocalBackupOperations {
  LocalBackupExportResult? exportResult;
  LocalBackupInspection? pickResult;
  Object? pickError;
  Object? restoreError;
  Completer<void>? restoreGate;
  int restoreCalls = 0;

  @override
  Future<LocalBackupExportResult?> exportToFile() async => exportResult;

  @override
  Future<LocalBackupInspection?> pickAndInspectBackup() async {
    if (pickError != null) throw pickError!;
    return pickResult;
  }

  @override
  LocalBackupInspection inspectArchiveBytes(
    Uint8List bytes, {
    required String fileName,
  }) => throw UnimplementedError();

  @override
  Future<void> restoreBackup(LocalBackupPayload payload) async {
    if (restoreGate != null) {
      await restoreGate!.future;
    }
    if (restoreError != null) throw restoreError!;
    restoreCalls += 1;
  }
}

class _SpyRefresher implements LocalBackupPostRestoreRefresher {
  int calls = 0;

  @override
  Future<void> refreshAfterRestore() async {
    calls += 1;
  }
}

LocalBackupManifest _sampleManifest() => LocalBackupManifest(
  format: LocalBackupFormat.formatId,
  formatVersion: LocalBackupFormat.formatVersion,
  appVersion: '1.3.6+89',
  exportedAt: DateTime.utc(2026, 11, 26, 14, 0, 0),
  appDbVersion: AppDatabase.dbVersion,
  historyDbVersion: HistoryLocalDb.dbVersion,
  summary: const LocalBackupSummary(
    comics: 3,
    novels: 2,
    favorites: 5,
    bookmarks: 4,
    historyEntries: 12,
    preferences: 7,
  ),
  checksums: const <String, String>{},
);

void main() {
  late _FakeLocalBackupOperations operations;
  late _SpyRefresher refresher;

  setUp(() {
    operations = _FakeLocalBackupOperations();
    refresher = _SpyRefresher();
  });

  Widget buildHarness({
    Locale locale = const Locale('zh'),
    VoidCallback? onRestored,
  }) {
    return ProviderScope(
      overrides: [
        localBackupServiceProvider.overrideWithValue(operations),
        localBackupPostRestoreRefresherProvider.overrideWithValue(refresher),
      ],
      child: LocalizedTestApp(
        locale: locale,
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: LocalBackupSection(enabled: true, onRestored: onRestored),
          ),
        ),
      ),
    );
  }

  testWidgets('exports backup and shows localized confirmation', (
    tester,
  ) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('zh'));
    operations.exportResult = LocalBackupExportResult(
      fileName: 'y300_backup_20261126.y300backup',
      savedPath: '/tmp/y300_backup_20261126.y300backup',
      archiveBytes: 2048,
      manifest: _sampleManifest(),
    );

    await tester.pumpWidget(buildHarness());

    await tester.tap(find.byKey(const Key('local-backup-export-button')));
    await tester.pumpAndSettle();

    expect(
      find.text(l10n.backupExportSuccess('y300_backup_20261126.y300backup')),
      findsOneWidget,
    );
  });

  testWidgets('shows preview dialog and restores only after confirmation', (
    tester,
  ) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('zh'));
    final manifest = _sampleManifest();
    operations.pickResult = LocalBackupInspection(
      fileName: 'sample.y300backup',
      archiveBytes: 4096,
      payload: LocalBackupPayload(
        manifest: manifest,
        libraryTables: const <String, List<Map<String, Object?>>>{},
        historyRows: const <Map<String, Object?>>[],
        preferences: const <String, LocalBackupPreferenceEntry>{},
      ),
    );

    var restoredCallbacks = 0;
    await tester.pumpWidget(
      buildHarness(onRestored: () => restoredCallbacks += 1),
    );

    // First attempt: cancel in confirmation dialog.
    await tester.tap(find.byKey(const Key('local-backup-import-button')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('local-backup-restore-dialog')),
      findsOneWidget,
    );
    expect(
      find.text(l10n.backupPreviewSummary(3, 2, 5, 4, 12, 7)),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('local-backup-restore-cancel')));
    await tester.pumpAndSettle();
    expect(operations.restoreCalls, 0);
    expect(refresher.calls, 0);
    expect(restoredCallbacks, 0);

    // Second attempt: confirm restore.
    await tester.tap(find.byKey(const Key('local-backup-import-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('local-backup-restore-confirm')));
    await tester.pumpAndSettle();

    expect(operations.restoreCalls, 1);
    expect(refresher.calls, 1);
    expect(restoredCallbacks, 1);
    expect(find.text(l10n.backupRestoreSuccess), findsOneWidget);
  });

  testWidgets('displays Traditional Chinese error for invalid archive', (
    tester,
  ) async {
    const locale = Locale('zh', 'TW');
    final l10n = await AppLocalizations.delegate.load(locale);
    operations.pickError = const LocalBackupException(
      LocalBackupFailureCode.invalidArchive,
    );

    await tester.pumpWidget(buildHarness(locale: locale));
    await tester.tap(find.byKey(const Key('local-backup-import-button')));
    await tester.pumpAndSettle();

    expect(find.text(l10n.backupErrorInvalidArchive), findsOneWidget);
    expect(find.byKey(const Key('local-backup-restore-dialog')), findsNothing);
  });

  testWidgets('displays localized error when background tasks are busy', (
    tester,
  ) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('zh'));
    operations.pickResult = LocalBackupInspection(
      fileName: 'sample.y300backup',
      archiveBytes: 2048,
      payload: LocalBackupPayload(
        manifest: _sampleManifest(),
        libraryTables: const <String, List<Map<String, Object?>>>{},
        historyRows: const <Map<String, Object?>>[],
        preferences: const <String, LocalBackupPreferenceEntry>{},
      ),
    );
    operations.restoreError = const LocalBackupException(
      LocalBackupFailureCode.backgroundTasksBusy,
    );

    await tester.pumpWidget(buildHarness());
    await tester.tap(find.byKey(const Key('local-backup-import-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('local-backup-restore-confirm')));
    await tester.pumpAndSettle();

    expect(find.text(l10n.backupErrorBackgroundTasksBusy), findsOneWidget);
    expect(refresher.calls, 0);
  });

  testWidgets(
    'preserves restoring busy state across sheet dismiss and reopen',
    (tester) async {
      final l10n = await AppLocalizations.delegate.load(const Locale('zh'));
      final gate = Completer<void>();
      operations.restoreGate = gate;
      operations.pickResult = LocalBackupInspection(
        fileName: 'sample.y300backup',
        archiveBytes: 2048,
        payload: LocalBackupPayload(
          manifest: _sampleManifest(),
          libraryTables: const <String, List<Map<String, Object?>>>{},
          historyRows: const <Map<String, Object?>>[],
          preferences: const <String, LocalBackupPreferenceEntry>{},
        ),
      );

      final showSection = ValueNotifier<bool>(true);
      addTearDown(showSection.dispose);
      var restoredCallbacks = 0;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localBackupServiceProvider.overrideWithValue(operations),
            localBackupPostRestoreRefresherProvider.overrideWithValue(
              refresher,
            ),
          ],
          child: LocalizedTestApp(
            home: Scaffold(
              body: ValueListenableBuilder<bool>(
                valueListenable: showSection,
                builder: (context, visible, _) => visible
                    ? Padding(
                        padding: const EdgeInsets.all(16),
                        child: LocalBackupSection(
                          enabled: true,
                          onRestored: () => restoredCallbacks += 1,
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('local-backup-import-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('local-backup-restore-confirm')));
      await tester.pump();
      await tester.pump();

      expect(find.text(l10n.backupRestoreInProgress), findsOneWidget);

      // Simulate dismissing and reopening the bottom sheet while restoring.
      showSection.value = false;
      await tester.pump();
      expect(find.byType(LocalBackupSection), findsNothing);

      showSection.value = true;
      await tester.pump();
      expect(find.text(l10n.backupRestoreInProgress), findsOneWidget);

      // Complete restore and verify UI transitions to success and notifies onRestored.
      gate.complete();
      await tester.pumpAndSettle();

      expect(operations.restoreCalls, 1);
      expect(refresher.calls, 1);
      expect(restoredCallbacks, 1);
      expect(find.text(l10n.backupRestoreSuccess), findsOneWidget);
    },
  );
}
