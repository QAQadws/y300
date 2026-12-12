part of 'thread_detail_widgets.dart';

// Native post cards share the HTML body and interaction widgets. A body-end
// landing uses separate header/body/footer entries to keep its target stable.

class _ThreadPostCardHeaderEntry extends StatelessWidget {
  const _ThreadPostCardHeaderEntry({
    super.key,
    required this.sourcePost,
    required this.displayPost,
    required this.displaySubject,
    required this.state,
    required this.highlighted,
    required this.palette,
    required this.imageReferer,
    this.defaultBodyChunkOrdinal,
    required this.onOpenAuthorProfile,
    required this.onOpenPostActions,
    this.inlineSelectionTarget,
    this.onExitInlineSelection,
    this.isSelectionCurrent,
    this.clipboardTextWriter,
  });

  final ThreadPost sourcePost;
  final ThreadPost displayPost;
  final String displaySubject;
  final ThreadDetailPageState state;
  final bool highlighted;
  final ThreadDetailNativePalette palette;
  final String? imageReferer;
  final int? defaultBodyChunkOrdinal;
  final ValueChanged<ThreadPost> onOpenAuthorProfile;
  final ValueChanged<ThreadPostActionTrigger> onOpenPostActions;
  final ThreadInlineSelectionTarget? inlineSelectionTarget;
  final VoidCallback? onExitInlineSelection;
  final bool Function()? isSelectionCurrent;
  final ClipboardTextWriter? clipboardTextWriter;

