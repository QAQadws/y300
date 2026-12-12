import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:y300/core/clipboard/clipboard_providers.dart';
import 'package:y300/features/comic/presentation/comic_comment_presentation_store.dart';
import 'package:y300/features/comic/presentation/controllers/comic_comment_interaction_controller.dart';
import 'package:y300/features/thread/domain/services/thread_post_navigation_session.dart';
import 'package:y300/features/thread/presentation/models/thread_inline_selection_target.dart';
import 'package:y300/features/thread/presentation/services/thread_post_actions.dart';
import 'package:y300/features/thread/presentation/services/thread_post_navigation.dart';
import 'package:y300/features/thread/data/repositories/thread_post_ratings_repository.dart';
import 'package:y300/app/localization/app_server_content_conversion_provider.dart';
import 'package:y300/features/reader_shared/domain/rich_text/text_conversion/plain_text_batch_conversion_service.dart';
import 'package:y300/features/reader_shared/domain/rich_text/text_conversion/text_converter_factory.dart';
import 'package:y300/features/thread/presentation/thread_post_text_slots.dart';
import 'package:flutter/material.dart';
import 'package:y300/features/comic/presentation/comic_comment_content_projection.dart';
import 'package:yamibo_forum_client/yamibo_forum_client_contracts.dart'
    hide ThreadPostRatingsRepository;
import 'package:y300/features/thread/presentation/widgets/thread_detail_theme.dart';
import 'package:y300/features/thread/presentation/widgets/thread_detail_widgets.dart';
import 'package:y300/features/thread/presentation/widgets/thread_post_render_context.dart';
import 'package:y300/shared/widgets/forum_cached_avatar.dart';

/// A full source post rendered through the shared native post surface.
class ComicCommentCard extends ConsumerStatefulWidget {
  const ComicCommentCard({
    super.key,
    required this.projection,
    required this.sourceTid,
    this.imageReferer,
    this.renderContext,
    this.interactionController,
    this.presentation,
  });

  final ComicCommentInteractionController? interactionController;
  final ComicCommentItemProjection projection;
  final String sourceTid;
  final String? imageReferer;
  final ThreadPostRenderContext? renderContext;
  final ComicCommentPostPresentation? presentation;

  /// Converts a comment to the existing parser-mode post-card input.
  ///
  /// The display projection keeps reader-only image filtering separate from
  /// the complete source and display bodies used by post actions.
  static ThreadPost toThreadPost(ComicCommentItemProjection projection) =>
      projection.renderPost;

  @override
  ConsumerState<ComicCommentCard> createState() => _ComicCommentCardState();
}

/// Lightweight pure-Dart coordinator keeping at most one [ComicCommentCard]
/// per [ComicCommentInteractionController] in inline selection mode without
/// allocating an undisposed [ChangeNotifier].
final class _ComicCommentSelectionCoordinator {
  final Set<void Function(Object? activeToken)> _listeners = {};
  Object? _activeToken;
  bool _suppressingExitTap = false;

  bool get blocksNavigationTap => _activeToken != null || _suppressingExitTap;

  void addListener(void Function(Object? activeToken) listener) {
    _listeners.add(listener);
  }

  void removeListener(void Function(Object? activeToken) listener) {
    _listeners.remove(listener);
  }

  void activate(Object token) {
    if (identical(_activeToken, token)) return;
    _activeToken = token;
    for (final listener in List<void Function(Object?)>.of(_listeners)) {
      listener(token);
    }
  }

  void clearIfOwned(Object? token, {bool suppressExitTap = false}) {
    if (token != null && identical(_activeToken, token)) {
      _activeToken = null;
      if (suppressExitTap) {
        _suppressingExitTap = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _suppressingExitTap = false;
        });
      }
    }
  }

  void dismissActive() {
    if (_activeToken == null) return;
    _activeToken = null;
    for (final listener in List<void Function(Object?)>.of(_listeners)) {
      listener(null);
    }
  }
}

final _comicCommentSelectionCoordinators =
    Expando<_ComicCommentSelectionCoordinator>(
      'comic-comment-selection-coordinator',
    );

