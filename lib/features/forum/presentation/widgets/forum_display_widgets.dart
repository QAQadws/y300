import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:y300/core/network/yamibo_forum_transport_providers.dart';
import 'package:y300/features/cache/data/providers/image_cache_providers.dart';
import 'package:y300/features/cache/domain/models/forum_image_dimensions.dart';
import 'package:y300/features/cache/domain/models/image_cache_models.dart';
import 'package:y300/features/cache/presentation/widgets/cached_library_image.dart';
import 'package:yamibo_forum_client/yamibo_forum_client_contracts.dart';
import 'package:y300/features/forum/domain/services/forum_chrome_image_adapter.dart';
import 'package:y300/features/forum/presentation/forum_display_content_projection.dart';
import 'package:y300/features/forum/presentation/forum_display_state.dart';
import 'package:y300/features/forum/presentation/forum_text_resolver.dart';
import 'package:y300/features/forum/presentation/widgets/forum_display_theme.dart';
import 'package:y300/shared/widgets/forum_cached_avatar.dart';
import 'package:y300/shared/widgets/forum_media_loading_style.dart';
import 'package:y300/shared/widgets/forum_native_surface.dart';
import 'package:y300/shared/widgets/forum_pull_to_refresh.dart';
import 'package:y300/shared/widgets/forum_thread_badges.dart';
import 'package:y300/shared/widgets/native_pagination_bar.dart';
import 'package:y300/l10n/app_localizations.dart';

part 'forum_display_filter_widgets.dart';
part 'forum_display_section_widgets.dart';
part 'forum_display_thread_card_widgets.dart';

class ForumDisplayContent extends StatefulWidget {
  const ForumDisplayContent({
    super.key,
    required this.projection,
    required this.scrollController,
    required this.filterAnchorKey,
    required this.headImageKey,
    required this.onLoadMore,
    required this.onLoadPrevious,
    required this.onSelectPage,
    required this.onOpenFilter,
    required this.onOpenThreadTag,
    required this.onOpenThread,
    required this.onOpenTopEntry,
    required this.onOpenSubForum,
  });

  final ForumDisplayContentProjection projection;
  final ScrollController scrollController;
  final GlobalKey filterAnchorKey;
  final GlobalKey headImageKey;
  final VoidCallback onLoadMore;
  final VoidCallback onLoadPrevious;
  final ValueChanged<int> onSelectPage;
  final ValueChanged<ForumDisplayFilterItem> onOpenFilter;
  final ValueChanged<ForumThreadSummary> onOpenThreadTag;
  final ValueChanged<ForumThreadSummary> onOpenThread;
  final ValueChanged<ForumDisplayTopEntry> onOpenTopEntry;
  final ValueChanged<ForumDisplaySubForum> onOpenSubForum;

  @override
  State<ForumDisplayContent> createState() => _ForumDisplayContentState();
}

class _ForumDisplayContentState extends State<ForumDisplayContent> {
  bool _topEntriesExpanded = false;

