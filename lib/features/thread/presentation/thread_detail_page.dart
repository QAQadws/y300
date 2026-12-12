import 'package:y300/features/thread/presentation/services/thread_post_navigation.dart';
import 'package:y300/features/thread/presentation/services/thread_image_reader_return_coordinator.dart';
import 'package:y300/features/thread/presentation/services/thread_post_actions.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:y300/features/thread/domain/services/thread_post_navigation_session.dart';
import 'package:flutter/widget_previews.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:y300/app/localization/app_server_content_conversion_provider.dart';
import 'package:y300/app/theme/app_theme.dart';
import 'package:y300/core/config/app_config.dart';
import 'package:y300/core/network/site_url_resolver.dart';
import 'package:y300/core/network/yamibo_forum_transport_providers.dart';
import 'package:y300/features/cache/data/providers/image_cache_providers.dart';
import 'package:y300/features/composer_shared/domain/models/composer_kind.dart';
import 'package:y300/features/composer_shared/presentation/services/composer_text_resolver.dart';
import 'package:y300/features/history/data/providers/history_providers.dart';
import 'package:y300/features/history/domain/models/history_models.dart';
import 'package:y300/features/history/domain/services/history_diagnostic_recorder.dart';
import 'package:y300/features/history/domain/services/history_visit_recorder.dart';
import 'package:y300/features/reply/domain/models/reply_models.dart';
import 'package:y300/features/reply/presentation/reply_composer_page.dart';
import 'package:y300/features/reply/presentation/reply_composer_state.dart';
import 'package:y300/features/reader_shared/domain/rich_text/text_conversion/text_conversion_mode.dart';
import 'package:y300/features/reader_shared/domain/rich_text/text_conversion/text_converter_factory.dart';
import 'package:yamibo_forum_client/yamibo_forum_client_contracts.dart';
import 'package:y300/features/thread/domain/models/thread_image_open_models.dart';
import 'package:y300/features/thread/domain/models/thread_ui_feedback.dart';
import 'package:y300/features/thread/domain/models/thread_post_target.dart';
import 'package:y300/features/content_rendering_shared/content_rendering.dart';
import 'package:y300/features/thread/presentation/thread_detail_controller.dart';
import 'package:y300/features/thread/presentation/thread_post_comment_projection_provider.dart';
import 'package:y300/features/thread/presentation/thread_content_projection_providers.dart';
import 'package:y300/features/thread/presentation/thread_detail_content_projection.dart';
import 'package:y300/features/thread/presentation/thread_detail_content_projector.dart';
import 'package:y300/features/thread/presentation/mappers/thread_history_visit_mapper.dart';
import 'package:y300/features/thread/presentation/services/thread_history_commit_guard.dart';
import 'package:y300/features/thread/presentation/services/thread_detail_quick_scroll_coordinator.dart';
import 'package:y300/features/thread/presentation/thread_detail_state.dart';
import 'package:y300/features/thread/presentation/widgets/thread_detail_entry_reveal.dart';
import 'package:y300/features/thread/presentation/thread_text_resolver.dart';
import 'package:y300/features/thread/domain/models/thread_quick_scroll_dock_side.dart';
import 'package:y300/features/thread/presentation/thread_quick_scroll_preferences_controller.dart';
import 'package:y300/features/thread/presentation/widgets/thread_detail_quick_scroll_dock.dart';
import 'package:y300/features/thread/presentation/widgets/thread_quick_scroll_dock_location.dart';
import 'package:y300/features/thread/presentation/models/thread_inline_selection_target.dart';
import 'package:y300/features/thread/presentation/widgets/thread_detail_theme.dart';
import 'package:y300/features/thread/presentation/widgets/thread_detail_widgets.dart';
import 'package:y300/shared/widgets/forum_pull_to_refresh.dart';
import 'package:y300/l10n/app_localizations.dart';
import 'package:y300/shared/widgets/app_popup_menu.dart';
import 'package:y300/shared/widgets/transient_feedback.dart';
import 'package:y300/features/thread/domain/contracts/thread_body_reading_observer.dart';
import 'package:y300/features/thread/presentation/services/thread_body_reading_coordinator.dart';

class ThreadDetailPage extends ConsumerStatefulWidget {
  const ThreadDetailPage({
    super.key,
    required this.tid,
    this.subject = '',
    this.initialPage,
    this.targetPid,
    this.initialHandoff,
    this.landing = ThreadPostLanding.top,
    this.initialForumName,
    this.bodyReadingObserver,
  }) : assert(
         landing == ThreadPostLanding.top ||
             (targetPid != null && targetPid != ''),
         'A body-end landing requires a target post.',
       );

  final String tid;
  final String subject;
  final int? initialPage;
  final String? targetPid;
  final ThreadDetailHandoff? initialHandoff;
  final ThreadPostLanding landing;
  final String? initialForumName;
  final ThreadBodyReadingObserver? bodyReadingObserver;

  @override
  ConsumerState<ThreadDetailPage> createState() => _ThreadDetailPageState();
}