class _ComicCommentCardState extends ConsumerState<ComicCommentCard> {
  ThreadPostRenderContext? _ownedRenderContext;
  Object? _ownedRenderContextIdentity;
  final _selectionRouteSession = ThreadPostNavigationSession();
  _ComicCommentSelectionCoordinator? _selectionCoordinator;
  ThreadInlineSelectionTarget? _inlineSelectionTarget;
  Object? _inlineSelectionToken;
  int? _inlineSelectionSessionGeneration;
  bool _suppressingSelectionExitTap = false;

  late ComicCommentPostPresentation _presentation;

  @override
  void initState() {
    super.initState();
    _bindPresentation();
    _bindSelectionCoordination();
  }

  void _bindSelectionCoordination() {
    final controller = widget.interactionController;
    _selectionCoordinator = controller == null
        ? null
        : (_comicCommentSelectionCoordinators[controller] ??=
              _ComicCommentSelectionCoordinator());
    _selectionCoordinator?.addListener(_onActiveSelectionTokenChanged);
    final session = controller?.session;
    if (session != null && session.isCurrent(session.generation)) {
      session.addListener(_onSessionChanged);
    }
  }

  void _unbindSelectionCoordination(
    ComicCommentInteractionController? controller,
  ) {
    final coordinator = _selectionCoordinator;
    coordinator?.removeListener(_onActiveSelectionTokenChanged);
    coordinator?.clearIfOwned(_inlineSelectionToken);
    _selectionCoordinator = null;
    final session = controller?.session;
    if (session != null && session.isCurrent(session.generation)) {
      session.removeListener(_onSessionChanged);
    }
  }

  void _onActiveSelectionTokenChanged(Object? activeToken) {
    if (_inlineSelectionTarget == null || !mounted) return;
    if (!identical(activeToken, _inlineSelectionToken)) {
      setState(() {
        _inlineSelectionTarget = null;
        _inlineSelectionToken = null;
        _inlineSelectionSessionGeneration = null;
      });
    }
  }

  void _onSessionChanged() {
    if (_inlineSelectionTarget == null || !mounted) return;
    final session = widget.interactionController?.session;
    final generation = _inlineSelectionSessionGeneration;
    if (session == null ||
        generation == null ||
        !session.isCurrent(generation)) {
      _exitInlineSelection();
    }
  }

  void _clearLocalInlineSelection({bool suppressExitTap = false}) {
    _selectionCoordinator?.clearIfOwned(
      _inlineSelectionToken,
      suppressExitTap: suppressExitTap,
    );
    _inlineSelectionTarget = null;
    _inlineSelectionToken = null;
    _inlineSelectionSessionGeneration = null;
  }

  void _bindPresentation() {
    _presentation = widget.presentation ?? ComicCommentPostPresentation();
    _presentation.addListener(_onPresentationChanged);
    _convertRatings();
  }

  void _onPresentationChanged() {
    if (mounted) {
      setState(() {});
      _convertRatings();
    }
  }

