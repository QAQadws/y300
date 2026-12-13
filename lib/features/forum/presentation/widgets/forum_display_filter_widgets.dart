part of 'forum_display_widgets.dart';

class _ForumHeadImage extends ConsumerStatefulWidget {
  const _ForumHeadImage({
    super.key,
    required this.fid,
    required this.url,
    required this.label,
    required this.palette,
    required this.initialDimensions,
  });

  final String fid;
  final String url;
  final String label;
  final ForumDisplayThemePalette palette;
  final ForumImageDimensions? initialDimensions;

  @override
  ConsumerState<_ForumHeadImage> createState() => _ForumHeadImageState();
}

class _ForumHeadImageState extends ConsumerState<_ForumHeadImage> {
  static const double _fallbackHeight = 72;

  ForumImageDimensions? _dimensions;
  bool _resolvedCurrentSource = false;

  @override
  void initState() {
    super.initState();
    _dimensions = _validDimensions(widget.initialDimensions);
  }

  @override
  void didUpdateWidget(covariant _ForumHeadImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final sourceChanged =
        oldWidget.fid != widget.fid || oldWidget.url != widget.url;
    if (sourceChanged) {
      _resolvedCurrentSource = false;
      _dimensions = _validDimensions(widget.initialDimensions);
      return;
    }
    if (!_resolvedCurrentSource &&
        oldWidget.initialDimensions != widget.initialDimensions) {
      _dimensions = _validDimensions(widget.initialDimensions);
    }
  }

