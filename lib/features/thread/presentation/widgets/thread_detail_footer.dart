part of 'thread_detail_widgets.dart';

// Post footer widgets: comment section, rating section, and tag links.

// These transient choices belong to the page, so entry-centered navigation
// can remount footer widgets without expanding previously collapsed sections.
final class _ThreadPostFooterExpansion
    extends ValueNotifier<({bool comments, bool ratings, bool poll})> {
  _ThreadPostFooterExpansion()
    : super((comments: true, ratings: true, poll: true));
}

class ThreadPostCommentSection extends StatefulWidget {
  const ThreadPostCommentSection({
    super.key,
    required this.comments,
    required this.imageReferer,
    required this.palette,
    this.onOpenAuthorProfile,
    this.expanded,
    this.onExpansionChanged,
    this.continuation,
    this.nextPage,
    this.onLoadMore,
  });

  final List<ThreadPostCommentEntry> comments;
  final String? imageReferer;
  final ThreadDetailNativePalette palette;
  final ValueChanged<ThreadPostCommentEntry>? onOpenAuthorProfile;
  final bool? expanded;
  final ValueChanged<bool>? onExpansionChanged;
  final ThreadPostCommentsViewState? continuation;
  final int? nextPage;
  final VoidCallback? onLoadMore;

  @override
  State<ThreadPostCommentSection> createState() =>
      _ThreadPostCommentSectionState();
}

