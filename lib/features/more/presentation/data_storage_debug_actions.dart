import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:y300/l10n/app_localizations.dart';

List<Widget> buildDataStorageDebugActionWidgets({
  required bool enabled,
  required AppLocalizations l10n,
  required VoidCallback onReloadUsage,
  required VoidCallback onExportDiagnostics,
}) {
  if (!kDebugMode) {
    return const <Widget>[];
  }
  return <Widget>[
    _DataStorageDebugActionRow(
      enabled: enabled,
      l10n: l10n,
      onReloadUsage: onReloadUsage,
      onExportDiagnostics: onExportDiagnostics,
    ),
  ];
}

class _DataStorageDebugActionRow extends StatelessWidget {
  const _DataStorageDebugActionRow({
    required this.enabled,
    required this.l10n,
    required this.onReloadUsage,
    required this.onExportDiagnostics,
  });

  final bool enabled;
  final AppLocalizations l10n;
  final VoidCallback onReloadUsage;
  final VoidCallback onExportDiagnostics;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final buttonStyle = FilledButton.styleFrom(
      backgroundColor: scheme.surfaceContainerHigh,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      minimumSize: const Size(0, 40),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
    );
    return Row(
      children: [
        Expanded(
          child: FilledButton.icon(
            key: const Key('data-storage-reload-usage-button'),
            style: buttonStyle,
            onPressed: enabled ? onReloadUsage : null,
            icon: Icon(Icons.refresh, size: 16, color: scheme.primary),
            label: Text(l10n.moreStorageReloadUsage),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: FilledButton.icon(
            key: const Key('data-storage-export-diagnostics-button'),
            style: buttonStyle,
            onPressed: enabled ? onExportDiagnostics : null,
            icon: Icon(
              Icons.file_download_outlined,
              size: 16,
              color: scheme.primary,
            ),
            label: Text(l10n.moreStorageExportDiagnostics),
          ),
        ),
      ],
    );
  }
}
