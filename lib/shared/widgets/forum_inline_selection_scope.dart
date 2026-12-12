import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:y300/core/clipboard/clipboard_text_writer.dart';
import 'package:y300/l10n/app_localizations.dart';

/// The caller owns navigation/failure feedback and checks `isCurrent` before
/// applying asynchronous results to this selection's source page.
typedef ForumSelectionLinkOpener = Future<void> Function(
  String url,
  bool Function() isCurrent,
);

/// Local inline text selection scope that mounts [SelectionArea] only while
/// [active] is true.
///
/// The wrapped [child] is kept inside a stable [GlobalKey] slot so toggling
/// [active] reparents the existing subtree without remounting HTML bodies,
/// images, or expanded collapse panels.
class ForumInlineSelectionScope extends StatefulWidget {
  const ForumInlineSelectionScope({
    super.key,
    required this.active,
    this.selectionSession,
    this.initialSelectionPosition,
    this.resolveForumLink,
    this.onOpenForumLink,
    this.clipboardTextWriter,
    this.isCurrent,
    this.exitOnCopy = true,
    this.exitOnOpenLink = true,
    this.exitOnTapOutside = true,
    this.keepAliveWhenActive = true,
    this.showActiveHighlight = true,
    this.highlightBorderRadius = const BorderRadius.all(Radius.circular(10)),
    this.onExitRequested,
    required this.child,
  }) : assert((resolveForumLink == null) == (onOpenForumLink == null));

  final bool active;

  /// Optional caller-supplied token representing one activation attempt.
  /// Changing this value while [active] remains true re-arms
  /// [initialSelectionPosition] and retires prior action leases.
  final Object? selectionSession;

  /// Global pointer position from the triggering long press. When non-null,
  /// the scope selects the word under this point and opens the selection
  /// toolbar automatically once child selectables register.
  final Offset? initialSelectionPosition;

  /// Synchronous local eligibility, including proof that the source URL is
  /// complete. Return its original text, or null to retain the default menu.
  final String? Function(String selectedText)? resolveForumLink;
  final ForumSelectionLinkOpener? onOpenForumLink;
  final ClipboardTextWriter? clipboardTextWriter;
  final bool Function()? isCurrent;

  /// Automatically invokes [onExitRequested] after a successful copy write.
  final bool exitOnCopy;

  /// Automatically invokes [onExitRequested] when opening a selected forum link.
  final bool exitOnOpenLink;

  /// Invokes [onExitRequested] on a short tap (within [kTouchSlop]) outside the
  /// active selection region, its handles, and its toolbar.
  final bool exitOnTapOutside;

  /// Keeps the enclosing sliver item alive only while [active] is true so
  /// dragging selection handles across a long post does not recycle the scope.
  final bool keepAliveWhenActive;

  /// Paints a zero-layout-shift foreground border and soft tint while active.
  final bool showActiveHighlight;
  final BorderRadiusGeometry highlightBorderRadius;
  final VoidCallback? onExitRequested;
  final Widget child;

  @override
  State<ForumInlineSelectionScope> createState() =>
      _ForumInlineSelectionScopeState();
}