  @override
  void didUpdateWidget(covariant ForumDisplayContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_topEntrySignature(oldWidget.projection.sourceState.topEntries) !=
        _topEntrySignature(widget.projection.sourceState.topEntries)) {
      _topEntriesExpanded = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = ForumDisplayThemePalette.resolve(Theme.of(context));
    final state = widget.projection.sourceState;
    final displayPrimaryFilters = _displayFilters(
      widget.projection.primaryFilters,
    );
    final displayTypeFilters = _displayFilters(widget.projection.typeFilters);
    final displaySubForums = _displaySubForums(widget.projection.subForums);
    final displayTopEntries = _displayTopEntries(widget.projection.topEntries);
    final displayThreads = _displayThreads(widget.projection.threads);
    return ColoredBox(
      color: palette.background,
      child: CustomScrollView(
        key: const Key('forum-display-list'),
        controller: widget.scrollController,
        physics: ForumPullToRefresh.scrollPhysics,
        slivers: [
          if (state.headImageUrl?.trim().isNotEmpty == true)
            SliverToBoxAdapter(
              child: _ForumHeadImage(
                key: widget.headImageKey,
                fid: state.fid,
                url: state.headImageUrl!.trim(),
                label: widget.projection.displayTitle,
                palette: palette,
                initialDimensions: state.headImageDimensions,
              ),
            ),
          if (displayPrimaryFilters.isNotEmpty || displayTypeFilters.isNotEmpty)
            SliverPersistentHeader(
              pinned: true,
              delegate: _ForumDisplayFilterHeaderDelegate(
                anchorKey: widget.filterAnchorKey,
                primaryItems: displayPrimaryFilters,
                typeItems: displayTypeFilters,
                onSelected: (item) => widget.onOpenFilter(
                  _sourceFilter(item, [
                    ...widget.projection.primaryFilters,
                    ...widget.projection.typeFilters,
                  ]),
                ),
                palette: palette,
              ),
            ),
          if (displaySubForums.isNotEmpty)
            SliverToBoxAdapter(
              child: _SubForumList(
                subForums: displaySubForums,
                onOpenSubForum: (item) => widget.onOpenSubForum(
                  _sourceSubForum(item, widget.projection.subForums),
                ),
                palette: palette,
              ),
            ),
          if (displayTopEntries.isNotEmpty)
            SliverToBoxAdapter(
              child: _TopEntrySection(
                entries: displayTopEntries,
                isExpanded: _topEntriesExpanded,
                onToggle: () {
                  setState(() => _topEntriesExpanded = !_topEntriesExpanded);
                },
                onOpenEntry: (item) => widget.onOpenTopEntry(
                  _sourceTopEntry(item, widget.projection.topEntries),
                ),
                palette: palette,
              ),
            ),
          if (displayThreads.isEmpty)
            SliverToBoxAdapter(child: _EmptyThreadList(palette: palette))
          else
            _ThreadListSection(
              signature: _threadListSignature(state),
              threads: displayThreads,
              onOpenThread: (item) => widget.onOpenThread(
                _sourceThread(item, widget.projection.threads),
              ),
              onOpenThreadTag: (item) => widget.onOpenThreadTag(
                _sourceThread(item, widget.projection.threads),
              ),
              palette: palette,
            ),
          SliverToBoxAdapter(
            child: _LoadMoreSection(
              currentPage: state.currentPage,
              lastPage: state.lastPage,
              canLoadPrevious: state.currentPage > 1,
              hasMore: state.hasMore,
              isLoadingMore: state.isLoadingMore,
              onLoadPrevious: widget.onLoadPrevious,
              onLoadMore: widget.onLoadMore,
              onSelectPage: widget.onSelectPage,
            ),
          ),
        ],
      ),
    );
  }

  String _topEntrySignature(List<ForumDisplayTopEntry> entries) {
    return entries.map((entry) => '${entry.tid}:${entry.url}').join('|');
  }

  String _threadListSignature(ForumDisplayPageState state) {
    final threads = state.threads;
    if (threads.isEmpty) {
      return '${state.currentPage}:empty';
    }
    return [
      state.currentPage,
      threads.length,
      threads.first.tid,
      threads.last.tid,
    ].join(':');
  }

  List<ForumDisplayFilterItem> _displayFilters(
    List<ForumDisplayFilterProjection> items,
  ) {
    return [
      for (final item in items)
        ForumDisplayFilterItem(
          label: item.displayLabel,
          url: item.source.url,
          isSelected: item.source.isSelected,
          typeid: item.source.typeid,
        ),
    ];
  }

  List<ForumDisplaySubForum> _displaySubForums(
    List<ForumDisplaySubForumProjection> items,
  ) {
    return [
      for (final item in items)
        ForumDisplaySubForum(
          fid: item.source.fid,
          title: item.displayTitle,
          url: item.source.url,
          iconUrl: item.source.iconUrl,
        ),
    ];
  }

