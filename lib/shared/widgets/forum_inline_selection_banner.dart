import 'package:flutter/material.dart';
import 'package:y300/l10n/app_localizations.dart';

/// Contextual [AppBar] shown while an inline text selection scope is active.
///
/// Replaces the page's [AppBar] at the same [kToolbarHeight] so entering or
/// exiting selection mode causes zero vertical shift in the scrollable body.
class ForumInlineSelectionAppBar extends StatelessWidget
    implements PreferredSizeWidget {
  const ForumInlineSelectionAppBar({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return TapRegion(
      groupId: SelectableRegion,
      child: AppBar(
        key: const Key('forum-inline-selection-appbar'),
        backgroundColor: colorScheme.secondaryContainer,
        foregroundColor: colorScheme.onSecondaryContainer,
        centerTitle: false,
        leading: IconButton(
          tooltip: l10n.inlineSelectionDone,
          onPressed: onDone,
          icon: const Icon(Icons.close),
        ),
        title: Text(l10n.inlineSelectionActiveHint),
        actions: [
          TextButton(
            key: const Key('forum-inline-selection-done-button'),
            style: TextButton.styleFrom(
              foregroundColor: colorScheme.onSecondaryContainer,
            ),
            onPressed: onDone,
            child: Text(l10n.inlineSelectionDone),
          ),
        ],
      ),
    );
  }
}

/// Compact floating status pill shown over an inline-selectable card that does
/// not own a page-level [AppBar] (for example, comic comment cards).
class ForumInlineSelectionBanner extends StatelessWidget {
  const ForumInlineSelectionBanner({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return TapRegion(
      groupId: SelectableRegion,
      child: Material(
        key: const Key('forum-inline-selection-banner'),
        color: colorScheme.secondaryContainer,
        elevation: 2,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 2, 4, 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.text_fields,
                size: 14,
                color: colorScheme.onSecondaryContainer,
              ),
              const SizedBox(width: 6),
              Text(
                l10n.inlineSelectionActiveHint,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colorScheme.onSecondaryContainer,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 4),
              TextButton(
                key: const Key('forum-inline-selection-done-button'),
                style: TextButton.styleFrom(
                  foregroundColor: colorScheme.onSecondaryContainer,
                  minimumSize: const Size(44, 30),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: onDone,
                child: Text(l10n.inlineSelectionDone),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