  @override
  Widget build(BuildContext context) {
    final post = displayPost;
    final isSelectingTitle =
        inlineSelectionTarget?.matchesTitle(sourcePost.pid) == true;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onLongPress: isSelectingTitle
          ? null
          : () => onOpenPostActions(
              ThreadPostActionTrigger(
                post: sourcePost,
                zone: ThreadPostSelectionZone.body,
                chunkOrdinal: defaultBodyChunkOrdinal,
              ),
            ),
      child: Container(
        key: Key('thread-post-card-${post.pid}'),
        padding: const EdgeInsets.fromLTRB(
          ForumContentSpacing.postBodyHorizontal,
          ForumContentSpacing.postCardHeaderTop,
          ForumContentSpacing.postBodyHorizontal,
          0,
        ),
        decoration: _cardSegmentDecoration(
          palette: palette,
          highlighted: highlighted,
          position: _ThreadPostCardSegmentPosition.header,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (post.isFirst) ...[
              GestureDetector(
                behavior: HitTestBehavior.translucent,
                onLongPressStart: isSelectingTitle
                    ? null
                    : (details) => onOpenPostActions(
                        ThreadPostActionTrigger(
                          post: sourcePost,
                          zone: ThreadPostSelectionZone.title,
                          globalPosition: details.globalPosition,
                        ),
                      ),
                child: ForumInlineSelectionScope(
                  active: isSelectingTitle,
                  selectionSession: isSelectingTitle
                      ? inlineSelectionTarget?.session
                      : null,
                  initialSelectionPosition: isSelectingTitle
                      ? inlineSelectionTarget?.initialSelectionPosition
                      : null,
                  clipboardTextWriter: isSelectingTitle
                      ? clipboardTextWriter
                      : null,
                  isCurrent: isSelectionCurrent,
                  onExitRequested: onExitInlineSelection,
                  child: _FirstPostThreadSummary(
                    subject: displaySubject,
                    palette: palette,
                  ),
                ),
              ),
              const SizedBox(height: 11),
            ],
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ThreadAuthorAvatar(
                  key: Key('thread-author-avatar-${post.pid}'),
                  author: post.author,
                  authorId: post.authorId,
                  avatarUrl: post.avatarUrl,
                  imageReferer: imageReferer,
                  onTap: post.authorId.trim().isEmpty
                      ? null
                      : () => onOpenAuthorProfile(sourcePost),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: _PostHeader(
                    post: post,
                    palette: palette,
                    viewsLabel: post.isFirst ? state.views.toString() : null,
                    repliesLabel: post.isFirst
                        ? state.replies.toString()
                        : null,
                    onOpenAuthorProfile: post.authorId.trim().isEmpty
                        ? null
                        : () => onOpenAuthorProfile(sourcePost),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ThreadPostCardBodyEntry extends StatelessWidget {
  const _ThreadPostCardBodyEntry({
    super.key,
    required this.sourcePost,
    required this.displayPost,
    required this.threadId,
    required this.highlighted,
    required this.imageReferer,
    required this.palette,
    required this.onOpenPostLink,
    required this.onOpenPostImages,
    required this.onHtmlFirstImageFallback,
    required this.onHtmlFirstImageLayoutShift,
    required this.onHtmlFirstImageFallbackAspectRatio,
    required this.onHtmlFirstBlockImageResolved,
    required this.onOpenPostActions,
    this.inlineSelectionTarget,
    this.onExitInlineSelection,
    this.onOpenSelectedPostLink,
    this.isSelectionCurrent,
    required this.imageViewportCoordinator,
    this.imageAnchorController,
    required this.imagePrecacheService,
    this.bodyReadingCoordinator,
    this.wholeBodyPresentation,
    this.onPreparedBody,
    this.preparerSelector,
    this.bodyManifest,
    this.chunkPreparation,
    this.preparedBodyStore,
    this.layoutIdentity,
    this.chunkOrdinal,
    this.enableSafeDisplayPlanning = false,
  });

  final ThreadPost sourcePost;
  final ThreadPost displayPost;
  final String threadId;
  final bool highlighted;
  final String imageReferer;
  final ThreadDetailNativePalette palette;
  final ValueChanged<String> onOpenPostLink;
  final void Function(ThreadPost post, ThreadImageOpenRequest request)?
  onOpenPostImages;
  final ThreadPostHtmlFirstImageFallback onHtmlFirstImageFallback;
  final void Function(ForumHtmlImageLayoutShift shift)
  onHtmlFirstImageLayoutShift;
  final double? Function(
    ThreadPost post,
    ForumImageLoadSpec spec,
    ImageCacheRequest request,
  )
  onHtmlFirstImageFallbackAspectRatio;
  final void Function(
    ThreadPost post,
    ForumImageLoadSpec spec,
    ImageCacheRequest request,
    Size size,
  )
  onHtmlFirstBlockImageResolved;
  final ForumHtmlImageViewportCoordinator? imageViewportCoordinator;
  final ForumHtmlImageAnchorController? imageAnchorController;
  final ForumImagePrecacheService? imagePrecacheService;
  final ThreadBodyReadingCoordinator? bodyReadingCoordinator;
  final ThreadBodyPresentation? wholeBodyPresentation;
  final ThreadPreparedBodyHandoff? onPreparedBody;
  final ThreadPreparedBodyPreparerSelector? preparerSelector;
  final ThreadDetailBodyManifest? bodyManifest;
  final ThreadBodyChunkPreparation? chunkPreparation;
  final ThreadDetailPreparedBodyStore? preparedBodyStore;
  final Object? layoutIdentity;
  final int? chunkOrdinal;
  final bool enableSafeDisplayPlanning;
  final ValueChanged<ThreadPostActionTrigger> onOpenPostActions;
  final ThreadInlineSelectionTarget? inlineSelectionTarget;
  final VoidCallback? onExitInlineSelection;
  final ForumSelectionLinkOpener? onOpenSelectedPostLink;
  final bool Function()? isSelectionCurrent;

  @override
  Widget build(BuildContext context) {
    final post = displayPost;
    final isSelectingBody =
        inlineSelectionTarget?.matchesBody(
          sourcePost.pid,
          chunkOrdinal: chunkOrdinal,
        ) ==
        true;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onLongPressStart: isSelectingBody
          ? null
          : (details) => onOpenPostActions(
              ThreadPostActionTrigger(
                post: sourcePost,
                zone: ThreadPostSelectionZone.body,
                chunkOrdinal: chunkOrdinal,
                globalPosition: details.globalPosition,
              ),
            ),
      child: Container(
        padding: EdgeInsets.fromLTRB(
          ForumContentSpacing.postBodyHorizontal,
          chunkOrdinal == null || chunkOrdinal == 0
              ? ForumContentSpacing.postCardBodyTop
              : 0,
          ForumContentSpacing.postBodyHorizontal,
          0,
        ),
        decoration: _cardSegmentDecoration(
          palette: palette,
          highlighted: highlighted,
          position: _ThreadPostCardSegmentPosition.middle,
        ),
        child: DefaultTextStyle.merge(
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: palette.bodyText, height: 1.5),
          child: ThreadInlineBodySelectionScope(
            active: isSelectingBody,
            displayHtml: post.message,
            selectionSession: isSelectingBody
                ? inlineSelectionTarget?.session
                : null,
            initialSelectionPosition: isSelectingBody
                ? inlineSelectionTarget?.initialSelectionPosition
                : null,
            onOpenSelectedPostLink: onOpenSelectedPostLink,
            isCurrent: isSelectionCurrent,
            onExitRequested: onExitInlineSelection,
            child: bodyManifest != null
                ? LayoutBuilder(
                    builder: (context, constraints) => _ThreadPostChunkBody(
                      manifest: bodyManifest!,
                      preparation: chunkPreparation!,
                      store: preparedBodyStore!,
                      // Parent constraints can change without MediaQuery changing.
                      layoutIdentity: (
                        layoutIdentity!,
                        constraints.maxWidth,
                        DefaultTextStyle.of(context).style,
                      ),
                      ordinal: chunkOrdinal!,
                      post: post,
                      sourcePost: sourcePost,
                      theme: const ForumHtmlRenderThemeFactory()
                          .fromThreadPalette(
                            palette: palette,
                            brightness: Theme.of(context).brightness,
                          ),
                      onPreparedBody: onPreparedBody!,
                      preparerSelector: preparerSelector,
                      onOpenPostLink: isSelectingBody
                          ? (_) => onExitInlineSelection?.call()
                          : onOpenPostLink,
                    ),
                  )
                : ThreadPostHtmlBody(
                    post: post,
                    sourcePost: sourcePost,
                    renderPreparer: enableSafeDisplayPlanning
                        ? const DefaultForumHtmlRenderPreparer(
                            enablePlainTextLinks: true,
                            enableSafeDisplayPlanning: true,
                          )
                        : const DefaultForumHtmlRenderPreparer(
                            enablePlainTextLinks: true,
                          ),
                    threadId: threadId,
                    imageReferer: imageReferer,
                    onOpenPostLink: isSelectingBody
                        ? (_) => onExitInlineSelection?.call()
                        : onOpenPostLink,
                    onOpenPostImage: isSelectingBody
                        ? (_, _) => onExitInlineSelection?.call()
                        : onOpenPostImages == null
                        ? null
                        : (_, request) =>
                              onOpenPostImages!.call(sourcePost, request),
                    theme: const ForumHtmlRenderThemeFactory()
                        .fromThreadPalette(
                          palette: palette,
                          brightness: Theme.of(context).brightness,
                        ),
                    onImageFallback: isSelectingBody
                        ? (_, _) => onExitInlineSelection?.call()
                        : onHtmlFirstImageFallback,
                    onImageLayoutShift: onHtmlFirstImageLayoutShift,
                    imageFallbackAspectRatioFor: (spec, request) =>
                        onHtmlFirstImageFallbackAspectRatio(
                          sourcePost,
                          spec,
                          request,
                        ),
                    onBlockImageResolved: (spec, request, size) =>
                        onHtmlFirstBlockImageResolved(
                          sourcePost,
                          spec,
                          request,
                          size,
                        ),
                    imageViewportCoordinator: imageViewportCoordinator,
                    imageAnchorController: imageAnchorController,
                    imagePrecacheService: imagePrecacheService,
                    readingCoordinator: bodyReadingCoordinator,
                    wholeBodyPresentation: wholeBodyPresentation,
                    onPreparedBody: onPreparedBody,
                    preparerSelector: preparerSelector,
                  ),
          ),
        ),
      ),
    );
  }
}

class _ThreadPostCardFooterEntry extends StatelessWidget {
  const _ThreadPostCardFooterEntry({
    super.key,
    required this.footerExpansion,
    required this.sourcePost,
    required this.displayPost,
    required this.displayRatingsByPostId,
    required this.state,
    required this.highlighted,
    required this.imageReferer,
    this.defaultBodyChunkOrdinal,
    required this.onOpenPostActions,
    this.inlineSelectionTarget,
    this.onExitInlineSelection,
    this.blocksSelectionExitTap,
    this.isSelectionCurrent,
    this.clipboardTextWriter,
    this.onOpenPollOptionActions,
    required this.onOpenPostLink,
    required this.onOpenCommentAuthorProfile,
    this.onOpenRatingAuthorProfile,
    required this.onTogglePollOption,
    required this.onSubmitPollVote,
    required this.onLoadAllRatings,
    this.onLoadMoreComments,
    this.displayExtraComments,
    this.showEmptyInteractionHint = false,
    required this.palette,
  });

  final ThreadPost sourcePost;
  final _ThreadPostFooterExpansion footerExpansion;
  final ThreadPost displayPost;
  final Map<String, ThreadPostRatingsViewState> displayRatingsByPostId;
  final ThreadDetailPageState state;
  final bool highlighted;
  final String? imageReferer;
  final int? defaultBodyChunkOrdinal;
  final ValueChanged<ThreadPostActionTrigger> onOpenPostActions;
  final ThreadInlineSelectionTarget? inlineSelectionTarget;
  final VoidCallback? onExitInlineSelection;
  final bool Function()? blocksSelectionExitTap;
  final bool Function()? isSelectionCurrent;
  final ClipboardTextWriter? clipboardTextWriter;
  final ThreadPollOptionActionCallback? onOpenPollOptionActions;
  final ValueChanged<String> onOpenPostLink;
  final ValueChanged<ThreadPostCommentEntry> onOpenCommentAuthorProfile;
  final ValueChanged<ThreadPostRating>? onOpenRatingAuthorProfile;
  final void Function(ThreadPoll poll, ThreadPollOption option)
  onTogglePollOption;
  final ValueChanged<ThreadPoll> onSubmitPollVote;
  final ValueChanged<ThreadPost> onLoadAllRatings;
  final ValueChanged<ThreadPost>? onLoadMoreComments;
  final List<ThreadPostCommentEntry>? displayExtraComments;
  final bool showEmptyInteractionHint;
  final ThreadDetailNativePalette palette;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: footerExpansion,
      builder: (context, _) => _buildFooter(context),
    );
  }

  Widget _buildFooter(BuildContext context) {
    final post = displayPost;
    final commentState = state.commentsByPostId[sourcePost.pid];
    final extraComments =
        displayExtraComments != null &&
            displayExtraComments!.length == commentState?.comments.length
        ? displayExtraComments!
        : commentState?.comments ?? const <ThreadPostCommentEntry>[];
    final visibleComments = <ThreadPostCommentEntry>[
      ...post.comments,
      ...extraComments,
    ];
    final nextCommentPage =
        commentState?.nextPage ??
        (commentState == null ? sourcePost.commentNextPage : null);
    final showComments =
        visibleComments.isNotEmpty ||
        nextCommentPage != null ||
        commentState?.hasFailure == true;
    final hasFooterContent =
        post.poll != null ||
        showComments ||
        post.ratingSummary != null ||
        showEmptyInteractionHint;
    final isSelectingComments =
        inlineSelectionTarget?.matchesComments(sourcePost.pid) == true;
    final isSelectingRatings =
        inlineSelectionTarget?.matchesRatings(sourcePost.pid) == true;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onLongPress: (isSelectingComments || isSelectingRatings)
          ? null
          : () => onOpenPostActions(
              ThreadPostActionTrigger(
                post: sourcePost,
                zone: ThreadPostSelectionZone.body,
                chunkOrdinal: defaultBodyChunkOrdinal,
              ),
            ),
      child: Container(
        margin: const EdgeInsets.only(bottom: ForumContentSpacing.postCardGap),
        padding: EdgeInsets.fromLTRB(
          ForumContentSpacing.postBodyHorizontal,
          hasFooterContent ? ForumContentSpacing.postCardFooterTop : 0,
          ForumContentSpacing.postBodyHorizontal,
          ForumContentSpacing.postCardFooterBottom,
        ),
        decoration: _cardSegmentDecoration(
          palette: palette,
          highlighted: highlighted,
          position: _ThreadPostCardSegmentPosition.footer,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (post.poll != null) ...[
              ThreadPollCard(
                imageOwnerId: state.tid,
                imageReferer: imageReferer,
                expanded: footerExpansion.value.poll,
                onExpansionChanged: (expanded) {
                  if (blocksSelectionExitTap?.call() == true) return;
                  footerExpansion.value = (
                    comments: footerExpansion.value.comments,
                    ratings: footerExpansion.value.ratings,
                    poll: expanded,
                  );
                },
                poll: post.poll!,
                onLongPressOption: onOpenPollOptionActions == null
                    ? null
                    : (option) => onOpenPollOptionActions!(sourcePost, option),
                selectedOptionIds: state.selectedPollOptionIds,
                isSubmitting: state.isPollVoteSubmitting,
                commandAvailable: state.pollVoteCommandAvailable,
                hint: state.pollVoteHint,
                notice: state.pollVoteNotice,
                onToggleOption: (option) {
                  final sourcePoll = sourcePost.poll;
                  ThreadPollOption? sourceOption;
                  if (sourcePoll != null) {
                    for (final candidate in sourcePoll.options) {
                      if (candidate.id == option.id) {
                        sourceOption = candidate;
                        break;
                      }
                    }
                  }
                  if (sourcePoll != null && sourceOption != null) {
                    onTogglePollOption(sourcePoll, sourceOption);
                  }
                },
                onSubmit: () {
                  final sourcePoll = sourcePost.poll;
                  if (sourcePoll != null) {
                    onSubmitPollVote(sourcePoll);
                  }
                },
                palette: palette,
              ),
            ],
            if (showComments) ...[
              if (post.poll != null) const SizedBox(height: 10),
              GestureDetector(
                behavior: HitTestBehavior.translucent,
                onLongPressStart: isSelectingComments
                    ? null
                    : (details) => onOpenPostActions(
                        ThreadPostActionTrigger(
                          post: sourcePost,
                          zone: ThreadPostSelectionZone.comments,
                          globalPosition: details.globalPosition,
                        ),
                      ),
                child: ForumInlineSelectionScope(
                  active: isSelectingComments,
                  selectionSession: isSelectingComments
                      ? inlineSelectionTarget?.session
                      : null,
                  initialSelectionPosition: isSelectingComments
                      ? inlineSelectionTarget?.initialSelectionPosition
                      : null,
                  clipboardTextWriter: isSelectingComments
                      ? clipboardTextWriter
                      : null,
                  isCurrent: isSelectionCurrent,
                  onExitRequested: onExitInlineSelection,
                  child: ThreadPostCommentSection(
                    expanded: footerExpansion.value.comments,
                    onExpansionChanged: isSelectingComments
                        ? (_) => onExitInlineSelection?.call()
                        : (expanded) {
                            if (blocksSelectionExitTap?.call() == true) return;
                            footerExpansion.value = (
                              comments: expanded,
                              ratings: footerExpansion.value.ratings,
                              poll: footerExpansion.value.poll,
                            );
                          },
                    comments: visibleComments,
                    continuation: commentState,
                    nextPage: nextCommentPage,
                    onLoadMore:
                        isSelectingComments || onLoadMoreComments == null
                        ? null
                        : () => onLoadMoreComments!(sourcePost),
                    imageReferer: imageReferer,
                    palette: palette,
                    onOpenAuthorProfile: isSelectingComments
                        ? null
                        : (displayComment) {
                            final index = visibleComments.indexOf(
                              displayComment,
                            );
                            if (index >= 0 &&
                                index < sourcePost.comments.length) {
                              onOpenCommentAuthorProfile(
                                sourcePost.comments[index],
                              );
                            } else if (index >= sourcePost.comments.length &&
                                index - sourcePost.comments.length <
                                    (commentState?.comments.length ?? 0)) {
                              onOpenCommentAuthorProfile(
                                commentState!.comments[index -
                                    sourcePost.comments.length],
                              );
                            }
                          },
                  ),
                ),
              ),
            ],
            if (post.ratingSummary != null) ...[
              if (post.poll != null || showComments) const SizedBox(height: 10),
              GestureDetector(
                behavior: HitTestBehavior.translucent,
                onLongPressStart: isSelectingRatings
                    ? null
                    : (details) => onOpenPostActions(
                        ThreadPostActionTrigger(
                          post: sourcePost,
                          zone: ThreadPostSelectionZone.ratings,
                          globalPosition: details.globalPosition,
                        ),
                      ),
                child: ForumInlineSelectionScope(
                  active: isSelectingRatings,
                  selectionSession: isSelectingRatings
                      ? inlineSelectionTarget?.session
                      : null,
                  initialSelectionPosition: isSelectingRatings
                      ? inlineSelectionTarget?.initialSelectionPosition
                      : null,
                  clipboardTextWriter: isSelectingRatings
                      ? clipboardTextWriter
                      : null,
                  isCurrent: isSelectionCurrent,
                  onExitRequested: onExitInlineSelection,
                  child: ThreadPostRatingSection(
                    expanded: footerExpansion.value.ratings,
                    onExpansionChanged: isSelectingRatings
                        ? (_) => onExitInlineSelection?.call()
                        : (expanded) {
                            if (blocksSelectionExitTap?.call() == true) return;
                            footerExpansion.value = (
                              comments: footerExpansion.value.comments,
                              ratings: expanded,
                              poll: footerExpansion.value.poll,
                            );
                          },
                    summary: post.ratingSummary!,
                    viewState:
                        displayRatingsByPostId[sourcePost.pid.trim()] ??
                        const ThreadPostRatingsViewState.idle(),
                    palette: palette,
                    onLoadAllRatings: isSelectingRatings
                        ? null
                        : () => onLoadAllRatings(sourcePost),
                    onOpenAuthorProfile: isSelectingRatings
                        ? null
                        : onOpenRatingAuthorProfile,
                  ),
                ),
              ),
            ],
            if (showEmptyInteractionHint &&
                !showComments &&
                post.ratingSummary == null)
              Text(AppLocalizations.of(context).threadInteractionsEmpty),
          ],
        ),
      ),
    );
  }
}