class _ForumInlineSelectionScopeState extends State<ForumInlineSelectionScope>
    with AutomaticKeepAliveClientMixin {
  final _childSlotKey = GlobalKey(debugLabel: 'forum-inline-selection-child');
  int _actionGeneration = 0;
  bool _closingForOpen = false;
  bool _awaitingExitForOpen = false;

  bool get _canInteract =>
      mounted &&
      (widget.isCurrent?.call() ?? true) &&
      ModalRoute.of(context)?.isCurrent != false;

  @override
  bool get wantKeepAlive => widget.keepAliveWhenActive && widget.active;

  @override
  void didUpdateWidget(ForumInlineSelectionScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active ||
        oldWidget.keepAliveWhenActive != widget.keepAliveWhenActive) {
      updateKeepAlive();
    }
    if (oldWidget.active && !widget.active) {
      if (_awaitingExitForOpen) {
        _awaitingExitForOpen = false;
      } else if (!_closingForOpen) {
        _actionGeneration++;
      }
      return;
    }
    if ((oldWidget.active != widget.active ||
            oldWidget.selectionSession != widget.selectionSession) &&
        !_closingForOpen) {
      _awaitingExitForOpen = false;
      _actionGeneration++;
    }
  }

  void _retireActionLease() {
    if (!_closingForOpen) {
      _awaitingExitForOpen = false;
      _actionGeneration++;
    }
  }

  Future<void> _openCommittedLink(
    String url,
    VoidCallback dismissSelection,
  ) async {
    final open = widget.onOpenForumLink;
    if (open == null) return;
    final action = ++_actionGeneration;
    // Clearing selection and exiting inline mode are part of this committed
    // navigation; only a later user selection change, route change, or host
    // invalidation should retire its lease.
    _closingForOpen = true;
    try {
      dismissSelection();
      if (widget.exitOnOpenLink && widget.onExitRequested != null) {
        _awaitingExitForOpen = widget.active;
        widget.onExitRequested!.call();
      }
    } finally {
      _closingForOpen = false;
    }
    await open(url, () => _canInteract && action == _actionGeneration);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final keyedChild = KeyedSubtree(key: _childSlotKey, child: widget.child);
    if (!widget.active) {
      return keyedChild;
    }
    return _ActiveInlineSelectionSurface(
      selectionSession: widget.selectionSession,
      initialSelectionPosition: widget.initialSelectionPosition,
      resolveForumLink: widget.resolveForumLink,
      hasOpenForumLink: widget.onOpenForumLink != null,
      clipboardTextWriter: widget.clipboardTextWriter,
      canInteract: () => _canInteract,
      exitOnCopy: widget.exitOnCopy,
      exitOnTapOutside: widget.exitOnTapOutside,
      showActiveHighlight: widget.showActiveHighlight,
      highlightBorderRadius: widget.highlightBorderRadius,
      onSelectionInvalidated: _retireActionLease,
      onOpenCommittedLink: _openCommittedLink,
      onExitRequested: widget.onExitRequested,
      child: keyedChild,
    );
  }
}

class _ActiveInlineSelectionSurface extends StatefulWidget {
  const _ActiveInlineSelectionSurface({
    required this.selectionSession,
    required this.initialSelectionPosition,
    required this.resolveForumLink,
    required this.hasOpenForumLink,
    required this.clipboardTextWriter,
    required this.canInteract,
    required this.exitOnCopy,
    required this.exitOnTapOutside,
    required this.showActiveHighlight,
    required this.highlightBorderRadius,
    required this.onSelectionInvalidated,
    required this.onOpenCommittedLink,
    required this.onExitRequested,
    required this.child,
  });

  final Object? selectionSession;
  final Offset? initialSelectionPosition;
  final String? Function(String selectedText)? resolveForumLink;
  final bool hasOpenForumLink;
  final ClipboardTextWriter? clipboardTextWriter;
  final bool Function() canInteract;
  final bool exitOnCopy;
  final bool exitOnTapOutside;
  final bool showActiveHighlight;
  final BorderRadiusGeometry highlightBorderRadius;
  final VoidCallback onSelectionInvalidated;
  final Future<void> Function(String url, VoidCallback dismissSelection)
  onOpenCommittedLink;
  final VoidCallback? onExitRequested;
  final Widget child;

  @override
  State<_ActiveInlineSelectionSurface> createState() =>
      _ActiveInlineSelectionSurfaceState();
}