class _ThreadDetailPageState extends ConsumerState<ThreadDetailPage>
    with WidgetsBindingObserver {
  late final ScrollController _scrollController;
  late final ThreadImageReaderReturnCoordinator _imageReaderReturnCoordinator;
  late final ThreadDetailQuickScrollCoordinator _quickScrollCoordinator;
  Timer? _highlightClearTimer;
  String? _highlightPostPid;
  bool _targetHighlightStarted = false;
  String? _latestImageReferer;
  bool _quickScrollMetricsSyncScheduled = false;
  bool _entryContentReady = false;

  final ThreadHistoryCommitGuard _historyCommitGuard =
      ThreadHistoryCommitGuard();
  bool _didReportHistoryDuplicate = false;
  bool _postActionActive = false;
  bool _replyComposerActive = false;
  final _postRouteSession = ThreadPostNavigationSession();
  final _selectionRouteSession = ThreadPostNavigationSession();
  ThreadInlineSelectionTarget? _inlineSelectionTarget;
  bool _suppressingSelectionExitTap = false;
  ThreadBodyReadingCoordinator? _bodyReadingCoordinator;
  bool _readingResumed = true;
  bool _readingVisible = false;
  bool _readingClosing = false;
  int _readingSuspensions = 0;
  int _readingVisibilityRevision = 0;
  int _readingCloseRevision = 0;
  int _readingOwnerRevision = 0;
  int _pageReturnGeneration = 0;
  bool _isReturningToPageTop = false;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
    _imageReaderReturnCoordinator = ThreadImageReaderReturnCoordinator(
      scrollController: _scrollController,
    );
    _quickScrollCoordinator = ThreadDetailQuickScrollCoordinator(
      scrollController: _scrollController,
      onUserNavigation: () => _bodyReadingCoordinator?.markUserNavigation(),
      onNavigationStarted: () =>
          _bodyReadingCoordinator?.beginExplicitNavigation(),
    );
    _bindReadingObserver();
  }

  void _bindReadingObserver() {
    final observer = widget.bodyReadingObserver;
    if (observer == null) return;
    WidgetsBinding.instance.addObserver(this);
    _bodyReadingCoordinator = ThreadBodyReadingCoordinator(
      observer: observer,
      scrollController: _scrollController,
      initialTargetPid: widget.targetPid,
    )..setActive(false);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.isCurrentOf(context) == false) {
      _cancelPageReturn();
    }
    _syncReadingVisibility();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _readingResumed = state == AppLifecycleState.resumed;
    _syncReadingVisibility();
  }

  void _syncReadingVisibility() {
    final observer = widget.bodyReadingObserver;
    if (observer == null || !mounted || _readingClosing) return;
    final frontmost =
        (ModalRoute.of(context)?.isCurrent ?? true) && _readingSuspensions == 0;
    final visible = frontmost && _readingResumed;
    if (_readingVisible == visible) return;
    _readingVisible = visible;
    final revision = ++_readingVisibilityRevision;
    if (visible) {
      observer.onVisibility(frontmost: frontmost, resumed: _readingResumed);
      _bodyReadingCoordinator?.setActive(true);
      return;
    }
    _bodyReadingCoordinator?.setActive(false);
    _quickScrollCoordinator.cancelNavigation();
    _pauseReading(observer);
    // Stop new measurements immediately, then flush the last confirmed lease
    // before changing producer visibility and invalidating that lease.
    unawaited(() async {
      await _flushReading(observer);
      if (mounted &&
          revision == _readingVisibilityRevision &&
          identical(observer, widget.bodyReadingObserver)) {
        observer.onVisibility(frontmost: frontmost, resumed: _readingResumed);
      }
    }());
  }

  Future<void> _flushReading(ThreadBodyReadingObserver observer) async {
    try {
      await observer.flush();
    } catch (error) {
      debugPrint('[ThreadBodyReading] flush_failure=${error.runtimeType}');
    }
  }

  void _pauseReading(ThreadBodyReadingObserver observer) {
    if (observer is ThreadBodyReadingSuspension) {
      (observer as ThreadBodyReadingSuspension).suspendForFlush();
    }
    observer.cancelPendingCompletion();
  }

  Future<void> _runReadingViewAction(
    FutureOr<void> Function() action, {
    bool userNavigation = false,
  }) async {
    _exitInlineSelection();
    final observer = widget.bodyReadingObserver;
    _quickScrollCoordinator.cancelNavigation();
    final ownerRevision = _readingOwnerRevision;
    if (observer == null) {
      await action();
      return;
    }
    _readingSuspensions++;
    if (userNavigation) _bodyReadingCoordinator?.markUserNavigation();
    _bodyReadingCoordinator?.setActive(false);
    _pauseReading(observer);
    try {
      await _flushReading(observer);
      if (mounted && ownerRevision == _readingOwnerRevision) await action();
    } finally {
      if (mounted && ownerRevision == _readingOwnerRevision) {
        _readingSuspensions--;
        _readingVisible = false;
        _syncReadingVisibility();
      }
    }
  }

  Future<void> _closeReadingAndPop() async {
    if (_readingClosing) return;
    final observer = widget.bodyReadingObserver;
    if (observer == null) return;
    final tid = widget.tid;
    final targetPid = widget.targetPid;
    final closeRevision = ++_readingCloseRevision;
    bool isCurrent() =>
        mounted &&
        closeRevision == _readingCloseRevision &&
        identical(observer, widget.bodyReadingObserver) &&
        tid == widget.tid &&
        targetPid == widget.targetPid;
    _readingClosing = true;
    _quickScrollCoordinator.cancelNavigation();
    _readingVisibilityRevision++;
    _bodyReadingCoordinator?.setActive(false);
    _pauseReading(observer);
    await _flushReading(observer);
    observer.retire();
    if (!isCurrent()) return;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (isCurrent()) Navigator.of(context).pop();
    });
  }

  @override
  void didUpdateWidget(covariant ThreadDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.bodyReadingObserver, widget.bodyReadingObserver) ||
        oldWidget.tid != widget.tid ||
        oldWidget.targetPid != widget.targetPid) {
      _readingCloseRevision++;
      _quickScrollCoordinator.cancelNavigation();
      _readingOwnerRevision++;
      _readingVisibilityRevision++;
      _readingClosing = false;
      _readingSuspensions = 0;
      WidgetsBinding.instance.removeObserver(this);
      _bodyReadingCoordinator?.dispose();
      _bodyReadingCoordinator = null;
      final oldObserver = oldWidget.bodyReadingObserver;
      if (oldObserver != null) {
        _pauseReading(oldObserver);
        unawaited(_flushReading(oldObserver).whenComplete(oldObserver.retire));
      }
      _readingVisible = false;
      _bindReadingObserver();
      _syncReadingVisibility();
    }
    if (oldWidget.tid != widget.tid ||
        oldWidget.targetPid != widget.targetPid ||
        oldWidget.initialPage != widget.initialPage ||
        !identical(oldWidget.initialHandoff, widget.initialHandoff) ||
        oldWidget.landing != widget.landing) {
      _entryContentReady = false;
      _postRouteSession.invalidate();
      _selectionRouteSession.invalidate();
      _inlineSelectionTarget = null;
    }
    if (oldWidget.tid != widget.tid ||
        oldWidget.targetPid?.trim() != widget.targetPid?.trim() ||
        oldWidget.landing != widget.landing) {
      _highlightClearTimer?.cancel();
      _highlightPostPid = null;
      _targetHighlightStarted = false;
    }
  }

  @override
  void dispose() {
    _pageReturnGeneration++;
    _readingCloseRevision++;
    _readingOwnerRevision++;
    WidgetsBinding.instance.removeObserver(this);
    _bodyReadingCoordinator?.dispose();
    final observer = widget.bodyReadingObserver;
    if (observer != null && !_readingClosing) {
      _pauseReading(observer);
      unawaited(_flushReading(observer).whenComplete(observer.retire));
    }
    _postRouteSession.dispose();
    _selectionRouteSession.dispose();
    _highlightClearTimer?.cancel();
    _quickScrollCoordinator.dispose();
    _imageReaderReturnCoordinator.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final args = ThreadDetailArgs(
      tid: widget.tid,
      subject: widget.subject,
      initialPage: widget.initialPage,
      targetPid: widget.targetPid,
      initialHandoff: widget.initialHandoff,
    );
    final asyncState = ref.watch(threadDetailControllerProvider(args));
    // Reading-source and explicit floor entries retain their existing restore
    // lifecycle; this reveal only coordinates the ordinary list-to-thread entry.
    final deferEntry =
        widget.bodyReadingObserver == null &&
        widget.targetPid == null &&
        widget.landing == ThreadPostLanding.top;
    final controller = ref.read(threadDetailControllerProvider(args).notifier);
    final state =
        asyncState.value ??
        ThreadDetailPageState.initial(tid: widget.tid, subject: widget.subject);
    final conversionMode = ref.watch(appServerContentConversionModeProvider);
    final converter = ref.watch(textConverterProvider(conversionMode));
    final projectionCandidate = ref
        .watch(threadDetailContentProjectionProvider(args))
        .value;
    final projection = _resolveProjection(
      state,
      mode: conversionMode,
      converterId: converter.id,
      candidate: projectionCandidate,
    );
    final extraCommentProjection = ref
        .watch(threadPostCommentProjectionProvider(args))
        .value;
    final extraComments =
        extraCommentProjection?.matches(state.commentsByPostId) == true
        ? extraCommentProjection!.displayLists
        : const <String, List<ThreadPostCommentEntry>>{};
    final imageReferer = ref.watch(
      forumImageRefererForSourceProvider(_imageRefererFor(state)),
    );
    final htmlFirstPrecacheService = ref.watch(
      forumImagePrecacheServiceProvider,
    );
    final historyRecorder = ref.watch(historyVisitRecorderProvider);
    final historyDiagnostics = ref.watch(historyDiagnosticRecorderProvider);
    _latestImageReferer = imageReferer;
    ref.listen<AsyncValue<ThreadDetailPageState>>(
      threadDetailControllerProvider(args),
      (previous, next) {
        final previousState = previous?.value;
        final nextState = next.value;
        final previousNotice = previousState?.threadFavoriteNotice;
        final nextNotice = nextState?.threadFavoriteNotice;
        if (nextNotice != null && nextNotice != previousNotice) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(ThreadTextResolver.actionNotice(l10n, nextNotice)),
            ),
          );
        }
        final nextFailure = nextState?.loadFailure;
        if (nextState != null &&
            nextState.posts.isNotEmpty &&
            nextFailure != null &&
            !identical(nextFailure, previousState?.loadFailure)) {
          showTransientSnackBar(
            context,
            ThreadTextResolver.loadFailure(
              l10n,
              nextFailure.code,
              nextFailure.detail,
            ),
            snackBarKey: const Key('thread-detail-page-load-failed'),
          );
        }
      },
    );
    final palette = ThreadDetailNativePalette.resolve(Theme.of(context));
    final quickScrollSide =
        ref.watch(threadQuickScrollPreferencesControllerProvider).value ??
        ThreadQuickScrollDockSide.right;
    if (state.posts.isNotEmpty) {
      _scheduleQuickScrollMetricsSync();
    }
    _scheduleHistoryVisit(
      asyncState: asyncState,
      state: state,
      recorder: historyRecorder,
      diagnostics: historyDiagnostics,
    );

    final activeSelection = _resolveActiveSelection(state);
    if (_inlineSelectionTarget != null && activeSelection == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _inlineSelectionTarget == null) return;
        final latest = ref.read(threadDetailControllerProvider(args)).value;
        if (latest == null || _resolveActiveSelection(latest) == null) {
          setState(() => _inlineSelectionTarget = null);
        }
      });
    }

    final page = Scaffold(
      backgroundColor: palette.background,
      appBar: AppBar(
        leading: widget.bodyReadingObserver == null
            ? null
            : BackButton(
                onPressed: () {
                  if (activeSelection != null) {
                    _exitInlineSelection();
                    return;
                  }
                  unawaited(_closeReadingAndPop());
                },
              ),
        centerTitle: false,
        title: GestureDetector(
          key: const Key('thread-detail-appbar-copy-link-area'),
          behavior: HitTestBehavior.opaque,
          onLongPress: () {
            unawaited(_copyThreadUrl(state));
          },
          child: SizedBox(
            width: double.infinity,
            height: kToolbarHeight,
            child: Align(
              alignment: Alignment.centerLeft,
              child: _ThreadDetailAppBarTitle(
                forumName: projection.displayForumName,
                initialForumName: widget.initialForumName,
              ),
            ),
          ),
        ),
        actions: [
          if (state.supports(ThreadDetailCapability.favoriteEntry))
            IconButton(
              key: const Key('thread-detail-favorite-button'),
              tooltip: state.isThreadFavorited
                  ? l10n.threadDetailUnfavorite
                  : l10n.threadDetailFavorite,
              onPressed:
                  asyncState.value == null ||
                      state.isThreadFavoriteActionLoading ||
                      state.isThreadFavorited
                  ? null
                  : controller.favoriteThread,
              icon: state.isThreadFavoriteActionLoading
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      state.isThreadFavorited
                          ? Icons.star
                          : Icons.star_border_outlined,
                    ),
            ),
          if (state.supports(ThreadDetailCapability.replyAction))
            IconButton(
              key: const Key('thread-detail-appbar-reply-button'),
              tooltip: l10n.threadDetailReplyPost,
              onPressed: asyncState.value == null
                  ? null
                  : () {
                      _openThreadReplyComposer(args, state);
                    },
              icon: const Icon(Icons.reply),
            ),
          _ThreadDetailMoreMenu(
            state: state,
            onOnlyAuthor: () => _runReadingViewAction(
              controller.openOnlyAuthor,
              userNavigation: true,
            ),
            onAllPosts: () => _runReadingViewAction(
              controller.openAllPosts,
              userNavigation: true,
            ),
            onReverseOrder: () => _runReadingViewAction(
              controller.openReverseOrder,
              userNavigation: true,
            ),
            onNormalOrder: () => _runReadingViewAction(
              controller.openNormalOrder,
              userNavigation: true,
            ),
            onCopyUrl: _copyUrl,
            onDisplaySettings: _openDisplaySettings,
          ),
        ],
      ),
      body: NotificationListener<ScrollMetricsNotification>(
        onNotification: _handleQuickScrollMetricsNotification,
        child: NotificationListener<ScrollNotification>(
          onNotification: _handleQuickScrollNotification,
          child: Column(
            children: [
              Expanded(
                child: ThreadDetailEntryReveal(
                  key: ValueKey(args),
                  enabled: deferEntry,
                  loading: asyncState.isLoading && state.posts.isEmpty,
                  failed:
                      !asyncState.isLoading &&
                      (asyncState.hasError || state.errorMessage != null) &&
                      state.posts.isEmpty,
                  preferFadeIn: switch (state.readMetadata?.origin) {
                    DataReadOrigin.network ||
                    DataReadOrigin.cachedDocumentFallback ||
                    DataReadOrigin.mixed => true,
                    _ => false,
                  },
                  keepTitle: state.posts.isEmpty || state.posts.first.isFirst,
                  loadingBuilder: (context, opacity) => ThreadDetailLoading(
                    subject: projection.displaySubject,
                    statusOpacity: opacity,
                  ),
                  onRevealed: () {
                    if (mounted && !_entryContentReady) {
                      setState(() => _entryContentReady = true);
                    }
                  },
                  child: (asyncState.isLoading && state.posts.isEmpty)
                      ? const SizedBox.expand()
                      : (asyncState.hasError || state.errorMessage != null) &&
                            state.posts.isEmpty
                      ? _ThreadErrorView(
                          subject: projection.displaySubject,
                          message: state.loadFailure == null
                              ? ThreadTextResolver.loadFailure(
                                  l10n,
                                  ThreadUiErrorCode.loadFailed,
                                  state.errorMessage,
                                )
                              : ThreadTextResolver.loadFailure(
                                  l10n,
                                  state.loadFailure!.code,
                                  state.loadFailure!.detail,
                                ),
                          onRetry: controller.refresh,
                          onOpenHome: widget.targetPid == null
                              ? null
                              : () {
                                  Navigator.of(context).pushReplacement(
                                    MaterialPageRoute<void>(
                                      builder: (_) => ThreadDetailPage(
                                        tid: widget.tid,
                                        subject: widget.subject,
                                      ),
                                    ),
                                  );
                                },
                        )
                      : ForumPullToRefresh(
                          enabled: activeSelection == null,
                          onRefresh: () => _runReadingViewAction(
                            () => controller.refresh(forceNetwork: true),
                          ),
                          child: ThreadDetailContent(
                            quickScrollCoordinator: _quickScrollCoordinator,
                            imageReaderReturnCoordinator:
                                _imageReaderReturnCoordinator,
                            bodyReadingCoordinator: _bodyReadingCoordinator,
                            state: state,
                            projection: projection,
                            displayExtraCommentsByPostId: extraComments,
                            scrollController: _scrollController,
                            highlightPostPid: _highlightPostPid,
                            targetPid: widget.targetPid,
                            landing: widget.landing,
                            onTargetVisible: _onTargetVisible,
                            imageReferer: _imageRefererFor(state),
                            onLoadPreviousPage: () {
                              if (_selectionBlocksNavigationTap) return;
                              unawaited(
                                _runPageActionAndScrollTop(
                                  args,
                                  controller.loadPreviousPage,
                                ),
                              );
                            },
                            onLoadNextPage: () {
                              if (_selectionBlocksNavigationTap) return;
                              unawaited(
                                _runPageActionAndScrollTop(
                                  args,
                                  controller.loadNextPage,
                                ),
                              );
                            },
                            onLoadPageNumber: (page) {
                              if (_selectionBlocksNavigationTap) return;
                              unawaited(
                                _runPageActionAndScrollTop(
                                  args,
                                  () => controller.loadPage(page),
                                ),
                              );
                            },
                            onOpenAuthorProfile: _openAuthorProfile,
                            onOpenCommentAuthorProfile:
                                _openCommentAuthorProfile,
                            onOpenRatingAuthorProfile: _openRatingAuthorProfile,
                            onCopyActionUrl: _copyActionUrl,
                            onOpenPostLink: _openForumLink,
                            onOpenPostImages: _openPostImages,
                            onOpenPostActions: (post) {
                              final postProjection = projection.findByPid(
                                post.pid,
                              );
                              _openPostActions(
                                args,
                                state,
                                controller,
                                post,
                                postProjection?.displayPost ?? post,
                              );
                            },
                            onOpenPostActionsWithTrigger: (trigger) {
                              final postProjection = projection.findByPid(
                                trigger.post.pid,
                              );
                              _openPostActions(
                                args,
                                state,
                                controller,
                                trigger.post,
                                postProjection?.displayPost ?? trigger.post,
                                trigger: trigger,
                              );
                            },
                            inlineSelectionTarget: activeSelection,
                            onExitInlineSelection: _exitInlineSelection,
                            blocksSelectionExitTap: () =>
                                _selectionBlocksNavigationTap,
                            onOpenSelectedPostLink:
                                _selectionNavigation.openSelectedLink,
                            isSelectionCurrent: () =>
                                mounted && widget.tid == args.tid,
                            htmlImagePrecacheService: htmlFirstPrecacheService,
                            onOpenPollOptionActions: (post, option) =>
                                _openPostActions(
                                  args,
                                  state,
                                  controller,
                                  post,
                                  projection.findByPid(post.pid)?.displayPost ??
                                      post,
                                  pollOption: option,
                                ),
                            onTogglePollOption: (poll, option) {
                              if (_selectionBlocksNavigationTap) return;
                              controller.togglePollOption(poll, option);
                            },
                            onSubmitPollVote: (poll) {
                              if (_selectionBlocksNavigationTap) return;
                              controller.submitPollVote(poll);
                            },
                            onLoadAllRatings: (post) {
                              if (_selectionBlocksNavigationTap) return;
                              controller.loadAllRatings(post);
                            },
                            onLoadMoreComments: (post) {
                              if (_selectionBlocksNavigationTap) return;
                              controller.loadMoreComments(post);
                            },
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
      floatingActionButton: ThreadDetailQuickScrollDock(
        coordinator: _quickScrollCoordinator,
        hasContent:
            state.posts.isNotEmpty &&
            (!deferEntry || _entryContentReady) &&
            activeSelection == null,
        backgroundColor: palette.cardElevated,
        foregroundColor: palette.title,
      ),
      floatingActionButtonLocation: ThreadQuickScrollDockLocation(
        quickScrollSide,
      ),
      floatingActionButtonAnimator: FloatingActionButtonAnimator.noAnimation,
    );
    final interceptPopForSelection = activeSelection != null;
    // Keep PopScope unconditionally mounted so toggling inline selection never
    // changes tree depth or remounts the Scaffold and its ScrollController.
    return PopScope<void>(
      canPop:
          !interceptPopForSelection &&
          (widget.bodyReadingObserver == null || _readingClosing),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (activeSelection != null) {
          _exitInlineSelection();
          return;
        }
        if (widget.bodyReadingObserver != null) {
          unawaited(_closeReadingAndPop());
        }
      },
      child: page,
    );
  }

  bool _handleQuickScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0) {
      return false;
    }
    _bodyReadingCoordinator?.handleScroll(notification);
    if (notification case UserScrollNotification(:final direction)) {
      if (direction != ScrollDirection.idle) {
        _cancelPageReturn(stopAnimation: false);
      }
      _quickScrollCoordinator.updateUserDirection(direction);
    }
    _quickScrollCoordinator.updateMetrics(notification.metrics);
    return false;
  }

  bool _handleQuickScrollMetricsNotification(
    ScrollMetricsNotification notification,
  ) {
    if (notification.depth == 0) {
      _quickScrollCoordinator.updateMetrics(notification.metrics);
      _bodyReadingCoordinator?.schedule();
    }
    return false;
  }

  void _scheduleQuickScrollMetricsSync() {
    if (_quickScrollMetricsSyncScheduled) {
      return;
    }
    _quickScrollMetricsSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _quickScrollMetricsSyncScheduled = false;
      if (!mounted || !_scrollController.hasClients) {
        return;
      }
      _quickScrollCoordinator.updateMetrics(_scrollController.position);
    });
  }

  void _scheduleHistoryVisit({
    required AsyncValue<ThreadDetailPageState> asyncState,
    required ThreadDetailPageState state,
    required HistoryVisitRecorder recorder,
    required HistoryDiagnosticRecorder diagnostics,
  }) {
    if (!asyncState.hasValue ||
        state.isLoadingInitial ||
        state.errorMessage != null ||
        state.posts.isEmpty) {
      return;
    }
    final routeTid = widget.tid.trim();
    final visibleTid = state.tid.trim().isEmpty ? routeTid : state.tid.trim();
    final routeSubject = widget.subject;
    final routeForumName = widget.initialForumName;
    final routePage = widget.initialPage;

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || widget.tid.trim() != routeTid) {
        return;
      }
      if (!_historyCommitGuard.tryCommit(visibleTid)) {
        if (!_didReportHistoryDuplicate) {
          _didReportHistoryDuplicate = true;
          diagnostics.recordSkip(
            surface: HistoryVisitSurface.threadNative,
            reason: 'route_session_duplicate',
          );
        }
        return;
      }
      try {
        final draft = const ThreadHistoryVisitMapper().map(
          state: state,
          routeTid: routeTid,
          routeSubject: routeSubject,
          routeForumName: routeForumName,
          routePage: routePage,
        );
        await recorder.record(draft);
      } catch (error) {
        debugPrint(
          '[ThreadDetail][native][history_record_failure] '
          'error=${error.runtimeType}',
        );
      }
    });
  }

  String _imageRefererFor(ThreadDetailPageState state) {
    final desktopUrl = state.desktopUrl?.trim();
    if (desktopUrl != null && desktopUrl.isNotEmpty) {
      return desktopUrl;
    }
    final currentPage = state.currentPage <= 0 ? 1 : state.currentPage;
    return Uri.parse(AppConfig.siteBaseUrl)
        .replace(
          path: '/forum.php',
          queryParameters: <String, String>{
            'mod': 'viewthread',
            'tid': widget.tid,
            'page': currentPage.toString(),
            'mobile': '2',
          },
        )
        .toString();
  }

  void _cancelPageReturn({bool stopAnimation = true}) {
    _pageReturnGeneration++;
    final wasReturning = _isReturningToPageTop;
    _isReturningToPageTop = false;
    if (stopAnimation && wasReturning && _scrollController.hasClients) {
      _scrollController.jumpTo(_scrollController.position.pixels);
    }
  }

  Future<void> _runPageActionAndScrollTop(
    ThreadDetailArgs args,
    FutureOr<void> Function() action,
  ) async {
    _exitInlineSelection();
    final observer = widget.bodyReadingObserver;
    final ownerRevision = _readingOwnerRevision;
    final previousState = ref.read(threadDetailControllerProvider(args)).value;
    _cancelPageReturn();
    final returnGeneration = _pageReturnGeneration;
    _quickScrollCoordinator.cancelNavigation();
    if (observer != null) {
      _readingSuspensions++;
      _bodyReadingCoordinator?.markUserNavigation();
      _bodyReadingCoordinator?.setActive(false);
      _pauseReading(observer);
      await _flushReading(observer);
    }
    try {
      if (!mounted || ownerRevision != _readingOwnerRevision) {
        return;
      }
      await action();
      if (!mounted ||
          ownerRevision != _readingOwnerRevision ||
          returnGeneration != _pageReturnGeneration ||
          ModalRoute.isCurrentOf(context) == false) {
        return;
      }
      final nextState = ref.read(threadDetailControllerProvider(args)).value;
      if (nextState == null ||
          nextState.loadFailure != null ||
          nextState.errorMessage != null) {
        return;
      }
      if (previousState != null &&
          nextState.currentPage == previousState.currentPage &&
          mapEquals(nextState.queryParameters, previousState.queryParameters)) {
        return;
      }
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted ||
          ownerRevision != _readingOwnerRevision ||
          returnGeneration != _pageReturnGeneration ||
          ModalRoute.isCurrentOf(context) == false ||
          !_scrollController.hasClients) {
        return;
      }
      final position = _scrollController.position;
      final targetOffset = position.minScrollExtent;
      if ((position.pixels - targetOffset).abs() < 1) {
        return;
      }
      if (MediaQuery.disableAnimationsOf(context)) {
        _scrollController.jumpTo(targetOffset);
        return;
      }
      _isReturningToPageTop = true;
      try {
        await _scrollController.animateTo(
          targetOffset,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      } finally {
        if (returnGeneration == _pageReturnGeneration) {
          _isReturningToPageTop = false;
        }
      }
    } finally {
      if (observer != null && ownerRevision == _readingOwnerRevision) {
        _readingSuspensions--;
        if (mounted) {
          _readingVisible = false;
          _syncReadingVisibility();
        }
      }
    }
  }

  Future<void> _openThreadReplyComposer(
    ThreadDetailArgs args,
    ThreadDetailPageState state,
  ) async {
    if (_replyComposerActive || ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    _exitInlineSelection();
    final fid = state.fid.trim();
    final tid = state.tid.trim();
    if (fid.isEmpty || tid.isEmpty) {
      return;
    }
    _replyComposerActive = true;
    try {
      final result = await Navigator.of(context).push<ReplyComposerResult>(
        MaterialPageRoute<ReplyComposerResult>(
          builder: (_) => ReplyComposerPage(
            args: ReplyComposerArgs(
              target: ReplyTarget.thread(
                fid: fid,
                tid: tid,
                sourceUri: Uri.tryParse(_threadUrlForCopy(state)),
              ),
              title: state.subject,
            ),
          ),
        ),
      );
      await _handleReplyComposerResult(args, result);
    } finally {
      _replyComposerActive = false;
    }
  }

  Future<void> _handleReplyComposerResult(
    ThreadDetailArgs args,
    ReplyComposerResult? result,
  ) async {
    if (!mounted || result == null || !result.sent) {
      return;
    }
    _showActionNotice(
      ThreadActionNotice(
        code: ThreadActionNoticeCode.success,
        action: ThreadActionKind.reply,
        detail: ComposerTextResolver.submitSuccess(
          AppLocalizations.of(context),
          ComposerKind.reply,
          result.rawSuccessDetail,
        ),
      ),
    );
    await ref
        .read(threadDetailControllerProvider(args).notifier)
        .refreshAfterMutation();
  }

  Future<void> _copyActionUrl(String label, String url) {
    return _copyUrl(label, url);
  }

  Future<void> _copyThreadUrl(ThreadDetailPageState state) {
    return _copyUrl(
      AppLocalizations.of(context).threadDetailPostLink,
      _threadUrlForCopy(state),
    );
  }

  void _openDisplaySettings() {
    _exitInlineSelection();
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        showDragHandle: false,
        builder: (context) => const ForumHtmlReaderSettingsSheet(
          key: Key('thread-detail-display-settings-sheet'),
          showAuthorStyleControls: false,
          showResetButton: false,
        ),
      ),
    );
  }

  String _threadUrlForCopy(ThreadDetailPageState state) {
    final desktopUrl = state.desktopUrl?.trim();
    if (desktopUrl != null && desktopUrl.isNotEmpty) {
      return desktopUrl;
    }
    final tid = state.tid.trim().isNotEmpty
        ? state.tid.trim()
        : widget.tid.trim();
    if (tid.isEmpty) {
      return '';
    }
    final page = state.currentPage > 0
        ? state.currentPage
        : (widget.initialPage ?? 1);
    return Uri.parse(AppConfig.siteBaseUrl)
        .replace(
          path: '/forum.php',
          queryParameters: <String, String>{
            'mod': 'viewthread',
            'tid': tid,
            'mobile': '2',
            if (page > 1) 'page': page.toString(),
          },
        )
        .toString();
  }

  ThreadPostNavigation get _postNavigation => ThreadPostNavigation(
    routeSession: _postRouteSession,
    context: context,
    ref: ref,
    tid: widget.tid,
    imageReferer: _latestImageReferer,
    isCurrent: () => mounted,
  );
  ThreadPostNavigation get _selectionNavigation => ThreadPostNavigation(
    routeSession: _selectionRouteSession,
    context: context,
    ref: ref,
    tid: widget.tid,
    imageReferer: _latestImageReferer,
    isCurrent: () => mounted,
  );

  void _enterInlineSelection(ThreadPostActionTrigger trigger) {
    if (!mounted) return;
    setState(() {
      _inlineSelectionTarget = ThreadInlineSelectionTarget(
        pid: trigger.post.pid,
        zone: trigger.zone,
        chunkOrdinal: trigger.chunkOrdinal,
        initialSelectionPosition: trigger.globalPosition,
        session: Object(),
      );
    });
  }

  bool get _selectionBlocksNavigationTap =>
      _inlineSelectionTarget != null || _suppressingSelectionExitTap;

  void _exitInlineSelection() {
    if (_inlineSelectionTarget == null || !mounted) return;
    _suppressingSelectionExitTap = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _suppressingSelectionExitTap = false;
    });
    setState(() => _inlineSelectionTarget = null);
  }

  ThreadInlineSelectionTarget? _resolveActiveSelection(
    ThreadDetailPageState state,
  ) {
    final target = _inlineSelectionTarget;
    if (target == null || state.posts.isEmpty) return null;
    ThreadPost? post;
    for (final candidate in state.posts) {
      if (candidate.pid == target.pid) {
        post = candidate;
        break;
      }
    }
    if (post == null) return null;
    switch (target.zone) {
      case ThreadPostSelectionZone.title:
        return post.isFirst ? target : null;
      case ThreadPostSelectionZone.body:
        return target;
      case ThreadPostSelectionZone.comments:
        final commentState = state.commentsByPostId[post.pid];
        final hasComments =
            post.comments.isNotEmpty ||
            (commentState?.comments.isNotEmpty ?? false) ||
            (commentState?.nextPage ??
                    (commentState == null ? post.commentNextPage : null)) !=
                null ||
            commentState?.hasFailure == true;
        return hasComments ? target : null;
      case ThreadPostSelectionZone.ratings:
        return post.ratingSummary != null ? target : null;
    }
  }

  void _openPostImages(ThreadPost post, ThreadImageOpenRequest request) {
    if (_selectionBlocksNavigationTap) return;
    _postNavigation.openImages(
      post,
      request,
      onBeforeExit: _imageReaderReturnCoordinator.beforeExitFor(request),
    );
  }

  Future<void> _openPostActions(
    ThreadDetailArgs args,
    ThreadDetailPageState state,
    ThreadDetailController controller,
    ThreadPost sourcePost,
    ThreadPost displayPost, {
    ThreadPollOption? pollOption,
    ThreadPostActionTrigger? trigger,
  }) async {
    if (_postActionActive) return;
    _exitInlineSelection();
    _postActionActive = true;
    final resolvedTrigger =
        trigger ?? ThreadPostActionTrigger(post: sourcePost);
    final invalidation = ref.read(nativePageCacheInvalidationServiceProvider);
    try {
      final mutation =
          await ThreadPostActions(
            context: context,
            ref: ref,
            target: ThreadPostActionContext(
              tid: args.tid,
              fid: state.fid,
              subject: state.subject,
              page: state.currentPage,
              capabilities: state.capabilities,
              sourceUri: Uri.tryParse(_threadUrlForCopy(state)),
            ),
            imageReferer: _imageRefererFor(state),
            isCurrent: () => mounted && widget.tid == args.tid,
          ).show(
            sourcePost: sourcePost,
            displayPost: displayPost,
            pollOption: pollOption,
            onSelectText: () => _enterInlineSelection(resolvedTrigger),
          );
      if (mutation == null) return;
      _exitInlineSelection();
      try {
        await invalidation.invalidateThread(args.tid);
      } catch (_) {
        // A confirmed write remains valid if cache maintenance fails.
      }
      if (mounted && widget.tid == args.tid) await controller.refresh();
    } finally {
      _postActionActive = false;
    }
  }

  void _openAuthorProfile(ThreadPost post) {
    if (_selectionBlocksNavigationTap) return;
    _postNavigation.openAuthor(post);
  }

  void _openCommentAuthorProfile(ThreadPostCommentEntry comment) {
    if (_selectionBlocksNavigationTap) return;
    _postNavigation.openCommentAuthor(comment);
  }

  void _openRatingAuthorProfile(ThreadPostRating rating) {
    if (_selectionBlocksNavigationTap) return;
    _postNavigation.openRatingAuthor(rating);
  }

  void _onTargetVisible(String pid) {
    if (!mounted ||
        _targetHighlightStarted ||
        widget.targetPid?.trim() != pid) {
      return;
    }
    _targetHighlightStarted = true;
    setState(() => _highlightPostPid = pid);
    _highlightClearTimer = Timer(const Duration(milliseconds: 1500), () {
      if (mounted && _highlightPostPid == pid) {
        setState(() => _highlightPostPid = null);
      }
    });
  }

  void _openForumLink(String url) {
    if (_selectionBlocksNavigationTap) return;
    final args = ThreadDetailArgs(
      tid: widget.tid,
      subject: widget.subject,
      initialPage: widget.initialPage,
      targetPid: widget.targetPid,
      initialHandoff: widget.initialHandoff,
    );
    final state = ref.read(threadDetailControllerProvider(args)).value;
    if (state != null &&
        state.supports(ThreadDetailCapability.replyAction) &&
        _isCurrentThreadReplyLink(
          url,
          currentTid: state.tid,
          currentFid: state.fid,
        )) {
      unawaited(_openThreadReplyComposer(args, state));
      return;
    }
    _postNavigation.openLink(url);
  }

  bool _isCurrentThreadReplyLink(
    String url, {
    required String currentTid,
    required String currentFid,
  }) {
    final expectedTid = currentTid.trim();
    final expectedFid = currentFid.trim();
    if (expectedTid.isEmpty || expectedFid.isEmpty) return false;
    final normalized = const SiteUrlResolver().resolve(url);
    if (normalized == null) return false;
    final uri = Uri.tryParse(normalized);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.userInfo.isNotEmpty ||
        (uri.hasPort && uri.port != (uri.scheme == 'https' ? 443 : 80))) {
      return false;
    }
    final siteHost = Uri.parse(AppConfig.siteBaseUrl).host.toLowerCase();
    if (uri.host.toLowerCase() != siteHost || uri.path != '/forum.php') {
      return false;
    }
    if (uri.queryParametersAll.values.any((values) => values.length != 1)) {
      return false;
    }
    final query = uri.queryParameters;
    if (query['mod'] != 'post' || query['action'] != 'reply') return false;
    if (query.keys.any((key) {
      final lower = key.toLowerCase();
      return lower == 'formhash' || lower.endsWith('submit');
    })) {
      return false;
    }
    if ((query['repquote']?.trim().isNotEmpty ?? false) ||
        (query['reppost']?.trim().isNotEmpty ?? false)) {
      return false;
    }
    final tid = query['tid']?.trim() ?? '';
    if (tid.isEmpty || tid != expectedTid) return false;
    final fid = query['fid']?.trim() ?? '';
    if (fid.isNotEmpty && fid != expectedFid) return false;
    return true;
  }

  Future<void> _copyUrl(String label, String url) =>
      _postNavigation.copyUrl(label, url);

  void _showActionNotice(ThreadActionNotice notice) {
    _showSnackBar(
      ThreadTextResolver.actionNotice(AppLocalizations.of(context), notice),
    );
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  ThreadDetailContentProjection _resolveProjection(
    ThreadDetailPageState source, {
    required TextConversionMode mode,
    required String converterId,
    required ThreadDetailContentProjection? candidate,
  }) {
    final sourceRevision = ThreadDetailContentProjector.sourceRevisionFor(
      source,
    );
    if (candidate != null &&
        candidate.mode == mode &&
        candidate.converterId == converterId &&
        candidate.sourceRevision == sourceRevision) {
      return candidate.rebaseTransientState(source);
    }
    return ThreadDetailContentProjection.raw(
      source,
      mode: mode,
      converterId: converterId,
      sourceRevision: sourceRevision,
    );
  }
}

