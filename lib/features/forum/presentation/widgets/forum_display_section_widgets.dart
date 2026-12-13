part of 'forum_display_widgets.dart';

class _SubForumList extends StatefulWidget {
  const _SubForumList({
    required this.subForums,
    required this.onOpenSubForum,
    required this.palette,
  });

  final List<ForumDisplaySubForum> subForums;
  final ValueChanged<ForumDisplaySubForum> onOpenSubForum;
  final ForumDisplayThemePalette palette;

  @override
  State<_SubForumList> createState() => _SubForumListState();
}

class _SubForumListState extends State<_SubForumList> {
  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) {
    return _ForumDisplayGroup(
      palette: widget.palette,
      keyOverride: const Key('forum-display-sub-forums'),
      shadowAlpha: 0.05,
      shadowBlurRadius: 7,
      shadowOffset: const Offset(0, 2),
      child: DecoratedBox(
        decoration: BoxDecoration(color: widget.palette.surfaceContainerLow),
        child: Column(
          children: [
            Material(
              color: Colors.transparent,
              child: InkWell(
                key: const Key('forum-display-sub-forums-toggle'),
                onTap: () => setState(() => _isExpanded = !_isExpanded),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                  child: Row(
                    children: [
                      _RotatingArrowIcon(
                        isExpanded: _isExpanded,
                        color: widget.palette.accent,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          AppLocalizations.of(context).forumDisplaySubForum,
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(
                                color: widget.palette.title,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (_isExpanded) _SoftDivider(palette: widget.palette),
            ClipRect(
              child: AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) {
                    return FadeTransition(
                      opacity: animation,
                      child: SizeTransition(
                        sizeFactor: animation,
                        alignment: const Alignment(-1, -1),
                        child: child,
                      ),
                    );
                  },
                  child: _isExpanded
                      ? Column(
                          key: const ValueKey('forum-sub-forums-expanded'),
                          children: [
                            for (final subForum in widget.subForums)
                              _SubForumTile(
                                key: Key(
                                  'forum-display-sub-forum-${subForum.fid}',
                                ),
                                subForum: subForum,
                                onTap: () => widget.onOpenSubForum(subForum),
                                palette: widget.palette,
                              ),
                          ],
                        )
                      : const SizedBox(
                          key: ValueKey('forum-sub-forums-collapsed'),
                          width: double.infinity,
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SubForumTile extends StatelessWidget {
  const _SubForumTile({
    super.key,
    required this.subForum,
    required this.onTap,
    required this.palette,
  });

  final ForumDisplaySubForum subForum;
  final VoidCallback onTap;
  final ForumDisplayThemePalette palette;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                subForum.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: palette.title,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Icon(Icons.chevron_right, color: palette.softText, size: 18),
          ],
        ),
      ),
    );
  }
}

class _TopEntrySection extends StatelessWidget {
  const _TopEntrySection({
    required this.entries,
    required this.isExpanded,
    required this.onToggle,
    required this.onOpenEntry,
    required this.palette,
  });

  final List<ForumDisplayTopEntry> entries;
  final bool isExpanded;
  final VoidCallback onToggle;
  final ValueChanged<ForumDisplayTopEntry> onOpenEntry;
  final ForumDisplayThemePalette palette;

  @override
  Widget build(BuildContext context) {
    return _ForumDisplayGroup(
      palette: palette,
      keyOverride: const Key('forum-display-top-entries'),
      shadowAlpha: 0.05,
      shadowBlurRadius: 7,
      shadowOffset: const Offset(0, 2),
      child: DecoratedBox(
        decoration: BoxDecoration(color: palette.surfaceContainerLow),
        child: Column(
          children: [
            Material(
              color: Colors.transparent,
              child: InkWell(
                key: const Key('forum-display-top-entries-toggle'),
                onTap: onToggle,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                  child: Row(
                    children: [
                      _RotatingArrowIcon(
                        isExpanded: isExpanded,
                        color: palette.accent,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '${AppLocalizations.of(context).forumDisplayAnnouncements} / '
                          '${AppLocalizations.of(context).forumDisplayPinned}',
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(
                                color: palette.title,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (isExpanded) _SoftDivider(palette: palette),
            ClipRect(
              child: AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) {
                    return FadeTransition(
                      opacity: animation,
                      child: SizeTransition(
                        sizeFactor: animation,
                        alignment: const Alignment(-1, -1),
                        child: child,
                      ),
                    );
                  },
                  child: isExpanded
                      ? Column(
                          key: const ValueKey('forum-top-expanded'),
                          children: [
                            for (final entry in entries)
                              _TopEntryTile(
                                key: ValueKey(
                                  'forum-top-${_topEntryIdentity(entry)}',
                                ),
                                entry: entry,
                                onTap: () => onOpenEntry(entry),
                                palette: palette,
                              ),
                          ],
                        )
                      : const SizedBox(
                          key: ValueKey('forum-top-collapsed'),
                          width: double.infinity,
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _filterIdentity(ForumDisplayFilterItem item) {
  final typeid = item.typeid.trim();
  final url = item.url.trim();
  return typeid.isEmpty ? url : '$typeid:$url';
}

String _topEntryIdentity(ForumDisplayTopEntry entry) {
  final tid = entry.tid.trim();
  final url = entry.url.trim();
  return tid.isEmpty ? url : '$tid:$url';
}

class _TopEntryTile extends StatelessWidget {
  const _TopEntryTile({
    super.key,
    required this.entry,
    required this.onTap,
    required this.palette,
  });

  final ForumDisplayTopEntry entry;
  final VoidCallback onTap;
  final ForumDisplayThemePalette palette;

  @override
  Widget build(BuildContext context) {
    final color =
        _parseColor(entry.titleColorHex) ??
        (entry.isAnnouncement ? palette.warning : palette.accent);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: entry.tid.trim().isEmpty ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 5, 10, 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _SmallBadge(
                label: entry.badgeLabel.isNotEmpty
                    ? entry.badgeLabel
                    : (entry.isAnnouncement
                          ? AppLocalizations.of(context)
                                .forumDisplayAnnouncements
                          : AppLocalizations.of(context).forumDisplayPinned),
                accentColor: entry.isAnnouncement
                    ? palette.warning
                    : palette.accent,
                palette: palette,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  entry.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w700,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