class _ThreadPostCardEntry extends StatefulWidget {
  const _ThreadPostCardEntry({
    required this.footerExpansion,
    required this.sourcePost,
    required this.displayPost,
    required this.displaySubject,
    required this.displayRatingsByPostId,
    required this.postIndex,
    required this.state,
    required this.highlighted,
    required this.imageReferer,
    required this.palette,
    required this.onOpenAuthorProfile,
    required this.onOpenPostLink,
    required this.onOpenPostImages,
    required this.onHtmlFirstImageFallback,
    required this.onHtmlFirstImageLayoutShift,
    required this.onHtmlFirstImageFallbackAspectRatio,
    required this.onHtmlFirstBlockImageResolved,
    required this.onOpenPostActions,
    this.inlineSelectionTarget,
    this.onExitInlineSelection,
    this.blocksSelectionExitTap,
    this.onOpenSelectedPostLink,
    this.isSelectionCurrent,
    this.clipboardTextWriter,
    this.onOpenPollOptionActions,
    required this.onOpenCommentAuthorProfile,
    this.onOpenRatingAuthorProfile,
    required this.onTogglePollOption,
    required this.onSubmitPollVote,
    required this.onLoadAllRatings,
    this.onLoadMoreComments,
    this.displayExtraComments,
    this.showEmptyInteractionHint = false,
    required this.onPostBuilt,
    required this.imageViewportCoordinator,
    this.imageAnchorController,
    required this.imagePrecacheService,
    this.bodyReadingCoordinator,
    this.wholeBodyPresentation,
    this.keepAlive = true,
    this.onPreparedBody,
    this.preparerSelector,
    this.enableSafeDisplayPlanning = false,
  });