  List<ForumDisplayTopEntry> _displayTopEntries(
    List<ForumDisplayTopEntryProjection> items,
  ) {
    return [
      for (final item in items)
        ForumDisplayTopEntry(
          title: item.displayTitle,
          url: item.source.url,
          tid: item.source.tid,
          badgeLabel: item.displayBadgeLabel,
          titleColorHex: item.source.titleColorHex,
          isAnnouncement: item.source.isAnnouncement,
        ),
    ];
  }

  List<ForumThreadSummary> _displayThreads(
    List<ForumDisplayThreadProjection> items,
  ) {
    return [
      for (final item in items)
        item.source.copyWith(
          subject: item.displaySubject,
          excerpt: item.displayExcerpt,
          sourceTagName: item.displaySourceTagName,
          badgeLabel: item.displayBadgeLabel,
          badges: item.displayBadges,
          dateline: item.displayDateline,
        ),
    ];
  }

  ForumDisplayFilterItem _sourceFilter(
    ForumDisplayFilterItem displayed,
    List<ForumDisplayFilterProjection> projections,
  ) {
    for (final projection in projections) {
      if (projection.source.url == displayed.url &&
          projection.source.typeid == displayed.typeid) {
        return projection.source;
      }
    }
    return displayed;
  }

  ForumDisplaySubForum _sourceSubForum(
    ForumDisplaySubForum displayed,
    List<ForumDisplaySubForumProjection> projections,
  ) {
    for (final projection in projections) {
      if (projection.source.fid == displayed.fid) {
        return projection.source;
      }
    }
    return displayed;
  }

  ForumDisplayTopEntry _sourceTopEntry(
    ForumDisplayTopEntry displayed,
    List<ForumDisplayTopEntryProjection> projections,
  ) {
    for (final projection in projections) {
      if (projection.source.tid == displayed.tid &&
          projection.source.url == displayed.url) {
        return projection.source;
      }
    }
    return displayed;
  }

  ForumThreadSummary _sourceThread(
    ForumThreadSummary displayed,
    List<ForumDisplayThreadProjection> projections,
  ) {
    for (final projection in projections) {
      if (projection.source.tid == displayed.tid) {
        return projection.source;
      }
    }
    return displayed;
  }
}

class _ForumDisplayFilterHeaderDelegate extends SliverPersistentHeaderDelegate {
  const _ForumDisplayFilterHeaderDelegate({
    required this.anchorKey,
    required this.primaryItems,
    required this.typeItems,
    required this.onSelected,
    required this.palette,
  });

  final GlobalKey anchorKey;
  final List<ForumDisplayFilterItem> primaryItems;
  final List<ForumDisplayFilterItem> typeItems;
  final ValueChanged<ForumDisplayFilterItem> onSelected;
  final ForumDisplayThemePalette palette;

  @override
  double get minExtent => _height;

  @override
  double get maxExtent => _height;

  double get _height => 44;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return _ForumDisplayFilterBand(
      anchorKey: anchorKey,
      primaryItems: primaryItems,
      typeItems: typeItems,
      onSelected: onSelected,
      palette: palette,
      overlapsContent: overlapsContent,
    );
  }

  @override
  bool shouldRebuild(covariant _ForumDisplayFilterHeaderDelegate oldDelegate) {
    return primaryItems != oldDelegate.primaryItems ||
        anchorKey != oldDelegate.anchorKey ||
        typeItems != oldDelegate.typeItems ||
        onSelected != oldDelegate.onSelected ||
        palette != oldDelegate.palette;
  }
}

class _ForumDisplayFilterBand extends StatelessWidget {
  const _ForumDisplayFilterBand({
    required this.anchorKey,
    required this.primaryItems,
    required this.typeItems,
    required this.onSelected,
    required this.palette,
    required this.overlapsContent,
  });

  final GlobalKey anchorKey;
  final List<ForumDisplayFilterItem> primaryItems;
  final List<ForumDisplayFilterItem> typeItems;
  final ValueChanged<ForumDisplayFilterItem> onSelected;
  final ForumDisplayThemePalette palette;
  final bool overlapsContent;

