import 'package:flutter/material.dart';
import 'package:y300/features/content_rendering_shared/content_rendering.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:y300/features/cache/domain/models/forum_image_load_spec.dart';
import 'package:y300/features/cache/domain/models/image_cache_models.dart';
import 'package:y300/features/cache/domain/services/forum_image_precache_service.dart';
import 'package:yamibo_forum_client/yamibo_forum_client_contracts.dart';
import 'package:y300/features/thread/domain/models/thread_image_open_models.dart';
import 'package:y300/features/thread/presentation/html_rendering/thread_html_image_reader_bridge.dart';
import 'package:y300/l10n/app_localizations.dart';
import 'package:y300/features/thread/presentation/services/thread_body_reading_coordinator.dart';
import 'package:y300/features/thread/presentation/services/thread_body_reading_image_host.dart';
import 'package:y300/features/thread/presentation/services/thread_body_presentation.dart';
import 'package:y300/features/thread/presentation/widgets/thread_detail_entry_reveal.dart';

typedef ThreadPostHtmlFirstImageFallback = void Function(
  ThreadPost post,
  ForumHtmlImageRequest request,
);

typedef ThreadPreparedBodyHandoff = bool Function(
  BuildContext context,
  ForumHtmlPreparationRequest request,
  ForumHtmlPreparedRenderDocument document,
);
typedef ThreadPreparedBodyPreparerSelector = ForumHtmlRenderPreparer Function(
  ForumHtmlPreparationRequest request,
);
typedef ThreadPostHtmlFirstImageDiagnostics = void Function(
  ThreadPost post,
  ForumHtmlImageRequest request,
  ThreadHtmlImageReaderBridgeResult result,
);

class ThreadPostHtmlFirstBody extends ConsumerStatefulWidget {
  const ThreadPostHtmlFirstBody({
    super.key,
    required this.post,
    this.sourcePost,
    required this.threadId,
    required this.imageReferer,
    required this.onOpenPostLink,
    required this.onOpenPostImage,
    required this.theme,
    this.onImageFallback,
    this.onImageDiagnostics,
    this.onImageLayoutShift,
    this.imageFallbackAspectRatioFor,
    this.onBlockImageResolved,
    this.imageViewportCoordinator,
    this.imageAnchorController,
    this.readingCoordinator,
    this.bodyPresentation,
    this.wholeBodyPresentation,
    this.imagePrecacheService,
    this.fallback,
    this.renderPreparer = const DefaultForumHtmlRenderPreparer(),
    this.preparationExecutor,
    this.onPreparedBody,
    this.preparerSelector,
    this.imageReaderBridge = const ThreadHtmlImageReaderBridge(),
  });

  final ThreadPost post;
  final ThreadPost? sourcePost;
  final String threadId;
  final String imageReferer;
  final ValueChanged<String> onOpenPostLink;
  final void Function(ThreadPost post, ThreadImageOpenRequest request)?
  onOpenPostImage;
  final ForumHtmlThemeContext theme;
  final ThreadPostHtmlFirstImageFallback? onImageFallback;
  final ThreadPostHtmlFirstImageDiagnostics? onImageDiagnostics;
  final void Function(ForumHtmlImageLayoutShift shift)? onImageLayoutShift;
  final double? Function(ForumImageLoadSpec spec, ImageCacheRequest request)?
  imageFallbackAspectRatioFor;
  final void Function(
    ForumImageLoadSpec spec,
    ImageCacheRequest request,
    Size size,
  )?
  onBlockImageResolved;
  final ForumHtmlImageViewportCoordinator? imageViewportCoordinator;
  final ForumHtmlImageAnchorController? imageAnchorController;
  final ThreadBodyReadingCoordinator? readingCoordinator;
  final ForumHtmlBodyPresentation? bodyPresentation;
  final ThreadBodyPresentation? wholeBodyPresentation;
  final ForumImagePrecacheService? imagePrecacheService;
  final Widget? fallback;
  final ForumHtmlRenderPreparer renderPreparer;
  final ForumHtmlPreparationExecutor? preparationExecutor;
  final ThreadPreparedBodyHandoff? onPreparedBody;
  final ThreadPreparedBodyPreparerSelector? preparerSelector;
  final ThreadHtmlImageReaderBridge imageReaderBridge;