  final ThreadPost sourcePost;
  final _ThreadPostFooterExpansion footerExpansion;
  final ThreadPost displayPost;
  final String displaySubject;
  final Map<String, ThreadPostRatingsViewState> displayRatingsByPostId;
  final int postIndex;
  final ThreadDetailPageState state;
  final bool highlighted;
  final String imageReferer;
  final ThreadDetailNativePalette palette;
  final ValueChanged<ThreadPost> onOpenAuthorProfile;
  final ValueChanged<String> onOpenPostLink;
  final void Function(ThreadPost post, ThreadImageOpenRequest request)?
  onOpenPostImages;
  final ThreadPostHtmlFirstImageFallback onHtmlFirstImageFallback;
  final void Function(ForumHtmlImageLayoutShift shift)
  onHtmlFirstImageLayoutShift;
  final double? Function(
    ThreadPost post,
    ForumImageLoadSpec spec,
    ImageCacheRequest request,
  )
  onHtmlFirstImageFallbackAspectRatio;
  final void Function(
    ThreadPost post,
    ForumImageLoadSpec spec,
    ImageCacheRequest request,
    Size size,
  )
  onHtmlFirstBlockImageResolved;
  final ValueChanged<ThreadPostActionTrigger> onOpenPostActions;
  final ThreadInlineSelectionTarget? inlineSelectionTarget;
  final VoidCallback? onExitInlineSelection;
  final bool Function()? blocksSelectionExitTap;
  final ForumSelectionLinkOpener? onOpenSelectedPostLink;
  final bool Function()? isSelectionCurrent;
  final ClipboardTextWriter? clipboardTextWriter;
  final ThreadPollOptionActionCallback? onOpenPollOptionActions;
  final ValueChanged<ThreadPostCommentEntry> onOpenCommentAuthorProfile;
  final ValueChanged<ThreadPostRating>? onOpenRatingAuthorProfile;
  final void Function(ThreadPoll poll, ThreadPollOption option)
  onTogglePollOption;
  final ValueChanged<ThreadPoll> onSubmitPollVote;
  final ValueChanged<ThreadPost> onLoadAllRatings;
  final ValueChanged<ThreadPost>? onLoadMoreComments;
  final List<ThreadPostCommentEntry>? displayExtraComments;
  final bool showEmptyInteractionHint;
  final ValueChanged<int>? onPostBuilt;
  final ForumHtmlImageViewportCoordinator? imageViewportCoordinator;
  final ForumHtmlImageAnchorController? imageAnchorController;
  final ForumImagePrecacheService? imagePrecacheService;
  final ThreadBodyReadingCoordinator? bodyReadingCoordinator;
  final ThreadBodyPresentation? wholeBodyPresentation;
  final bool keepAlive;
  final ThreadPreparedBodyHandoff? onPreparedBody;
  final ThreadPreparedBodyPreparerSelector? preparerSelector;
  final bool enableSafeDisplayPlanning;

