part of 'forum_display_widgets.dart';

class _ThreadListSection extends StatelessWidget {
  const _ThreadListSection({
    required this.signature,
    required this.threads,
    required this.onOpenThread,
    required this.onOpenThreadTag,
    required this.palette,
  });

  final String signature;
  final List<ForumThreadSummary> threads;
  final ValueChanged<ForumThreadSummary> onOpenThread;
  final ValueChanged<ForumThreadSummary> onOpenThreadTag;
  final ForumDisplayThemePalette palette;

  @override
  Widget build(BuildContext context) {
    final indices = <Key, int>{
      for (var index = 0; index < threads.length; index++)
        ValueKey('forum-thread-row-${threads[index].tid}'): index,
    };
    // Keep only the viewport/cache extent alive. Cross-fading whole pages
    // would retain both lists and start offscreen avatar work on page changes.
    return SliverPadding(
      key: ValueKey('forum-thread-list-$signature'),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
      sliver: SliverList.builder(
        key: const Key('forum-thread-list-group'),
        itemCount: threads.length,
        findChildIndexCallback: (key) => indices[key],
        itemBuilder: (context, index) {
          final thread = threads[index];
          // Lazy rows may be recreated when scrolling back. Keep ready cards
          // visible immediately instead of replaying an entrance fade each time.
          return Padding(
            key: ValueKey('forum-thread-row-${thread.tid}'),
            padding: EdgeInsets.only(top: index == 0 ? 0 : 8),
            child: _ThreadCard(
              thread: thread,
              onTap: () => onOpenThread(thread),
              onTapTag: () => onOpenThreadTag(thread),
              palette: palette,
            ),
          );
        },
      ),
    );
  }
}

class _ThreadCard extends StatelessWidget {
  const _ThreadCard({
    required this.thread,
    required this.onTap,
    required this.onTapTag,
    required this.palette,
  });

  final ForumThreadSummary thread;
  final VoidCallback onTap;
  final VoidCallback onTapTag;
  final ForumDisplayThemePalette palette;

