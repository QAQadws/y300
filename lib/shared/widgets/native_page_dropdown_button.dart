import 'dart:math' as math;

import 'package:flutter/material.dart';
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
    final canOpenMenu = widget.enabled && !widget.isLoading && _pageCount > 1;

    return SizedBox(
      key: widget.buttonKey,
      height: 34,
      child: TextButton(
        key: _anchorKey,
        onPressed: canOpenMenu ? _showPageMenu : null,
        style: widget.style,
        child: widget.isLoading
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(widget.label),
                  const SizedBox(width: 6),
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 1.8),
                  ),
                ],
              )
            : Text(widget.label),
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
    final menuWidth = math.max(120.0, anchor.size.width);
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
    final spaceBelow = math.max(
      0.0,
      overlay.size.height - anchorRect.bottom - 8.0,
    );
    final spaceAbove = math.max(0.0, anchorRect.top - 8.0);
    final maxMenuHeight = math.max(
      _NativePageListPopupEntry.itemExtent + menuChromePadding,
      overlay.size.height - 16.0,
    );
    final maxListHeight = math.max(
      _NativePageListPopupEntry.itemExtent,
      maxMenuHeight - menuChromePadding,
    );
    final viewportHeight = math.min(preferredListHeight, maxListHeight);
    final estimatedMenuHeight = viewportHeight + menuChromePadding;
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
        maxHeight: maxMenuHeight,
      ),
      items: [
        _NativePageListPopupEntry(
          key: Key('${widget.menuKeyPrefix}-page-menu'),
          menuKeyPrefix: widget.menuKeyPrefix,
          currentPage: currentPage,
          pageCount: pageCount,
          width: menuWidth,
          viewportHeight: viewportHeight,
        ),
      ],
    );

    if (!mounted ||
        selected == null ||
        !widget.enabled ||
        widget.isLoading ||
        selected < 1 ||
        selected > _pageCount ||
        selected == _currentPage) {
      return;
    }
    widget.onSelected(selected);
  }
}

class _NativePageListPopupEntry extends PopupMenuEntry<int> {
  const _NativePageListPopupEntry({
    super.key,
    required this.menuKeyPrefix,
    required this.currentPage,
    required this.pageCount,
    required this.width,
    required this.viewportHeight,
  });

  static const int maxVisibleItems = 8;
  static const double itemExtent = 44;
  static const double maximumHeight = itemExtent * maxVisibleItems;

  final String menuKeyPrefix;
  final int currentPage;
  final int pageCount;
  final double width;
  final double viewportHeight;

  @override
  double get height => viewportHeight;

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
        (widget.viewportHeight - _NativePageListPopupEntry.itemExtent) / 2;
    final maxOffset = math.max(
      0.0,
      widget.pageCount * _NativePageListPopupEntry.itemExtent -
          widget.viewportHeight,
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
    final colorScheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    return SizedBox(
      width: widget.width,
      height: widget.viewportHeight,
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
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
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
    );
  }
}