  @override
  State<_ThreadPostCardEntry> createState() => _ThreadPostCardEntryState();
}

class _ThreadPostCardEntryState extends State<_ThreadPostCardEntry>
    with AutomaticKeepAliveClientMixin {
  @override
  void initState() {
    super.initState();
    _scheduleNotify();
  }

  @override
  void didUpdateWidget(covariant _ThreadPostCardEntry oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldSelected =
        oldWidget.inlineSelectionTarget?.pid == oldWidget.sourcePost.pid;
    final newSelected =
        widget.inlineSelectionTarget?.pid == widget.sourcePost.pid;
    if (oldWidget.keepAlive != widget.keepAlive || oldSelected != newSelected) {
      updateKeepAlive();
    }
    if (oldWidget.sourcePost.pid != widget.sourcePost.pid ||
        oldWidget.postIndex != widget.postIndex ||
        oldWidget.onPostBuilt != widget.onPostBuilt) {
      _scheduleNotify();
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ThreadPostCardHeaderEntry(
          key: Key('thread-post-header-${widget.sourcePost.pid}'),
          sourcePost: widget.sourcePost,
          displayPost: widget.displayPost,
          displaySubject: widget.displaySubject,
          state: widget.state,
          highlighted: widget.highlighted,
          palette: widget.palette,
          imageReferer: widget.imageReferer,
          onOpenAuthorProfile: widget.onOpenAuthorProfile,
          onOpenPostActions: widget.onOpenPostActions,
          inlineSelectionTarget: widget.inlineSelectionTarget,
          onExitInlineSelection: widget.onExitInlineSelection,
          isSelectionCurrent: widget.isSelectionCurrent,
          clipboardTextWriter: widget.clipboardTextWriter,
        ),
        _ThreadPostCardBodyEntry(
          key: Key('thread-post-body-${widget.sourcePost.pid}'),
          sourcePost: widget.sourcePost,
          displayPost: widget.displayPost,
          threadId: widget.state.tid,
          highlighted: widget.highlighted,
          imageReferer: widget.imageReferer,
          palette: widget.palette,
          onOpenPostLink: widget.onOpenPostLink,
          onOpenPostImages: widget.onOpenPostImages,
          onHtmlFirstImageFallback: widget.onHtmlFirstImageFallback,
          onHtmlFirstImageLayoutShift: widget.onHtmlFirstImageLayoutShift,
          onHtmlFirstImageFallbackAspectRatio:
              widget.onHtmlFirstImageFallbackAspectRatio,
          onHtmlFirstBlockImageResolved: widget.onHtmlFirstBlockImageResolved,
          onOpenPostActions: widget.onOpenPostActions,
          inlineSelectionTarget: widget.inlineSelectionTarget,
          onExitInlineSelection: widget.onExitInlineSelection,
          onOpenSelectedPostLink: widget.onOpenSelectedPostLink,
          isSelectionCurrent: widget.isSelectionCurrent,
          imageViewportCoordinator: widget.imageViewportCoordinator,
          imageAnchorController: widget.imageAnchorController,
          imagePrecacheService: widget.imagePrecacheService,
          bodyReadingCoordinator: widget.bodyReadingCoordinator,
          wholeBodyPresentation: widget.wholeBodyPresentation,
          onPreparedBody: widget.onPreparedBody,
          preparerSelector: widget.preparerSelector,
          enableSafeDisplayPlanning: widget.enableSafeDisplayPlanning,
        ),
        _ThreadPostCardFooterEntry(
          footerExpansion: widget.footerExpansion,
          key: Key('thread-post-footer-${widget.sourcePost.pid}'),
          sourcePost: widget.sourcePost,
          displayPost: widget.displayPost,
          displayRatingsByPostId: widget.displayRatingsByPostId,
          state: widget.state,
          highlighted: widget.highlighted,
          imageReferer: widget.imageReferer,
          onOpenPostActions: widget.onOpenPostActions,
          inlineSelectionTarget: widget.inlineSelectionTarget,
          onExitInlineSelection: widget.onExitInlineSelection,
          blocksSelectionExitTap: widget.blocksSelectionExitTap,
          isSelectionCurrent: widget.isSelectionCurrent,
          clipboardTextWriter: widget.clipboardTextWriter,
          onOpenPollOptionActions: widget.onOpenPollOptionActions,
          onOpenPostLink: widget.onOpenPostLink,
          onOpenCommentAuthorProfile: widget.onOpenCommentAuthorProfile,
          onOpenRatingAuthorProfile: widget.onOpenRatingAuthorProfile,
          onTogglePollOption: widget.onTogglePollOption,
          onSubmitPollVote: widget.onSubmitPollVote,
          onLoadAllRatings: widget.onLoadAllRatings,
          onLoadMoreComments: widget.onLoadMoreComments,
          displayExtraComments: widget.displayExtraComments,
          showEmptyInteractionHint: widget.showEmptyInteractionHint,
          palette: widget.palette,
        ),
      ],
    );
  }

  @override
  bool get wantKeepAlive =>
      widget.keepAlive ||
      widget.inlineSelectionTarget?.pid == widget.sourcePost.pid;

  void _scheduleNotify() {
    final callback = widget.onPostBuilt;
    if (callback == null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        callback(widget.postIndex);
      }
    });
  }
}