class _ThreadPostCommentSectionState extends State<ThreadPostCommentSection> {
  var _localExpanded = true;
  bool get _expanded => widget.expanded ?? _localExpanded;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Container(
      key: const Key('thread-post-comment-section'),
      padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
      decoration: BoxDecoration(
        color: widget.palette.panelBackground,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CollapsibleSectionHeader(
            key: const Key('thread-post-comment-header'),
            label: l10n.threadCommentTitle,
            icon: Icons.chat_bubble_outline,
            palette: widget.palette,
            showSummaries: !_expanded,
            collapsedSummaries: [
              _SectionSummaryPill(
                label: widget.comments.length.toString(),
                palette: widget.palette,
              ),
            ],
            onTap: () {
              final next = !_expanded;
              if (widget.expanded == null) {
                setState(() => _localExpanded = next);
              }
              widget.onExpansionChanged?.call(next);
            },
          ),
          if (_expanded)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 9),
                for (
                  var index = 0;
                  index < widget.comments.length;
                  index++
                ) ...[
                  if (index > 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Divider(
                        height: 1,
                        thickness: 1,
                        color: widget.palette.outlineSoft,
                      ),
                    ),
                  ThreadPostCommentRow(
                    comment: widget.comments[index],
                    imageReferer: widget.imageReferer,
                    palette: widget.palette,
                    onOpenAuthorProfile: widget.onOpenAuthorProfile,
                  ),
                ],
                if (widget.nextPage != null ||
                    widget.continuation?.hasFailure == true) ...[
                  const SizedBox(height: 9),
                  if (widget.continuation?.hasFailure == true)
                    Text(switch (widget.continuation!.failure) {
                      ThreadPostCommentsFailure.loginRequired =>
                        l10n.threadCommentLoginRequired,
                      ThreadPostCommentsFailure.permissionDenied =>
                        l10n.threadCommentPermissionDenied,
                      _ => l10n.threadCommentLoadFailed,
                    }),
                  TextButton(
                    key: const Key('thread-comment-load-more'),
                    onPressed: widget.continuation?.isLoading == true
                        ? null
                        : widget.onLoadMore,
                    child: widget.continuation?.isLoading == true
                        ? Text(l10n.threadCommentLoadingMore)
                        : Text(
                            widget.continuation?.hasFailure == true
                                ? l10n.threadCommentRetry
                                : l10n.threadCommentLoadMore,
                          ),
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }
}

class _CollapsibleSectionHeader extends StatelessWidget {
  const _CollapsibleSectionHeader({
    super.key,
    required this.label,
    required this.icon,
    required this.palette,
    required this.showSummaries,
    required this.collapsedSummaries,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final ThreadDetailNativePalette palette;
  final bool showSummaries;
  final List<Widget> collapsedSummaries;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              Icon(icon, size: 15, color: palette.accent),
              const SizedBox(width: 5),
              Text(
                label,
                style: textTheme.labelLarge?.copyWith(
                  color: palette.title,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Spacer(),
              if (showSummaries) Wrap(spacing: 5, children: collapsedSummaries),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionSummaryPill extends StatelessWidget {
  const _SectionSummaryPill({required this.label, required this.palette});

  final String label;
  final ThreadDetailNativePalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      decoration: BoxDecoration(
        color: palette.chipBackground,
        borderRadius: BorderRadius.circular(8),
      ),
      alignment: Alignment.center,
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: palette.muted,
          fontWeight: FontWeight.w700,
          height: 1,
        ),
      ),
    );
  }
}

class _ThreadPostRatingCollapseSummary {
  const _ThreadPostRatingCollapseSummary({
    required this.countLabel,
    required this.scoreLabel,
  });

  final String countLabel;
  final String? scoreLabel;

  factory _ThreadPostRatingCollapseSummary.from(
    ThreadPostRatingSummary summary,
  ) {
    final count = _firstInt(summary.participantText) ?? summary.ratings.length;
    final score =
        _firstSignedInt(summary.scoreText) ?? _sumRatingScores(summary.ratings);
    return _ThreadPostRatingCollapseSummary(
      countLabel: count.toString(),
      scoreLabel: score == null ? null : _formatSignedScore(score),
    );
  }

  static int? _firstInt(String text) {
    return int.tryParse(RegExp(r'\d+').firstMatch(text)?.group(0) ?? '');
  }

  static int? _firstSignedInt(String text) {
    final match = RegExp(r'[+-]?\s*\d+').firstMatch(text);
    if (match == null) {
      return null;
    }
    return int.tryParse(match.group(0)!.replaceAll(' ', ''));
  }

  static int? _sumRatingScores(List<ThreadPostRating> ratings) {
    var hasScore = false;
    var total = 0;
    for (final rating in ratings) {
      final score = _firstSignedInt(rating.score);
      if (score == null) {
        continue;
      }
      hasScore = true;
      total += score;
    }
    return hasScore ? total : null;
  }

  static String _formatSignedScore(int score) {
    if (score > 0) {
      return '+$score';
    }
    return score.toString();
  }
}

class ThreadPostCommentRow extends StatelessWidget {
  const ThreadPostCommentRow({
    super.key,
    required this.comment,
    required this.imageReferer,
    required this.palette,
    this.onOpenAuthorProfile,
  });

  final ThreadPostCommentEntry comment;
  final String? imageReferer;
  final ThreadDetailNativePalette palette;
  final ValueChanged<ThreadPostCommentEntry>? onOpenAuthorProfile;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final authorLabel = comment.author.isEmpty
        ? AppLocalizations.of(context).threadDetailAnonymous
        : comment.author;
    final authorProfileTap = onOpenAuthorProfile == null
        ? null
        : () => onOpenAuthorProfile!(comment);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ThreadCommentAuthorTapTarget(
          onTap: authorProfileTap,
          borderRadius: BorderRadius.circular(999),
          child: _ThreadCommentAvatar(
            key: Key(
              'thread-comment-author-avatar-${_commentAuthorKey(comment)}',
            ),
            comment: comment,
            imageReferer: imageReferer,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _ThreadCommentAuthorTapTarget(
                      onTap: authorProfileTap,
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 1),
                        child: Text(
                          authorLabel,
                          key: Key(
                            'thread-comment-author-name-${_commentAuthorKey(comment)}',
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.labelMedium?.copyWith(
                            color: palette.author,
                            fontWeight: FontWeight.w800,
                            height: 1.15,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (comment.dateline.trim().isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        comment.dateline,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: textTheme.labelSmall?.copyWith(
                          color: palette.softText,
                          height: 1.15,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              if (comment.message.trim().isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  comment.message,
                  style: textTheme.bodySmall?.copyWith(
                    color: palette.bodyText,
                    fontWeight: FontWeight.w500,
                    height: 1.35,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _ThreadCommentAuthorTapTarget extends StatelessWidget {
  const _ThreadCommentAuthorTapTarget({
    required this.onTap,
    required this.borderRadius,
    required this.child,
  });

  final VoidCallback? onTap;
  final BorderRadius borderRadius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // Keep Material + InkWell unconditionally mounted so toggling `onTap`
    // (e.g. entering/exiting inline text selection) never changes tree depth
    // and remounts stateful descendants like comment avatars.
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: borderRadius,
        canRequestFocus: onTap != null,
        excludeFromSemantics: onTap == null,
        child: child,
      ),
    );
  }
}

class _ThreadCommentAvatar extends StatelessWidget {
  const _ThreadCommentAvatar({
    super.key,
    required this.comment,
    required this.imageReferer,
  });

  final ThreadPostCommentEntry comment;
  final String? imageReferer;

  @override
  Widget build(BuildContext context) {
    const size = 24.0;
    return ForumCachedAvatar(
      imageUrl: comment.avatarUrl?.trim(),
      ownerId: comment.authorId?.trim().isNotEmpty == true
          ? comment.authorId!
          : comment.author,
      ownerType: ImageCacheOwnerType.thread,
      size: size,
      imageReferer: imageReferer,
    );
  }
}

String _commentAuthorKey(ThreadPostCommentEntry comment) {
  final authorId = comment.authorId?.trim();
  if (authorId != null && authorId.isNotEmpty) {
    return authorId;
  }
  final authorUrl = comment.authorUrl?.trim();
  if (authorUrl != null && authorUrl.isNotEmpty) {
    return authorUrl.replaceAll(RegExp(r'[^0-9A-Za-z_-]+'), '_');
  }
  final author = comment.author.trim();
  return author.isNotEmpty ? author : 'unknown';
}

class ThreadPostRatingSection extends StatefulWidget {
  const ThreadPostRatingSection({
    super.key,
    required this.summary,
    required this.viewState,
    required this.palette,
    this.onLoadAllRatings,
    this.onOpenAuthorProfile,
    this.expanded,
    this.onExpansionChanged,
  });

  final ThreadPostRatingSummary summary;
  final ThreadPostRatingsViewState viewState;
  final ThreadDetailNativePalette palette;
  final VoidCallback? onLoadAllRatings;
  final ValueChanged<ThreadPostRating>? onOpenAuthorProfile;
  final bool? expanded;
  final ValueChanged<bool>? onExpansionChanged;

  @override
  State<ThreadPostRatingSection> createState() =>
      _ThreadPostRatingSectionState();
}

class _ThreadPostRatingSectionState extends State<ThreadPostRatingSection> {
  var _localExpanded = true;
  bool get _expanded => widget.expanded ?? _localExpanded;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final effectiveSummary = _effectiveSummary(l10n);
    final collapsedSummary = _ThreadPostRatingCollapseSummary.from(
      effectiveSummary,
    );
    return Container(
      key: const Key('thread-post-rating-section'),
      padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
      decoration: BoxDecoration(
        color: widget.palette.panelBackground,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CollapsibleSectionHeader(
            key: const Key('thread-post-rating-header'),
            label: l10n.threadRatingTitle,
            icon: Icons.favorite_outline,
            palette: widget.palette,
            showSummaries: !_expanded,
            collapsedSummaries: [
              _SectionSummaryPill(
                label: collapsedSummary.countLabel,
                palette: widget.palette,
              ),
              if (collapsedSummary.scoreLabel != null)
                _SectionSummaryPill(
                  label: collapsedSummary.scoreLabel!,
                  palette: widget.palette,
                ),
            ],
            onTap: () {
              final next = !_expanded;
              if (widget.expanded == null) {
                setState(() => _localExpanded = next);
              }
              widget.onExpansionChanged?.call(next);
            },
          ),
          if (_expanded)
            Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              child: Semantics(
                button: _canRequestAllRatings,
                label: _semanticsLabel,
                child: InkWell(
                  key: const Key('thread-post-rating-body'),
                  onTap: _canRequestAllRatings ? widget.onLoadAllRatings : null,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: Text(
                                effectiveSummary.participantText.isEmpty
                                    ? l10n.threadRatingParticipants
                                    : effectiveSummary.participantText,
                                style: textTheme.labelSmall?.copyWith(
                                  color: widget.palette.muted,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            Expanded(
                              flex: 2,
                              child: Text(
                                effectiveSummary.scoreText.isEmpty
                                    ? l10n.threadRatingPoints
                                    : effectiveSummary.scoreText,
                                style: textTheme.labelSmall?.copyWith(
                                  color: widget.palette.muted,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            Expanded(
                              flex: 3,
                              child: Text(
                                l10n.threadRatingReason,
                                style: textTheme.labelSmall?.copyWith(
                                  color: widget.palette.muted,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                        for (final rating in effectiveSummary.ratings) ...[
                          const SizedBox(height: 6),
                          ThreadPostRatingRow(
                            rating: rating,
                            palette: widget.palette,
                            onOpenAuthorProfile: widget.onOpenAuthorProfile,
                          ),
                        ],
                        _buildLoadStatus(context),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  ThreadPostRatingSummary _effectiveSummary(AppLocalizations l10n) {
    final details = widget.viewState.details;
    if (details == null) {
      return widget.summary;
    }
    return ThreadPostRatingSummary(
      participantText: l10n.threadRatingParticipantsCount(
        details.participantCount,
      ),
      scoreText: details.totalScoreText,
      ratings: details.ratings,
      viewAllUrl: widget.summary.viewAllUrl,
    );
  }

  bool get _canRequestAllRatings {
    final hasUrl = widget.summary.viewAllUrl?.trim().isNotEmpty == true;
    final status = widget.viewState.status;
    return hasUrl &&
        widget.onLoadAllRatings != null &&
        status != ThreadPostRatingsLoadStatus.loading &&
        status != ThreadPostRatingsLoadStatus.loaded;
  }

  String? get _semanticsLabel {
    if (!_canRequestAllRatings) {
      return null;
    }
    return widget.viewState.status == ThreadPostRatingsLoadStatus.failure
        ? AppLocalizations.of(context).threadRatingRetry
        : AppLocalizations.of(context).threadRatingExpand;
  }

  Widget _buildLoadStatus(BuildContext context) {
    switch (widget.viewState.status) {
      case ThreadPostRatingsLoadStatus.idle:
        return const SizedBox.shrink();
      case ThreadPostRatingsLoadStatus.loading:
        return Center(
          child: Padding(
            padding: const EdgeInsets.only(top: 9, bottom: 2),
            child: SizedBox(
              key: const Key('thread-post-rating-loading-indicator'),
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: widget.palette.accent,
              ),
            ),
          ),
        );
      case ThreadPostRatingsLoadStatus.loaded:
        return const SizedBox.shrink();
      case ThreadPostRatingsLoadStatus.failure:
        return Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  widget.viewState.failure != null
                      ? ThreadTextResolver.actionFailure(
                          AppLocalizations.of(context),
                          widget.viewState.failure!,
                        )
                      : widget.viewState.errorMessage?.trim().isNotEmpty == true
                      ? widget.viewState.errorMessage!
                      : AppLocalizations.of(context).threadRatingLoadFailed,
                  key: const Key('thread-post-rating-load-error'),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: widget.palette.muted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                key: const Key('thread-post-rating-retry-button'),
                tooltip: AppLocalizations.of(context).threadRatingRetry,
                visualDensity: VisualDensity.compact,
                onPressed: widget.onLoadAllRatings,
                icon: Icon(
                  Icons.refresh,
                  size: 18,
                  color: widget.palette.accent,
                ),
              ),
            ],
          ),
        );
    }
  }
}

class ThreadPostRatingRow extends StatelessWidget {
  const ThreadPostRatingRow({
    super.key,
    required this.rating,
    required this.palette,
    this.onOpenAuthorProfile,
  });

  final ThreadPostRating rating;
  final ThreadDetailNativePalette palette;
  final ValueChanged<ThreadPostRating>? onOpenAuthorProfile;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    // Only bind a tap target when a valid uid is present so rows without a
    // profile target let taps pass through to expand all ratings.
    final authorProfileTap =
        onOpenAuthorProfile != null && _hasValidRatingUserId(rating)
        ? () => onOpenAuthorProfile!(rating)
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 2,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: _ThreadCommentAuthorTapTarget(
                    onTap: authorProfileTap,
                    borderRadius: BorderRadius.circular(4),
                    child: Text(
                      rating.userName.isEmpty
                          ? l10n.threadRatingUnknownUser
                          : rating.userName,
                      key: Key(
                        'thread-rating-author-name-${_ratingAuthorKey(rating)}',
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.labelSmall?.copyWith(
                        color: authorProfileTap == null
                            ? palette.bodyText
                            : palette.author,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              flex: 2,
              child: Text(
                rating.score,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.labelSmall?.copyWith(
                  color: palette.accent,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Expanded(
              flex: 3,
              child: Text(
                rating.reason,
                style: textTheme.labelSmall?.copyWith(
                  color: palette.softText,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        if (rating.dateline?.trim().isNotEmpty == true) ...[
          const SizedBox(height: 2),
          Text(
            rating.dateline!,
            style: textTheme.labelSmall?.copyWith(
              color: palette.muted,
              fontSize: 10,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ],
    );
  }
}

bool _hasValidRatingUserId(ThreadPostRating rating) {
  final userId = rating.userId?.trim();
  return userId != null && RegExp(r'^[1-9]\d*$').hasMatch(userId);
}

String _ratingAuthorKey(ThreadPostRating rating) {
  final userId = rating.userId?.trim();
  if (userId != null && userId.isNotEmpty) {
    return userId;
  }
  final userName = rating.userName.trim();
  return userName.isNotEmpty ? userName : 'unknown';
}