class _ThreadDetailAppBarTitle extends StatelessWidget {
  const _ThreadDetailAppBarTitle({
    required this.forumName,
    this.initialForumName,
  });

  final String? forumName;
  final String? initialForumName;

  @override
  Widget build(BuildContext context) {
    final parsedForumName = forumName?.trim();
    final fallbackForumName = initialForumName?.trim();
    final resolvedForumName = parsedForumName?.isNotEmpty == true
        ? parsedForumName
        : fallbackForumName;
    return Text(
      resolvedForumName == null || resolvedForumName.isEmpty
          ? AppLocalizations.of(context).threadDetailTitle
          : resolvedForumName,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

class _ThreadDetailMoreMenu extends StatelessWidget {
  const _ThreadDetailMoreMenu({
    required this.state,
    required this.onOnlyAuthor,
    required this.onAllPosts,
    required this.onReverseOrder,
    required this.onNormalOrder,
    required this.onCopyUrl,
    required this.onDisplaySettings,
  });

  final ThreadDetailPageState state;
  final VoidCallback onOnlyAuthor;
  final VoidCallback onAllPosts;
  final VoidCallback onReverseOrder;
  final VoidCallback onNormalOrder;
  final void Function(String label, String url) onCopyUrl;
  final VoidCallback onDisplaySettings;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AppPopupMenuButton<String>(
      key: const Key('thread-detail-more-menu'),
      tooltip: l10n.threadDetailMore,
      itemBuilder: (context) => [
        if (state.supports(ThreadDetailCapability.alternateViews)) ...[
          AppPopupMenuItem<String>(
            value: state.isOnlyAuthorView ? 'all-posts' : 'only-author',
            label: state.isOnlyAuthorView
                ? l10n.threadDetailAllPosts
                : l10n.threadDetailOnlyAuthor,
          ),
          AppPopupMenuItem<String>(
            value: state.isReverseOrderView ? 'normal-order' : 'reverse-order',
            label: state.isReverseOrderView
                ? l10n.threadDetailNormalOrder
                : l10n.threadDetailReverseOrder,
          ),
        ],
        AppPopupMenuItem<String>(
          key: const Key('thread-detail-display-settings-menu-item'),
          value: 'display-settings',
          label: l10n.threadDetailDisplaySettings,
        ),
        if (state.homeUrl?.trim().isNotEmpty == true)
          AppPopupMenuItem<String>(
            value: 'home',
            label: l10n.threadDetailBackHome,
          ),
      ],
      onSelected: (value) {
        switch (value) {
          case 'only-author':
            onOnlyAuthor();
            return;
          case 'all-posts':
            onAllPosts();
            return;
          case 'reverse-order':
            onReverseOrder();
            return;
          case 'normal-order':
            onNormalOrder();
            return;
          case 'display-settings':
            onDisplaySettings();
            return;
          case 'home':
            onCopyUrl(l10n.threadDetailHomeLink, state.homeUrl!);
            return;
        }
      },
    );
  }
}

class _ThreadErrorView extends StatelessWidget {
  const _ThreadErrorView({
    required this.subject,
    required this.message,
    required this.onRetry,
    this.onOpenHome,
  });

  final String subject;
  final String message;
  final VoidCallback onRetry;
  final VoidCallback? onOpenHome;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ThreadDetailEntrySurface(
      subject: subject,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(
              key: const Key('thread-detail-retry-button'),
              onPressed: onRetry,
              child: Text(l10n.commonRetry),
            ),
            if (onOpenHome != null)
              TextButton(
                onPressed: onOpenHome,
                child: Text(l10n.threadPostOpenHome),
              ),
          ],
        ),
      ),
    );
  }
}