class _PostBuildObserver extends StatefulWidget {
  const _PostBuildObserver({
    required this.index,
    required this.onPostBuilt,
    required this.child,
  });

  final int index;
  final ValueChanged<int>? onPostBuilt;
  final Widget child;

  @override
  State<_PostBuildObserver> createState() => _PostBuildObserverState();
}

class _PostBuildObserverState extends State<_PostBuildObserver> {
  @override
  void initState() {
    super.initState();
    _scheduleNotify();
  }

  @override
  void didUpdateWidget(covariant _PostBuildObserver oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index ||
        oldWidget.onPostBuilt != widget.onPostBuilt) {
      _scheduleNotify();
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;

  void _scheduleNotify() {
    final callback = widget.onPostBuilt;
    if (callback == null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        callback(widget.index);
      }
    });
  }
}

/// Reusable native post card for comment and standalone surfaces.
///
/// Hosts provide interaction policy and HTML image/layout hooks through
/// [ThreadPostRenderContext]; no semantic render plan is built for the card.
class ThreadPostCard extends StatelessWidget {
  const ThreadPostCard({
    super.key,
    required this.post,
    this.state,
    this.highlighted = false,
    required this.imageReferer,
    this.onOpenAuthorProfile,
    this.onCopyActionUrl,
    this.onOpenPostLink,
    this.onOpenPostImages,
    this.onTogglePollOption,
    this.onSubmitPollVote,
    this.onLoadAllRatings,
    required this.palette,
    this.onOpenCommentAuthorProfile,
    this.onOpenRatingAuthorProfile,
    this.onOpenPostActions,
    this.onOpenPostActionsWithTrigger,
    this.inlineSelectionTarget,
    this.onExitInlineSelection,
    this.onOpenSelectedPostLink,
    this.isSelectionCurrent,
    this.clipboardTextWriter,
    this.onOpenPollOptionActions,
    this.interactionPolicy = const ThreadPostCardInteractionPolicy.full(),
    this.avatarFallbackPolicy = ForumAvatarFallbackPolicy.neutralSurface,
    this.renderContext,
    this.showBody = true,
    this.ratingsViewState,
    this.ratingsExpanded,
    this.onRatingsExpansionChanged,
    this.commentsExpanded,
    this.onCommentsExpansionChanged,
  });

  final bool showBody;
  final ThreadPostRatingsViewState? ratingsViewState;
  final bool? ratingsExpanded;
  final ValueChanged<bool>? onRatingsExpansionChanged;
  final bool? commentsExpanded;
  final ValueChanged<bool>? onCommentsExpansionChanged;
  final ThreadPost post;
  final ThreadDetailPageState? state;
  final bool highlighted;
  final String? imageReferer;
  final ValueChanged<ThreadPost>? onOpenAuthorProfile;
  final void Function(String label, String url)? onCopyActionUrl;
  final ValueChanged<String>? onOpenPostLink;
  final void Function(ThreadPost post, ThreadImageOpenRequest request)?
  onOpenPostImages;
  final void Function(ThreadPoll poll, ThreadPollOption option)?
  onTogglePollOption;
  final ValueChanged<ThreadPoll>? onSubmitPollVote;
  final ValueChanged<ThreadPost>? onLoadAllRatings;
  final ThreadDetailNativePalette palette;
  final ValueChanged<ThreadPostCommentEntry>? onOpenCommentAuthorProfile;
  final ValueChanged<ThreadPostRating>? onOpenRatingAuthorProfile;
  final ValueChanged<ThreadPost>? onOpenPostActions;
  final ValueChanged<ThreadPostActionTrigger>? onOpenPostActionsWithTrigger;
  final ThreadInlineSelectionTarget? inlineSelectionTarget;
  final VoidCallback? onExitInlineSelection;
  final ForumSelectionLinkOpener? onOpenSelectedPostLink;
  final bool Function()? isSelectionCurrent;
  final ClipboardTextWriter? clipboardTextWriter;
  final ThreadPollOptionActionCallback? onOpenPollOptionActions;
  final ThreadPostCardInteractionPolicy interactionPolicy;
  final ForumAvatarFallbackPolicy avatarFallbackPolicy;
  final ThreadPostRenderContext? renderContext;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final renderContext = this.renderContext;
    final detailState = state;
    final resolvedPalette = renderContext?.palette ?? palette;
    final renderOwner = renderContext?.renderOwnerFor(post) ?? detailState?.tid;
    final threadId = renderOwner == null || renderOwner.trim().isEmpty
        ? post.pid
        : renderOwner;
    final contextualReferer = renderContext?.imageRefererFor(post).trim();
    final resolvedImageReferer = contextualReferer?.isNotEmpty == true
        ? contextualReferer!
        : (detailState?.desktopUrl?.trim().isNotEmpty == true
              ? detailState!.desktopUrl!.trim()
              : imageReferer);
    final authorProfileCallback = interactionPolicy.allowAuthorProfile
        ? onOpenAuthorProfile
        : null;
    final postActionCallback = interactionPolicy.allowPostActions
        ? onOpenPostActions
        : null;
    final postActionTriggerCallback = interactionPolicy.allowPostActions
        ? onOpenPostActionsWithTrigger
        : null;
    void openPostActionTrigger(ThreadPostActionTrigger trigger) {
      if (postActionTriggerCallback != null) {
        postActionTriggerCallback(trigger);
        return;
      }
      postActionCallback?.call(trigger.post);
    }

