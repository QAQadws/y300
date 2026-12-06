import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:y300/app/theme/app_theme_tokens.dart';
import 'package:y300/l10n/app_localizations.dart';

/// A lazy, anchored page picker for native forum pagination surfaces.
///
/// Only visible rows are built, so threads and forums with many pages do not
/// pay the cost of materializing every menu item when the picker opens.
class NativePageDropdownButton extends StatefulWidget {
  const NativePageDropdownButton({
    super.key,
    required this.buttonKey,
    required this.menuKeyPrefix,
    required this.currentPage,
    required this.lastPage,
    required this.hasMore,
    required this.enabled,
    required this.label,
    required this.style,
    required this.onSelected,
    this.isLoading = false,
  });

  final Key buttonKey;
  final String menuKeyPrefix;
  final int currentPage;
  final int? lastPage;
  final bool hasMore;
  final bool enabled;
  final String label;
  final ButtonStyle? style;
  final ValueChanged<int> onSelected;
  final bool isLoading;

  @override
  State<NativePageDropdownButton> createState() =>
      _NativePageDropdownButtonState();
}

class _NativePageDropdownButtonState extends State<NativePageDropdownButton> {
  static const int _jumpToPageSentinel = -1;

  final GlobalKey _anchorKey = GlobalKey();

  int get _currentPage => math.max(1, widget.currentPage);

  int? get _knownLastPage {
    final last = widget.lastPage;
    return last != null && last > 0 ? last : null;
  }

