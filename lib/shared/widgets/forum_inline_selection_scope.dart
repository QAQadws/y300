import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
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
    this.exitOnSelectionCleared = true,
    this.autoSelectOnActivate = true,
    this.keepAliveWhenActive = true,
    this.onExitRequested,
    required this.child,
  }) : assert((resolveForumLink == null) == (onOpenForumLink == null));

  final bool active;

  /// Optional caller-supplied token representing one activation attempt.
  /// Changing this value while [active] remains true re-arms
  /// [initialSelectionPosition] and retires prior action leases.
  final Object? selectionSession;

  /// Global pointer position from the triggering long press. When non-null,
  /// the scope selects the short paragraph (or visual line for long paragraphs,
  /// falling back to the word) under this point and opens the selection toolbar
  /// automatically once child selectables register.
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

  /// Invokes [onExitRequested] once an established selection is cleared (for
  /// example, tapping empty space inside the active text) and no pointers are
  /// down, or if activation cannot establish any selectable text.
  final bool exitOnSelectionCleared;

  /// Automatically selects the short paragraph (or visual line for long
  /// paragraphs) under [initialSelectionPosition] (clamped to the scope's
  /// bounds, or the first block when null) upon activation so native selection
  /// handles and the toolbar appear immediately.
  final bool autoSelectOnActivate;

  /// Keeps the enclosing sliver item alive only while [active] is true so
  /// dragging selection handles across a long post does not recycle the scope.
  final bool keepAliveWhenActive;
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
        if (_awaitingExitForOpen) {
          // Only exempt the immediately scheduled rebuild from retiring the
          // committed open lease; a later manual deactivation must still
          // advance `_actionGeneration`.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _awaitingExitForOpen) {
              _awaitingExitForOpen = false;
            }
          });
        }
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
      exitOnSelectionCleared: widget.exitOnSelectionCleared,
      autoSelectOnActivate: widget.autoSelectOnActivate,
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
    required this.exitOnSelectionCleared,
    required this.autoSelectOnActivate,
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
  final bool exitOnSelectionCleared;
  final bool autoSelectOnActivate;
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
  bool _needsAutoSelect = false;
  bool _replaceExistingOnInitial = false;
  int _initialSelectionToken = 0;
  bool _initialSelectionScheduled = false;
  bool _hasEstablishedSelection = false;
  bool _suppressClearedExit = false;
  bool _emptyExitScheduled = false;
  final Set<int> _downPointers = <int>{};

  int? _outsideDownPointer;
  Offset? _outsideDownPosition;

  bool get _canInteract => mounted && widget.canInteract();
  bool get _hasSelection {
    if (_selectedText?.isNotEmpty ?? false) return true;
    final range = _selectedRange;
    // Tapping inside a SelectableRegion collapses the selection to a zero-width
    // range (startOffset == endOffset) rather than clearing it to null; treat a
    // collapsed range as empty so tapping inside exits inline selection cleanly.
    return range != null && range.startOffset != range.endOffset;
  }

  @override
  void initState() {
    super.initState();
    GestureBinding.instance.pointerRouter.addGlobalRoute(
      _handleGlobalPointerEvent,
    );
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
    GestureBinding.instance.pointerRouter.removeGlobalRoute(
      _handleGlobalPointerEvent,
    );
    _downPointers.clear();
    _pendingInitialPosition = null;
    _needsAutoSelect = false;
    _initialSelectionToken++;
    _selectionDelegate.dispose();
    _toolbarRevision.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _handleGlobalPointerEvent(PointerEvent event) {
    if (event is PointerDownEvent) {
      _downPointers.add(event.pointer);
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _downPointers.remove(event.pointer);
      if (_downPointers.isEmpty &&
          _hasEstablishedSelection &&
          !_hasSelection &&
          !_suppressClearedExit &&
          widget.exitOnSelectionCleared &&
          widget.onExitRequested != null) {
        _scheduleExitIfStillEmpty();
      }
    }
  }

  void _armInitialSelection(
    Offset? globalPosition, {
    bool replaceExisting = false,
  }) {
    _initialSelectionToken++;
    _initialSelectionScheduled = false;
    _pendingInitialPosition = globalPosition;
    _needsAutoSelect = widget.autoSelectOnActivate || globalPosition != null;
    _replaceExistingOnInitial = replaceExisting;
    _hasEstablishedSelection = false;
    _suppressClearedExit = false;
    if (!_needsAutoSelect) return;
    if (_selectionDelegate.selectables.isNotEmpty) {
      _scheduleInitialSelectionIfReady();
    } else {
      _scheduleNoSelectablesFallback(_initialSelectionToken);
    }
  }

  void _scheduleNoSelectablesFallback(int token) {
    if (!widget.exitOnSelectionCleared || widget.onExitRequested == null) {
      return;
    }
    // Give nested SelectionContainers two post-frame flushes to register child
    // RichText selectables before concluding the scope has no selectable text.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          token != _initialSelectionToken ||
          !_needsAutoSelect ||
          _selectionDelegate.selectables.isNotEmpty) {
        return;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            token != _initialSelectionToken ||
            !_needsAutoSelect ||
            _selectionDelegate.selectables.isNotEmpty ||
            !_canInteract) {
          return;
        }
        _needsAutoSelect = false;
        _suppressClearedExit = true;
        widget.onExitRequested?.call();
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _handleSelectablesChanged() {
    if (_selectionDelegate.selectables.isEmpty) return;
    // Nested SelectionContainers flush via chained microtasks after
    // postFrameCallbacks, at which point SelectableRegion's outer delegate
    // schedules its own addPostFrameCallback during SchedulerPhase.idle without
    // requesting a frame. Schedule a visual update so the outer delegate always
    // flushes promptly, even when no animations are running.
    WidgetsBinding.instance.ensureVisualUpdate();
    if (!_needsAutoSelect) return;
    _scheduleInitialSelectionIfReady();
  }

  void _scheduleInitialSelectionIfReady() {
    if (!_needsAutoSelect ||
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
    if (!_needsAutoSelect ||
        token != _initialSelectionToken ||
        !_canInteract ||
        _selectionDelegate.selectables.isEmpty) {
      return;
    }
    _pendingInitialPosition = null;
    _needsAutoSelect = false;
    _replaceExistingOnInitial = false;
    if (!replaceExisting && _hasSelection) {
      _hasEstablishedSelection = true;
      return;
    }
    Offset? targetGlobal = position;
    final renderBox = context.findRenderObject();
    if (renderBox is RenderBox &&
        renderBox.attached &&
        renderBox.hasSize &&
        !renderBox.size.isEmpty) {
      final insetX = math.min(4.0, renderBox.size.width / 2);
      final insetY = math.min(4.0, renderBox.size.height / 2);
      if (position != null) {
        final local = renderBox.globalToLocal(position);
        // Clamp coordinates that originated from a card header or margin to
        // the nearest interior point so activation always selects a visible
        // word rather than leaving an invisible empty selection state.
        final clampedLocal = Offset(
          local.dx.clamp(insetX, renderBox.size.width - insetX),
          local.dy.clamp(insetY, renderBox.size.height - insetY),
        );
        targetGlobal = renderBox.localToGlobal(clampedLocal);
      } else {
        targetGlobal = renderBox.localToGlobal(
          Offset(
            math.min(8.0, renderBox.size.width / 2),
            math.min(8.0, renderBox.size.height / 2),
          ),
        );
      }
    }
    if (targetGlobal == null) return;
    final areaState = _selectionAreaKey.currentState;
    if (areaState == null || !areaState.mounted) return;
    final region = areaState.selectableRegion;
    if (!region.mounted) return;
    _focusNode.requestFocus();
    _selectionDelegate.armInitialSelection(targetGlobal);
    try {
      region.selectAll(SelectionChangedCause.toolbar);
    } finally {
      _selectionDelegate.clearInitialSelection();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || token != _initialSelectionToken || !_canInteract) return;
      if (_hasSelection) {
        _hasEstablishedSelection = true;
      } else if (!_needsAutoSelect &&
          !_suppressClearedExit &&
          widget.exitOnSelectionCleared &&
          widget.onExitRequested != null) {
        _suppressClearedExit = true;
        widget.onExitRequested!.call();
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _scheduleExitIfStillEmpty() {
    if (_emptyExitScheduled ||
        _downPointers.isNotEmpty ||
        _suppressClearedExit ||
        !widget.exitOnSelectionCleared ||
        widget.onExitRequested == null) {
      return;
    }
    _emptyExitScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _emptyExitScheduled = false;
      if (!mounted ||
          !_canInteract ||
          _downPointers.isNotEmpty ||
          _needsAutoSelect ||
          _suppressClearedExit ||
          !_hasEstablishedSelection ||
          _hasSelection) {
        return;
      }
      _suppressClearedExit = true;
      widget.onExitRequested?.call();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _rangeChanged() {
    final range = _selectionDelegate.getSelection();
    if (range == _selectedRange) return;
    _selectedRange = range;
    if (_hasSelection) {
      _hasEstablishedSelection = true;
      _suppressClearedExit = false;
      _needsAutoSelect = false;
      _pendingInitialPosition = null;
    } else if (_hasEstablishedSelection) {
      _scheduleExitIfStillEmpty();
    }
    _invalidateSelection();
  }

  void _textChanged(SelectedContent? content) {
    if (_selectedText == content?.plainText) return;
    _selectedText = content?.plainText;
    if (_hasSelection) {
      _hasEstablishedSelection = true;
      _suppressClearedExit = false;
      _needsAutoSelect = false;
      _pendingInitialPosition = null;
    } else if (_hasEstablishedSelection) {
      _scheduleExitIfStillEmpty();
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
    _suppressClearedExit = true;
    defaultCopy?.call();
    if (widget.exitOnCopy && _canInteract) {
      unawaited(HapticFeedback.selectionClick());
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
        _suppressClearedExit = true;
        unawaited(HapticFeedback.selectionClick());
        region.hideToolbar();
        region.clearSelection();
        widget.onExitRequested!.call();
        return;
      }
      // Match Flutter's public toolbar behavior without invoking its default
      // Copy callback, which would write to the clipboard a second time.
      _suppressClearedExit = true;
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
      _suppressClearedExit = true;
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
    _suppressClearedExit = true;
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
    Widget result = SelectionArea(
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

/// Tracks selection range changes and supports one-shot smart initial selection
/// (whole short paragraph, visual line for long paragraphs, or word fallback)
/// when [SelectableRegionState.selectAll] is invoked programmatically on entry.
final class _InlineSelectionDelegate extends StaticSelectionContainerDelegate {
  _InlineSelectionDelegate({
    required this.onSelectionChanged,
    required this.onSelectablesChanged,
  });

  /// Short sentences/paragraphs up to this length are selected in full on entry
  /// so users can tap Copy immediately; longer paragraphs select the tapped
  /// visual line instead so handles stay visible on screen.
  static const int _maxInitialParagraphChars = 160;

  final VoidCallback onSelectionChanged;
  final VoidCallback onSelectablesChanged;

  SelectionGeometry? _initialSelectionGeometry;
  Offset? _pendingInitialOffset;
  final Set<Selectable> _paragraphSeededSelectables = <Selectable>{};

  void armInitialSelection(Offset globalPosition) {
    _pendingInitialOffset = globalPosition;
  }

  void clearInitialSelection() {
    _pendingInitialOffset = null;
  }

  @override
  void remove(Selectable selectable) {
    _paragraphSeededSelectables.remove(selectable);
    super.remove(selectable);
  }

  @override
  SelectionResult handleClearSelection(ClearSelectionEvent event) {
    _paragraphSeededSelectables.clear();
    return super.handleClearSelection(event);
  }

  @override
  SelectionResult handleSelectWord(SelectWordSelectionEvent event) {
    _paragraphSeededSelectables.clear();
    return super.handleSelectWord(event);
  }

  @override
  SelectionResult handleSelectParagraph(SelectParagraphSelectionEvent event) {
    _paragraphSeededSelectables.clear();
    final result = super.handleSelectParagraph(event);
    _recordParagraphSeededSelectables();
    return result;
  }

  @override
  SelectionResult handleSelectionEdgeUpdate(SelectionEdgeUpdateEvent event) {
    // Flutter's _ScrollableSelectionContainerDelegate (used by nested
    // SingleChildScrollView code blocks) does not override
    // handleSelectParagraph to seed its opposite drag anchor. Seed that anchor
    // from the existing selection geometry before the first edge drag so
    // dragging across a scrollable code block never leaves unselected gaps.
    final isEnd = event.type == SelectionEventType.endEdgeUpdate;
    final oppositeIndex = isEnd
        ? currentSelectionStartIndex
        : currentSelectionEndIndex;
    if (oppositeIndex >= 0 && oppositeIndex < selectables.length) {
      final oppositeChild = selectables[oppositeIndex];
      if (_paragraphSeededSelectables.remove(oppositeChild) &&
          oppositeChild.value.hasSelection) {
        final anchorPoint = isEnd
            ? oppositeChild.value.startSelectionPoint
            : oppositeChild.value.endSelectionPoint;
        if (anchorPoint != null) {
          final localEdge =
              anchorPoint.localPosition +
              Offset(0, -anchorPoint.lineHeight / 2);
          final globalEdge = MatrixUtils.transformPoint(
            oppositeChild.getTransformTo(null),
            localEdge,
          );
          updateLastSelectionEdgeLocation(
            globalSelectionEdgeLocation: globalEdge,
            forEnd: !isEnd,
          );
          oppositeChild.dispatchSelectionEvent(
            isEnd
                ? SelectionEdgeUpdateEvent.forStart(globalPosition: globalEdge)
                : SelectionEdgeUpdateEvent.forEnd(globalPosition: globalEdge),
          );
        }
      }
    }
    return super.handleSelectionEdgeUpdate(event);
  }

  void _recordParagraphSeededSelectables() {
    if (currentSelectionStartIndex == -1 || currentSelectionEndIndex == -1) {
      return;
    }
    final start = math.min(
      currentSelectionStartIndex,
      currentSelectionEndIndex,
    );
    final end = math.max(currentSelectionStartIndex, currentSelectionEndIndex);
    for (var i = start; i <= end && i < selectables.length; i++) {
      _paragraphSeededSelectables.add(selectables[i]);
    }
  }

  @override
  void didChangeSelectables() {
    super.didChangeSelectables();
    onSelectablesChanged();
  }

  @override
  SelectionResult handleSelectAll(SelectAllSelectionEvent event) {
    final initialOffset = _pendingInitialOffset;
    if (initialOffset == null) {
      _paragraphSeededSelectables.clear();
      return super.handleSelectAll(event);
    }
    _pendingInitialOffset = null;
    return _selectInitialContent(initialOffset);
  }

  SelectionResult _selectInitialContent(Offset initialOffset) {
    final paragraphResult = handleSelectParagraph(
      SelectParagraphSelectionEvent(globalPosition: initialOffset),
    );
    var paragraphRaw = getSelectedContent()?.plainText ?? '';
    // ParagraphBoundary includes a trailing newline between lines in a single
    // RichText; pull the end edge back before '\n' so copied text stays clean.
    while (paragraphRaw.length > 1 && paragraphRaw.endsWith('\n')) {
      handleGranularlyExtendSelection(
        const GranularlyExtendSelectionEvent(
          forward: false,
          isEnd: true,
          granularity: TextGranularity.character,
        ),
      );
      final trimmed = getSelectedContent()?.plainText ?? '';
      if (trimmed.length >= paragraphRaw.length) break;
      paragraphRaw = trimmed;
    }
    final paragraphText = paragraphRaw.trim();
    if (paragraphText.isNotEmpty &&
        paragraphText.length <= _maxInitialParagraphChars) {
      return paragraphResult;
    }

    if (paragraphText.length > _maxInitialParagraphChars &&
        currentSelectionStartIndex != -1 &&
        currentSelectionStartIndex == currentSelectionEndIndex) {
      final targetIndex = currentSelectionStartIndex;
      final target = selectables[targetIndex];
      handleClearSelection(const ClearSelectionEvent());
      // Dispatch directly to the target selectable so neither edge-init nor
      // line extension can touch or spill into adjacent paragraphs.
      currentSelectionStartIndex = targetIndex;
      currentSelectionEndIndex = targetIndex;
      dispatchSelectionEventToChild(
        target,
        SelectionEdgeUpdateEvent.forStart(globalPosition: initialOffset),
      );
      dispatchSelectionEventToChild(
        target,
        SelectionEdgeUpdateEvent.forEnd(globalPosition: initialOffset),
      );
      dispatchSelectionEventToChild(
        target,
        const GranularlyExtendSelectionEvent(
          forward: false,
          isEnd: false,
          granularity: TextGranularity.line,
        ),
      );
      dispatchSelectionEventToChild(
        target,
        const GranularlyExtendSelectionEvent(
          forward: true,
          isEnd: true,
          granularity: TextGranularity.line,
        ),
      );
      var lineRaw = getSelectedContent()?.plainText ?? '';
      while (lineRaw.length > 1 && lineRaw.endsWith('\n')) {
        dispatchSelectionEventToChild(
          target,
          const GranularlyExtendSelectionEvent(
            forward: false,
            isEnd: true,
            granularity: TextGranularity.character,
          ),
        );
        final trimmed = getSelectedContent()?.plainText ?? '';
        if (trimmed.length >= lineRaw.length) break;
        lineRaw = trimmed;
      }
      if (lineRaw.trim().isNotEmpty) {
        return SelectionResult.end;
      }
    }

    handleClearSelection(const ClearSelectionEvent());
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
    _paragraphSeededSelectables.clear();
    _pendingInitialOffset = null;
    _initialSelectionGeometry = null;
    super.dispose();
  }
}