    final hasPostActions =
        postActionTriggerCallback != null || postActionCallback != null;
    final isSelectingTitle =
        inlineSelectionTarget?.matchesTitle(post.pid) == true;
    final isSelectingBody =
        inlineSelectionTarget?.matchesBody(post.pid) == true;
    final isSelectingComments =
        inlineSelectionTarget?.matchesComments(post.pid) == true;
    final isSelectingRatings =
        inlineSelectionTarget?.matchesRatings(post.pid) == true;
    final isSelectingAny =
        isSelectingTitle ||
        isSelectingBody ||
        isSelectingComments ||
        isSelectingRatings;
    final commentAuthorProfileCallback =
        interactionPolicy.allowCommentAuthorProfile
        ? onOpenCommentAuthorProfile
        : null;
    final ratingAuthorProfileCallback =
        interactionPolicy.allowRatingAuthorProfile
        ? onOpenRatingAuthorProfile
        : null;
    final imageOpenCallback = interactionPolicy.allowImageOpen
        ? onOpenPostImages
        : null;
    final linkCallback = interactionPolicy.allowPostLinks
        ? (onOpenPostLink ?? _ignoreLink)
        : _ignoreLink;
    ThreadPostHtmlFirstImageFallback? imageFallback;
    if (interactionPolicy.allowImageFallbackCopy && onCopyActionUrl != null) {
      imageFallback = (post, request) {
        onCopyActionUrl?.call(
          '${post.number}# ${l10n.threadDetailImageLink}',
          request.url,
        );
      };
    }
    final card = Container(
      key: Key('thread-post-card-${post.pid}'),
      margin: const EdgeInsets.only(bottom: ForumContentSpacing.postCardGap),
      padding: const EdgeInsets.fromLTRB(
        ForumContentSpacing.postBodyHorizontal,
        ForumContentSpacing.postCardHeaderTop,
        ForumContentSpacing.postBodyHorizontal,
        ForumContentSpacing.postCardSingleBottom,
      ),
      decoration: highlighted
          ? _highlightedCardDecoration(resolvedPalette)
          : _cardDecoration(resolvedPalette),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (post.isFirst && detailState != null) ...[
            GestureDetector(
              behavior: HitTestBehavior.translucent,
              onLongPressStart: !hasPostActions || isSelectingTitle
                  ? null
                  : (details) => openPostActionTrigger(
                      ThreadPostActionTrigger(
                        post: post,
                        zone: ThreadPostSelectionZone.title,
                        globalPosition: details.globalPosition,
                      ),
                    ),
              child: ForumInlineSelectionScope(
                active: isSelectingTitle,
                selectionSession: isSelectingTitle
                    ? inlineSelectionTarget?.session
                    : null,
                initialSelectionPosition: isSelectingTitle
                    ? inlineSelectionTarget?.initialSelectionPosition
                    : null,
                clipboardTextWriter: isSelectingTitle
                    ? clipboardTextWriter
                    : null,
                isCurrent: isSelectionCurrent,
                onExitRequested: onExitInlineSelection,
                child: _FirstPostThreadSummary(
                  subject: detailState.subject,
                  palette: resolvedPalette,
                ),
              ),
            ),
            const SizedBox(height: 11),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ThreadAuthorAvatar(
                key: Key('thread-author-avatar-${post.pid}'),
                author: post.author,
                authorId: post.authorId,
                avatarUrl: post.avatarUrl,
                imageReferer: resolvedImageReferer,
                avatarFallbackPolicy: avatarFallbackPolicy,
                onTap:
                    post.authorId.trim().isEmpty ||
                        authorProfileCallback == null
                    ? null
                    : () => authorProfileCallback(post),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: _PostHeader(
                  post: post,
                  palette: resolvedPalette,
                  viewsLabel: post.isFirst && detailState != null
                      ? detailState.views.toString()
                      : null,
                  repliesLabel: post.isFirst && detailState != null
                      ? detailState.replies.toString()
                      : null,
                  onOpenAuthorProfile:
                      post.authorId.trim().isEmpty ||
                          authorProfileCallback == null
                      ? null
                      : () => authorProfileCallback(post),
                ),
              ),
            ],
          ),
          if (showBody) ...[
            const SizedBox(height: 8),
            GestureDetector(
              behavior: HitTestBehavior.translucent,
              onLongPressStart: !hasPostActions || isSelectingBody
                  ? null
                  : (details) => openPostActionTrigger(
                      ThreadPostActionTrigger(
                        post: post,
                        zone: ThreadPostSelectionZone.body,
                        globalPosition: details.globalPosition,
                      ),
                    ),
              child: DefaultTextStyle.merge(
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: palette.bodyText, height: 1.5),
                child: ThreadInlineBodySelectionScope(
                  active: isSelectingBody,
                  displayHtml: post.message,
                  selectionSession: isSelectingBody
                      ? inlineSelectionTarget?.session
                      : null,
                  initialSelectionPosition: isSelectingBody
                      ? inlineSelectionTarget?.initialSelectionPosition
                      : null,
                  onOpenSelectedPostLink: onOpenSelectedPostLink,
                  isCurrent: isSelectionCurrent,
                  onExitRequested: onExitInlineSelection,
                  child: ThreadPostHtmlBody(
                    key: Key('thread-post-${post.pid}'),
                    post: post,
                    threadId: threadId,
                    imageReferer: resolvedImageReferer ?? '',
                    onOpenPostLink: isSelectingBody
                        ? (_) => onExitInlineSelection?.call()
                        : linkCallback,
                    onOpenPostImage: imageOpenCallback == null
                        ? null
                        : isSelectingBody
                        ? (_, _) => onExitInlineSelection?.call()
                        : imageOpenCallback,
                    theme: const ForumHtmlRenderThemeFactory()
                        .fromThreadPalette(
                          palette: resolvedPalette,
                          brightness: Theme.of(context).brightness,
                        ),
                    onImageFallback: imageFallback == null
                        ? null
                        : isSelectingBody
                        ? (_, _) => onExitInlineSelection?.call()
                        : imageFallback,
                    onImageDiagnostics: renderContext?.onImageDiagnostics,
                    bodyPresentation: renderContext?.bodyPresentationFor?.call(
                      post,
                    ),
                    imageViewportCoordinator:
                        renderContext?.imageViewportCoordinator,
                    onImageLayoutShift: renderContext?.onImageLayoutShift,
                    imageFallbackAspectRatioFor:
                        renderContext?.imageFallbackAspectRatioFor == null
                        ? null
                        : (spec, request) =>
                              renderContext!.imageFallbackAspectRatioFor!(
                                post,
                                spec,
                                request,
                              ),
                    onBlockImageResolved:
                        renderContext?.onBlockImageResolved == null
                        ? null
                        : (spec, request, size) =>
                              renderContext!.onBlockImageResolved!(
                                post,
                                spec,
                                request,
                                size,
                              ),
                  ),
                ),
              ),
            ),
          ],
          if (showBody && post.poll != null && interactionPolicy.showPoll) ...[
            const SizedBox(height: 10),
            ThreadPollCard(
              imageOwnerId: detailState?.tid ?? 'post:${post.pid}',
              imageReferer: resolvedImageReferer,
              poll: post.poll!,
              onLongPressOption:
                  interactionPolicy.allowPostActions &&
                      onOpenPollOptionActions != null
                  ? (option) => onOpenPollOptionActions!(post, option)
                  : null,
              selectedOptionIds:
                  detailState?.selectedPollOptionIds ?? const <String>{},
              isSubmitting: detailState?.isPollVoteSubmitting ?? false,
              commandAvailable: detailState?.pollVoteCommandAvailable ?? false,
              hint: detailState?.pollVoteHint,
              notice: detailState?.pollVoteNotice,
              onToggleOption: (option) =>
                  onTogglePollOption?.call(post.poll!, option),
              onSubmit: () => onSubmitPollVote?.call(post.poll!),
              palette: resolvedPalette,
            ),
          ],
          if (post.comments.isNotEmpty && interactionPolicy.showComments) ...[
            const SizedBox(height: 10),
            GestureDetector(
              behavior: HitTestBehavior.translucent,
              onLongPressStart: !hasPostActions || isSelectingComments
                  ? null
                  : (details) => openPostActionTrigger(
                      ThreadPostActionTrigger(
                        post: post,
                        zone: ThreadPostSelectionZone.comments,
                        globalPosition: details.globalPosition,
                      ),
                    ),
              child: ForumInlineSelectionScope(
                active: isSelectingComments,
                selectionSession: isSelectingComments
                    ? inlineSelectionTarget?.session
                    : null,
                initialSelectionPosition: isSelectingComments
                    ? inlineSelectionTarget?.initialSelectionPosition
                    : null,
                clipboardTextWriter: isSelectingComments
                    ? clipboardTextWriter
                    : null,
                isCurrent: isSelectionCurrent,
                onExitRequested: onExitInlineSelection,
                child: ThreadPostCommentSection(
                  comments: post.comments,
                  imageReferer: resolvedImageReferer,
                  palette: resolvedPalette,
                  onOpenAuthorProfile: isSelectingComments
                      ? null
                      : commentAuthorProfileCallback,
                  expanded: isSelectingComments
                      ? (commentsExpanded ?? true)
                      : commentsExpanded,
                  onExpansionChanged: isSelectingComments
                      ? (_) => onExitInlineSelection?.call()
                      : onCommentsExpansionChanged,
                ),
              ),
            ),
          ],
          if (post.ratingSummary != null && interactionPolicy.showRating) ...[
            const SizedBox(height: 10),
            GestureDetector(
              behavior: HitTestBehavior.translucent,
              onLongPressStart: !hasPostActions || isSelectingRatings
                  ? null
                  : (details) => openPostActionTrigger(
                      ThreadPostActionTrigger(
                        post: post,
                        zone: ThreadPostSelectionZone.ratings,
                        globalPosition: details.globalPosition,
                      ),
                    ),
              child: ForumInlineSelectionScope(
                active: isSelectingRatings,
                selectionSession: isSelectingRatings
                    ? inlineSelectionTarget?.session
                    : null,
                initialSelectionPosition: isSelectingRatings
                    ? inlineSelectionTarget?.initialSelectionPosition
                    : null,
                clipboardTextWriter: isSelectingRatings
                    ? clipboardTextWriter
                    : null,
                isCurrent: isSelectionCurrent,
                onExitRequested: onExitInlineSelection,
                child: ThreadPostRatingSection(
                  summary: post.ratingSummary!,
                  expanded: isSelectingRatings
                      ? (ratingsExpanded ?? true)
                      : ratingsExpanded,
                  onExpansionChanged: isSelectingRatings
                      ? (_) => onExitInlineSelection?.call()
                      : onRatingsExpansionChanged,
                  viewState:
                      ratingsViewState ??
                      detailState?.ratingsByPostId[post.pid.trim()] ??
                      const ThreadPostRatingsViewState.idle(),
                  palette: resolvedPalette,
                  onLoadAllRatings:
                      isSelectingRatings || onLoadAllRatings == null
                      ? null
                      : () => onLoadAllRatings!(post),
                  onOpenAuthorProfile: isSelectingRatings
                      ? null
                      : ratingAuthorProfileCallback,
                ),
              ),
            ),
          ],
        ],
      ),
    );
    if (!hasPostActions) {
      return card;
    }
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onLongPress: isSelectingAny
          ? null
          : () => openPostActionTrigger(
              ThreadPostActionTrigger(
                post: post,
                zone: ThreadPostSelectionZone.body,
              ),
            ),
      child: card,
    );
  }

  static void _ignoreLink(String _) {}
}