class _ActiveInlineSelectionSurfaceState
    extends State<_ActiveInlineSelectionSurface> {
  final _selectionAreaKey = GlobalKey<SelectionAreaState>();
  final _toolbarRevision = ValueNotifier<int>(0);
  final _focusNode = FocusNode(debugLabel: 'forum-inline-selection-focus');
  late final _InlineSelectionDelegate _selectionDelegate =
      _InlineSelectionDelegate(
        onSelectionChanged: _rangeChanged,
        onSelectablesChanged: _handleSelectablesChanged,
      );

  String? _selectedText;
  SelectedContentRange? _selectedRange;
  int _selectionGeneration = 0;
  int? _pendingCopyGeneration;
  bool _refreshScheduled = false;

  Offset? _pendingInitialPosition;
  bool _replaceExistingOnInitial = false;
  int _initialSelectionToken = 0;
  bool _initialSelectionScheduled = false;

  int? _outsideDownPointer;
  Offset? _outsideDownPosition;

  bool get _canInteract => mounted && widget.canInteract();

  @override
  void initState() {
    super.initState();
    _armInitialSelection(widget.initialSelectionPosition);
  }

  @override
  void didUpdateWidget(_ActiveInlineSelectionSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.resolveForumLink != widget.resolveForumLink ||
        oldWidget.hasOpenForumLink != widget.hasOpenForumLink ||
        oldWidget.clipboardTextWriter != widget.clipboardTextWriter) {
      _invalidateSelection();
    }
    if (oldWidget.selectionSession != widget.selectionSession) {
      _armInitialSelection(
        widget.initialSelectionPosition,
        replaceExisting: true,
      );
    } else if (oldWidget.initialSelectionPosition !=
            widget.initialSelectionPosition &&
        widget.initialSelectionPosition != null) {
      _armInitialSelection(widget.initialSelectionPosition);
    }
  }

  @override
  void dispose() {
    _pendingInitialPosition = null;
    _initialSelectionToken++;
    _selectionDelegate.dispose();
    _toolbarRevision.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _armInitialSelection(
    Offset? globalPosition, {
    bool replaceExisting = false,
  }) {
    _initialSelectionToken++;
    _initialSelectionScheduled = false;
    _pendingInitialPosition = globalPosition;
    _replaceExistingOnInitial = replaceExisting;
    if (globalPosition == null) return;
    _scheduleInitialSelectionIfReady();
  }

  void _handleSelectablesChanged() {
    if (_selectionDelegate.selectables.isEmpty) return;
    // Nested SelectionContainers flush via chained microtasks after
    // postFrameCallbacks, at which point SelectableRegion's outer delegate
    // schedules its own addPostFrameCallback during SchedulerPhase.idle without
    // requesting a frame. Schedule a visual update so the outer delegate always
    // flushes promptly, even when no animations are running.
    WidgetsBinding.instance.ensureVisualUpdate();
    if (_pendingInitialPosition == null) return;
    _scheduleInitialSelectionIfReady();
  }

  void _scheduleInitialSelectionIfReady() {
    if (_pendingInitialPosition == null ||
        _initialSelectionScheduled ||
        _selectionDelegate.selectables.isEmpty) {
      return;
    }
    _initialSelectionScheduled = true;
    final token = _initialSelectionToken;
    // Queued after SelectableRegion's outer delegate post-frame flush so all
    // ancestor selection containers have incorporated our child selectables.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initialSelectionScheduled = false;
      _applyInitialSelection(token);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _applyInitialSelection(int token) {
    final position = _pendingInitialPosition;
    final replaceExisting = _replaceExistingOnInitial;
    if (position == null ||
        token != _initialSelectionToken ||
        !_canInteract ||
        _selectionDelegate.selectables.isEmpty) {
      return;
    }
    _pendingInitialPosition = null;
    _replaceExistingOnInitial = false;
    if (!replaceExisting &&
        ((_selectedText?.isNotEmpty ?? false) || _selectedRange != null)) {
      return;
    }
    // Ignore stale or out-of-bounds press coordinates rather than letting
    // MultiSelectableSelectionContainerDelegate clamp to an unrelated word.
    final renderBox = context.findRenderObject();
    if (renderBox is RenderBox && renderBox.attached && renderBox.hasSize) {
      final local = renderBox.globalToLocal(position);
      if (!(Offset.zero & renderBox.size).contains(local)) {
        return;
      }
    }
    final areaState = _selectionAreaKey.currentState;
    if (areaState == null || !areaState.mounted) return;
    final region = areaState.selectableRegion;
    if (!region.mounted) return;
    _focusNode.requestFocus();
    _selectionDelegate.armInitialWordSelection(position);
    try {
      region.selectAll(SelectionChangedCause.toolbar);
    } finally {
      _selectionDelegate.clearInitialWordSelection();
    }
  }

  void _rangeChanged() {
    final range = _selectionDelegate.getSelection();
    if (range == _selectedRange) return;
    _selectedRange = range;
    if (range != null) {
      _pendingInitialPosition = null;
    }
    _invalidateSelection();
  }

  void _textChanged(SelectedContent? content) {
    if (_selectedText == content?.plainText) return;
    _selectedText = content?.plainText;
    if (_selectedText?.isNotEmpty == true) {
      _pendingInitialPosition = null;
    }
    _invalidateSelection();
  }

  void _invalidateSelection() {
    _selectionGeneration++;
    widget.onSelectionInvalidated();
    // Selection notifications can arrive during layout. Retire old callbacks
    // immediately, but rebuild the toolbar overlay after the current frame.
    if (_refreshScheduled) return;
    _refreshScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshScheduled = false;
      if (mounted) _toolbarRevision.value++;
    });
  }

  bool _menuCurrent(int generation, SelectableRegionState region) =>
      _canInteract && region.mounted && generation == _selectionGeneration;

  bool get _interceptsCopy =>
      widget.clipboardTextWriter != null ||
      (widget.exitOnCopy && widget.onExitRequested != null);

  bool get _usesCustomToolbar => widget.hasOpenForumLink || _interceptsCopy;

  Widget _buildToolbar(BuildContext context, SelectableRegionState region) =>
      ValueListenableBuilder<int>(
        valueListenable: _toolbarRevision,
        builder: (context, _, _) {
          final generation = _selectionGeneration;
          final selectedText = _selectedText;
          final selectedUrl = selectedText == null || !_canInteract
              ? null
              : widget.resolveForumLink?.call(selectedText);
          final items = region.contextMenuButtonItems.map((item) {
            if (item.type != ContextMenuButtonType.copy || !_interceptsCopy) {
              return item;
            }
            if (widget.clipboardTextWriter != null) {
              return item.copyWith(
                onPressed: () => unawaited(_copyWithWriter(region, generation)),
              );
            }
            final defaultCopy = item.onPressed;
            return item.copyWith(
              onPressed: () =>
                  _copyWithDefaultAction(region, generation, defaultCopy),
            );
          }).toList();
          if (selectedUrl != null) {
            items.add(
              ContextMenuButtonItem(
                label: AppLocalizations.of(context).selectionOpenForumLink,
                onPressed: () => unawaited(
                  _open(region, generation, selectedText!, selectedUrl),
                ),
              ),
            );
          }
          return AdaptiveTextSelectionToolbar.buttonItems(
            anchors: region.contextMenuAnchors,
            buttonItems: items,
          );
        },
      );

  void _copyWithDefaultAction(
    SelectableRegionState region,
    int generation,
    VoidCallback? defaultCopy,
  ) {
    if (!_menuCurrent(generation, region)) return;
    defaultCopy?.call();
    if (widget.exitOnCopy && _canInteract) {
      if (region.mounted) {
        region.hideToolbar();
        region.clearSelection();
      }
      widget.onExitRequested?.call();
    }
  }

  Future<void> _copyWithWriter(
    SelectableRegionState region,
    int generation,
  ) async {
    final text = _selectedText;
    final writer = widget.clipboardTextWriter;
    if (!_menuCurrent(generation, region) ||
        text == null ||
        text.isEmpty ||
        writer == null ||
        _pendingCopyGeneration == generation) {
      return;
    }
    _pendingCopyGeneration = generation;
    try {
      await writer.writeText(text);
      if (!_menuCurrent(generation, region)) return;
      if (widget.exitOnCopy && widget.onExitRequested != null) {
        region.hideToolbar();
        region.clearSelection();
        widget.onExitRequested!.call();
        return;
      }
      // Match Flutter's public toolbar behavior without invoking its default
      // Copy callback, which would write to the clipboard a second time.
      switch (defaultTargetPlatform) {
        case TargetPlatform.android:
        case TargetPlatform.fuchsia:
          region.clearSelection();
        case TargetPlatform.iOS:
          region.hideToolbar(false);
        case TargetPlatform.linux:
        case TargetPlatform.macOS:
        case TargetPlatform.windows:
          region.hideToolbar();
      }
    } on Object {
      // Keep the selection and menu available for an explicit retry. Failed
      // writes never produce self-copy evidence in the injected adapter.
    } finally {
      if (_pendingCopyGeneration == generation) _pendingCopyGeneration = null;
    }
  }

  Future<void> _open(
    SelectableRegionState region,
    int generation,
    String selectedText,
    String url,
  ) async {
    if (!widget.hasOpenForumLink ||
        !_menuCurrent(generation, region) ||
        _selectedText != selectedText ||
        widget.resolveForumLink?.call(selectedText) != url) {
      return;
    }
    await widget.onOpenCommittedLink(url, () {
      if (region.mounted) {
        region.hideToolbar();
        region.clearSelection();
      }
    });
  }

  void _handleTapOutsideDown(PointerDownEvent event) {
    _outsideDownPointer = event.pointer;
    _outsideDownPosition = event.position;
  }

  void _handleTapOutsideUp(PointerUpEvent event) {
    final downPointer = _outsideDownPointer;
    final downPosition = _outsideDownPosition;
    _outsideDownPointer = null;
    _outsideDownPosition = null;
    if (downPointer != event.pointer || downPosition == null) return;
    if ((event.position - downPosition).distance > kTouchSlop) return;
    if (!_canInteract) return;
    final areaState = _selectionAreaKey.currentState;
    if (areaState != null && areaState.mounted) {
      final region = areaState.selectableRegion;
      if (region.mounted) {
        region.hideToolbar();
        region.clearSelection();
      }
    }
    widget.onExitRequested?.call();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final selectionSurface = SelectionArea(
      key: _selectionAreaKey,
      focusNode: _focusNode,
      onSelectionChanged: _textChanged,
      contextMenuBuilder: _usesCustomToolbar
          ? _buildToolbar
          : (context, region) => AdaptiveTextSelectionToolbar.selectableRegion(
              selectableRegionState: region,
            ),
      child: SelectionContainer(
        delegate: _selectionDelegate,
        child: widget.child,
      ),
    );

    Widget result = widget.showActiveHighlight
        ? DecoratedBox(
            key: const Key('forum-inline-selection-highlight'),
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              color: colorScheme.primary.withValues(alpha: 0.05),
              borderRadius: widget.highlightBorderRadius,
              border: Border.all(
                color: colorScheme.primary.withValues(alpha: 0.35),
                width: 1.5,
              ),
            ),
            child: selectionSurface,
          )
        : selectionSurface;

    if (widget.exitOnTapOutside && widget.onExitRequested != null) {
      result = TapRegion(
        groupId: SelectableRegion,
        onTapOutside: _handleTapOutsideDown,
        onTapUpOutside: _handleTapOutsideUp,
        child: result,
      );
    }

    return result;
  }
}