  int get _pageCount {
    final knownLastPage = _knownLastPage;
    return knownLastPage != null
        ? math.max(_currentPage, knownLastPage)
        : _currentPage + (widget.hasMore ? 1 : 0);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final currentPage = _currentPage;
    final knownLastPage = _knownLastPage;
    final hasMultiplePages = _pageCount > 1;
    final canOpenMenu = widget.enabled && !widget.isLoading && hasMultiplePages;
    final semanticsLabel = knownLastPage != null && knownLastPage > 1
        ? l10n.commonPageOf(currentPage, knownLastPage)
        : widget.label;

    return Semantics(
      label: semanticsLabel,
      child: SizedBox(
        key: widget.buttonKey,
        height: 34,
        child: TextButton(
          key: _anchorKey,
          onPressed: canOpenMenu ? _showPageMenu : null,
          style: widget.style,
          child: Builder(
            builder: (buttonContext) {
              final textStyle = DefaultTextStyle.of(buttonContext).style;
              return ExcludeSemantics(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(widget.label),
                    if (knownLastPage != null && knownLastPage > 1)
                      Text(
                        ' / $knownLastPage',
                        style: TextStyle(
                          fontWeight: FontWeight.w500,
                          color: textStyle.color?.withValues(alpha: 0.72),
                        ),
                      ),
                    if (widget.isLoading) ...[
                      const SizedBox(width: 6),
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 1.8),
                      ),
                    ] else if (hasMultiplePages) ...[
                      const SizedBox(width: 2),
                      const Icon(Icons.arrow_drop_down, size: 16),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _showPageMenu() async {
    final anchor = _anchorKey.currentContext?.findRenderObject() as RenderBox?;
    final overlay =
        Navigator.of(context).overlay?.context.findRenderObject() as RenderBox?;
    if (anchor == null || overlay == null || !anchor.hasSize) {
      return;
    }

    final currentPage = _currentPage;
    final pageCount = _pageCount;
    if (pageCount <= 1) {
      return;
    }

    final anchorTopLeft = anchor.localToGlobal(Offset.zero, ancestor: overlay);
    final anchorBottomRight = anchor.localToGlobal(
      anchor.size.bottomRight(Offset.zero),
      ancestor: overlay,
    );
    final anchorRect = Rect.fromPoints(anchorTopLeft, anchorBottomRight);
    final showJumpAction =
        pageCount > _NativePageListPopupEntry.maxVisibleItems;
    final menuWidth = math.max(132.0, anchor.size.width);
    const horizontalMargin = 8.0;
    const verticalGap = 4.0;
    const menuChromePadding = 16.0;
    final menuLeft = (anchorRect.center.dx - menuWidth / 2)
        .clamp(
          horizontalMargin,
          math.max(
            horizontalMargin,
            overlay.size.width - menuWidth - horizontalMargin,
          ),
        )
        .toDouble();
    final preferredListHeight = math.min(
      _NativePageListPopupEntry.itemExtent * pageCount,
      _NativePageListPopupEntry.maximumHeight,
    );
    final jumpHeight = showJumpAction
        ? _NativePageListPopupEntry.jumpActionHeight
        : 0.0;
    final spaceBelow = math.max(
      0.0,
      overlay.size.height - anchorRect.bottom - 8.0,
    );
    final spaceAbove = math.max(0.0, anchorRect.top - 8.0);
    final maxMenuHeight = math.max(
      _NativePageListPopupEntry.itemExtent + jumpHeight + menuChromePadding,
      overlay.size.height - 16.0,
    );
    final maxListHeight = math.max(
      _NativePageListPopupEntry.itemExtent,
      maxMenuHeight - jumpHeight - menuChromePadding,
    );
    final listViewportHeight = math.min(preferredListHeight, maxListHeight);
    final estimatedMenuHeight =
        listViewportHeight + jumpHeight + menuChromePadding;
    final openUpward =
        spaceBelow < estimatedMenuHeight && spaceAbove > spaceBelow;
    final menuTop = openUpward
        ? math.max(8.0, anchorRect.top - estimatedMenuHeight - verticalGap)
        : anchorRect.bottom + verticalGap;

    final selected = await showMenu<int>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(menuLeft, menuTop, menuWidth, 0),
        Offset.zero & overlay.size,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadiusTokens.standard),
      ),
      constraints: BoxConstraints(
        minWidth: menuWidth,
        maxWidth: menuWidth,
        maxHeight: math.max(
          _NativePageListPopupEntry.itemExtent + menuChromePadding,
          overlay.size.height - 16.0,
        ),
      ),
      items: [
        _NativePageListPopupEntry(
          key: Key('${widget.menuKeyPrefix}-page-menu'),
          menuKeyPrefix: widget.menuKeyPrefix,
          currentPage: currentPage,
          pageCount: pageCount,
          width: menuWidth,
          listViewportHeight: listViewportHeight,
          showJumpAction: showJumpAction,
          jumpActionSentinel: _jumpToPageSentinel,
        ),
      ],
    );

    if (!mounted || selected == null || !widget.enabled || widget.isLoading) {
      return;
    }
    if (selected == _jumpToPageSentinel) {
      final latestPageCount = _pageCount;
      if (latestPageCount <= 1) {
        return;
      }
      final jumped = await _showJumpPageDialog(
        currentPage: _currentPage,
        pageCount: latestPageCount,
      );
      if (!mounted ||
          jumped == null ||
          !widget.enabled ||
          widget.isLoading ||
          jumped < 1 ||
          jumped > _pageCount ||
          jumped == _currentPage) {
        return;
      }
      widget.onSelected(jumped);
      return;
    }
    if (selected < 1 || selected > _pageCount || selected == _currentPage) {
      return;
    }
    widget.onSelected(selected);
  }

  Future<int?> _showJumpPageDialog({
    required int currentPage,
    required int pageCount,
  }) {
    return showDialog<int>(
      context: context,
      builder: (_) => _JumpPageDialog(
        menuKeyPrefix: widget.menuKeyPrefix,
        currentPage: currentPage,
        pageCount: pageCount,
      ),
    );
  }
}

class _JumpPageDialog extends StatefulWidget {
  const _JumpPageDialog({
    required this.menuKeyPrefix,
    required this.currentPage,
    required this.pageCount,
  });

  final String menuKeyPrefix;
  final int currentPage;
  final int pageCount;

  @override
  State<_JumpPageDialog> createState() => _JumpPageDialogState();
}

class _JumpPageDialogState extends State<_JumpPageDialog> {
  late final TextEditingController _controller = () {
    final initial = '${widget.currentPage}';
    return TextEditingController.fromValue(
      TextEditingValue(
        text: initial,
        selection: TextSelection(baseOffset: 0, extentOffset: initial.length),
      ),
    );
  }();
  String? _errorText;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final l10n = AppLocalizations.of(context);
    final parsed = int.tryParse(_controller.text.trim());
    if (parsed == null || parsed < 1 || parsed > widget.pageCount) {
      setState(() {
        _errorText = l10n.commonJumpToPageInvalid(widget.pageCount);
      });
      return;
    }
    Navigator.of(context).pop(parsed);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: Key('${widget.menuKeyPrefix}-jump-page-dialog'),
      title: Text(l10n.commonJumpToPage),
      content: TextField(
        key: Key('${widget.menuKeyPrefix}-jump-page-input'),
        controller: _controller,
        autofocus: true,
        keyboardType: TextInputType.number,
        textInputAction: TextInputAction.go,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(
          hintText: l10n.commonJumpToPageHint(widget.pageCount),
          errorText: _errorText,
        ),
        onChanged: (_) {
          if (_errorText != null) {
            setState(() => _errorText = null);
          }
        },
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          key: Key('${widget.menuKeyPrefix}-jump-page-confirm'),
          onPressed: _submit,
          child: Text(l10n.commonConfirm),
        ),
      ],
    );
  }
}