  @override
  ConsumerState<ThreadPostHtmlFirstBody> createState() =>
      _ThreadPostHtmlFirstBodyState();
}

class _ThreadPostHtmlFirstBodyState
    extends ConsumerState<ThreadPostHtmlFirstBody> {
  bool _loggedEmptyBody = false;
  String? _lastPreparedLogKey;
  String? _lastRenderFailureLogKey;
  late var _preparation = _createPreparation();

  ForumHtmlPreparationController _createPreparation() =>
      ForumHtmlPreparationController(executor: widget.preparationExecutor)
        ..addListener(_onPreparationChanged);
  final _readingKey = GlobalKey();
  final _readingExpansion = <String, bool>{};
  late var _imageFade = ForumHtmlImageFadeState();
  ThreadBodyReadingImageTracker? _readingImages;
  ForumHtmlImageHost? _readingImageHost;
  Object? _readingIdentity;
  ForumHtmlPreparationRequest? _awaitingHandoff;
  bool _readingReady = false;
  int _readingRevision = 0;
  final _bodyLayoutConsumer = Object();
  ThreadBodyLayoutLease? _bodyLayoutLease;
  ThreadBodyLayoutPhase _bodyLayoutPhase = ThreadBodyLayoutPhase.preparing;
  Object? _entryBodyIdentity;
  bool _entryBodyReady = false;

  void _onPreparationChanged() {
    if (!mounted) return;
    final request = _awaitingHandoff;
    _awaitingHandoff = null;
    if (request != null &&
        request.identity == _preparation.identity &&
        !_preparation.hasError &&
        ref.read(forumHtmlReaderFontBindingProvider).isReady) {
      // The worker has already completed this request. Offer the result before
      // another frame builds a placeholder just to request a parent rebuild.
      final document = _preparation.resolve(request);
      if (document != null && document.safeDisplayPlan?.isChunked == true) {
        widget.onPreparedBody?.call(context, request, document);
      }
    }
    setState(() {});
  }

  @override
  void didUpdateWidget(covariant ThreadPostHtmlFirstBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.preparationExecutor != widget.preparationExecutor) {
      _preparation.dispose();
      _preparation = _createPreparation();
    }
    if (_preparation.hasError) _preparation.reset();
    if (widget.threadId != oldWidget.threadId ||
        widget.post.pid != oldWidget.post.pid ||
        widget.post.message != oldWidget.post.message ||
        widget.imageReferer != oldWidget.imageReferer) {
      _imageFade = ForumHtmlImageFadeState();
    }
    if (!identical(oldWidget.readingCoordinator, widget.readingCoordinator)) {
      oldWidget.readingCoordinator?.unregister(this);
      _clearReading();
    }
    if (!identical(
          oldWidget.wholeBodyPresentation,
          widget.wholeBodyPresentation,
        ) ||
        widget.readingCoordinator != null) {
      _releaseBodyLayout();
    }
  }

  void _releaseBodyLayout() {
    _bodyLayoutLease?.release();
    _bodyLayoutLease = null;
    _bodyLayoutPhase = ThreadBodyLayoutPhase.preparing;
  }

  void _clearReading({bool preserveExpansion = false}) {
    _readingReady = false;
    _readingIdentity = null;
    _readingImageHost = null;
    _readingImages?.dispose();
    _readingImages = null;
    if (!preserveExpansion) _readingExpansion.clear();
    _readingRevision++;
  }

  @override
  void dispose() {
    _releaseBodyLayout();
    widget.readingCoordinator?.unregister(this);
    _readingImages?.dispose();
    _preparation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ThreadEntryBody(ready: () => _entryBodyReady, child: _buildBody(context));

  Widget _buildBody(BuildContext context) {
    final html = widget.post.message.trim();
    final sourcePost = widget.sourcePost ?? widget.post;
    if (html.isEmpty) {
      _entryBodyReady = true;
      _releaseBodyLayout();
      _preparation.reset();
      widget.readingCoordinator?.unregister(this);
      _clearReading();
      if (!_loggedEmptyBody) {
        _loggedEmptyBody = true;
        _logNative(
          'render_empty_body',
          'tid=${widget.threadId} pid=${sourcePost.pid} '
              'postNo=${sourcePost.number} authorId=${sourcePost.authorId}',
        );
      }
      return widget.fallback ?? const SizedBox.shrink();
    }
    final fontBinding = ref.watch(forumHtmlReaderFontBindingProvider);
    final preferences = fontBinding.preferences;
    final textStyle = resolveForumHtmlReaderTextStyle(
      context,
      preferences: preferences,
      theme: widget.theme,
      font: fontBinding.resolvedFont,
    );
    if (!fontBinding.isReady) {
      _releaseBodyLayout();
      widget.readingCoordinator?.unregister(this);
      _clearReading();
      // Font resolution blocks publication, not font-neutral HTML work. A
      // later preference snapshot still retires preparation through identity.
      return _buildHtmlBody(
        html,
        preferences,
        textStyle: textStyle,
        fontIdentity: fontBinding.cacheKey,
        fontReady: false,
      );
    }
    // B-class conversion is owned by the page-level display projector. This
    // boundary only prepares and renders the already projected HTML.
    final presentation = widget.wholeBodyPresentation;
    if (widget.readingCoordinator != null ||
        presentation == null ||
        !presentation.isActive ||
        presentation.html != widget.post.message) {
      _releaseBodyLayout();
      return _buildHtmlBody(
        html,
        preferences,
        textStyle: textStyle,
        fontIdentity: fontBinding.cacheKey,
      );
    }
    late ForumHtmlPreparationRequest request;
    try {
      request = _requestForBody(html, preferences);
    } catch (error, stackTrace) {
      _entryBodyReady = true;
      _releaseBodyLayout();
      _logRenderFailure(
        htmlLength: html.length,
        error: error,
        stackTrace: stackTrace,
      );
      return widget.fallback ?? const ThreadPostHtmlBodyError();
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final lease = presentation.bind(
          consumer: _bodyLayoutConsumer,
          layoutIdentity: (
            request.identity,
            preferences.renderOptions,
            fontBinding.cacheKey,
            textStyle,
            Theme.of(context),
            DefaultTextStyle.of(context).style,
            constraints.maxWidth,
            MediaQuery.textScalerOf(context),
            Directionality.of(context),
            Localizations.localeOf(context),
          ),
        );
        if (!identical(_bodyLayoutLease, lease)) {
          _bodyLayoutLease = lease;
          _bodyLayoutPhase = ThreadBodyLayoutPhase.preparing;
        }
        return ThreadBodyWaitingLayout(
          lease: lease,
          phase: () => _bodyLayoutPhase,
          child: _buildHtmlBody(
            html,
            preferences,
            textStyle: textStyle,
            fontIdentity: fontBinding.cacheKey,
            bodyLayout: lease,
            preparationRequest: request,
          ),
        );
      },
    );
  }

  ForumHtmlPreparationRequest _requestForBody(
    String html,
    ForumHtmlReaderPreferences preferences,
  ) {
    final sourcePost = widget.sourcePost ?? widget.post;
    final sourceId = sourcePost.pid.trim().isEmpty
        ? 'post'
        : sourcePost.pid.trim();
    final baseRequest = ForumHtmlPreparationRequest(
      html: html,
      preferences: preferences,
      theme: widget.theme,
      sourceId: sourceId,
      threadId: widget.threadId,
      imageCacheOwnerId: widget.threadId,
      preparer: widget.renderPreparer,
    );
    final selected = widget.preparerSelector?.call(baseRequest);
    return selected == null || identical(selected, baseRequest.preparer)
        ? baseRequest
        : baseRequest.withPreparer(selected);
  }

  Widget _buildHtmlBody(
    String html,
    ForumHtmlReaderPreferences preferences, {
    required TextStyle textStyle,
    required Object fontIdentity,
    bool fontReady = true,
    ThreadBodyLayoutLease? bodyLayout,
    ForumHtmlPreparationRequest? preparationRequest,
  }) {
    final sourcePost = widget.sourcePost ?? widget.post;
    try {
      final sourceId = sourcePost.pid.trim().isEmpty
          ? 'post'
          : sourcePost.pid.trim();
      final request = preparationRequest ?? _requestForBody(html, preferences);
      final identity = request.identity;
      final entryIdentity = (
        identity,
        fontIdentity,
        textStyle,
        preferences.renderOptions,
      );
      if (_entryBodyIdentity != entryIdentity) {
        _entryBodyIdentity = entryIdentity;
        _entryBodyReady = false;
      }
      if (_preparation.identity != identity) {
        // Retire the previous reading handle before a new asynchronous wait.
        widget.readingCoordinator?.unregister(this);
        _clearReading();
      }
      final preparedDocument = _preparation.resolve(request);
      _awaitingHandoff =
          preparedDocument == null && fontReady && widget.onPreparedBody != null
          ? request
          : null;
      if (preparedDocument == null || !fontReady) {
        _entryBodyReady = false;
        _bodyLayoutPhase = ThreadBodyLayoutPhase.preparing;
        return const ForumHtmlPreparationPlaceholder();
      }
      if (widget.onPreparedBody?.call(context, request, preparedDocument) ==
          true) {
        _entryBodyReady = false;
        _bodyLayoutPhase = ThreadBodyLayoutPhase.preparing;
        widget.readingCoordinator?.unregister(this);
        _clearReading();
        return const ForumHtmlPreparationPlaceholder();
      }
      final coordinator = widget.readingCoordinator;
      final tracked =
          coordinator?.tracks(widget.threadId, sourcePost.pid) == true;
      final imageFade = bodyLayout?.imageFade ?? _imageFade;
      final readingIdentity = (
        identity,
        // Preparation reuse does not remove reading layout/ready invalidation.
        preferences.renderOptions,
        fontIdentity,
        textStyle,
        sourcePost.message,
        widget.imageReferer,
        widget.imagePrecacheService,
        imageFade,
      );
      if (tracked && _readingIdentity != readingIdentity) {
        // A font or image-host change retires layout readiness, while folds
        // still belong to the same prepared HTML document.
        _clearReading(preserveExpansion: true);
        _readingIdentity = readingIdentity;
        _readingImages = ThreadBodyReadingImageTracker(coordinator!.schedule);
        if (preparedDocument.sequence.entries.isNotEmpty) {
          final delegate = ref
              .read(forumHtmlImageHostProvider)
              .forContent(
                threadId: widget.threadId,
                imageReferer: widget.imageReferer,
                imageCacheOwnerId: widget.threadId,
                fallbackAspectRatioFor: widget.imageFallbackAspectRatioFor,
                onBlockImageResolved: widget.onBlockImageResolved,
                imagePrecacheService: widget.imagePrecacheService,
                imageFade: imageFade,
              );
          _readingImageHost = ThreadBodyReadingImageHost(
            delegate: delegate,
            tracker: _readingImages!,
          );
        }
      }
      if (tracked) {
        coordinator!.register(
          ThreadBodyReadingHandle(
            owner: this,
            key: _readingKey,
            tid: widget.threadId,
            pid: sourcePost.pid,
            bodyIdentity: readingIdentity,
            htmlReady: () => _readingReady,
            imagesReady: (viewport) =>
                _readingImages?.readyIn(viewport) ?? true,
            // This boundary measures the current rendered body. Closed folds
            // contribute their visible header, not their unmounted contents.
            finalBoundaryKnown: () => true,
            layoutRevision: () => (
              _readingRevision,
              Object.hashAll(
                _readingExpansion.entries.map(
                  (entry) => (entry.key, entry.value),
                ),
              ),
            ),
          ),
        );
      }
      _logPreparedDocument(
        sourceId: sourceId,
        htmlLength: html.length,
        preparedDocument: preparedDocument,
      );
      final readingRevision = _readingRevision;
      final body = KeyedSubtree(
        key: Key('thread-post-html-first-body-${sourcePost.pid}'),
        child: ForumHtmlWidgetPostRenderer(
          html: html,
          theme: widget.theme,
          textStyle: textStyle,
          preparedDocument: preparedDocument,
          sourceId: sourceId,
          threadId: widget.threadId,
          imageReferer: widget.imageReferer,
          imageCacheOwnerId: widget.threadId,
          imageFallbackAspectRatioFor: widget.imageFallbackAspectRatioFor,
          onBlockImageResolved: widget.onBlockImageResolved,
          imageViewportCoordinator: widget.imageViewportCoordinator,
          imageAnchorController: widget.imageAnchorController,
          bodyPresentation: bodyLayout?.rendering ?? widget.bodyPresentation,
          collapseExpansion: tracked
              ? _readingExpansion
              : (bodyLayout?.rendering ?? widget.bodyPresentation)
                    ?.collapseExpansion,
          imageHost: tracked ? _readingImageHost : null,
          imageFade: imageFade,
          onBodyBuilt: () {
            if (mounted &&
                _preparation.identity == identity &&
                _entryBodyIdentity == entryIdentity) {
              _entryBodyReady = true;
            }
            if (tracked && mounted && readingRevision == _readingRevision) {
              _readingReady = true;
              coordinator!.schedule();
            }
            if (mounted &&
                identical(_bodyLayoutLease, bodyLayout) &&
                _preparation.identity == identity &&
                bodyLayout?.isCurrent == true) {
              _bodyLayoutPhase = ThreadBodyLayoutPhase.built;
            }
          },
          imagePrecacheService: widget.imagePrecacheService,
          preferences: preferences,
          callbacks: ForumHtmlRenderCallbacks(
            onInteraction: !tracked
                ? null
                : () {
                    _readingRevision++;
                    coordinator!.observer.cancelPendingCompletion();
                    coordinator.schedule();
                  },
            onTapUrl: (url) {
              widget.onOpenPostLink(url);
              return true;
            },
            onTapImage:
                widget.onOpenPostImage == null && widget.onImageFallback == null
                ? null
                : (request) =>
                      _handleTapImage(request, preparedDocument.sequence),
            onImageLayoutShift: widget.onImageLayoutShift,
          ),
        ),
      );
      return !tracked
          ? body
          : ThreadBodyReadingBoundary(
              key: _readingKey,
              coordinator: coordinator!,
              child: body,
            );
    } catch (error, stackTrace) {
      _entryBodyReady = true;
      _bodyLayoutPhase = ThreadBodyLayoutPhase.failed;
      _logRenderFailure(
        htmlLength: html.length,
        error: error,
        stackTrace: stackTrace,
      );
      return widget.fallback ?? const ThreadPostHtmlBodyError();
    }
  }

  void _logPreparedDocument({
    required String sourceId,
    required int htmlLength,
    required ForumHtmlPreparedRenderDocument preparedDocument,
  }) {
    if (!kDebugMode) {
      return;
    }
    final key = [
      sourceId,
      htmlLength,
      preparedDocument.preparedHtml.length,
      preparedDocument.sequence.entries.length,
      preparedDocument.totalImageCount,
      preparedDocument.themeSignature,
    ].join(':');
    if (_lastPreparedLogKey == key) {
      return;
    }
    _lastPreparedLogKey = key;
    final sourcePost = widget.sourcePost ?? widget.post;
    final themeStats = preparedDocument.themeAdaptationStats;
    final minimumContrast = themeStats.minimumResultContrast;
    _logNative(
      'render_prepare_success',
      'tid=${widget.threadId} pid=${sourcePost.pid} postNo=${sourcePost.number} '
          'rawLength=$htmlLength preparedLength=${preparedDocument.preparedHtml.length} '
          'totalImages=${preparedDocument.totalImageCount} '
          'readableImages=${preparedDocument.sequence.entries.length} '
          'stickers=${preparedDocument.skippedStickerCount} '
          'nonNetwork=${preparedDocument.skippedNonNetworkCount} '
          'duplicates=${preparedDocument.duplicatedReadableUrlCount} '
          'attachments=${preparedDocument.attachmentTaggedCount} '
          'theme=${widget.theme.brightness.name} '
          'foregrounds=${themeStats.explicitForegroundCount} '
          'foregroundRemapped=${themeStats.remappedForegroundCount} '
          'backgrounds=${themeStats.explicitBackgroundCount} '
          'backgroundRemapped=${themeStats.remappedBackgroundCount} '
          'unsupported=${themeStats.unsupportedColorCount} '
          'concealed=${themeStats.concealedTextRangeCount} '
          'minimumContrast=${minimumContrast?.toStringAsFixed(2) ?? '-'}',
    );
  }

  void _logRenderFailure({
    required int htmlLength,
    required Object error,
    required StackTrace stackTrace,
  }) {
    if (!kDebugMode) {
      return;
    }
    final sourcePost = widget.sourcePost ?? widget.post;
    final key = '${sourcePost.pid}:$htmlLength:$error';
    if (_lastRenderFailureLogKey == key) {
      return;
    }
    _lastRenderFailureLogKey = key;
    _logNative(
      'render_failure',
      'tid=${widget.threadId} pid=${sourcePost.pid} postNo=${sourcePost.number} '
          'rawLength=$htmlLength error=${_oneLine(error.toString())} '
          'stack=${_stackHead(stackTrace)}',
    );
  }

  void _handleTapImage(
    ForumHtmlImageRequest request,
    ForumHtmlReadableImageSequence sequence,
  ) {
    final sourcePost = widget.sourcePost ?? widget.post;
    final result = widget.imageReaderBridge.buildOpenRequest(
      post: sourcePost,
      threadId: widget.threadId,
      imageReferer: widget.imageReferer,
      sequence: sequence,
      imageRequest: request,
    );
    widget.onImageDiagnostics?.call(sourcePost, request, result);
    final openRequest = result.request;
    if (openRequest == null) {
      if (!request.isSticker) {
        widget.onImageFallback?.call(sourcePost, request);
      }
      return;
    }
    final imageOpenHandler = widget.onOpenPostImage;
    if (imageOpenHandler == null) {
      widget.onImageFallback?.call(sourcePost, request);
      return;
    }
    imageOpenHandler(sourcePost, openRequest);
  }

  void _logNative(String stage, String message) {
    debugPrint('[ThreadDetail][native][$stage] $message');
  }

  String _oneLine(String value) {
    return value.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  String _stackHead(StackTrace stackTrace) {
    final text = stackTrace.toString().trim();
    if (text.isEmpty) {
      return '-';
    }
    return _oneLine(text.split('\n').first);
  }
}