  @override
  void didUpdateWidget(covariant ComicCommentCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(
      oldWidget.interactionController,
      widget.interactionController,
    )) {
      _unbindSelectionCoordination(oldWidget.interactionController);
      _inlineSelectionTarget = null;
      _inlineSelectionToken = null;
      _inlineSelectionSessionGeneration = null;
      _selectionRouteSession.invalidate();
      _bindSelectionCoordination();
    } else if (oldWidget.sourceTid != widget.sourceTid ||
        oldWidget.projection.sourceItem.pid !=
            widget.projection.sourceItem.pid) {
      _clearLocalInlineSelection();
      _selectionRouteSession.invalidate();
    }
    if (!identical(oldWidget.presentation, widget.presentation) ||
        (widget.presentation == null &&
            !identical(
              oldWidget.projection.sourceItem.sourcePost,
              widget.projection.sourceItem.sourcePost,
            ))) {
      _presentation.removeListener(_onPresentationChanged);
      if (oldWidget.presentation == null) _presentation.dispose();
      _bindPresentation();
    }
  }

  @override
  void dispose() {
    _unbindSelectionCoordination(widget.interactionController);
    _selectionRouteSession.dispose();
    _presentation.removeListener(_onPresentationChanged);
    if (widget.presentation == null) _presentation.dispose();
    super.dispose();
  }

  void _enterInlineSelection(ThreadPostActionTrigger trigger) {
    if (!mounted) return;
    final token = Object();
    final generation = widget.interactionController?.session.generation;
    setState(() {
      if (trigger.zone == ThreadPostSelectionZone.comments) {
        _presentation.commentsExpanded = true;
      } else if (trigger.zone == ThreadPostSelectionZone.ratings) {
        _presentation.ratingsExpanded = true;
      }
      _inlineSelectionToken = token;
      _inlineSelectionSessionGeneration = generation;
      _inlineSelectionTarget = ThreadInlineSelectionTarget(
        pid: widget.projection.sourceItem.pid,
        zone: trigger.zone,
        chunkOrdinal: trigger.chunkOrdinal,
        initialSelectionPosition: trigger.globalPosition,
        session: token,
      );
    });
    _selectionCoordinator?.activate(token);
  }

  void _exitInlineSelection() {
    if (_inlineSelectionTarget == null || !mounted) return;
    _suppressingSelectionExitTap = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _suppressingSelectionExitTap = false;
    });
    setState(() => _clearLocalInlineSelection(suppressExitTap: true));
  }

  Future<void> _openActions(
    ThreadPostActions actions,
    ThreadPostActionTrigger trigger,
  ) async {
    _exitInlineSelection();
    _selectionCoordinator?.dismissActive();
    ThreadPostMutation? mutation;
    final source = widget.projection.sourceItem;
    await widget.interactionController?.perform(
      invoke: (_, current) async {
        mutation = await actions.show(
          sourcePost: source.post,
          displayPost: widget.projection.displayPost,
          onSelectText: () => _enterInlineSelection(trigger),
        );
        return mutation != null;
      },
      refreshPage: () =>
          mutation == ThreadPostMutation.reply ? null : source.sourcePage,
    );
  }

  Future<void> _loadRatings() async {
    final url = widget.projection.sourceItem.post.ratingSummary?.viewAllUrl;
    if (url == null) return;
    final repository = ref.read(threadPostRatingsRepositoryProvider);
    await _presentation.loadRatings(() => repository.loadAll(url));
  }

  Future<void> _convertRatings() async {
    if (_presentation.ratings.details == null) return;
    final mode = ref.read(appServerContentConversionModeProvider);
    final converter = ref.read(textConverterProvider(mode));
    final service = ref.read(plainTextBatchConversionServiceProvider);
    await _presentation.convertRatings(
      identity: (mode, converter.id),
      convert: (details) async {
        final collector = ThreadPlainTextCollector();
        final slots = ThreadRatingDetailsTextSlots.collect(details, collector);
        final values = await service.convertAll(
          sources: collector.sources,
          converter: converter,
        );
        return slots.build(details, values);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final post = _postForComment();
    final renderContext = widget.renderContext ?? _ensureRenderContext(context);
    final controller = widget.interactionController;
    final source = widget.projection.sourceItem;
    final read = controller?.session.state.result?.reads[source.sourcePage];
    final ownerGeneration = controller?.session.generation;
    bool current() =>
        mounted &&
        controller != null &&
        controller.session.isCurrent(ownerGeneration!);
    final actions = read == null
        ? null
        : ThreadPostActions(
            context: context,
            ref: ref,
            target: ThreadPostActionContext(
              tid: widget.sourceTid,
              fid: read.data.fid,
              subject: read.data.subject,
              page: source.sourcePage,
              capabilities: read.capabilities,
              sourceUri: Uri.tryParse(read.data.desktopUrl ?? ''),
            ),
            isCurrent: current,
            imageReferer: widget.imageReferer,
          );
    final selectionNavigation = read == null
        ? null
        : ThreadPostNavigation(
            context: context,
            ref: ref,
            tid: widget.sourceTid,
            imageReferer: widget.imageReferer,
            isCurrent: current,
            routeSession: _selectionRouteSession,
          );
    final activeSelection =
        _inlineSelectionTarget != null &&
            (controller == null ||
                (_inlineSelectionSessionGeneration != null &&
                    controller.session.isCurrent(
                      _inlineSelectionSessionGeneration!,
                    )))
        ? _inlineSelectionTarget
        : null;
    final selectionWriter = activeSelection == null
        ? null
        : ref.watch(clipboardTextWriterProvider);
    ref.listen(appServerContentConversionModeProvider, (_, next) {
      _convertRatings();
    });
    bool blocksNavigationTap() =>
        activeSelection != null ||
        _suppressingSelectionExitTap ||
        (_selectionCoordinator?.blocksNavigationTap ?? false);
    final card = ThreadPostCard(
      key: Key('comic-comment-card-${widget.projection.sourceItem.pid}'),
      post: post,
      state: null,
      imageReferer: widget.imageReferer,
      palette: ThreadDetailNativePalette.resolve(Theme.of(context)),
      ratingsViewState: _presentation.displayRatings,
      ratingsExpanded: _presentation.ratingsExpanded,
      onRatingsExpansionChanged: (value) {
        if (blocksNavigationTap()) return;
        setState(() {
          _presentation.ratingsExpanded = value;
        });
      },
      commentsExpanded: _presentation.commentsExpanded,
      onCommentsExpansionChanged: (value) {
        if (blocksNavigationTap()) return;
        setState(() {
          _presentation.commentsExpanded = value;
        });
      },
      onOpenAuthorProfile: actions == null
          ? null
          : (value) {
              if (blocksNavigationTap()) return;
              actions.navigation.openAuthor(value);
            },
      onOpenCommentAuthorProfile: actions == null
          ? null
          : (value) {
              if (blocksNavigationTap()) return;
              actions.navigation.openCommentAuthor(value);
            },
      onOpenRatingAuthorProfile: actions == null
          ? null
          : (value) {
              if (blocksNavigationTap()) return;
              actions.navigation.openRatingAuthor(value);
            },
      onOpenPostLink: actions == null
          ? null
          : (url) {
              if (blocksNavigationTap()) return;
              actions.navigation.openLink(url);
            },
      onOpenPostImages: actions == null
          ? null
          : (value, request) {
              if (blocksNavigationTap()) return;
              actions.navigation.openImages(value, request);
            },
      onCopyActionUrl: actions?.navigation.copyUrl,
      onLoadAllRatings:
          read?.capabilities.supports(ThreadDetailCapability.ratingSummary) ==
              true
          ? (_) {
              if (blocksNavigationTap()) return;
              _loadRatings();
            }
          : null,
      onOpenPostActionsWithTrigger: actions == null
          ? null
          : (trigger) => _openActions(actions, trigger),
      inlineSelectionTarget: activeSelection,
      onExitInlineSelection: _exitInlineSelection,
      onOpenSelectedPostLink: selectionNavigation?.openSelectedLink,
      isSelectionCurrent: current,
      clipboardTextWriter: selectionWriter,
      avatarFallbackPolicy: ForumAvatarFallbackPolicy.localDefaultAvatar,
      renderContext: renderContext,
    );
    // Keep PopScope unconditionally mounted so entering or exiting inline
    // selection never remounts ThreadPostCard or shifts its coordinates.
    return PopScope<void>(
      canPop: activeSelection == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && activeSelection != null) {
          _exitInlineSelection();
        }
      },
      child: card,
    );
  }

  ThreadPost _postForComment() =>
      ComicCommentCard.toThreadPost(widget.projection);

  ThreadPostRenderContext _ensureRenderContext(BuildContext context) {
    final palette = ThreadDetailNativePalette.resolve(Theme.of(context));
    final identity = (
      sourceTid: widget.sourceTid.trim(),
      imageReferer: widget.imageReferer,
      brightness: Theme.of(context).brightness,
      palette: palette.card.toARGB32(),
    );
    if (_ownedRenderContextIdentity != identity ||
        _ownedRenderContext == null) {
      _ownedRenderContextIdentity = identity;
      _ownedRenderContext = ThreadPostRenderContext(
        palette: palette,
        imageReferer: widget.imageReferer,
        bodyPresentationFor: (_) => _presentation.body,
        imageFallbackAspectRatioFor: (_, _, request) =>
            _presentation.imageAspectRatio(request.cacheKey),
        onBlockImageResolved: (_, _, request, size) =>
            _presentation.recordImageSize(request.cacheKey, size),
        renderOwnerFor: (post) => ThreadPostRenderContext.commentRenderOwner(
          sourceTid: widget.sourceTid,
          pid: post.pid,
        ),
      );
    }
    return _ownedRenderContext!;
  }
}