class _NativePageListPopupEntry extends PopupMenuEntry<int> {
  const _NativePageListPopupEntry({
    super.key,
    required this.menuKeyPrefix,
    required this.currentPage,
    required this.pageCount,
    required this.width,
    required this.listViewportHeight,
    required this.showJumpAction,
    required this.jumpActionSentinel,
  });

  static const int maxVisibleItems = 8;
  static const double itemExtent = 44;
  static const double maximumHeight = itemExtent * maxVisibleItems;
  static const double jumpActionHeight = 40;

  final String menuKeyPrefix;
  final int currentPage;
  final int pageCount;
  final double width;
  final double listViewportHeight;
  final bool showJumpAction;
  final int jumpActionSentinel;

  @override
  double get height =>
      listViewportHeight + (showJumpAction ? jumpActionHeight : 0);

  @override
  bool represents(int? value) => value == currentPage;

  @override
  State<_NativePageListPopupEntry> createState() =>
      _NativePageListPopupEntryState();
}

class _NativePageListPopupEntryState extends State<_NativePageListPopupEntry> {
  late final ScrollController _scrollController;

  @override
  void initState() {
    super.initState();
    final selectedOffset =
        (widget.currentPage - 1) * _NativePageListPopupEntry.itemExtent;
    final centeredOffset =
        selectedOffset -
        (widget.listViewportHeight - _NativePageListPopupEntry.itemExtent) / 2;
    final maxOffset = math.max(
      0.0,
      widget.pageCount * _NativePageListPopupEntry.itemExtent -
          widget.listViewportHeight,
    );
    _scrollController = ScrollController(
      initialScrollOffset: centeredOffset.clamp(0.0, maxOffset),
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints.tightFor(
        width: widget.width,
        height: widget.height,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.showJumpAction) ...[
            SizedBox(
              height: _NativePageListPopupEntry.jumpActionHeight - 1,
              width: double.infinity,
              child: InkWell(
                key: Key('${widget.menuKeyPrefix}-jump-page-action'),
                onTap: () =>
                    Navigator.of(context).pop(widget.jumpActionSentinel),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.tag, size: 15, color: colorScheme.primary),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          l10n.commonJumpToPage,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colorScheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Divider(
              height: 1,
              thickness: 1,
              color: colorScheme.outlineVariant.withValues(alpha: 0.6),
            ),
          ],
          Expanded(
            child: ListView.builder(
              key: Key('${widget.menuKeyPrefix}-page-list'),
              controller: _scrollController,
              itemExtent: _NativePageListPopupEntry.itemExtent,
              itemCount: widget.pageCount,
              padding: EdgeInsets.zero,
              itemBuilder: (context, index) {
                final page = index + 1;
                final selected = page == widget.currentPage;
                return Semantics(
                  button: true,
                  selected: selected,
                  label: l10n.commonPage(page),
                  child: InkWell(
                    key: Key('${widget.menuKeyPrefix}-page-option-$page'),
                    onTap: () => Navigator.of(context).pop(page),
                    child: ColoredBox(
                      color: selected
                          ? colorScheme.secondaryContainer
                          : Colors.transparent,
                      child: Row(
                        children: [
                          SizedBox(
                            width: 36,
                            child: selected
                                ? Icon(
                                    Icons.check,
                                    size: 18,
                                    color: colorScheme.onSecondaryContainer,
                                  )
                                : null,
                          ),
                          Expanded(
                            child: Text(
                              '$page',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: selected
                                    ? colorScheme.onSecondaryContainer
                                    : colorScheme.onSurface,
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w400,
                              ),
                            ),
                          ),
                          const SizedBox(width: 36),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