class _FirstPostThreadSummary extends StatelessWidget {
  const _FirstPostThreadSummary({required this.subject, required this.palette});

  final String subject;
  final ThreadDetailNativePalette palette;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    return ThreadEntryTitle(
      child: Column(
        key: const Key('thread-detail-first-post-summary'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            subject.isNotEmpty ? subject : l10n.threadDetailTitle,
            style: textTheme.titleMedium?.copyWith(
              color: palette.title,
              fontWeight: FontWeight.w800,
              height: 1.24,
            ),
          ),
        ],
      ),
    );
  }
}

class _PostHeader extends StatelessWidget {
  const _PostHeader({
    required this.post,
    required this.palette,
    this.viewsLabel,
    this.repliesLabel,
    this.onOpenAuthorProfile,
  });

  final ThreadPost post;
  final ThreadDetailNativePalette palette;
  final String? viewsLabel;
  final String? repliesLabel;
  final VoidCallback? onOpenAuthorProfile;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final views = viewsLabel?.trim();
    final replies = repliesLabel?.trim();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(4),
                  onTap: onOpenAuthorProfile,
                  child: Text(
                    post.author.isNotEmpty
                        ? post.author
                        : l10n.threadDetailAnonymous,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.labelLarge?.copyWith(
                      color: palette.author,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              if (post.dateline.trim().isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  post.dateline,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelSmall?.copyWith(
                    color: palette.softText,
                    height: 1.1,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 8),
        Wrap(
          spacing: 6,
          runSpacing: 5,
          alignment: WrapAlignment.end,
          children: [
            if (views != null && views.isNotEmpty)
              ThreadMetricPill(
                icon: Icons.visibility_outlined,
                label: views,
                palette: palette,
              ),
            if (replies != null && replies.isNotEmpty)
              ThreadMetricPill(
                icon: Icons.forum_outlined,
                label: replies,
                palette: palette,
              ),
            ThreadPill(label: '${post.number}#', palette: palette),
          ],
        ),
      ],
    );
  }
}