/// Production HTML-first thread body.
///
/// Renders prepared HTML and opens images from that document's readable
/// sequence. Preparation failures show a recoverable error block.
class ThreadPostHtmlBody extends StatelessWidget {
  const ThreadPostHtmlBody({
    super.key,
    required this.post,
    this.sourcePost,
    required this.threadId,
    required this.imageReferer,
    required this.onOpenPostLink,
    required this.onOpenPostImage,
    required this.theme,
    this.onImageFallback,
    this.onImageDiagnostics,
    this.onImageLayoutShift,
    this.imageFallbackAspectRatioFor,
    this.onBlockImageResolved,
    this.imageViewportCoordinator,
    this.imageAnchorController,
    this.readingCoordinator,
    this.bodyPresentation,
    this.wholeBodyPresentation,
    this.imagePrecacheService,
    this.renderPreparer = const DefaultForumHtmlRenderPreparer(),
    this.preparationExecutor,
    this.onPreparedBody,
    this.preparerSelector,
    this.imageReaderBridge = const ThreadHtmlImageReaderBridge(),
  });

  final ThreadPost post;
  final ThreadPost? sourcePost;
  final String threadId;
  final String imageReferer;
  final ValueChanged<String> onOpenPostLink;
  final void Function(ThreadPost post, ThreadImageOpenRequest request)?
  onOpenPostImage;
  final ForumHtmlThemeContext theme;
  final ThreadPostHtmlFirstImageFallback? onImageFallback;
  final ThreadPostHtmlFirstImageDiagnostics? onImageDiagnostics;
  final void Function(ForumHtmlImageLayoutShift shift)? onImageLayoutShift;
  final double? Function(ForumImageLoadSpec spec, ImageCacheRequest request)?
  imageFallbackAspectRatioFor;
  final void Function(
    ForumImageLoadSpec spec,
    ImageCacheRequest request,
    Size size,
  )?
  onBlockImageResolved;
  final ForumHtmlImageViewportCoordinator? imageViewportCoordinator;
  final ForumHtmlImageAnchorController? imageAnchorController;
  final ThreadBodyReadingCoordinator? readingCoordinator;
  final ForumHtmlBodyPresentation? bodyPresentation;
  final ThreadBodyPresentation? wholeBodyPresentation;
  final ForumImagePrecacheService? imagePrecacheService;
  final ForumHtmlRenderPreparer renderPreparer;
  final ForumHtmlPreparationExecutor? preparationExecutor;
  final ThreadPreparedBodyHandoff? onPreparedBody;
  final ThreadPreparedBodyPreparerSelector? preparerSelector;
  final ThreadHtmlImageReaderBridge imageReaderBridge;