Widget threadDetailPreviewShell(Widget child) {
  return ProviderScope(
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: Scaffold(
        body: SafeArea(
          child: ColoredBox(
            color: ThreadDetailNativePalette.resolve(AppTheme.light())
                .background,
            child: child,
          ),
        ),
      ),
    ),
  );
}

@Preview(
  name: 'Thread detail post card',
  group: 'Thread/Detail',
  size: Size(393, 520),
  wrapper: threadDetailPreviewShell,
)
Widget threadDetailPostCardPreview() {
  final state = ThreadDetailPageState.initial(tid: '572529', subject: '帖子楼卡片预览')
      .copyWith(
        fid: '33',
        typeid: '86',
        sourceTagName: '讨论',
        currentPage: 1,
        lastPage: 8,
        views: 4096,
        replies: 128,
        posts: <ThreadPost>[_threadDetailPreviewPost],
      );
  final palette = ThreadDetailNativePalette.resolve(AppTheme.light());
  return SingleChildScrollView(
    padding: const EdgeInsets.all(12),
    child: ThreadPostCard(
      post: _threadDetailPreviewPost,
      state: state,
      imageReferer: null,
      onOpenAuthorProfile: (_) {},
      onCopyActionUrl: (_, _) {},
      onOpenPostLink: (_) {},
      onOpenPostImages: null,
      onTogglePollOption: (_, _) {},
      onSubmitPollVote: (_) {},
      palette: palette,
    ),
  );
}