/// Tracks selection range changes and supports one-shot word selection when
/// [SelectableRegionState.selectAll] is invoked programmatically on entry.
final class _InlineSelectionDelegate extends StaticSelectionContainerDelegate {
  _InlineSelectionDelegate({
    required this.onSelectionChanged,
    required this.onSelectablesChanged,
  });

  final VoidCallback onSelectionChanged;
  final VoidCallback onSelectablesChanged;

  SelectionGeometry? _initialSelectionGeometry;
  Offset? _pendingInitialWordOffset;

  void armInitialWordSelection(Offset globalPosition) {
    _pendingInitialWordOffset = globalPosition;
  }

  void clearInitialWordSelection() {
    _pendingInitialWordOffset = null;
  }

  @override
  void didChangeSelectables() {
    super.didChangeSelectables();
    onSelectablesChanged();
  }

  @override
  SelectionResult handleSelectAll(SelectAllSelectionEvent event) {
    final initialOffset = _pendingInitialWordOffset;
    if (initialOffset == null) {
      return super.handleSelectAll(event);
    }
    _pendingInitialWordOffset = null;
    return handleSelectWord(
      SelectWordSelectionEvent(globalPosition: initialOffset),
    );
  }

  @override
  void notifyListeners() {
    super.notifyListeners();
    // Skip initial notification if selection is not valid.
    if (_initialSelectionGeometry == null && !value.hasSelection) {
      _initialSelectionGeometry = value;
      return;
    }
    onSelectionChanged();
  }

  @override
  void dispose() {
    _pendingInitialWordOffset = null;
    _initialSelectionGeometry = null;
    super.dispose();
  }
}