  @override
  Widget build(BuildContext context) {
    return KeyedSubtree(
      key: anchorKey,
      child: ColoredBox(
        key: const Key('forum-display-filter-header'),
        color: palette.background,
        child: SizedBox(
          height: 44,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: palette.outlineSoft.withValues(alpha: 0.72),
                ),
              ),
              boxShadow: overlapsContent
                  ? [
                      BoxShadow(
                        color: palette.stateLayer.withValues(alpha: 0.18),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ]
                  : null,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: SizedBox(
                height: 44,
                child: Row(
                  children: [
                    Expanded(
                      child: _FilterStrip(
                        items: primaryItems,
                        onSelected: onSelected,
                        palette: palette,
                      ),
                    ),
                    if (typeItems.isNotEmpty)
                      _TypeFilterMenu(
                        items: typeItems,
                        onSelected: onSelected,
                        palette: palette,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ForumDisplayGroup extends StatelessWidget {
  const _ForumDisplayGroup({
    required this.palette,
    required this.child,
    this.keyOverride,
    this.shadowAlpha = 0.12,
    this.shadowBlurRadius = 12,
    this.shadowOffset = const Offset(0, 4),
  });

  final ForumDisplayThemePalette palette;
  final Widget child;
  final Key? keyOverride;
  final double shadowAlpha;
  final double shadowBlurRadius;
  final Offset shadowOffset;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(12);
    final content = DecoratedBox(
      key: keyOverride,
      decoration: BoxDecoration(
        color: palette.surfaceContainer,
        borderRadius: radius,
        border: Border.all(color: palette.outlineSoft),
        boxShadow: [
          BoxShadow(
            color: palette.stateLayer.withValues(alpha: shadowAlpha),
            blurRadius: shadowBlurRadius,
            offset: shadowOffset,
          ),
        ],
      ),
      child: ClipRRect(borderRadius: radius, child: child),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
      child: content,
    );
  }
}

class _SoftDivider extends StatelessWidget {
  const _SoftDivider({required this.palette});

  final ForumDisplayThemePalette palette;

  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 1,
      thickness: 1,
      indent: 12,
      endIndent: 12,
      color: palette.outlineSoft,
    );
  }
}

class ForumDisplayInitialLoading extends StatefulWidget {
  const ForumDisplayInitialLoading({super.key});

  @override
  State<ForumDisplayInitialLoading> createState() =>
      _ForumDisplayInitialLoadingState();
}

class _ForumDisplayInitialLoadingState
    extends State<ForumDisplayInitialLoading> {
  late final Timer _indicatorTimer;
  bool _showIndicator = false;

  @override
  void initState() {
    super.initState();
    // Fast cache/network results should not flash a spinner during navigation.
    // Only delay the indicator: requests and ready content remain immediate.
    _indicatorTimer = Timer(const Duration(milliseconds: 150), () {
      setState(() => _showIndicator = true);
    });
  }

  @override
  void dispose() {
    _indicatorTimer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = ForumDisplayThemePalette.resolve(Theme.of(context));
    return ColoredBox(
      color: palette.background,
      child: Center(
        child: _showIndicator ? const CircularProgressIndicator() : null,
      ),
    );
  }
}

class ForumDisplayErrorView extends StatelessWidget {
  const ForumDisplayErrorView({
    super.key,
    this.failure,
    this.legacyDetail,
    required this.onRetry,
  });

  final ForumDisplayFailure? failure;
  final String? legacyDetail;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = ForumDisplayThemePalette.resolve(Theme.of(context));
    final message = failure == null
        ? ForumTextResolver.legacyDisplayFailure(l10n, legacyDetail)
        : ForumTextResolver.displayFailure(l10n, failure!);
    return ColoredBox(
      color: palette.background,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                message,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: palette.title),
              ),
              const SizedBox(height: 12),
              FilledButton(
                key: const Key('forum-display-retry-button'),
                onPressed: onRetry,
                child: Text(l10n.commonRetry),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