  @override
  Widget build(BuildContext context) {
    final spec = const ForumChromeImageAdapter().headImage(
      fid: widget.fid,
      imageUrl: widget.url,
    );
    final request = spec == null
        ? null
        : ref
              .watch(forumImageRequestResolverProvider)
              .resolveCacheRequest(spec);
    final theme = Theme.of(context);
    final placeholder = ColoredBox(
      key: const Key('forum-head-image-placeholder'),
      color: ForumMediaLoadingStyle.placeholderColorFor(
        theme.scaffoldBackgroundColor,
      ),
    );
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : ForumMediaLoadingStyle.fadeInDuration;
    final sourceIdentity = '${widget.fid}\u0000${widget.url}';
    return Semantics(
      image: true,
      label: widget.label,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final availableWidth = constraints.hasBoundedWidth
              ? constraints.maxWidth
              : MediaQuery.sizeOf(context).width;
          final dimensions = _validDimensions(_dimensions);
          final targetHeight = dimensions == null
              ? _fallbackHeight
              : availableWidth / dimensions.aspectRatio;
          return ColoredBox(
            key: const Key('forum-display-head-image'),
            color: widget.palette.panel,
            child: AnimatedSize(
              duration: duration,
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: double.infinity,
                height: targetHeight,
                child: ClipRect(
                  child: CachedLibraryImage(
                    request: request,
                    width: double.infinity,
                    height: targetHeight,
                    decodeDisplaySize: Size(availableWidth, targetHeight),
                    placeholder: placeholder,
                    errorPlaceholder: placeholder,
                    referer: ref.watch(forumImageRefererProvider),
                    fit: BoxFit.fitWidth,
                    fadeInDuration: duration,
                    remoteDisplayPolicy:
                        CachedImageRemoteDisplayPolicy.afterCacheWrite,
                    onImageResolved: (size) =>
                        _handleImageResolved(size, sourceIdentity),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _handleImageResolved(Size size, String sourceIdentity) {
    if (sourceIdentity != '${widget.fid}\u0000${widget.url}') {
      return;
    }
    final dimensions = ForumImageDimensions.fromValues(
      width: size.width,
      height: size.height,
      source: ForumImageDimensionSource.decodedImage,
    );
    if (!mounted || dimensions == null || dimensions == _dimensions) {
      return;
    }
    setState(() {
      _resolvedCurrentSource = true;
      _dimensions = dimensions;
    });
  }

  ForumImageDimensions? _validDimensions(ForumImageDimensions? dimensions) {
    return dimensions?.isValid == true ? dimensions : null;
  }
}

class _FilterStrip extends StatelessWidget {
  const _FilterStrip({
    required this.items,
    required this.onSelected,
    required this.palette,
  });

  final List<ForumDisplayFilterItem> items;
  final ValueChanged<ForumDisplayFilterItem> onSelected;
  final ForumDisplayThemePalette palette;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: items.length,
        separatorBuilder: (context, index) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final item = items[index];
          return _FilterChipButton(
            key: Key('forum-display-filter-${_filterIdentity(item)}'),
            item: item,
            palette: palette,
            onSelected: onSelected,
          );
        },
      ),
    );
  }
}

class _TypeFilterMenu extends StatefulWidget {
  const _TypeFilterMenu({
    required this.items,
    required this.onSelected,
    required this.palette,
  });

  final List<ForumDisplayFilterItem> items;
  final ValueChanged<ForumDisplayFilterItem> onSelected;
  final ForumDisplayThemePalette palette;

  @override
  State<_TypeFilterMenu> createState() => _TypeFilterMenuState();
}

class _TypeFilterMenuState extends State<_TypeFilterMenu> {
  final LayerLink _layerLink = LayerLink();
  bool _isMenuOpen = false;
  OverlayEntry? _overlayEntry;

  void _setMenuOpen(bool value) {
    if (_isMenuOpen == value) {
      return;
    }
    setState(() => _isMenuOpen = value);
  }

  @override
  void dispose() {
    _removeOverlay();
    super.dispose();
  }

  void _toggleMenu() {
    if (_overlayEntry != null) {
      _removeOverlay();
      return;
    }
    _showOverlay();
  }

  void _showOverlay() {
    final overlay = Overlay.of(context);
    final renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.hasSize) {
      return;
    }
    _setMenuOpen(true);
    _overlayEntry = OverlayEntry(
      builder: (context) {
        return _TypeFilterMenuOverlay(
          layerLink: _layerLink,
          anchorSize: renderBox.size,
          items: widget.items,
          selectedItem: _selectedFilterItem(widget.items),
          palette: widget.palette,
          onDismiss: _removeOverlay,
          onSelected: (item) {
            _removeOverlay();
            widget.onSelected(item);
          },
        );
      },
    );
    overlay.insert(_overlayEntry!);
  }

  void _removeOverlay() {
    _overlayEntry?.remove();
    _overlayEntry = null;
    if (mounted) {
      _setMenuOpen(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return CompositedTransformTarget(
      link: _layerLink,
      child: SizedBox(
        width: 40,
        height: 44,
        child: Material(
          key: const Key('forum-display-type-filter-menu'),
          color: Colors.transparent,
          child: InkWell(
            onTap: _toggleMenu,
            customBorder: const CircleBorder(),
            child: Center(
              child: _RotatingArrowIcon(
                isExpanded: _isMenuOpen,
                color: widget.palette.softText,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TypeFilterMenuOverlay extends StatelessWidget {
  const _TypeFilterMenuOverlay({
    required this.layerLink,
    required this.anchorSize,
    required this.items,
    required this.selectedItem,
    required this.palette,
    required this.onDismiss,
    required this.onSelected,
  });

  static const double _width = 112;
  static const double _maxHeight = 320;
  static const double _itemHeight = 44;

  final LayerLink layerLink;
  final Size anchorSize;
  final List<ForumDisplayFilterItem> items;
  final ForumDisplayFilterItem? selectedItem;
  final ForumDisplayThemePalette palette;
  final VoidCallback onDismiss;
  final ValueChanged<ForumDisplayFilterItem> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final menuHeight = (items.length * _itemHeight).clamp(0, _maxHeight);
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: onDismiss,
            child: const SizedBox.expand(),
          ),
        ),
        CompositedTransformFollower(
          link: layerLink,
          showWhenUnlinked: false,
          targetAnchor: Alignment.bottomRight,
          followerAnchor: Alignment.topRight,
          offset: const Offset(0, 4),
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: 1),
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            builder: (context, value, child) {
              return Opacity(
                opacity: value,
                child: Transform.scale(
                  alignment: Alignment.topRight,
                  scaleY: value,
                  child: child,
                ),
              );
            },
            child: Material(
              color: Colors.transparent,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: _width,
                  maxWidth: _width,
                  maxHeight: _maxHeight,
                ),
                child: DecoratedBox(
                  key: const Key('forum-display-type-filter-panel'),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surface,
                    borderRadius: BorderRadius.circular(8),
                    boxShadow: [
                      BoxShadow(
                        color: palette.stateLayer.withValues(alpha: 0.12),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: _width,
                      height: menuHeight.toDouble(),
                      child: ListView.builder(
                        padding: EdgeInsets.zero,
                        itemExtent: _itemHeight,
                        itemCount: items.length,
                        itemBuilder: (context, index) {
                          final item = items[index];
                          final isSelected = item == selectedItem;
                          return InkWell(
                            key: Key(
                              'forum-display-type-filter-'
                              '${_filterIdentity(item)}',
                            ),
                            onTap: isSelected ? null : () => onSelected(item),
                            child: Center(
                              child: Text(
                                item.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: isSelected
                                      ? palette.selectedForeground
                                      : palette.title,
                                  fontWeight: isSelected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _RotatingArrowIcon extends StatelessWidget {
  const _RotatingArrowIcon({required this.isExpanded, required this.color});

  final bool isExpanded;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: isExpanded ? 0.5 : 0),
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      builder: (context, turns, child) {
        return RotationTransition(
          turns: AlwaysStoppedAnimation<double>(turns),
          child: child,
        );
      },
      child: Icon(Icons.keyboard_arrow_down, color: color, size: 20),
    );
  }
}

class _FilterChipButton extends StatelessWidget {
  const _FilterChipButton({
    super.key,
    required this.item,
    required this.palette,
    required this.onSelected,
  });

  final ForumDisplayFilterItem item;
  final ForumDisplayThemePalette palette;
  final ValueChanged<ForumDisplayFilterItem> onSelected;

  @override
  Widget build(BuildContext context) {
    final isSelected = item.isSelected;
    final radius = BorderRadius.circular(12);
    final indicatorColor = isSelected
        ? palette.selectedForeground
        : Colors.transparent;
    return Material(
      color: Colors.transparent,
      borderRadius: radius,
      child: InkWell(
        borderRadius: radius,
        overlayColor: WidgetStatePropertyAll<Color>(palette.stateLayer),
        onTap: isSelected ? null : () => onSelected(item),
        child: SizedBox(
          height: 44,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Center(
                  child: Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: isSelected
                          ? palette.selectedForeground
                          : palette.softText,
                      fontWeight: isSelected
                          ? FontWeight.w800
                          : FontWeight.w400,
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    curve: Curves.easeOutCubic,
                    width: isSelected ? 18 : 0,
                    height: 3,
                    decoration: BoxDecoration(
                      color: indicatorColor,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

ForumDisplayFilterItem? _selectedFilterItem(
  List<ForumDisplayFilterItem> items,
) {
  for (final item in items) {
    if (item.isSelected) {
      return item;
    }
  }
  return null;
}