final ThreadPost _threadDetailPreviewPost = ThreadPost(
  pid: 'preview-post',
  author: '蜥蜴少女与神明',
  authorId: '278948',
  number: 12,
  isFirst: false,
  dateline: '2026-06-23 12:48',
  avatarUrl: 'https://bbs.yamibo.com/uc_server/data/avatar/000/27/89/48_avatar_small.jpg',
  replyUrl: 'https://bbs.yamibo.com/forum.php?mod=post&action=reply&fid=33&tid=572529&repquote=preview-post',
  rateUrl: 'https://bbs.yamibo.com/forum.php?mod=misc&action=rate&tid=572529&pid=preview-post',
  commentUrl: 'https://bbs.yamibo.com/forum.php?mod=misc&action=comment&tid=572529&pid=preview-post',
  message:
      '<div class="quote"><blockquote><b>hsyhlj</b>: 后面楼主参加活动的应该就是梅小雪那篇武侠了吧。</blockquote></div>'
      '<p>那篇很好啊我很喜欢 <img src="static/image/smiley/comcom/2.gif" class="vm"> '
      '角色之间的互动很轻盈，读起来像是在夏天的海边慢慢展开的一封信。</p>',
  tagLinks: const <ThreadPostTagLink>[
    ThreadPostTagLink(
      label: '百合',
      tagId: '20674',
      url: 'https://bbs.yamibo.com/misc.php?mod=tag&id=20674&type=thread',
    ),
    ThreadPostTagLink(
      label: '读后感',
      tagId: '21920',
      url: 'https://bbs.yamibo.com/misc.php?mod=tag&id=21920&type=thread',
    ),
  ],
  comments: const <ThreadPostCommentEntry>[
    ThreadPostCommentEntry(
      author: '花実',
      authorId: '231169',
      avatarUrl: 'https://bbs.yamibo.com/uc_server/data/avatar/000/23/11/69_avatar_small.jpg',
      message: '这一段点评会展示在正文下面，头像、名称、内容和时间都保留下来。',
      dateline: '2026-06-23 13:12',
    ),
    ThreadPostCommentEntry(
      author: 'tagami',
      authorId: '14577',
      avatarUrl: 'https://bbs.yamibo.com/uc_server/data/avatar/000/01/45/77_avatar_small.jpg',
      message: '短点评也应该保持轻量，不抢正文和评分的视觉层级。',
      dateline: '2026-06-23 13:18',
    ),
  ],
  ratingSummary: const ThreadPostRatingSummary(
    participantText: '已有 2 人评分',
    scoreText: '积分 +8',
    ratings: <ThreadPostRating>[
      ThreadPostRating(userName: 'hsyhlj', score: '+5', reason: '我很赞同'),
      ThreadPostRating(userName: 'thessky', score: '+3', reason: '好萌好萌好萌'),
    ],
  ),
);