  @override
  Widget build(BuildContext context) {
    final badges = thread.effectiveBadges;
    final titleColor = _parseColor(thread.titleColorHex) ?? palette.threadTitle;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        boxShadow: ForumNativeSurfaceShadows.card(palette.stateLayer),
      ),
      child: Material(
        color: palette.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('forum-thread-${thread.tid}'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) => Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Avatar(
                        url: thread.avatarUrl,
                        ownerId: thread.uid.trim().isNotEmpty
                            ? thread.uid
                            : thread.author,
                        threadId: thread.tid,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _ThreadAuthorBlock(
                          thread: thread,
                          palette: palette,
                        ),
                      ),
                      if (badges.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: constraints.maxWidth * 0.45,
                          ),
                          child: ForumThreadBadgeGroup(badges: badges),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  thread.subject,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: titleColor,
                    height: 1.28,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (thread.excerpt.trim().isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    thread.excerpt.trim(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(color: palette.bodyText, height: 1.35),
                  ),
                ],
                const SizedBox(height: 10),
                _ThreadFooter(
                  thread: thread,
                  onTapTag: onTapTag,
                  palette: palette,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ThreadAuthorBlock extends StatelessWidget {
  const _ThreadAuthorBlock({required this.thread, required this.palette});

  final ForumThreadSummary thread;
  final ForumDisplayThemePalette palette;

  @override
  Widget build(BuildContext context) {
    final authorStyle = Theme.of(context).textTheme.bodyMedium?.copyWith(
      color: palette.author,
      fontWeight: FontWeight.w700,
      height: 1.08,
    );
    final dateStyle = Theme.of(context).textTheme.labelSmall?.copyWith(
      color: palette.softText,
      fontWeight: FontWeight.w600,
      height: 1.08,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          thread.author.isNotEmpty
              ? thread.author
              : AppLocalizations.of(context).forumDisplayAnonymous,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: authorStyle,
        ),
        if (thread.dateline.trim().isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(
            thread.dateline.trim(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: dateStyle,
          ),
        ],
      ],
    );
  }
}

class _ThreadFooter extends StatelessWidget {
  const _ThreadFooter({
    required this.thread,
    required this.onTapTag,
    required this.palette,
  });

  final ForumThreadSummary thread;
  final VoidCallback onTapTag;
  final ForumDisplayThemePalette palette;

  @override
  Widget build(BuildContext context) {
    final tagName = _forumTagNameForDisplay(thread.sourceTagName);
    final hasTag = tagName != null;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Row(
            children: [
              _MetricChip(
                icon: Icons.visibility_outlined,
                value: thread.views,
                palette: palette,
              ),
              const SizedBox(width: 6),
              _MetricChip(
                icon: Icons.chat_bubble_outline,
                value: thread.replies,
                palette: palette,
              ),
            ],
          ),
        ),
        if (hasTag) ...[
          const SizedBox(width: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 118),
            child: Align(
              alignment: Alignment.centerRight,
              widthFactor: 1,
              child: _ThreadTagChip(
                thread: thread,
                tagName: tagName,
                onTapTag: onTapTag,
                palette: palette,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _ThreadTagChip extends StatelessWidget {
  const _ThreadTagChip({
    required this.thread,
    required this.tagName,
    required this.onTapTag,
    required this.palette,
  });

  final ForumThreadSummary thread;
  final String tagName;
  final VoidCallback onTapTag;
  final ForumDisplayThemePalette palette;

  @override
  Widget build(BuildContext context) {
    final isClickable = thread.sourceTagUrl?.trim().isNotEmpty == true;
    return InkWell(
      key: Key('forum-thread-tag-${thread.tid}'),
      borderRadius: BorderRadius.circular(8),
      onTap: isClickable ? onTapTag : null,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: palette.surfaceContainerHigh.withValues(alpha: 0.42),
          borderRadius: BorderRadius.circular(8),
          border: isClickable ? null : Border.all(color: palette.outlineSoft),
          boxShadow: isClickable
              ? [
                  BoxShadow(
                    color: palette.stateLayer.withValues(alpha: 0.045),
                    blurRadius: 5,
                    offset: const Offset(0, 1.5),
                  ),
                ]
              : null,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          child: Text(
            tagName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.end,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: palette.tag, fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }
}

/// The hash is a forum-side visual marker, not part of the tag label shown
/// in the native list. Keep this normalization at the presentation boundary
/// so the raw tag value remains available for parsing, snapshots and routing.
String? _forumTagNameForDisplay(String? sourceTagName) {
  final normalized = sourceTagName?.trim();
  if (normalized == null || normalized.isEmpty) {
    return null;
  }
  final displayName = normalized.replaceFirst(RegExp(r'^#+'), '').trim();
  return displayName.isEmpty ? null : displayName;
}

class _Avatar extends StatelessWidget {
  const _Avatar({
    required this.url,
    required this.ownerId,
    required this.threadId,
  });

  final String? url;
  final String ownerId;
  final String threadId;

  @override
  Widget build(BuildContext context) {
    return ForumCachedAvatar(
      key: Key('forum-thread-summary-avatar-$threadId'),
      imageUrl: url?.trim(),
      ownerId: ownerId,
      ownerType: ImageCacheOwnerType.forumDisplay,
      size: 36,
    );
  }
}

class _MetricChip extends StatelessWidget {
  const _MetricChip({
    required this.icon,
    required this.value,
    required this.palette,
  });

  final IconData icon;
  final int value;
  final ForumDisplayThemePalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      decoration: BoxDecoration(
        color: palette.surfaceContainerHigh.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: palette.softText),
          const SizedBox(width: 4),
          Text(
            value.toString(),
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: palette.softText,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _SmallBadge extends StatelessWidget {
  const _SmallBadge({
    required this.label,
    required this.accentColor,
    required this.palette,
  });

  final String label;
  final Color accentColor;
  final ForumDisplayThemePalette palette;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.surfaceContainerHigh.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(8),
        boxShadow: [
          BoxShadow(
            color: palette.stateLayer.withValues(alpha: 0.045),
            blurRadius: 5,
            offset: const Offset(0, 1.5),
          ),
        ],
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 26, minHeight: 18),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: accentColor,
                height: 1.1,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LoadMoreSection extends StatelessWidget {
  const _LoadMoreSection({
    required this.currentPage,
    required this.lastPage,
    required this.canLoadPrevious,
    required this.hasMore,
    required this.isLoadingMore,
    required this.onLoadPrevious,
    required this.onLoadMore,
    required this.onSelectPage,
  });

  final int currentPage;
  final int? lastPage;
  final bool canLoadPrevious;
  final bool hasMore;
  final bool isLoadingMore;
  final VoidCallback onLoadPrevious;
  final VoidCallback onLoadMore;
  final ValueChanged<int> onSelectPage;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final page = currentPage > 0 ? currentPage : 1;
    return NativePaginationBar(
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 24),
      currentPage: page,
      lastPage: lastPage,
      hasMore: hasMore,
      canLoadPrevious: canLoadPrevious,
      isLoading: isLoadingMore,
      onLoadPrevious: onLoadPrevious,
      onLoadNext: onLoadMore,
      onSelectPage: onSelectPage,
      previousLabel: l10n.forumDisplayPreviousPage,
      currentLabel: l10n.forumDisplayPage(page),
      nextLabel: hasMore ? l10n.forumDisplayNextPage : l10n.forumDisplayNoMore,
      previousButtonKey: const Key('forum-display-prev-page-button'),
      currentPageButtonKey: const Key('forum-display-current-page-button'),
      nextButtonKey: const Key('forum-display-load-more-button'),
      menuKeyPrefix: 'forum-display',
    );
  }
}

class _EmptyThreadList extends StatelessWidget {
  const _EmptyThreadList({required this.palette});

  final ForumDisplayThemePalette palette;

  @override
  Widget build(BuildContext context) {
    return _ForumDisplayGroup(
      palette: palette,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 36),
        child: Center(
          child: Text(
            AppLocalizations.of(context).forumDisplayEmpty,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: palette.softText),
          ),
        ),
      ),
    );
  }
}

Color? _parseColor(String? source) {
  final value = source?.trim();
  if (value == null || value.isEmpty || !value.startsWith('#')) {
    return null;
  }
  final hex = value.substring(1);
  if (hex.length == 3) {
    final expanded = hex.split('').map((char) => '$char$char').join();
    return Color(int.parse('FF$expanded', radix: 16));
  }
  if (hex.length == 6) {
    return Color(int.parse('FF$hex', radix: 16));
  }
  if (hex.length == 8) {
    return Color(int.parse(hex, radix: 16));
  }
  return null;
}
