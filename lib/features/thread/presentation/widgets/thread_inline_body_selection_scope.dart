import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:y300/app/navigation/forum_selected_link_policy.dart';
import 'package:y300/core/clipboard/clipboard_providers.dart';
import 'package:y300/shared/widgets/forum_inline_selection_scope.dart';

/// Wraps a post HTML body with [ForumInlineSelectionScope] while deferring
/// [ForumSelectedLinkSource] parsing until selection is actually activated.
class ThreadInlineBodySelectionScope extends ConsumerStatefulWidget {
  const ThreadInlineBodySelectionScope({
    super.key,
    required this.active,
    required this.displayHtml,
    this.selectionSession,
    this.initialSelectionPosition,
    this.onOpenSelectedPostLink,
    this.isCurrent,
    this.onExitRequested,
    this.autoSelectOnActivate = true,
    this.exitOnSelectionCleared = true,
    this.keepAliveWhenActive = true,
    required this.child,
  });

  final bool active;
  final String displayHtml;
  final Object? selectionSession;
  final Offset? initialSelectionPosition;
  final ForumSelectionLinkOpener? onOpenSelectedPostLink;
  final bool Function()? isCurrent;
  final VoidCallback? onExitRequested;
  final bool autoSelectOnActivate;
  final bool exitOnSelectionCleared;
  final bool keepAliveWhenActive;
  final Widget child;

  @override
  ConsumerState<ThreadInlineBodySelectionScope> createState() =>
      _ThreadInlineBodySelectionScopeState();
}

class _ThreadInlineBodySelectionScopeState
    extends ConsumerState<ThreadInlineBodySelectionScope> {
  ForumSelectedLinkSource? _linkSource;
  String? _cachedHtml;
  int _sourceGeneration = 0;

  @override
  void initState() {
    super.initState();
    if (widget.active) _ensureLinkSource();
  }

  @override
  void didUpdateWidget(ThreadInlineBodySelectionScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.active) {
      if (oldWidget.active) {
        _linkSource = null;
        _cachedHtml = null;
      }
      return;
    }
    if (!oldWidget.active ||
        oldWidget.displayHtml != widget.displayHtml ||
        (oldWidget.onOpenSelectedPostLink == null) !=
            (widget.onOpenSelectedPostLink == null)) {
      _ensureLinkSource();
    } else if (oldWidget.onOpenSelectedPostLink !=
        widget.onOpenSelectedPostLink) {
      _sourceGeneration++;
    }
  }

  void _ensureLinkSource() {
    _sourceGeneration++;
    if (widget.onOpenSelectedPostLink == null) {
      _linkSource = null;
      _cachedHtml = null;
      return;
    }
    if (_cachedHtml == widget.displayHtml && _linkSource != null) return;
    _cachedHtml = widget.displayHtml;
    _linkSource = ForumSelectedLinkSource.fromHtml(widget.displayHtml);
  }

  String? _resolveSelection(String text) {
    final url = const ForumSelectedLinkPolicy().resolve(text);
    return url != null && _linkSource?.confirms(url) == true ? url : null;
  }

  Future<void> _openSelection(String url, bool Function() isCurrent) async {
    final generation = _sourceGeneration;
    await widget.onOpenSelectedPostLink?.call(
      url,
      () => mounted && generation == _sourceGeneration && isCurrent(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canOpenLink = widget.onOpenSelectedPostLink != null;
    final writer = widget.active
        ? ref.watch(clipboardTextWriterProvider)
        : null;
    return ForumInlineSelectionScope(
      active: widget.active,
      selectionSession: widget.selectionSession,
      initialSelectionPosition: widget.initialSelectionPosition,
      resolveForumLink: canOpenLink ? _resolveSelection : null,
      onOpenForumLink: canOpenLink ? _openSelection : null,
      clipboardTextWriter: writer,
      isCurrent: widget.isCurrent,
      autoSelectOnActivate: widget.autoSelectOnActivate,
      exitOnSelectionCleared: widget.exitOnSelectionCleared,
      keepAliveWhenActive: widget.keepAliveWhenActive,
      onExitRequested: widget.onExitRequested,
      child: widget.child,
    );
  }
}
