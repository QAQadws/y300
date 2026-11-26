import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:y300/app/storage/local_backup_providers.dart';
import 'package:y300/features/backup/domain/models/local_backup_models.dart';
import 'package:y300/features/backup/presentation/local_backup_text_resolver.dart';
import 'package:y300/l10n/app_localizations.dart';

enum _LocalBackupBusyPhase { exporting, inspecting, restoring }

class LocalBackupSection extends ConsumerStatefulWidget {
  const LocalBackupSection({super.key, required this.enabled, this.onRestored});

  final bool enabled;
  final VoidCallback? onRestored;

  @override
  ConsumerState<LocalBackupSection> createState() => _LocalBackupSectionState();
}

class _LocalBackupSectionState extends ConsumerState<LocalBackupSection> {
  _LocalBackupBusyPhase? _busyPhase;
  String? _statusMessage;
  bool _statusIsError = false;

  bool get _canAct => widget.enabled && _busyPhase == null;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final busyLabel = switch (_busyPhase) {
      _LocalBackupBusyPhase.exporting => l10n.backupExportInProgress,
      _LocalBackupBusyPhase.inspecting => l10n.backupInspectInProgress,
      _LocalBackupBusyPhase.restoring => l10n.backupRestoreInProgress,
      null => null,
    };
    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
    );

    return Column(
      key: const Key('data-storage-backup-section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.backupSectionTitle,
          style: theme.textTheme.titleSmall?.copyWith(
            color: scheme.primary,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.backupSectionDescription,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      key: const Key('local-backup-export-button'),
                      style: FilledButton.styleFrom(
                        backgroundColor: scheme.secondaryContainer,
                        foregroundColor: scheme.onSecondaryContainer,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 11,
                        ),
                        shape: buttonShape,
                        textStyle: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onPressed: _canAct
                          ? () => unawaited(_exportBackup())
                          : null,
                      icon: const Icon(Icons.upload_file_outlined, size: 18),
                      label: Text(l10n.backupExportAction),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      key: const Key('local-backup-import-button'),
                      style: FilledButton.styleFrom(
                        backgroundColor: scheme.surfaceContainerHighest,
                        foregroundColor: scheme.onSurface,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 11,
                        ),
                        shape: buttonShape,
                        textStyle: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onPressed: _canAct
                          ? () => unawaited(_importBackup())
                          : null,
                      icon: const Icon(Icons.restore_outlined, size: 18),
                      label: Text(l10n.backupImportAction),
                    ),
                  ),
                ],
              ),
              if (busyLabel != null) ...[
                const SizedBox(height: 12),
                Row(
                  key: const Key('local-backup-busy-status'),
                  children: [
                    const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(busyLabel, style: theme.textTheme.bodySmall),
                    ),
                  ],
                ),
              ] else if (_statusMessage != null) ...[
                const SizedBox(height: 10),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _statusMessage!,
                    key: const Key('local-backup-status-message'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: _statusIsError ? scheme.error : scheme.primary,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _exportBackup() async {
    if (!_canAct) return;
    setState(() {
      _busyPhase = _LocalBackupBusyPhase.exporting;
      _statusMessage = null;
      _statusIsError = false;
    });
    try {
      final result = await ref.read(localBackupServiceProvider).exportToFile();
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      setState(() {
        _busyPhase = null;
        if (result != null) {
          _statusMessage = l10n.backupExportSuccess(result.fileName);
          _statusIsError = false;
        }
      });
    } on LocalBackupException catch (error) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      setState(() {
        _busyPhase = null;
        _statusMessage = LocalBackupTextResolver.failure(l10n, error.code);
        _statusIsError = true;
      });
    } catch (_) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      setState(() {
        _busyPhase = null;
        _statusMessage = LocalBackupTextResolver.failure(
          l10n,
          LocalBackupFailureCode.storageIo,
        );
        _statusIsError = true;
      });
    }
  }

  Future<void> _importBackup() async {
    if (!_canAct) return;
    setState(() {
      _busyPhase = _LocalBackupBusyPhase.inspecting;
      _statusMessage = null;
      _statusIsError = false;
    });
    LocalBackupInspection? inspection;
    try {
      inspection = await ref
          .read(localBackupServiceProvider)
          .pickAndInspectBackup();
    } on LocalBackupException catch (error) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      setState(() {
        _busyPhase = null;
        _statusMessage = LocalBackupTextResolver.failure(l10n, error.code);
        _statusIsError = true;
      });
      return;
    } catch (_) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      setState(() {
        _busyPhase = null;
        _statusMessage = LocalBackupTextResolver.failure(
          l10n,
          LocalBackupFailureCode.invalidArchive,
        );
        _statusIsError = true;
      });
      return;
    }

    if (!mounted) return;
    if (inspection == null) {
      setState(() => _busyPhase = null);
      return;
    }
    setState(() => _busyPhase = null);

    final confirmed = await _confirmRestore(inspection);
    if (!mounted || !confirmed) return;

    setState(() {
      _busyPhase = _LocalBackupBusyPhase.restoring;
      _statusMessage = null;
      _statusIsError = false;
    });
    try {
      await ref
          .read(localBackupServiceProvider)
          .restoreBackup(inspection.payload);
      await ref
          .read(localBackupPostRestoreRefresherProvider)
          .refreshAfterRestore();
      widget.onRestored?.call();
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      setState(() {
        _busyPhase = null;
        _statusMessage = l10n.backupRestoreSuccess;
        _statusIsError = false;
      });
    } on LocalBackupException catch (error) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      setState(() {
        _busyPhase = null;
        _statusMessage = LocalBackupTextResolver.failure(l10n, error.code);
        _statusIsError = true;
      });
    } catch (_) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      setState(() {
        _busyPhase = null;
        _statusMessage = LocalBackupTextResolver.failure(
          l10n,
          LocalBackupFailureCode.restoreFailedRolledBack,
        );
        _statusIsError = true;
      });
    }
  }

  Future<bool> _confirmRestore(LocalBackupInspection inspection) async {
    final l10n = AppLocalizations.of(context);
    final manifest = inspection.manifest;
    final summary = manifest.summary;
    final formattedTime = LocalBackupTextResolver.formatExportedAt(
      context,
      manifest.exportedAt,
    );
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('local-backup-restore-dialog'),
        title: Text(l10n.backupRestoreConfirmTitle),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.backupRestoreConfirmMessage),
              const SizedBox(height: 12),
              Text(
                l10n.backupPreviewFileName(inspection.fileName),
                style: Theme.of(dialogContext).textTheme.bodySmall,
              ),
              const SizedBox(height: 4),
              Text(
                l10n.backupPreviewExportedAt(formattedTime),
                style: Theme.of(dialogContext).textTheme.bodySmall,
              ),
              const SizedBox(height: 4),
              Text(
                l10n.backupPreviewAppVersion(manifest.appVersion),
                style: Theme.of(dialogContext).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              Text(
                l10n.backupPreviewSummary(
                  summary.comics,
                  summary.novels,
                  summary.favorites,
                  summary.bookmarks,
                  summary.historyEntries,
                  summary.preferences,
                ),
                key: const Key('local-backup-preview-summary'),
                style: Theme.of(dialogContext).textTheme.bodyMedium
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            key: const Key('local-backup-restore-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.commonCancel),
          ),
          FilledButton(
            key: const Key('local-backup-restore-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.backupRestoreConfirmButton),
          ),
        ],
      ),
    );
    return result == true;
  }
}