  @override
  Widget build(BuildContext context) {
    return ThreadPostHtmlFirstBody(
      post: post,
      sourcePost: sourcePost,
      threadId: threadId,
      imageReferer: imageReferer,
      onOpenPostLink: onOpenPostLink,
      onOpenPostImage: onOpenPostImage,
      theme: theme,
      onImageFallback: onImageFallback,
      onImageDiagnostics: onImageDiagnostics,
      onImageLayoutShift: onImageLayoutShift,
      imageFallbackAspectRatioFor: imageFallbackAspectRatioFor,
      onBlockImageResolved: onBlockImageResolved,
      imageViewportCoordinator: imageViewportCoordinator,
      imageAnchorController: imageAnchorController,
      readingCoordinator: readingCoordinator,
      bodyPresentation: bodyPresentation,
      wholeBodyPresentation: wholeBodyPresentation,
      imagePrecacheService: imagePrecacheService,
      renderPreparer: renderPreparer,
      preparationExecutor: preparationExecutor,
      onPreparedBody: onPreparedBody,
      preparerSelector: preparerSelector,
      imageReaderBridge: imageReaderBridge,
    );
  }
}

class ThreadPostHtmlBodyError extends StatelessWidget {
  const ThreadPostHtmlBodyError({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      key: const Key('thread-post-html-body-error'),
      decoration: BoxDecoration(
        color: colors.errorContainer.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Text(
          AppLocalizations.of(context).threadHtmlRenderFailed,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: colors.onErrorContainer),
        ),
      ),
    );
  }
}
