import 'dart:async';

import 'package:continuous_image_geometry/continuous_image_geometry.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show RenderAbstractViewport, ScrollCacheExtent;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:y300/features/cache/data/providers/image_cache_providers.dart';
import 'package:y300/features/library_shared/presentation/reader/reader.dart';
import 'package:y300/features/reader_shared/data/export/reader_image_export_providers.dart';
import 'package:y300/features/reader_shared/domain/continuous_image/continuous_image.dart';
import 'package:y300/features/reader_shared/domain/export/reader_image_export.dart';
import 'package:y300/features/reader_shared/domain/metrics/reader_performance_metrics.dart';
import 'package:y300/features/reader_shared/domain/reader_preferences/reader_preferences.dart';
import 'package:y300/features/reader_shared/presentation/continuous_image/continuous_image_reader_view.dart';
import 'package:y300/features/reader_shared/presentation/continuous_image/continuous_image_viewport_tracker.dart';
import 'package:y300/features/reader_shared/presentation/engine/reader_capability.dart';
import 'package:y300/features/reader_shared/presentation/engine/reader_display_settings_sheet.dart';
import 'package:y300/features/reader_shared/presentation/engine/reader_image_session_coordinator.dart';
import 'package:y300/features/reader_shared/presentation/engine/reader_page_indicator_overlay.dart';
import 'package:y300/features/reader_shared/presentation/engine/reader_paged_image_fit_surface.dart';
import 'package:y300/features/reader_shared/presentation/engine/reader_position_state.dart';
import 'package:y300/features/reader_shared/presentation/engine/reader_restore_coordinator.dart';
import 'package:y300/features/reader_shared/presentation/engine/reader_seek_coordinator.dart';
import 'package:y300/features/reader_shared/presentation/engine/reader_tail_surface.dart';
import 'package:y300/features/reader_shared/presentation/engine/reader_tail_action_controller.dart';
import 'package:y300/features/reader_shared/presentation/engine/reader_vertical_position_driver.dart';
import 'package:y300/features/reader_shared/presentation/engine/reader_vertical_compensation_coordinator.dart';
import 'package:y300/features/reader_shared/presentation/engine/reader_zoomable_image.dart';
import 'package:y300/features/reader_shared/presentation/reader_preferences/reader_preferences_provider.dart';
import 'package:y300/features/reader_shared/presentation/reader_text_resolver.dart';
import 'package:y300/features/reader_shared/presentation/services/reader_image_session_preload_coordinator.dart';
import 'package:y300/features/reader_shared/presentation/services/reader_image_session_store.dart';
import 'package:y300/l10n/app_localizations.dart';

/// 通用图片阅读壳：垂直/横向模式、缩放、overlay 工具栏、进度滑块、页码浮层、
/// 显示设置、滚动锚定补偿、解码预热。
///
/// 引擎零业务知识，一切业务差异（标题、章节、书签、缓存、过场卡、图片内容本体、
/// 阅读进度落地）通过 [ReaderCapability] 注入。漫画与帖子图片阅读器共用本引擎。
///
/// 行为对齐自原 `ComicReaderPage`：滚动锚定/补偿、滑块 commit 状态机、PageController
/// 同步等时序敏感逻辑均按原实现迁移，仅把业务部分替换为能力回调。
class ImageReaderEngine extends ConsumerStatefulWidget {
  const ImageReaderEngine({
    super.key,
    required this.capability,
    this.flowPolicy = ContinuousImageFlowPolicy.comicVerticalReading,
    this.listKey = const Key('image-reader-engine-image-list'),
    this.pageKey = const Key('image-reader-engine-page-view'),
    this.slotKeyPrefix = 'image-reader-engine-image-slot',
  });

  final ReaderCapability capability;
  final ContinuousImageFlowPolicy flowPolicy;
  final Key listKey;
  final Key pageKey;
  final String slotKeyPrefix;

  @override
  ConsumerState<ImageReaderEngine> createState() => _ImageReaderEngineState();
}

class _ImageReaderEngineState extends ConsumerState<ImageReaderEngine>
    with WidgetsBindingObserver
    implements ReaderEngineActions {
  late ScrollController _scrollController;
  int _scrollControllerSessionGeneration = -1;
  PageController? _pageController;
  String? _pageControllerOwnerId;
  late final ReaderOverlayController _overlayController;
  late final ReaderGestureCoordinator _gestureCoordinator;
  late final ValueNotifier<bool> _zoomGate;
  late final ValueNotifier<int> _activePagedIndex;
  ScrollHoldController? _pagedZoomScrollHold;
  final Map<int, bool> _pagedHorizontalOverflowByIndex = <int, bool>{};
  final Map<String, ContinuousImageDimensions> _resolvedDimensionsByItemId =
      <String, ContinuousImageDimensions>{};

  int _lastKnownIndex = 0;
  ReaderSequencePosition _pagedPosition = const ReaderSequencePosition.image(0);
  final Set<int> _chapterBoundaryPointers = <int>{};
  ({ScrollController controller, double distance})? _previousBoundaryPull;
  final Set<String> _reportedTailSurfaceKeys = <String>{};
  final Set<String> _reportedAdvanceSurfaceKeys = <String>{};
  final Set<String> _reportedAdjacentPreloadKeys = <String>{};
  final ReaderTailActionController _tailActionController =
      ReaderTailActionController();

  final ReaderSeekCoordinator _seekCoordinator = ReaderSeekCoordinator();
  final ReaderRestoreCoordinator _restoreCoordinator =
      ReaderRestoreCoordinator();
  int? get _sliderPreviewIndex => _seekCoordinator.previewIndex;
  bool get _isSliderCommitInFlight => _seekCoordinator.isSliderLocked;
  int? get _pendingCommittedIndex => _seekCoordinator.pendingIndex;
  int get _seekGeneration => _seekCoordinator.generation;

  final ValueNotifier<bool> _pageIndicatorHighlighted = ValueNotifier(false);
  bool _pageIndicatorVisible = false;
  Timer? _pageIndicatorDimTimer;

  final Set<int> _reportedVisibleImageIndexes = <int>{};

  final ReaderImageSessionCoordinator _readerSession =
      ReaderImageSessionCoordinator();
  String? get _lastOwnerId => _readerSession.current?.ownerId;
  int? get _lastContentRevision => _readerSession.current?.revision;
  int get _readerSessionGeneration => _readerSession.generation;
  ReaderPositionState? _positionState;
  bool _exitFlushed = false;
  Future<void>? _exitFlushFuture;

  int _verticalViewportPrimedGeneration = -1;
  ReaderModePreference _diagnosticMode = ReaderModePreference.vertical;
  bool _positionRetryScheduled = false;
  String? _exportingIdentity;
  final Set<String> _imageRetryInFlight = <String>{};
  bool _isAppResumed = true;
  bool _wasBackgrounded = false;
  bool _isCurrentRoute = true;
  bool _pendingForegroundRecovery = false;

  // 连续图片高度/锚定基础设施（迁移自 ComicReaderPage）。
  static const ContinuousImageLayoutResolver _layoutResolver =
      ContinuousImageLayoutResolver();
  static const ContinuousImageViewportTracker _viewportTracker =
      ContinuousImageViewportTracker(layoutResolver: _layoutResolver);
  static const ContinuousImageScrollAnchorCoordinator _anchorCoordinator =
      ContinuousImageScrollAnchorCoordinator(layoutResolver: _layoutResolver);
  final InMemoryContinuousImageExtentRegistry _extentRegistry =
      InMemoryContinuousImageExtentRegistry();
  late final ReaderImageSessionStore _imageSessionStore;
  late final ReaderImageSessionPreloadCoordinator _sessionPreloadCoordinator;
  late final ReaderVerticalPositionDriver _verticalPositionDriver;
  final ReaderPerformanceMetricsCollector _performanceMetrics =
      ReaderPerformanceMetricsCollector();
  final Map<String, GlobalKey> _verticalItemAnchors = <String, GlobalKey>{};

  List<ContinuousImageItem> _latestItems = const <ContinuousImageItem>[];
  ContinuousImageLayoutIndex? _verticalLayoutIndex;
  List<ContinuousImageItem>? _indexedItems;
  double? _indexedWidth;
  final _verticalCompensation = ReaderVerticalCompensationCoordinator();

  ReaderCapability get _capability => widget.capability;

  ReaderTailSurface? get _tailSurface => _capability.tailSurface;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycleState = WidgetsBinding.instance.lifecycleState;
    _isAppResumed =
        lifecycleState == null || lifecycleState == AppLifecycleState.resumed;
    _scrollController = _createScrollController();
    _tailActionController.addListener(_onTailActionChanged);
    _overlayController = ReaderOverlayController()
      ..addListener(_onOverlayVisibilityChanged);
    _gestureCoordinator = ReaderGestureCoordinator(
      doubleTapTimeout: ReaderPagedTurnMotion.tapConfirmationDelay,
    )..addPointerListener(_onChapterBoundaryPointer);
    _zoomGate = ValueNotifier<bool>(false);
    _activePagedIndex = ValueNotifier<int>(0);
    _imageSessionStore = ReaderImageSessionStore();
    _sessionPreloadCoordinator = ReaderImageSessionPreloadCoordinator(
      sessionStore: _imageSessionStore,
      onScheduled: _recordSessionPreloadScheduled,
      onResult: _recordSessionPreload,
      performanceMetrics: _performanceMetrics,
    );
    _verticalPositionDriver = ReaderVerticalPositionDriver(
      isReady: () => mounted && _scrollController.hasClients,
      currentOffset: () => _scrollController.offset,
      clampOffset: _clampVerticalOffset,
      jumpTo: (offset) => _scrollController.jumpTo(offset),
      estimateOffset: _estimateVerticalOffset,
      exactOffset: _resolveExactVerticalOffset,
      waitForLayout: _waitForVerticalLayout,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _verticalCompensation.close();
    _readerSession.close();
    _restoreCoordinator.close();
    _seekCoordinator.close();
    if (!_exitFlushed) {
      unawaited(_capability.onExit());
    }
    _scrollController
      ..removeListener(_onVerticalScroll)
      ..removeListener(_tailActionController.schedule)
      ..dispose();
    _releasePagedZoomScrollHold();
    _pageController?.dispose();
    _overlayController
      ..removeListener(_onOverlayVisibilityChanged)
      ..dispose();
    _gestureCoordinator.dispose();
    _zoomGate.dispose();
    _activePagedIndex.dispose();
    _pageIndicatorDimTimer?.cancel();
    _pageIndicatorHighlighted.dispose();
    _verticalPositionDriver.dispose();
    _sessionPreloadCoordinator.dispose();
    _imageSessionStore.dispose();
    _disposeTailSurface();
    _tailActionController.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    final becameCurrent = isCurrent && !_isCurrentRoute;
    _isCurrentRoute = isCurrent;
    if (becameCurrent && _pendingForegroundRecovery && _isAppResumed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _tryRecoverAfterForegroundResume();
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _isAppResumed = false;
      _wasBackgrounded = true;
      _sessionPreloadCoordinator.pauseBackgroundPreloads();
      _capability.onAppPaused();
      return;
    }
    if (state == AppLifecycleState.resumed) {
      _isAppResumed = true;
      if (_wasBackgrounded) {
        _wasBackgrounded = false;
        _pendingForegroundRecovery = true;
        _tryRecoverAfterForegroundResume();
      }
    }
  }

  void _tryRecoverAfterForegroundResume() {
    if (!mounted ||
        !_isAppResumed ||
        !_isCurrentRoute ||
        !_pendingForegroundRecovery) {
      return;
    }
    _pendingForegroundRecovery = false;
    _recoverAfterForegroundResume();
  }

  void _recoverAfterForegroundResume() {
    if (!mounted || !_isAppResumed || !_isCurrentRoute) {
      return;
    }
    final items = _latestItems;
    final session = _readerSession.current;
    if (items.isEmpty || session == null || !_isCurrentImageSession(session)) {
      return;
    }
    _sessionPreloadCoordinator.clearFailedTasks();
    final focusIndex = _lastKnownIndex.clamp(0, items.length - 1).toInt();
    final minIndex = (focusIndex - 1).clamp(0, items.length - 1).toInt();
    final maxIndex = (focusIndex + 3).clamp(0, items.length - 1).toInt();
    final failedInWindow =
        _imageSessionStore
            .failedItemIndices()
            .where((index) => index >= minIndex && index <= maxIndex)
            .toList()
          ..sort((left, right) {
            final dist = (left - focusIndex).abs().compareTo(
              (right - focusIndex).abs(),
            );
            if (dist != 0) {
              return dist;
            }
            // Prefer recovering images ahead of the current page in forward reading.
            return right.compareTo(left);
          });
    for (final index in failedInWindow) {
      unawaited(_retrySessionImage(index));
    }
    _submitSessionPreloadWindow(
      focusIndex: focusIndex,
      scrollDirection: ContinuousImageScrollDirection.idle,
    );
  }

  void _onTailActionChanged() {
    if (mounted) setState(() {});
  }
  // ENGINE_BODY_PLACEHOLDER

  @override
  Widget build(BuildContext context) {
    final preferencesState = ref.watch(readerPreferencesControllerProvider);
    final preferences = preferencesState.value ?? ReaderPreferences.defaults();
    final mode = _readerMode(preferences);
    final content = _capability.content;
    _diagnosticMode = preferences.readerMode;

    if (content.isEmpty) {
      _verticalCompensation.deactivate();
      return Scaffold(
        body: Center(child: Text(AppLocalizations.of(context).readerNoImages)),
      );
    }

    final positionState = _resetIfOwnerChanged(content, preferences.readerMode);
    _syncScrollControllerIfNeeded();
    _syncPageControllerIfNeeded(
      mode,
      positionState.needsInitialRestore && _startsOnPagedTail(content)
          ? content.length
          : positionState.committedLogicalIndex,
      content.ownerId,
    );
    _restorePositionIfNeeded(mode, preferences.readerMode, content);

    final total = content.length;
    final session = _readerSession.current!;
    final engineContext = _engineContext(preferences, total);
    final chapterNav = _capability.chapterNav(engineContext);
    final tail = _tailSurface;
    final actionSurface = tail is ReaderTailActionSurface
        ? tail as ReaderTailActionSurface
        : null;
    _tailActionController.configure(
      identity: (content.ownerId, tail, preferences.readerMode),
      surface: actionSurface,
      vertical: mode == ContinuousImageReaderMode.vertical,
      pagedVisible: _pagedPosition.isTail,
    );
    _pageIndicatorVisible =
        !_overlayController.isMenuVisible &&
        !_tailActionController.visible &&
        preferences.showPageIndicator;
    if (!_pageIndicatorVisible) {
      _pageIndicatorDimTimer?.cancel();
      _pageIndicatorDimTimer = null;
      _pageIndicatorHighlighted.value = false;
    }

    // Chrome and viewport must retire together: a chapter can change while a
    // modal is dismissing and the old tail's semantics are still offstage.
    return Scaffold(
      key: ValueKey<int>(_readerSessionGeneration),
      body: Stack(
        children: [
          ReaderOverlayScaffold(
            controller: _overlayController,
            gestureCoordinator: _gestureCoordinator,
            topBar: _buildTopBar(engineContext),
            bottomBar: _buildBottomBar(engineContext, preferences, chapterNav),
            onLeftTap: mode == ContinuousImageReaderMode.vertical
                ? null
                : () => _turnPageByTap(
                    mode: preferences.readerMode,
                    session: session,
                    isLeftTap: true,
                  ),
            onRightTap: mode == ContinuousImageReaderMode.vertical
                ? null
                : () => _turnPageByTap(
                    mode: preferences.readerMode,
                    session: session,
                    isLeftTap: false,
                  ),
            bottomSafeFraction: mode == ContinuousImageReaderMode.vertical
                ? 0.2
                : 0,
            tapZonesBlockedListenable: _zoomGate,
            child: _buildContentLayer(
              context: context,
              content: content,
              mode: mode,
              preferences: preferences,
              engineContext: engineContext,
              hasPreviousChapter: chapterNav?.hasPrevious ?? false,
            ),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: _pageIndicatorHighlighted,
            builder: (context, highlighted, _) => ReaderPageIndicatorOverlay(
              visible: _pageIndicatorVisible,
              highlighted: highlighted,
              currentPage: (_sliderPreviewIndex ?? _lastKnownIndex) + 1,
              totalPages: total,
              positionLabel: _sequencePositionLabel(),
            ),
          ),
          if (actionSurface != null)
            ReaderTailActionOverlay(
              key: ValueKey(_tailActionController.identity),
              controller: _tailActionController,
              surface: actionSurface,
              menuVisible: _overlayController.isMenuVisible,
            ),
        ],
      ),
    );
  }

  Widget _buildVertical(
    ReaderContent content,
    ReaderPreferences preferences,
    ReaderEngineContext engineContext, {
    required bool hasPreviousChapter,
  }) {
    final session = _readerSession.current!;
    final scrollController = _scrollController;
    _verticalCompensation.bind(
      session: session,
      controller: scrollController,
      // Explicit seek/restore owns its own layout corrections while active.
      isCurrent: () =>
          _isCurrentVerticalSessionToken(session, scrollController) &&
          !_isSliderCommitInFlight &&
          !(_positionState?.needsInitialRestore ?? true),
    );
    final pageSpacing = preferences.pageSpacing.clamp(0.0, 48.0).toDouble();
    final items = _applyVerticalPageSpacing(
      _applyResolvedVerticalDimensions(content.items),
      pageSpacing,
    );
    _scheduleVerticalPageSpacingCompensation(pageSpacing: pageSpacing);
    _latestItems = items;
    _syncVerticalItemAnchors(items);
    final verticalTrailing = _buildVerticalTrailingSpec(engineContext);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_isCurrentVerticalSessionToken(session, scrollController)) {
        _verticalCompensation.syncPosition();
        if (_verticalViewportPrimedGeneration != _readerSessionGeneration) {
          // A ListView may build cached rows without scrolling. Resolve the
          // initial viewport here so only the actual reading position is
          // reported to the business capability. This is once per owner;
          // running it on every rebuild can create a persistent UI loop while
          // image extents are settling.
          _onVerticalScroll();
        }
        _submitSessionPreloadWindow(
          focusIndex: _lastKnownIndex,
          scrollDirection: ContinuousImageScrollDirection.idle,
        );
      }
    });
    final reader = NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (_isCurrentVerticalSessionToken(session, scrollController)) {
          _onVerticalScrollNotification(notification);
          if (hasPreviousChapter &&
              notification.metrics.axis == Axis.vertical) {
            _trackPreviousBoundaryPull(notification, scrollController);
          }
        }
        return false;
      },
      child: ContinuousImageReaderView(
        items: items,
        mode: ContinuousImageReaderMode.vertical,
        scrollController: scrollController,
        verticalPhysics: hasPreviousChapter
            ? const AlwaysScrollableScrollPhysics()
            : null,
        scrollCacheExtent: ScrollCacheExtent.pixels(
          MediaQuery.sizeOf(context).height *
              widget.flowPolicy.viewportCacheExtentFactor,
        ),
        layoutResolver: _layoutResolver,
        onExtentResolved: (extent) => _recordExtent(extent, session: session),
        verticalListKey: widget.listKey,
        slotKeyPrefix: widget.slotKeyPrefix,
        verticalItemAnchorKeyBuilder: (item, _) =>
            _verticalItemAnchors[item.id]!,
        verticalTrailingBuilder: verticalTrailing.builder,
        verticalTrailingItemCount: verticalTrailing.itemCount,
        verticalTrailingItemBuilder: verticalTrailing.indexedBuilder,
        itemBuilder: (context, item, index, {required paged}) {
          return _buildImage(item, index, preferences, paged: false);
        },
      ),
    );
    return ReaderZoomableImage(
      key: const Key('image-reader-engine-vertical-zoom-surface'),
      gestureCoordinator: _gestureCoordinator,
      behavior: ReaderZoomBehavior.continuousVertical,
      onZoomStateChanged: _onVerticalReaderZoomStateChanged,
      child: reader,
    );
  }

  Widget _buildPaged(
    ReaderContent content,
    ReaderPreferences preferences, {
    required bool hasPreviousChapter,
  }) {
    _verticalCompensation.deactivate();
    final items = content.items;
    final tail = _tailSurface;
    final pageController = _pageController;
    final session = _readerSession.current;
    _latestItems = items;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_isCurrentImageSession(session) &&
          identical(pageController, _pageController)) {
        _precachePagedWindow(_lastKnownIndex);
      }
    });
    final reader = ContinuousImageReaderView(
      key: ValueKey<String>('reader-paged-owner-${content.ownerId}'),
      items: items,
      mode: ContinuousImageReaderMode.horizontal,
      pageController: pageController,
      horizontalPhysics: _pagedHorizontalOverflowActive(preferences)
          ? const NeverScrollableScrollPhysics()
          : const PageScrollPhysics(),
      reverse: preferences.readerMode == ReaderModePreference.rtl,
      onPageChanged: pageController == null
          ? null
          : (pageIndex) {
              if (_isCurrentImageSession(session)) {
                unawaited(
                  _onPageChanged(
                    pageIndex,
                    ownerId: content.ownerId,
                    pageController: pageController,
                  ),
                );
              }
            },
      horizontalPageKey: widget.pageKey,
      horizontalPagePadding: EdgeInsets.all(
        preferences.pageSpacing.clamp(0.0, 48.0).toDouble(),
      ),
      horizontalTrailingBuilder: tail == null
          ? null
          : (context) => _buildPagedTail(context, tail),
      horizontalAdvanceBuilder: tail == null || !tail.hasAdvance
          ? null
          : (context) => _buildPagedAdvance(context, tail),
      layoutResolver: _layoutResolver,
      onExtentResolved: (extent) => _recordExtent(extent, session: session),
      itemBuilder: (context, item, index, {required paged}) {
        return _buildImage(item, index, preferences, paged: true);
      },
    );
    return ReaderPagedSwipeGate(
      blockedListenable: _zoomGate,
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (hasPreviousChapter &&
              notification.depth == 0 &&
              notification.metrics.axis == Axis.horizontal &&
              pageController != null &&
              identical(pageController, _pageController) &&
              _diagnosticMode == preferences.readerMode &&
              session != null &&
              _readerSession.isCurrent(session)) {
            _trackPreviousBoundaryPull(notification, pageController);
          }
          return false;
        },
        child: reader,
      ),
    );
  }

  List<ContinuousImageItem> _applyVerticalPageSpacing(
    List<ContinuousImageItem> items,
    double pageSpacing,
  ) {
    if (items.every((item) => item.spacingAfter == pageSpacing)) {
      return items;
    }
    return List<ContinuousImageItem>.unmodifiable(
      items.map((item) => item.copyWith(spacingAfter: pageSpacing)),
    );
  }

  List<ContinuousImageItem> _applyResolvedVerticalDimensions(
    List<ContinuousImageItem> items,
  ) {
    if (!widget.flowPolicy.updateVisibleItemAspectRatio ||
        _resolvedDimensionsByItemId.isEmpty) {
      return items;
    }
    var changed = false;
    final resolvedItems = items
        .map((item) {
          final dimensions = _resolvedDimensionsByItemId[item.id];
          if (dimensions == null ||
              (item.knownWidth == dimensions.width &&
                  item.knownHeight == dimensions.height &&
                  item.knownDimensionSource ==
                      ContinuousImageDimensionSource.decodedImage)) {
            return item;
          }
          changed = true;
          return item.copyWith(
            knownWidth: dimensions.width,
            knownHeight: dimensions.height,
            knownDimensionSource: ContinuousImageDimensionSource.decodedImage,
          );
        })
        .toList(growable: false);
    return changed
        ? List<ContinuousImageItem>.unmodifiable(resolvedItems)
        : items;
  }

  void _scheduleVerticalPageSpacingCompensation({required double pageSpacing}) {
    final anchorIndex = _latestItems.isEmpty
        ? null
        : _lastKnownIndex.clamp(0, _latestItems.length - 1).toInt();
    final anchorId = anchorIndex == null ? null : _latestItems[anchorIndex].id;
    _verticalCompensation.updatePageSpacing(
      pageSpacing: pageSpacing,
      readAnchorOffset: () {
        if (anchorIndex == null ||
            anchorIndex >= _latestItems.length ||
            _latestItems[anchorIndex].id != anchorId) {
          return null;
        }
        return _resolveExactVerticalOffset(anchorIndex) ??
            _estimateVerticalOffset(anchorIndex);
      },
    );
  }

  Widget _buildImage(
    ContinuousImageItem item,
    int index,
    ReaderPreferences preferences, {
    required bool paged,
  }) {
    final ownerId = item.ownerId;
    final session = _readerSession.current;
    final pageController = _pageController;
    final aspectRatio = paged
        ? _resolvedDimensionsByItemId[item.id]?.aspectRatioOrNull ??
              _layoutResolver.resolveInitialHint(item: item).aspectRatio
        : null;
    final sessionBinding = _imageSessionStore.bindingFor(
      item,
      initialLocalPath: _capability.initialLocalPathFor(item),
    );
    final image = _capability.buildImageContent(
      context,
      ReaderImageBuildSpec(
        item: item,
        index: index,
        paged: paged,
        fit: _imageFitFor(preferences.pageFit),
        sessionBinding: sessionBinding,
        expectedDisplaySize: _expectedImageDisplaySize(
          preferences,
          paged: paged,
          aspectRatio: aspectRatio,
        ),
        loadingIndicatorColor: _loadingIndicatorColor(preferences),
        onDimensionsResolved: (size) => _onImageDimensionsResolved(
          ownerId: ownerId,
          session: session,
          itemId: item.id,
          paged: paged,
          size: size,
        ),
        onRetry: () {
          if (_isCurrentImageSession(session)) {
            unawaited(_retrySessionImage(index, cascadeOnSuccess: true));
          }
        },
      ),
    );
    if (!paged) {
      return image;
    }
    final fittedImage = ReaderPagedImageFitSurface(
      key: ValueKey<String>(
        'reader-paged-fit-$ownerId-${item.id}-'
        '${preferences.pageFit.name}-${preferences.readerMode.name}',
      ),
      ownerId: ownerId,
      itemId: item.id,
      pageIndex: index,
      pageFit: preferences.pageFit,
      readerMode: preferences.readerMode,
      aspectRatio: aspectRatio!,
      onHorizontalOverflowChanged: (hasOverflow) {
        _onPagedHorizontalOverflowChanged(
          ownerId: ownerId,
          session: session,
          pageIndex: index,
          hasOverflow: hasOverflow,
        );
      },
      onEdgeTurnRequested: (intent) {
        _onPagedEdgeTurnRequested(
          ownerId: ownerId,
          session: session,
          sourcePageIndex: index,
          expectedPageController: pageController,
          intent: intent,
        );
      },
      child: image,
    );
    return ReaderZoomableImage(
      key: ValueKey<String>('reader-zoom-surface-${item.id}'),
      gestureCoordinator: _gestureCoordinator,
      activePageIndexListenable: _activePagedIndex,
      pageIndex: index,
      resetToken: '${preferences.pageFit.name}:${preferences.readerMode.name}',
      onZoomStateChanged: (isZoomed) {
        if (_isCurrentImageSession(session)) {
          _onPagedImageZoomStateChanged(index, isZoomed);
        }
      },
      child: fittedImage,
    );
  }

  bool _pagedHorizontalOverflowActive(ReaderPreferences preferences) {
    if (preferences.pageFit != ReaderPageFitPreference.fitHeight ||
        !_pagedPosition.isImage) {
      return false;
    }
    final activeIndex = _pagedPosition.index;
    return activeIndex != null &&
        _pagedHorizontalOverflowByIndex[activeIndex] == true;
  }

  void _onImageDimensionsResolved({
    required String ownerId,
    required ReaderImageSessionToken? session,
    required String itemId,
    required bool paged,
    required Size size,
  }) {
    if (!_isCurrentImageSession(session) ||
        session?.ownerId != ownerId ||
        !size.width.isFinite ||
        !size.height.isFinite ||
        size.width <= 0 ||
        size.height <= 0) {
      return;
    }
    final dimensions = ContinuousImageDimensions(
      width: size.width.round(),
      height: size.height.round(),
    );
    if (!dimensions.isValid ||
        (!paged && !widget.flowPolicy.updateVisibleItemAspectRatio)) {
      return;
    }
    final previous = _resolvedDimensionsByItemId[itemId];
    if (previous?.width == dimensions.width &&
        previous?.height == dimensions.height) {
      return;
    }
    _resolvedDimensionsByItemId[itemId] = dimensions;
    setState(() {});
  }

  void _onPagedHorizontalOverflowChanged({
    required String ownerId,
    required ReaderImageSessionToken? session,
    required int pageIndex,
    required bool hasOverflow,
  }) {
    if (!_isCurrentImageSession(session) || session?.ownerId != ownerId) {
      return;
    }
    final previous = _pagedHorizontalOverflowByIndex[pageIndex] == true;
    if (hasOverflow) {
      _pagedHorizontalOverflowByIndex[pageIndex] = true;
    } else {
      _pagedHorizontalOverflowByIndex.remove(pageIndex);
    }
    if (previous == hasOverflow ||
        !_pagedPosition.isImage ||
        _pagedPosition.index != pageIndex) {
      return;
    }
    setState(() {});
  }

  void _onPagedEdgeTurnRequested({
    required String ownerId,
    required ReaderImageSessionToken? session,
    required int sourcePageIndex,
    required PageController? expectedPageController,
    required ReaderPageTurnIntent intent,
  }) {
    final pageController = _pageController;
    final content = _capability.content;
    if (!_isCurrentImageSession(session) ||
        _zoomGate.value ||
        expectedPageController == null ||
        !identical(pageController, expectedPageController) ||
        !expectedPageController.hasClients ||
        session?.ownerId != ownerId ||
        content.ownerId != ownerId ||
        !_pagedPosition.isImage ||
        _pagedPosition.index != sourcePageIndex ||
        _activePagedIndex.value != sourcePageIndex) {
      return;
    }
    final currentPage = expectedPageController.page;
    if (currentPage == null || (currentPage - sourcePageIndex).abs() > 0.5) {
      return;
    }
    final delta = intent == ReaderPageTurnIntent.next ? 1 : -1;
    final target = sourcePageIndex + delta;
    if (target < 0) {
      if (_chapterBoundaryPointers.length <= 1 && _canTurnAtChapterBoundary) {
        _previousBoundaryPull = (
          controller: expectedPageController,
          distance: ReaderPagedImageFitSurface.edgeTurnThreshold,
        );
        if (_chapterBoundaryPointers.isEmpty) _finishPreviousBoundaryPull();
      }
      return;
    }
    if (target >= _pagedPageCount(content.length)) {
      return;
    }
    if (target < content.length) {
      _promoteSessionSeekTarget(target);
    }
    _animatePagedTurn(expectedPageController, target);
  }

  void _syncVerticalItemAnchors(List<ContinuousImageItem> items) {
    final activeIds = items.map((item) => item.id).toSet();
    _verticalItemAnchors.removeWhere(
      (itemId, _) => !activeIds.contains(itemId),
    );
    for (final item in items) {
      _verticalItemAnchors.putIfAbsent(
        item.id,
        () => GlobalKey(debugLabel: 'reader-vertical-anchor-${item.id}'),
      );
    }
  }

  _ReaderVerticalTrailingSpec _buildVerticalTrailingSpec(
    ReaderEngineContext engineContext,
  ) {
    final tail = _tailSurface;
    final legacyTrailing = _capability.verticalTrailingBuilder(engineContext);
    final tailCount = tail?.verticalItemCount ?? 0;
    if (tailCount <= 0) {
      return _ReaderVerticalTrailingSpec.single(legacyTrailing);
    }
    final hasActionBar = tail is ReaderTailActionSurface;
    return _ReaderVerticalTrailingSpec(
      itemCount:
          tailCount + (hasActionBar ? 1 : 0) + (legacyTrailing == null ? 0 : 1),
      indexedBuilder: (context, index) {
        if (index < tailCount) {
          return _buildVerticalTailItem(context, tail!, index);
        }
        if (legacyTrailing != null && index == tailCount) {
          final trailing = legacyTrailing(context);
          return hasActionBar
              ? ReaderTailVisibilityItem(
                  controller: _tailActionController,
                  identity: _tailActionController.identity,
                  child: trailing,
                )
              : trailing;
        }
        // The measured bar includes SafeArea. Reserve it once, after all
        // content, so it cannot create a gap before the chapter transition.
        return ReaderTailVisibilityItem(
          controller: _tailActionController,
          identity: _tailActionController.identity,
          child: SizedBox(height: _tailActionController.barHeight),
        );
      },
    );
  }

  Widget _buildPagedTail(BuildContext context, ReaderTailSurface tail) {
    _scheduleAdjacentPreloadIfReady(tail);
    return KeyedSubtree(
      key: Key('reader-tail-${tail.id}'),
      child: Padding(
        padding: EdgeInsets.only(
          bottom: tail is ReaderTailActionSurface
              ? _tailActionController.barHeight
              : 0,
        ),
        child: tail.buildPaged(context, _tailActions(tail)),
      ),
    );
  }

  Widget _buildPagedAdvance(BuildContext context, ReaderTailSurface tail) {
    return KeyedSubtree(
      key: Key('reader-tail-advance-${tail.id}'),
      child: tail.buildAdvance(context, _tailActions(tail)),
    );
  }

  Widget _buildVerticalTailItem(
    BuildContext context,
    ReaderTailSurface tail,
    int index,
  ) {
    if (index == 0) {
      _scheduleTailVisible(tail);
    }
    _scheduleAdjacentPreloadIfReady(tail);
    final child = KeyedSubtree(
      key: Key('reader-tail-vertical-${tail.id}-$index'),
      child: tail.buildVerticalItem(context, _tailActions(tail), index),
    );
    if (tail is! ReaderTailActionSurface) return child;
    return ReaderTailVisibilityItem(
      key: ValueKey((_tailActionController.identity, index)),
      controller: _tailActionController,
      identity: _tailActionController.identity,
      child: child,
    );
  }

  ReaderTailActions _tailActions(ReaderTailSurface tail) {
    return ReaderTailActions(
      onRetry: () => _invokeTailCallback(tail, tail.onRetry),
      onAdvance: () => _invokeTailCallback(tail, tail.onAdvance),
    );
  }

  void _scheduleTailVisible(ReaderTailSurface tail) {
    final key = '${_lastOwnerId ?? '-'}:${tail.id}';
    if (!_reportedTailSurfaceKeys.add(key)) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_isCurrentTail(tail)) {
        return;
      }
      _invokeTailCallback(tail, tail.onVerticalVisible);
    });
  }

  void _scheduleAdjacentPreloadIfReady(ReaderTailSurface tail) {
    if (!tail.isAdjacentPreloadReady) {
      return;
    }
    final ownerId = _lastOwnerId;
    if (ownerId == null) {
      return;
    }
    final key = '$ownerId:${tail.id}';
    if (!_reportedAdjacentPreloadKeys.add(key)) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_isCurrentTail(tail)) {
        return;
      }
      unawaited(_prepareAdjacentPreload(tail, key));
    });
  }

  Future<void> _prepareAdjacentPreload(
    ReaderTailSurface tail,
    String key,
  ) async {
    try {
      final plan = await _capability.buildAdjacentPreloadPlan();
      if (!mounted || !_isCurrentTail(tail)) {
        return;
      }
      final ownerId = _lastOwnerId;
      if (ownerId == null || !_reportedAdjacentPreloadKeys.contains(key)) {
        return;
      }
      if (plan == null ||
          plan.images.isEmpty ||
          !_isAppResumed ||
          !_isCurrentRoute) {
        return;
      }
      _sessionPreloadCoordinator.submitAdjacentWindow(
        context: context,
        plan: plan,
        precacheService: ref.read(forumImagePrecacheServiceProvider),
        expectedDisplaySize: _expectedPreloadDisplaySize(),
      );
    } catch (error) {
      // Lookahead is optional: metadata failure must not escape this unawaited
      // task or turn the current image/comment surface into a chapter error.
      // Keep the reported key so rebuilds do not repeatedly retry the request.
      if (!_isCurrentTail(tail) ||
          !_reportedAdjacentPreloadKeys.contains(key)) {
        return;
      }
      _recordReaderDiagnostic(
        type: ContinuousImageDiagnosticEventType.prefetchCompleted,
        status: 'adjacentPlanFailed',
        result: error.runtimeType.toString(),
        preloadKind: 'adjacent',
        applied: false,
      );
    }
  }

  void _invokeTailCallback(
    ReaderTailSurface tail,
    FutureOr<void> Function() callback,
  ) {
    unawaited(_invokeTailCallbackAndWait(tail, callback));
  }

  Future<void> _invokeTailCallbackAndWait(
    ReaderTailSurface tail,
    FutureOr<void> Function() callback,
  ) async {
    if (!_isCurrentTail(tail)) {
      return;
    }
    try {
      await callback();
    } catch (error, stack) {
      _recordReaderDiagnostic(
        type: ContinuousImageDiagnosticEventType.seekFailed,
        status: 'tailCallbackFailed',
        result: error.runtimeType.toString(),
        message: stack.toString().split('\n').first,
      );
    }
  }

  bool _isCurrentTail(ReaderTailSurface tail) {
    return mounted && identical(_tailSurface, tail);
  }

  void _disposeTailSurface() {
    final tail = _tailSurface;
    if (tail == null) {
      return;
    }
    try {
      tail.dispose();
    } catch (_) {
      // A tail is optional chrome; disposal must never block reader teardown.
    }
  }

  String? _sequencePositionLabel() {
    final tail = _tailSurface;
    final position = _pagedPosition;
    if (tail == null || position.isImage) {
      return null;
    }
    if (position.isAdvance) return null;
    return tail.indicatorLabel(context);
  }

  double? _estimateVerticalOffset(int targetIndex) {
    if (!_scrollController.hasClients || _latestItems.isEmpty) {
      return null;
    }
    final position = _scrollController.position;
    final maxScroll = position.maxScrollExtent;
    if (!position.hasContentDimensions || maxScroll <= 0) {
      return null;
    }
    final clampedIndex = targetIndex.clamp(0, _latestItems.length - 1).toInt();
    final estimated = _extentRegistry.estimateOffsetForIndex(
      clampedIndex,
      _latestItems,
      crossAxisExtent: MediaQuery.sizeOf(context).width,
      resolver: _layoutResolver,
    );
    if (estimated.isFinite && (estimated > 0 || clampedIndex == 0)) {
      return estimated;
    }
    if (_latestItems.length <= 1) {
      return 0;
    }
    return maxScroll * (clampedIndex / (_latestItems.length - 1));
  }

  double? _resolveExactVerticalOffset(int targetIndex) {
    if (!_scrollController.hasClients ||
        targetIndex < 0 ||
        targetIndex >= _latestItems.length) {
      return null;
    }
    final item = _latestItems[targetIndex];
    final itemContext = _verticalItemAnchors[item.id]?.currentContext;
    final renderObject = itemContext?.findRenderObject();
    if (renderObject == null || !renderObject.attached) {
      return null;
    }
    final viewport = RenderAbstractViewport.maybeOf(renderObject);
    if (viewport == null) {
      return null;
    }
    return viewport.getOffsetToReveal(renderObject, 0).offset;
  }

  double _clampVerticalOffset(double offset) {
    if (!_scrollController.hasClients || !offset.isFinite) {
      return 0;
    }
    final position = _scrollController.position;
    return offset
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
  }

  Future<void> _waitForVerticalLayout() async {
    await WidgetsBinding.instance.endOfFrame;
  }

  void _onVerticalScrollNotification(ScrollNotification notification) {
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _verticalPositionDriver.cancelActive(
        ReaderVerticalSeekCancelReason.userScroll,
      );
    }
  }

  bool get _canTurnAtChapterBoundary =>
      !_exitFlushed &&
      !_zoomGate.value &&
      !_isSliderCommitInFlight &&
      _positionState?.needsInitialRestore == false;

  void _onChapterBoundaryPointer(PointerEvent event) {
    if (event is PointerDownEvent) {
      _chapterBoundaryPointers.add(event.pointer);
      _previousBoundaryPull = null;
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      if (!_chapterBoundaryPointers.remove(event.pointer)) return;
      if (event is PointerUpEvent && _chapterBoundaryPointers.isEmpty) {
        // Touch release can precede the scroll end on bouncing physics.
        // Let the old viewport keep ownership until the finger is lifted.
        _finishPreviousBoundaryPull();
      } else {
        _previousBoundaryPull = null;
      }
    }
  }

  void _trackPreviousBoundaryPull(
    ScrollNotification notification,
    ScrollController controller,
  ) {
    if (notification.depth != 0) return;
    final metrics = notification.metrics;
    final distanceBeforeStart = metrics.minScrollExtent - metrics.pixels;
    if (notification is ScrollStartNotification) {
      // A single drag must start on the boundary. Landing on the first image
      // as part of an ordinary swipe never opens another chapter.
      _previousBoundaryPull =
          notification.dragDetails != null &&
              _canTurnAtChapterBoundary &&
              _chapterBoundaryPointers.length <= 1 &&
              distanceBeforeStart.abs() <= 0.5
          ? (controller: controller, distance: 0.0)
          : null;
      return;
    }
    final pull = _previousBoundaryPull;
    if (pull == null || !identical(pull.controller, controller)) return;
    if (!_canTurnAtChapterBoundary) {
      _previousBoundaryPull = null;
      return;
    }
    if (notification is ScrollEndNotification) {
      if (_chapterBoundaryPointers.isEmpty) _finishPreviousBoundaryPull();
      return;
    }
    final double? distance;
    if (notification is OverscrollNotification &&
        notification.dragDetails != null) {
      distance = notification.overscroll < 0
          ? pull.distance - notification.overscroll
          : null;
    } else if (notification is ScrollUpdateNotification &&
        notification.dragDetails != null) {
      // Bouncing physics reports movement beyond the edge as a scroll update.
      distance = distanceBeforeStart >= 0 ? distanceBeforeStart : null;
    } else {
      return;
    }
    _previousBoundaryPull = distance == null
        ? null
        : (controller: controller, distance: distance);
  }

  void _finishPreviousBoundaryPull() {
    final pull = _previousBoundaryPull;
    _previousBoundaryPull = null;
    if (pull == null ||
        pull.distance < ReaderPagedImageFitSurface.edgeTurnThreshold) {
      return;
    }
    _schedulePreviousChapterFromBoundary(pull.controller);
  }

  void _schedulePreviousChapterFromBoundary(ScrollController controller) {
    final session = _readerSession.current;
    final mode = _diagnosticMode;
    // Scroll notifications can arrive during layout. Revalidate the owner
    // and active viewport before calling the business navigation action.
    scheduleMicrotask(() {
      if (!_isCurrentImageSession(session) ||
          _diagnosticMode != mode ||
          !identical(
            controller,
            mode == ReaderModePreference.vertical
                ? _scrollController
                : _pageController,
          ) ||
          !controller.hasClients) {
        return;
      }
      final position = controller.position;
      if (position.pixels <= position.minScrollExtent + 0.5) {
        _requestPreviousChapter();
      }
    });
  }

  void _requestPreviousChapter() {
    if (!_canTurnAtChapterBoundary) return;
    final preferences =
        ref.read(readerPreferencesControllerProvider).value ??
        ReaderPreferences.defaults();
    final nav = _capability.chapterNav(
      _engineContext(preferences, _capability.content.length),
    );
    if (nav == null || !nav.hasPrevious) return;
    _hideReaderMenuForContentMotion();
    nav.onPrevious();
  }

  BoxFit _imageFitFor(ReaderPageFitPreference fit) {
    switch (fit) {
      case ReaderPageFitPreference.fitWidth:
        return BoxFit.fitWidth;
      case ReaderPageFitPreference.fitHeight:
        return BoxFit.fitHeight;
      case ReaderPageFitPreference.contain:
        return BoxFit.contain;
    }
  }

  Color _backgroundColor(ReaderPreferences preferences) {
    final scheme = Theme.of(context).colorScheme;
    switch (preferences.background) {
      case ReaderBackgroundPreference.followTheme:
        return scheme.surface;
      case ReaderBackgroundPreference.black:
        return Colors.black;
      case ReaderBackgroundPreference.white:
        return Colors.white;
      case ReaderBackgroundPreference.gray:
        return const Color(0xFF202124);
    }
  }

  Color _loadingIndicatorColor(ReaderPreferences preferences) {
    final background = _backgroundColor(preferences);
    return ThemeData.estimateBrightnessForColor(background) == Brightness.dark
        ? Colors.white70
        : Colors.black54;
  }

  ReaderEngineContext _engineContext(ReaderPreferences preferences, int total) {
    return ReaderEngineContext(
      currentIndex: _lastKnownIndex,
      totalCount: total,
      mode: _readerMode(preferences),
      actions: this,
    );
  }

  // --- owner reset / page controller sync / restore ---

  ScrollController _createScrollController() =>
      ScrollController(keepScrollOffset: false)
        ..addListener(_onVerticalScroll)
        ..addListener(_tailActionController.schedule);

  void _syncScrollControllerIfNeeded() {
    if (_scrollControllerSessionGeneration == _readerSessionGeneration) return;
    final previous = _scrollController;
    _verticalCompensation.deactivate();
    previous
      ..removeListener(_onVerticalScroll)
      ..removeListener(_tailActionController.schedule);
    _scrollController = _createScrollController();
    _scrollControllerSessionGeneration = _readerSessionGeneration;
    // The old keyed viewport detaches during this frame's tree update.
    WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
  }

  bool _isCurrentImageSession(ReaderImageSessionToken? session) {
    if (!mounted || session == null || !_readerSession.isCurrent(session)) {
      return false;
    }
    final content = _capability.content;
    return !content.isEmpty &&
        content.ownerId == session.ownerId &&
        content.sessionRevision == session.revision;
  }

  bool _isCurrentVerticalSessionToken(
    ReaderImageSessionToken? session,
    ScrollController controller,
  ) =>
      _isCurrentImageSession(session) &&
      identical(controller, _scrollController) &&
      _diagnosticMode == ReaderModePreference.vertical;

  bool _isCurrentVerticalSession(int generation, ScrollController controller) =>
      generation == _readerSessionGeneration &&
      _isCurrentVerticalSessionToken(_readerSession.current, controller);

  ReaderPositionState _resetIfOwnerChanged(
    ReaderContent content,
    ReaderModePreference readerMode,
  ) {
    final current = _positionState;
    if (current != null && current.ownerId == content.ownerId) {
      if (_lastContentRevision != content.sessionRevision) {
        _readerSession.activate(
          ownerId: content.ownerId,
          revision: content.sessionRevision,
        );
        _verticalPositionDriver.cancelActive(
          ReaderVerticalSeekCancelReason.ownerChanged,
        );
        _extentRegistry.clearForOwner(content.ownerId);
        _invalidateVerticalLayoutIndex();
        _verticalItemAnchors.clear();
        final initialIndex = content.initialIndex
            .clamp(0, content.length - 1)
            .toInt();
        final refreshedPosition = ReaderPositionState(
          ownerId: content.ownerId,
          initialLogicalIndex: initialIndex,
        );
        _positionState = refreshedPosition;
        _latestItems = const <ContinuousImageItem>[];
        _verticalCompensation.deactivate();
        _resolvedDimensionsByItemId.clear();
        _reportedVisibleImageIndexes.clear();
        _reportedTailSurfaceKeys.clear();
        _reportedAdvanceSurfaceKeys.clear();
        _reportedAdjacentPreloadKeys.clear();
        _pagedHorizontalOverflowByIndex.clear();
        _chapterBoundaryPointers.clear();
        _previousBoundaryPull = null;
        _pagedPosition = _openingPagedPosition(
          content,
          readerMode,
          initialIndex,
        );
        _setZoomGate(false, paged: false);
        _activePagedIndex.value = initialIndex;
        _lastKnownIndex = initialIndex;
        _seekCoordinator.reset(resetThrottle: false);
        _restoreCoordinator.invalidate();
        _pendingForegroundRecovery = false;
        _sessionPreloadCoordinator.resetSession(
          readerOwnerId: content.ownerId,
          items: content.items,
        );
        return refreshedPosition;
      }
      return current;
    }
    final previous = _lastOwnerId;
    _verticalPositionDriver.cancelActive(
      ReaderVerticalSeekCancelReason.ownerChanged,
    );
    if (previous != null) {
      _extentRegistry.clearForOwner(previous);
    }
    _verticalItemAnchors.clear();
    _performanceMetrics.reset();
    _invalidateVerticalLayoutIndex();
    final initialIndex = content.initialIndex
        .clamp(0, content.length - 1)
        .toInt();
    final next = ReaderPositionState(
      ownerId: content.ownerId,
      initialLogicalIndex: initialIndex,
    );
    _positionState = next;
    _readerSession.activate(
      ownerId: content.ownerId,
      revision: content.sessionRevision,
    );
    _latestItems = const <ContinuousImageItem>[];
    _verticalCompensation.deactivate();
    _reportedVisibleImageIndexes.clear();
    _reportedTailSurfaceKeys.clear();
    _reportedAdvanceSurfaceKeys.clear();
    _reportedAdjacentPreloadKeys.clear();
    _pagedHorizontalOverflowByIndex.clear();
    _resolvedDimensionsByItemId.clear();
    _chapterBoundaryPointers.clear();
    _previousBoundaryPull = null;
    _pagedPosition = _openingPagedPosition(content, readerMode, initialIndex);
    _setZoomGate(false, paged: false);
    _activePagedIndex.value = initialIndex;
    _lastKnownIndex = initialIndex;
    _seekCoordinator.reset();
    _restoreCoordinator.invalidate();
    _positionRetryScheduled = false;
    _pendingForegroundRecovery = false;
    _sessionPreloadCoordinator.resetSession(
      readerOwnerId: content.ownerId,
      items: content.items,
    );
    _verticalViewportPrimedGeneration = -1;
    _recordReaderDiagnostic(
      type: ContinuousImageDiagnosticEventType.readerSessionCreated,
      index: _lastKnownIndex,
      mode: readerMode,
      generation: _readerSessionGeneration,
      status: 'created',
      result: 'ready',
      message: _readerMemoryBudgetLogFields(),
    );
    return next;
  }

  String _readerMemoryBudgetLogFields() {
    final imageCache = PaintingBinding.instance.imageCache;
    const policy = ReaderImageSessionPreloadPolicy.aggressiveReaderSession;
    return 'decodedRadius=${policy.decodedRadius} '
        'diskRadius=${policy.diskRadius} '
        'maxConcurrent=${policy.maxConcurrentTasks} '
        'imageCacheMaxEntries=${imageCache.maximumSize} '
        'imageCacheMaxBytes=${imageCache.maximumSizeBytes}';
  }

  void _syncPageControllerIfNeeded(
    ContinuousImageReaderMode mode,
    int initialPage,
    String ownerId,
  ) {
    if (mode == ContinuousImageReaderMode.vertical) {
      return;
    }
    final controller = _pageController;
    if (controller == null || _pageControllerOwnerId != ownerId) {
      // The page controller belongs to one reader owner. Persisting its
      // scroll offset would restore a previous chapter's tail/sentinel page
      // and clamp it to the new chapter's last image.
      _pageController = PageController(
        initialPage: initialPage,
        keepPage: false,
      );
      _pageControllerOwnerId = ownerId;
      if (controller != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          controller.dispose();
        });
      }
      return;
    }
  }

  void _restorePositionIfNeeded(
    ContinuousImageReaderMode mode,
    ReaderModePreference readerMode,
    ReaderContent content,
  ) {
    final positionState = _positionState;
    if (positionState == null ||
        positionState.ownerId != content.ownerId ||
        _isSliderCommitInFlight ||
        (!positionState.needsInitialRestore &&
            (mode == ContinuousImageReaderMode.vertical ||
                positionState.pendingPagedSeek == null))) {
      return;
    }
    final session = _readerSession.current;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!_isCurrentImageSession(session) ||
          _isSliderCommitInFlight ||
          !_isCurrentPositionState(positionState, content.length) ||
          _diagnosticMode != readerMode) {
        return;
      }
      if (positionState.needsInitialRestore) {
        final request = _restoreCoordinator.begin(
          isSurfaceCurrent: () =>
              _isCurrentImageSession(session) &&
              _isCurrentPositionState(positionState, content.length) &&
              _diagnosticMode == readerMode &&
              !_isSliderCommitInFlight,
        );
        if (request == null) return;
        try {
          if (mode == ContinuousImageReaderMode.vertical) {
            await _restoreVertical(content, positionState, request);
          } else {
            _restorePaged(content, readerMode, positionState, request);
          }
        } finally {
          _restoreCoordinator.finish(request);
        }
      }
      if (_isCurrentImageSession(session) &&
          mode == ContinuousImageReaderMode.horizontal) {
        _applyPendingPagedSeekIfPossible(content, positionState);
      }
    });
  }

  Future<void> _restoreVertical(
    ReaderContent content,
    ReaderPositionState positionState,
    ReaderRestoreRequest request,
  ) async {
    if (!positionState.needsInitialRestore ||
        !_restoreCoordinator.isCurrent(request)) {
      return;
    }
    final generation = request.generation;
    final targetIndex = positionState.initialLogicalIndex;
    _recordReaderDiagnostic(
      type: ContinuousImageDiagnosticEventType.initialRestoreStarted,
      index: targetIndex,
      mode: ReaderModePreference.vertical,
      generation: generation,
      targetIndex: targetIndex,
      status: 'started',
      result: 'pending',
    );
    if (!_scrollController.hasClients) {
      _recordInitialRestoreCompleted(
        index: targetIndex,
        mode: ReaderModePreference.vertical,
        generation: generation,
        status: 'pending',
        result: 'controllerNotAttached',
      );
      _schedulePositionRetry();
      return;
    }

    final targetOffset = _capability.initialVerticalScrollOffset;
    _verticalCompensation.cancelPending();
    var result = 'noStoredOffset';
    ReaderVerticalSeekResult? verticalSeek;
    if (_scrollController.offset == 0 &&
        targetOffset != null &&
        targetOffset > 0) {
      final maxScroll = _scrollController.position.maxScrollExtent;
      if (maxScroll > 0) {
        final offset = targetOffset.clamp(0.0, maxScroll).toDouble();
        if (offset > 0) {
          _scrollController.jumpTo(offset);
          result = 'jumped';
        }
      } else {
        result = 'noScrollableExtent';
      }
    } else if (_scrollController.offset == 0 && targetIndex > 0) {
      verticalSeek = await _verticalPositionDriver.seekToIndex(targetIndex);
      if (!_restoreCoordinator.isCurrent(request)) {
        return;
      }
      _performanceMetrics.recordSeek(
        elapsed: verticalSeek.elapsed,
        correctionDelta: verticalSeek.correctionDelta,
      );
      if (verticalSeek.status == ReaderVerticalSeekStatus.cancelled) {
        positionState.consumeInitialRestore();
        _recordInitialRestoreCompleted(
          index: _lastKnownIndex,
          mode: ReaderModePreference.vertical,
          generation: generation,
          status: 'cancelled',
          result: verticalSeek.cancelReason?.name ?? 'cancelled',
          elapsedMs: verticalSeek.elapsed.inMilliseconds,
          correctionDelta: verticalSeek.correctionDelta,
        );
        _scheduleVerticalProgressSync();
        return;
      }
      result = verticalSeek.exact ? 'indexExact' : 'indexEstimated';
    } else if (_scrollController.offset != 0) {
      result = 'alreadyMoved';
    }

    if (!_restoreCoordinator.isCurrent(request)) {
      return;
    }
    positionState.consumeInitialRestore();
    _commitLogicalIndex(targetIndex);
    _recordInitialRestoreCompleted(
      index: targetIndex,
      mode: ReaderModePreference.vertical,
      generation: generation,
      status: 'consumed',
      result: result,
      elapsedMs: verticalSeek?.elapsed.inMilliseconds,
      correctionDelta: verticalSeek?.correctionDelta,
    );
    _scheduleVerticalProgressSync();
  }

  void _restorePaged(
    ReaderContent content,
    ReaderModePreference readerMode,
    ReaderPositionState positionState,
    ReaderRestoreRequest request,
  ) {
    if (!positionState.needsInitialRestore ||
        !_restoreCoordinator.isCurrent(request)) {
      return;
    }
    final generation = request.generation;
    final targetIndex = positionState.initialLogicalIndex;
    final opensOnTail = _startsOnPagedTail(content);
    final targetPage = opensOnTail ? content.length : targetIndex;
    _recordReaderDiagnostic(
      type: ContinuousImageDiagnosticEventType.initialRestoreStarted,
      index: targetIndex,
      mode: readerMode,
      generation: generation,
      targetIndex: targetIndex,
      status: 'started',
      result: 'pending',
    );
    final pageController = _pageController;
    if (pageController == null || !pageController.hasClients) {
      _recordInitialRestoreCompleted(
        index: targetIndex,
        mode: readerMode,
        generation: generation,
        status: 'pending',
        result: 'controllerNotAttached',
      );
      _schedulePositionRetry();
      return;
    }
    if (pageController.position.isScrollingNotifier.value) {
      _recordInitialRestoreCompleted(
        index: targetIndex,
        mode: readerMode,
        generation: generation,
        status: 'pending',
        result: 'controllerStillScrolling',
      );
      _schedulePositionRetry();
      return;
    }
    final page = pageController.page;
    var result = 'alreadyAtTarget';
    if (page == null || (page - targetPage).abs() >= 0.01) {
      pageController.jumpToPage(targetPage);
      result = 'jumped';
    }
    positionState.consumeInitialRestore();
    _commitLogicalIndex(targetIndex);
    if (opensOnTail) {
      // PageView does not call onPageChanged for its own initial page.
      // Enter the tail through the normal lifecycle without reporting an image.
      unawaited(
        _onPageChanged(
          targetPage,
          ownerId: content.ownerId,
          pageController: pageController,
        ),
      );
    } else {
      _reportActualImageVisible(
        index: targetIndex,
        ownerId: content.ownerId,
        sessionGeneration: _readerSessionGeneration,
      );
    }
    _recordInitialRestoreCompleted(
      index: targetIndex,
      mode: readerMode,
      generation: generation,
      status: 'consumed',
      result: result,
    );
  }

  void _recordInitialRestoreCompleted({
    required int index,
    required ReaderModePreference mode,
    required int generation,
    required String status,
    required String result,
    int? elapsedMs,
    double? correctionDelta,
  }) {
    _recordReaderDiagnostic(
      type: ContinuousImageDiagnosticEventType.initialRestoreCompleted,
      index: index,
      mode: mode,
      generation: generation,
      targetIndex: index,
      status: status,
      result: result,
      elapsedMs: elapsedMs,
      correctionDelta: correctionDelta,
    );
  }

  bool _isCurrentPositionState(
    ReaderPositionState positionState,
    int expectedItemCount,
  ) {
    final content = _capability.content;
    return _isCurrentImageSession(_readerSession.current) &&
        identical(_positionState, positionState) &&
        content.ownerId == positionState.ownerId &&
        content.length == expectedItemCount;
  }

  void _commitLogicalIndex(int index) {
    final positionState = _positionState;
    if (positionState != null) {
      positionState.commitLogicalIndex(index);
    }
    _lastKnownIndex = index;
    if (_diagnosticMode != ReaderModePreference.vertical &&
        _activePagedIndex.value != index) {
      _setZoomGate(false, paged: true);
      _activePagedIndex.value = index;
    }
  }

  void _schedulePositionRetry() {
    if (_positionRetryScheduled) {
      return;
    }
    _positionRetryScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _positionRetryScheduled = false;
      if (mounted) {
        setState(() {});
      }
    });
  }

  bool _queueOrApplyPagedSeek({
    required ReaderContent content,
    required ReaderPositionState positionState,
    required int targetIndex,
    required int generation,
    bool recordReached = false,
  }) {
    positionState.queuePagedSeek(index: targetIndex, generation: generation);
    return _applyPendingPagedSeekIfPossible(
      content,
      positionState,
      recordReached: recordReached,
    );
  }

  bool _applyPendingPagedSeekIfPossible(
    ReaderContent content,
    ReaderPositionState positionState, {
    bool recordReached = true,
  }) {
    final pending = positionState.pendingPagedSeek;
    if (pending == null ||
        !_isCurrentPositionState(positionState, content.length)) {
      return false;
    }
    if (pending.logicalIndex < 0 || pending.logicalIndex >= content.length) {
      positionState.clearPendingPagedSeek(pending);
      _recordReaderDiagnostic(
        type: ContinuousImageDiagnosticEventType.seekFailed,
        index: positionState.committedLogicalIndex,
        generation: pending.generation,
        targetIndex: pending.logicalIndex,
        status: 'rejected',
        result: 'targetOutOfRange',
      );
      return false;
    }
    final pageController = _pageController;
    if (pageController == null || !pageController.hasClients) {
      _schedulePositionRetry();
      return false;
    }
    final page = pageController.page;
    if (page == null || (page - pending.logicalIndex).abs() >= 0.01) {
      pageController.jumpToPage(pending.logicalIndex);
    }
    positionState.clearPendingPagedSeek(pending);
    _commitLogicalIndex(pending.logicalIndex);
    if (recordReached) {
      _recordReaderDiagnostic(
        type: ContinuousImageDiagnosticEventType.seekReached,
        index: pending.logicalIndex,
        generation: pending.generation,
        targetIndex: pending.logicalIndex,
        status: 'completed',
        result: 'pendingApplied',
      );
    }
    return true;
  }

  // --- vertical scroll progress + active index ---

  void _onVerticalScroll() {
    if (!_scrollController.hasClients ||
        _isSliderCommitInFlight ||
        (_positionState?.needsInitialRestore ?? true)) {
      return;
    }
    _verticalViewportPrimedGeneration = _readerSessionGeneration;
    _verticalCompensation.syncPosition();
    _verticalCompensation.flushIfIdle();
    _hideReaderMenuForContentMotion();
    _pulsePageIndicator();
    final position = _scrollController.position;
    if (!position.hasContentDimensions || position.maxScrollExtent <= 0) {
      return;
    }
    final items = _latestItems;
    final total = items.length;
    if (total == 0) {
      return;
    }
    final viewport = _verticalLayoutFor(MediaQuery.sizeOf(context).width)
        .resolve(
          scrollOffset: position.pixels,
          viewportExtent: position.viewportDimension,
          userScrollDirection: _viewportTracker.directionFromPosition(position),
        );
    final index =
        viewport.lastEndVisibleIndex ??
        viewport.lastVisibleIndex ??
        viewport.firstVisibleIndex;
    // Tail rows contribute to scroll extent, but never to image progress or
    // image preloading. Keep the last real image position in the comment feed.
    if (index == null) return;
    _reportActualImageVisible(
      index: index,
      ownerId: _lastOwnerId ?? _capability.content.ownerId,
      sessionGeneration: _readerSessionGeneration,
    );
    if (index != _lastKnownIndex) {
      _commitLogicalIndex(index);
      _capability.onScrollProgress(index: index, offset: position.pixels);
      _submitSessionPreloadWindow(
        focusIndex: index,
        scrollDirection: viewport.userScrollDirection,
      );
      if (mounted) {
        setState(() {});
      }
    }
  }

  void _recordExtent(
    ContinuousImageExtent extent, {
    required ReaderImageSessionToken? session,
  }) {
    if (!_isCurrentImageSession(session) ||
        extent.ownerId != session?.ownerId) {
      return;
    }
    final previous = _extentRegistry.extentOf(extent.itemId);
    final plan = _planScrollCompensation(previous, extent);
    _extentRegistry.record(extent);
    if (previous?.mainAxisExtent != extent.mainAxisExtent) {
      _verticalLayoutIndex = null;
    }
    _verticalCompensation.applyPlan(plan);
  }

  ContinuousImageLayoutIndex _verticalLayoutFor(double width) {
    if (_verticalLayoutIndex == null ||
        !identical(_indexedItems, _latestItems) ||
        _indexedWidth != width) {
      _verticalLayoutIndex = ContinuousImageLayoutIndex(
        items: _latestItems,
        extentRegistry: _extentRegistry,
        crossAxisExtent: width,
        resolver: _layoutResolver,
      );
      _indexedItems = _latestItems;
      _indexedWidth = width;
    }
    return _verticalLayoutIndex!;
  }

  void _invalidateVerticalLayoutIndex() {
    _verticalLayoutIndex = null;
    _indexedItems = null;
    _indexedWidth = null;
  }

  ContinuousImageScrollCompensationPlan _planScrollCompensation(
    ContinuousImageExtent? previous,
    ContinuousImageExtent next,
  ) {
    if (!_scrollController.hasClients || _latestItems.isEmpty) {
      return ContinuousImageScrollCompensationPlan.none('noScrollContext');
    }
    _verticalCompensation.syncPosition();
    final position = _scrollController.position;
    return _anchorCoordinator.planForExtentChange(
      previousExtent: previous,
      nextExtent: next,
      items: _latestItems,
      extentRegistry: _extentRegistry,
      allowScrollOffsetCompensation:
          widget.flowPolicy.allowScrollOffsetCompensation,
      metrics: ContinuousImageScrollAnchorMetrics(
        scrollOffset: position.pixels,
        minScrollExtent: position.minScrollExtent,
        maxScrollExtent: position.maxScrollExtent,
        viewportExtent: position.viewportDimension,
        userScrollDirection: _viewportTracker.directionFromPosition(position),
        isScrollActivityInProgress: position.isScrollingNotifier.value,
      ),
    );
  }

  void _reportActualImageVisible({
    required int index,
    required String ownerId,
    required int sessionGeneration,
  }) {
    final content = _capability.content;
    if (index < 0 ||
        index >= content.length ||
        _lastOwnerId != ownerId ||
        _readerSessionGeneration != sessionGeneration ||
        content.ownerId != ownerId ||
        !_reportedVisibleImageIndexes.add(index)) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _lastOwnerId != ownerId ||
          _readerSessionGeneration != sessionGeneration ||
          _capability.content.ownerId != ownerId ||
          index < 0 ||
          index >= _capability.content.length) {
        return;
      }
      _capability.onImageVisible(index);
    });
  }

  // --- paged turning + page change ---

  Future<void> _onPageChanged(
    int pageIndex, {
    required String ownerId,
    required PageController pageController,
  }) async {
    if (!mounted ||
        _lastOwnerId != ownerId ||
        _capability.content.ownerId != ownerId ||
        !identical(_pageController, pageController)) {
      return;
    }
    final content = _capability.content;
    final page = pageController.page;
    if (page != null && (page - pageIndex).abs() > 0.5) {
      return;
    }
    final positionState = _positionState;
    if (positionState != null &&
        positionState.needsInitialRestore &&
        positionState.ownerId == content.ownerId &&
        pageIndex !=
            (_startsOnPagedTail(content)
                ? content.length
                : positionState.initialLogicalIndex)) {
      return;
    }
    final wasOnImage = _pagedPosition.isImage;
    final position = _pagedPositionForPage(pageIndex, content.length);
    if (!position.isImage) {
      _hideReaderMenuForContentMotion();
      _pagedPosition = position;
      if (position.isTail) {
        final tail = _tailSurface;
        if (tail != null) {
          final key = '${_lastOwnerId ?? '-'}:${tail.id}';
          if (_reportedTailSurfaceKeys.add(key)) {
            _invokeTailCallback(tail, tail.onVisible);
          }
        }
      } else if (position.isAdvance) {
        final tail = _tailSurface;
        if (tail != null) {
          final key = '${_lastOwnerId ?? '-'}:${tail.id}';
          if (_reportedAdvanceSurfaceKeys.add(key)) {
            unawaited(_invokeAdvanceCallbackAndAllowRetry(tail, key));
          }
        }
      }
      if (mounted) {
        setState(() {});
      }
      return;
    }
    _pagedPosition = position;
    _reportActualImageVisible(
      index: pageIndex,
      ownerId: ownerId,
      sessionGeneration: _readerSessionGeneration,
    );
    if (pageIndex == _lastKnownIndex) {
      if (!wasOnImage && mounted) {
        setState(() {});
      }
      return;
    }
    final previousIndex = _lastKnownIndex;
    _hideReaderMenuForContentMotion();
    _pulsePageIndicator();
    _commitLogicalIndex(pageIndex);
    _recordReaderDiagnostic(
      type: ContinuousImageDiagnosticEventType.pageChanged,
      index: pageIndex,
      generation: _isSliderCommitInFlight ? _seekGeneration : null,
      targetIndex: _pendingCommittedIndex,
      status: 'arrived',
      result: 'pageChanged',
    );
    _capability.onScrollProgress(index: pageIndex, offset: 0);
    _submitSessionPreloadWindow(
      focusIndex: pageIndex,
      scrollDirection: pageIndex < previousIndex
          ? ContinuousImageScrollDirection.reverse
          : ContinuousImageScrollDirection.forward,
    );
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _invokeAdvanceCallbackAndAllowRetry(
    ReaderTailSurface tail,
    String key,
  ) async {
    await _invokeTailCallbackAndWait(tail, tail.onAdvance);
    if (mounted) {
      // A successful owner change clears this set during the next session
      // reset. On failure, removing the key lets the user retry after
      // returning to the comment tail; never animate the old PageView back.
      _reportedAdvanceSurfaceKeys.remove(key);
    }
  }

  void _turnPageByTap({
    required ReaderModePreference mode,
    required ReaderImageSessionToken session,
    required bool isLeftTap,
  }) {
    if (!_isCurrentImageSession(session) ||
        _diagnosticMode != mode ||
        _zoomGate.value) {
      return;
    }
    final pageController = _pageController;
    if (pageController == null || !pageController.hasClients) {
      return;
    }
    final total = _capability.content.length;
    final page = pageController.page;
    final current =
        page?.round() ?? _pagedPageForPosition(_pagedPosition, total);
    final isRtl = mode == ReaderModePreference.rtl;
    final isPreviousAction = isRtl ? !isLeftTap : isLeftTap;
    final delta = isPreviousAction ? -1 : 1;
    final target = (current + delta)
        .clamp(0, _pagedPageCount(total) - 1)
        .toInt();
    if (target == current) {
      if (isPreviousAction && current == 0 && page != null && page <= 0.01) {
        _requestPreviousChapter();
      }
      return;
    }
    if (target < total) {
      _promoteSessionSeekTarget(target);
    }
    _animatePagedTurn(pageController, target);
  }

  void _animatePagedTurn(PageController pageController, int target) {
    unawaited(
      pageController.animateToPage(
        target,
        duration: ReaderPagedTurnMotion.animationDuration,
        curve: ReaderPagedTurnMotion.animationCurve,
      ),
    );
  }

  int _pagedPageCount(int imageCount) {
    final tail = _tailSurface;
    if (tail == null) {
      return imageCount;
    }
    return imageCount + 1 + (tail.hasAdvance ? 1 : 0);
  }

  bool _startsOnPagedTail(ReaderContent content) =>
      content.initialPagedTail && _tailSurface != null;

  ReaderSequencePosition _openingPagedPosition(
    ReaderContent content,
    ReaderModePreference mode,
    int initialIndex,
  ) {
    if (mode != ReaderModePreference.vertical && _startsOnPagedTail(content)) {
      return ReaderSequencePosition.tail(_tailSurface!.id);
    }
    return ReaderSequencePosition.image(initialIndex);
  }

  int _pagedPageForPosition(ReaderSequencePosition position, int imageCount) {
    if (position.isImage) {
      return (position.index ?? 0).clamp(0, imageCount - 1).toInt();
    }
    if (position.isTail) {
      return imageCount;
    }
    return imageCount + 1;
  }

  ReaderSequencePosition _pagedPositionForPage(int pageIndex, int imageCount) {
    if (pageIndex < imageCount) {
      return ReaderSequencePosition.image(pageIndex);
    }
    final tail = _tailSurface;
    if (tail == null) {
      return ReaderSequencePosition.image(
        pageIndex.clamp(0, imageCount - 1).toInt(),
      );
    }
    if (pageIndex == imageCount) {
      return ReaderSequencePosition.tail(tail.id);
    }
    if (tail.hasAdvance && pageIndex == imageCount + 1) {
      return ReaderSequencePosition.advance('${tail.id}:advance');
    }
    return ReaderSequencePosition.tail(tail.id);
  }

  // --- slider commit state machine ---

  void _onProgressChangeStart(double sliderValue, int total) {
    final index = sliderValue.round().clamp(0, total - 1).toInt();
    setState(() => _seekCoordinator.preview(index));
    _recordReaderDiagnostic(
      type: ContinuousImageDiagnosticEventType.seekPreviewChanged,
      index: index,
      generation: _seekGeneration,
      targetIndex: index,
      status: 'started',
      result: 'preview',
    );
  }

  void _onProgressChanged(double sliderValue, int total) {
    final index = sliderValue.round().clamp(0, total - 1).toInt();
    final didChange = _sliderPreviewIndex != index;
    setState(() => _seekCoordinator.preview(index));
    if (didChange) {
      _recordReaderDiagnostic(
        type: ContinuousImageDiagnosticEventType.seekPreviewChanged,
        index: index,
        generation: _seekGeneration,
        targetIndex: index,
        status: 'changed',
        result: 'preview',
      );
    }
  }

  Future<void> _onProgressChangeEnd({
    required double sliderValue,
    required ReaderPreferences preferences,
    required int total,
  }) async {
    final content = _capability.content;
    final positionState = _positionState;
    final targetIndex = sliderValue.round().clamp(0, total - 1).toInt();
    if (!mounted ||
        positionState == null ||
        positionState.ownerId != content.ownerId ||
        total != content.length ||
        targetIndex < 0 ||
        targetIndex >= content.length) {
      if (mounted) {
        setState(() => _seekCoordinator.preview(null));
      }
      _recordReaderDiagnostic(
        type: ContinuousImageDiagnosticEventType.seekFailed,
        index: _lastKnownIndex,
        mode: preferences.readerMode,
        generation: _seekGeneration,
        targetIndex: targetIndex,
        status: 'rejected',
        result: 'staleOwnerOrItemCount',
      );
      return;
    }
    final session = _readerSession.current;
    final request = _seekCoordinator.beginSlider(
      targetIndex: targetIndex,
      now: DateTime.now(),
      isSurfaceCurrent: () =>
          _isCurrentImageSession(session) &&
          _isCurrentPositionState(positionState, total) &&
          _diagnosticMode == preferences.readerMode,
    );
    if (request == null) return;
    _verticalCompensation.cancelPending();
    _restoreCoordinator.invalidate();
    final previousIndex = _lastKnownIndex;
    final seekGeneration = request.generation;
    final seekStopwatch = Stopwatch()..start();
    var seekCorrectionDelta = 0.0;
    var performanceRecorded = false;
    if (positionState.needsInitialRestore) {
      positionState.consumeInitialRestore();
    }
    _pulsePageIndicator();

    _recordReaderDiagnostic(
      type: ContinuousImageDiagnosticEventType.seekStarted,
      index: previousIndex,
      mode: preferences.readerMode,
      generation: seekGeneration,
      targetIndex: targetIndex,
      status: 'inFlight',
      result: 'pending',
    );

    setState(() {});
    _promoteSessionSeekTarget(targetIndex);

    try {
      var reached = false;
      if (preferences.readerMode == ReaderModePreference.vertical) {
        final verticalResult = await _jumpVerticalToIndex(targetIndex);
        if (!_seekCoordinator.isCurrent(request)) return;
        seekCorrectionDelta = verticalResult.correctionDelta;
        _performanceMetrics.recordSeek(
          elapsed: verticalResult.elapsed,
          correctionDelta: seekCorrectionDelta,
        );
        performanceRecorded = true;
        if (verticalResult.status == ReaderVerticalSeekStatus.cancelled) {
          _recordSeekSuperseded(
            seekGeneration: seekGeneration,
            targetIndex: targetIndex,
            mode: preferences.readerMode,
            reason: verticalResult.cancelReason?.name ?? 'cancelled',
            elapsedMs: verticalResult.elapsed.inMilliseconds,
            correctionDelta: seekCorrectionDelta,
          );
          _scheduleVerticalProgressSync();
          return;
        }
        if (!verticalResult.reached) {
          throw StateError('verticalSeekUnavailable');
        }
        if (!_seekCoordinator.isCurrent(request)) {
          _recordSeekSuperseded(
            seekGeneration: seekGeneration,
            targetIndex: targetIndex,
            mode: preferences.readerMode,
            elapsedMs: verticalResult.elapsed.inMilliseconds,
            correctionDelta: seekCorrectionDelta,
          );
          return;
        }
        _commitLogicalIndex(targetIndex);
        reached = true;
      } else {
        reached = _queueOrApplyPagedSeek(
          content: content,
          positionState: positionState,
          targetIndex: targetIndex,
          generation: seekGeneration,
        );
        if (reached) {
          _performanceMetrics.recordSeek(
            elapsed: seekStopwatch.elapsed,
            correctionDelta: 0,
          );
          performanceRecorded = true;
        }
      }

      if (!_seekCoordinator.isCurrent(request)) {
        _recordSeekSuperseded(
          seekGeneration: seekGeneration,
          targetIndex: targetIndex,
          mode: preferences.readerMode,
          elapsedMs: seekStopwatch.elapsed.inMilliseconds,
          correctionDelta: seekCorrectionDelta,
        );
        return;
      }
      await _capability.onSeek(
        index: targetIndex,
        offset:
            preferences.readerMode == ReaderModePreference.vertical &&
                _scrollController.hasClients
            ? _scrollController.offset
            : 0,
      );
      if (!_seekCoordinator.isCurrent(request)) return;
      if (reached) {
        _recordReaderDiagnostic(
          type: ContinuousImageDiagnosticEventType.seekReached,
          index: targetIndex,
          mode: preferences.readerMode,
          generation: seekGeneration,
          targetIndex: targetIndex,
          status: 'completed',
          result: 'reached',
          elapsedMs: seekStopwatch.elapsed.inMilliseconds,
          correctionDelta: seekCorrectionDelta,
        );
      } else {
        _recordReaderDiagnostic(
          type: ContinuousImageDiagnosticEventType.seekStarted,
          index: positionState.committedLogicalIndex,
          mode: preferences.readerMode,
          generation: seekGeneration,
          targetIndex: targetIndex,
          status: 'pendingAttach',
          result: 'queued',
        );
      }
    } catch (error) {
      if (!_seekCoordinator.isCurrent(request)) return;
      if (!performanceRecorded) {
        _performanceMetrics.recordSeek(
          elapsed: seekStopwatch.elapsed,
          correctionDelta: seekCorrectionDelta,
        );
      }
      _recordReaderDiagnostic(
        type: ContinuousImageDiagnosticEventType.seekFailed,
        index: _lastKnownIndex,
        mode: preferences.readerMode,
        generation: seekGeneration,
        targetIndex: targetIndex,
        status: 'failed',
        result: error.runtimeType.toString(),
        elapsedMs: seekStopwatch.elapsed.inMilliseconds,
        correctionDelta: seekCorrectionDelta,
      );
    } finally {
      _releaseSliderCommitLock(request);
    }
  }

  void _recordSeekSuperseded({
    required int seekGeneration,
    required int targetIndex,
    required ReaderModePreference mode,
    String reason = 'ownerOrItemCountChanged',
    int? elapsedMs,
    double? correctionDelta,
  }) {
    _recordReaderDiagnostic(
      type: ContinuousImageDiagnosticEventType.seekSuperseded,
      index: _lastKnownIndex,
      mode: mode,
      generation: seekGeneration,
      targetIndex: targetIndex,
      status: 'superseded',
      result: reason,
      elapsedMs: elapsedMs,
      correctionDelta: correctionDelta,
    );
  }

  void _releaseSliderCommitLock(ReaderSeekRequest request) {
    if (_seekCoordinator.finish(request) && mounted) {
      setState(() {});
      if (_diagnosticMode == ReaderModePreference.vertical) {
        _scheduleVerticalProgressSync();
      }
    }
  }

  Future<ReaderVerticalSeekResult> _jumpVerticalToIndex(int targetIndex) {
    return _verticalPositionDriver.seekToIndex(targetIndex);
  }

  void _scheduleVerticalProgressSync() {
    final sessionGeneration = _readerSessionGeneration;
    final scrollController = _scrollController;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_isCurrentVerticalSession(sessionGeneration, scrollController) &&
          !_isSliderCommitInFlight) {
        _onVerticalScroll();
      }
    });
  }

  void _precachePagedWindow(int centerIndex) {
    _submitSessionPreloadWindow(
      focusIndex: centerIndex,
      scrollDirection: ContinuousImageScrollDirection.idle,
    );
  }

  void _submitSessionPreloadWindow({
    required int focusIndex,
    required ContinuousImageScrollDirection scrollDirection,
  }) {
    final items = _latestItems;
    if (!mounted || !_isAppResumed || !_isCurrentRoute || items.isEmpty) {
      return;
    }
    _sessionPreloadCoordinator.submitWindow(
      context: context,
      content: ReaderContent(
        ownerId: _lastOwnerId ?? _capability.content.ownerId,
        items: items,
        initialIndex: _capability.content.initialIndex,
        sessionRevision: _capability.content.sessionRevision,
      ),
      focusIndex: focusIndex,
      scrollDirection: scrollDirection,
      capability: _capability,
      precacheService: ref.read(forumImagePrecacheServiceProvider),
      expectedDisplaySize: _expectedPreloadDisplaySize(),
    );
  }

  void _promoteSessionSeekTarget(int index) {
    final items = _latestItems;
    if (!mounted || items.isEmpty) {
      return;
    }
    _sessionPreloadCoordinator.promoteSeekTarget(
      context: context,
      content: ReaderContent(
        ownerId: _lastOwnerId ?? _capability.content.ownerId,
        items: items,
        initialIndex: _capability.content.initialIndex,
        sessionRevision: _capability.content.sessionRevision,
      ),
      index: index,
      capability: _capability,
      precacheService: ref.read(forumImagePrecacheServiceProvider),
      expectedDisplaySize: _expectedPreloadDisplaySize(),
    );
  }

  Future<void> _retrySessionImage(
    int index, {
    bool cascadeOnSuccess = false,
  }) async {
    final items = _latestItems;
    final content = _capability.content;
    if (!mounted || items.isEmpty || index < 0 || index >= items.length) {
      return;
    }
    final item = items[index];
    final ownerId = content.ownerId;
    final revision = content.sessionRevision;
    final session = _readerSession.current;
    final storeGeneration = _imageSessionStore.generation;
    final retryIdentity = '$ownerId:$revision:${item.id}';
    if (!_imageRetryInFlight.add(retryIdentity)) {
      return;
    }
    _imageSessionStore.beginRetry(
      readerOwnerId: ownerId,
      itemId: item.id,
      generation: storeGeneration,
    );
    var retryCompletedSuccessfully = false;
    String? failureReason;
    try {
      try {
        await _capability.beforeImageRetry(item: item, index: index);
      } catch (_) {
        // Business recovery is best effort. Preserve the original direct
        // image retry even when the chapter probe cannot be confirmed.
      }
      if (!mounted ||
          !_isCurrentImageSession(session) ||
          index >= _latestItems.length) {
        return;
      }
      final currentItem = _latestItems[index];
      if (currentItem.id != item.id || currentItem.url != item.url) {
        return;
      }
      final result = await _sessionPreloadCoordinator.prepareOne(
        context: context,
        content: ReaderContent(
          ownerId: ownerId,
          items: _latestItems,
          initialIndex: _capability.content.initialIndex,
          sessionRevision: revision,
        ),
        index: index,
        capability: _capability,
        precacheService: ref.read(forumImagePrecacheServiceProvider),
        expectedDisplaySize: _expectedPreloadDisplaySize(),
        force: true,
      );
      if (result != null && result.applied && result.result.success) {
        retryCompletedSuccessfully = true;
      } else {
        failureReason = result?.result.failureReason;
      }
    } finally {
      if (!retryCompletedSuccessfully) {
        _imageSessionStore.finishRetryFailed(
          readerOwnerId: ownerId,
          itemId: item.id,
          generation: storeGeneration,
          failureReason: failureReason,
        );
      }
      _imageRetryInFlight.remove(retryIdentity);
    }
    if (retryCompletedSuccessfully && cascadeOnSuccess) {
      _cascadeRecoverNearbyFailedImages(
        succeededIndex: index,
        expectedSession: session,
      );
    }
  }

  void _cascadeRecoverNearbyFailedImages({
    required int succeededIndex,
    required ReaderImageSessionToken? expectedSession,
  }) {
    if (!mounted ||
        !_isAppResumed ||
        !_isCurrentImageSession(expectedSession) ||
        _latestItems.isEmpty) {
      return;
    }
    _sessionPreloadCoordinator.clearFailedTasks();
    final maxItemIndex = _latestItems.length - 1;
    final focusIndex = _lastKnownIndex.clamp(0, maxItemIndex).toInt();
    final minIndex =
        (focusIndex < succeededIndex ? focusIndex : succeededIndex) - 1;
    final maxIndex =
        (focusIndex > succeededIndex ? focusIndex : succeededIndex) + 3;
    final clampedMin = minIndex.clamp(0, maxItemIndex).toInt();
    final clampedMax = maxIndex.clamp(0, maxItemIndex).toInt();
    final failedNeighbors =
        _imageSessionStore
            .failedItemIndices()
            .where(
              (index) =>
                  index != succeededIndex &&
                  index >= clampedMin &&
                  index <= clampedMax,
            )
            .toList()
          ..sort((left, right) {
            final dist = (left - focusIndex).abs().compareTo(
              (right - focusIndex).abs(),
            );
            if (dist != 0) {
              return dist;
            }
            return right.compareTo(left);
          });
    for (final neighborIndex in failedNeighbors) {
      unawaited(_retrySessionImage(neighborIndex));
    }
  }

  Size? _expectedPreloadDisplaySize() {
    if (!mounted) {
      return null;
    }
    final preferences =
        ref.read(readerPreferencesControllerProvider).value ??
        ReaderPreferences.defaults();
    return _expectedImageDisplaySize(
      preferences,
      paged: _diagnosticMode != ReaderModePreference.vertical,
    );
  }

  Size _expectedImageDisplaySize(
    ReaderPreferences preferences, {
    required bool paged,
    double? aspectRatio,
  }) {
    final mediaSize = MediaQuery.sizeOf(context);
    if (!paged) {
      return mediaSize;
    }
    final inset = preferences.pageSpacing.clamp(0.0, 48.0).toDouble() * 2;
    final viewport = Size(
      (mediaSize.width - inset).clamp(1.0, double.infinity).toDouble(),
      (mediaSize.height - inset).clamp(1.0, double.infinity).toDouble(),
    );
    final ratio = aspectRatio;
    if (ratio == null || !ratio.isFinite || ratio <= 0) {
      return viewport;
    }
    switch (preferences.pageFit) {
      case ReaderPageFitPreference.fitWidth:
        return Size(viewport.width, viewport.width / ratio);
      case ReaderPageFitPreference.fitHeight:
        return Size(viewport.height * ratio, viewport.height);
      case ReaderPageFitPreference.contain:
        return applyBoxFit(
          BoxFit.contain,
          Size(ratio, 1),
          viewport,
        ).destination;
    }
  }

  void _recordSessionPreloadScheduled(
    ReaderImageSessionPreloadScheduled scheduled,
  ) {
    _recordReaderDiagnostic(
      type: ContinuousImageDiagnosticEventType.prefetchScheduled,
      ownerId: scheduled.readerOwnerId,
      itemId: scheduled.itemId,
      index: scheduled.imageIndex,
      source: scheduled.spec.sourceUrl,
      generation: scheduled.generation,
      status: 'scheduled',
      result: 'pending',
      preloadKind: scheduled.kind.name,
      applied: true,
    );
  }

  void _recordSessionPreload(ReaderImageSessionPreloadResult result) {
    _recordReaderDiagnostic(
      type: ContinuousImageDiagnosticEventType.prefetchCompleted,
      ownerId: result.readerOwnerId,
      itemId: result.itemId,
      index: result.imageIndex,
      source: result.spec.sourceUrl,
      generation: result.generation,
      status: 'completed',
      result: result.result.success ? 'success' : 'failure',
      preloadKind: result.kind.name,
      applied: result.applied,
      elapsedMs: result.elapsed.inMilliseconds,
      message:
          'diskAttempted=${result.result.diskCacheAttempted} '
          'diskHit=${result.result.fromDiskCache} '
          'decodeAttempted=${result.result.decodePrecacheAttempted} '
          'decoded=${result.result.decoded} '
          'stale=${result.stale} '
          'providerMatched=${result.providerMatched} '
          'reason=${result.result.failureReason ?? '-'} '
          '${_performanceMetrics.snapshot.toLogFields()}',
    );
  }

  // --- mode + display settings sheets ---

  @override
  void openDisplaySettings() {
    unawaited(_showDisplaySettingsSheet());
  }

  @override
  void openModeSheet() {
    unawaited(_showModeSheet());
  }

  @override
  void cycleReaderMode() {
    final currentMode =
        ref.read(readerPreferencesControllerProvider).value?.readerMode ??
        ReaderPreferences.defaults().readerMode;
    const modes = ReaderModePreference.values;
    final nextMode = modes[(currentMode.index + 1) % modes.length];
    unawaited(_onReaderModeChanged(nextMode));
  }

  @override
  void exportCurrentImage() {
    unawaited(_exportCurrentImage());
  }

  Future<void> _exportCurrentImage() async {
    final content = _capability.content;
    if (content.isEmpty) {
      return;
    }
    final index = _lastKnownIndex.clamp(0, content.length - 1).toInt();
    final item = content.items[index];
    final metadata = _capability.exportMetadataFor(item);
    if (metadata == null) {
      _showExportMessage(
        AppLocalizations.of(context).readerDownloadUnsupported,
      );
      return;
    }
    final identity = '${content.ownerId}:${item.id}';
    if (_exportingIdentity == identity) {
      return;
    }
    _exportingIdentity = identity;
    _overlayController.hideMenu();
    _showExportMessage(AppLocalizations.of(context).readerExportSaving);
    try {
      final result = await ref
          .read(readerImageExportServiceProvider)
          .export(
            ReaderImageExportRequest(
              cacheRequest: _capability.cacheRequestFor(item),
              metadata: metadata,
            ),
          );
      if (!mounted || _exportingIdentity != identity) {
        return;
      }
      final l10n = AppLocalizations.of(context);
      _showExportMessage(
        result.success
            ? l10n.readerExportSaved(
                result.destination?.displayLocation ??
                    l10n.readerExportDefaultDestination,
              )
            : ReaderTextResolver.exportFailure(l10n, result.failureReason),
      );
    } finally {
      if (_exportingIdentity == identity) {
        _exportingIdentity = null;
      }
    }
  }

  void _showExportMessage(String message) {
    if (!mounted) {
      return;
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _showDisplaySettingsSheet() async {
    _overlayController.hideMenu();
    final preferences =
        ref.read(readerPreferencesControllerProvider).value ??
        ReaderPreferences.defaults();
    final controller = ref.read(readerPreferencesControllerProvider.notifier);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => ReaderDisplaySettingsSheet(
        preferences: preferences,
        onModeChanged: (mode) => unawaited(_onReaderModeChanged(mode)),
        onPageFitChanged: (value) => unawaited(controller.setPageFit(value)),
        onBackgroundChanged: (value) =>
            unawaited(controller.setBackground(value)),
        onPageSpacingChanged: (value) =>
            unawaited(controller.setPageSpacing(value)),
        onShowPageIndicatorChanged: (value) =>
            unawaited(controller.setShowPageIndicator(value)),
      ),
    );
  }

  Future<void> _showModeSheet() async {
    _overlayController.hideMenu();
    final currentMode =
        ref.read(readerPreferencesControllerProvider).value?.readerMode ??
        ReaderPreferences.defaults().readerMode;
    final selected = await showModalBottomSheet<ReaderModePreference>(
      context: context,
      builder: (context) => ReaderModeSheet(currentMode: currentMode),
    );
    if (selected == null || !mounted) {
      return;
    }
    await _onReaderModeChanged(selected);
  }

  Future<void> _onReaderModeChanged(ReaderModePreference nextMode) async {
    final currentMode =
        ref.read(readerPreferencesControllerProvider).value?.readerMode ??
        ReaderPreferences.defaults().readerMode;
    if (currentMode == nextMode) {
      return;
    }
    if (currentMode == ReaderModePreference.vertical) {
      _verticalPositionDriver.cancelActive(
        ReaderVerticalSeekCancelReason.modeChanged,
      );
    }
    final positionState = _positionState;
    if (positionState == null) {
      return;
    }
    final targetIndex = positionState.committedLogicalIndex;
    final itemCount = _capability.content.length;
    final session = _readerSession.current;
    final request = _seekCoordinator.beginModeChange(
      targetIndex: targetIndex,
      isSurfaceCurrent: () =>
          _isCurrentImageSession(session) &&
          _isCurrentPositionState(positionState, itemCount),
    );
    if (request == null) return;
    _chapterBoundaryPointers.clear();
    _previousBoundaryPull = null;
    _restoreCoordinator.invalidate();
    try {
      await ref
          .read(readerPreferencesControllerProvider.notifier)
          .setReaderMode(nextMode);
      if (!mounted || !_seekCoordinator.isCurrent(request)) {
        return;
      }
      positionState.consumeInitialRestore();
      final pendingPagedSeek = positionState.pendingPagedSeek;
      if (pendingPagedSeek != null) {
        positionState.clearPendingPagedSeek(pendingPagedSeek);
      }
      _commitLogicalIndex(targetIndex);
      _setZoomGate(false, paged: false);
      _activePagedIndex.value = targetIndex;
      if (nextMode == ReaderModePreference.vertical) {
        _pageController?.dispose();
        _pageController = null;
        _pageControllerOwnerId = null;
      }
      setState(() {});
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted ||
          !_seekCoordinator.isCurrent(request) ||
          _diagnosticMode != nextMode) {
        return;
      }

      final generation = request.generation;
      _recordReaderDiagnostic(
        type: ContinuousImageDiagnosticEventType.seekStarted,
        index: targetIndex,
        mode: nextMode,
        generation: generation,
        targetIndex: targetIndex,
        status: 'modeSwitch',
        result: 'pending',
      );
      if (nextMode == ReaderModePreference.vertical) {
        final verticalResult = await _jumpVerticalToIndex(targetIndex);
        if (!_seekCoordinator.isCurrent(request) ||
            _diagnosticMode != nextMode) {
          return;
        }
        _performanceMetrics.recordSeek(
          elapsed: verticalResult.elapsed,
          correctionDelta: verticalResult.correctionDelta,
        );
        if (verticalResult.status == ReaderVerticalSeekStatus.cancelled) {
          _recordSeekSuperseded(
            seekGeneration: generation,
            targetIndex: targetIndex,
            mode: nextMode,
            reason: verticalResult.cancelReason?.name ?? 'cancelled',
            elapsedMs: verticalResult.elapsed.inMilliseconds,
            correctionDelta: verticalResult.correctionDelta,
          );
          _scheduleVerticalProgressSync();
          return;
        }
        if (!verticalResult.reached) {
          _recordReaderDiagnostic(
            type: ContinuousImageDiagnosticEventType.seekFailed,
            index: _lastKnownIndex,
            mode: nextMode,
            generation: generation,
            targetIndex: targetIndex,
            status: 'modeSwitch',
            result: 'verticalSeekUnavailable',
            elapsedMs: verticalResult.elapsed.inMilliseconds,
            correctionDelta: verticalResult.correctionDelta,
          );
          return;
        }
        if (!_seekCoordinator.isCurrent(request)) {
          return;
        }
        _commitLogicalIndex(targetIndex);
        _recordReaderDiagnostic(
          type: ContinuousImageDiagnosticEventType.seekReached,
          index: targetIndex,
          mode: nextMode,
          generation: generation,
          targetIndex: targetIndex,
          status: 'modeSwitch',
          result: 'reached',
          elapsedMs: verticalResult.elapsed.inMilliseconds,
          correctionDelta: verticalResult.correctionDelta,
        );
        return;
      }
      _queueOrApplyPagedSeek(
        content: _capability.content,
        positionState: positionState,
        targetIndex: targetIndex,
        generation: generation,
        recordReached: true,
      );
    } catch (error) {
      if (!_seekCoordinator.isCurrent(request)) return;
      _recordReaderDiagnostic(
        type: ContinuousImageDiagnosticEventType.seekFailed,
        index: _lastKnownIndex,
        mode: nextMode,
        generation: request.generation,
        targetIndex: targetIndex,
        status: 'modeSwitch',
        result: error.runtimeType.toString(),
      );
    } finally {
      _seekCoordinator.finish(request);
    }
  }

  ContinuousImageReaderMode _readerMode(ReaderPreferences preferences) {
    return preferences.readerMode == ReaderModePreference.vertical
        ? ContinuousImageReaderMode.vertical
        : ContinuousImageReaderMode.horizontal;
  }

  ReaderTopBarConfig _buildTopBar(ReaderEngineContext context) {
    final title = _capability.titleFor(context);
    return ReaderTopBarConfig(
      title: title.title,
      subtitle: title.subtitle,
      onBack: () => unawaited(_popReader(_capability.exitResult)),
      onTitleTap: () => unawaited(_popReader(_capability.exitResult)),
      actions: _withMenuDismiss(_capability.topActions(context)),
    );
  }

  ReaderBottomBarConfig _buildBottomBar(
    ReaderEngineContext context,
    ReaderPreferences preferences,
    ReaderChapterNavSpec? nav,
  ) {
    final total = context.totalCount;
    final currentIndex = _sliderPreviewIndex ?? _lastKnownIndex;
    return ReaderBottomBarConfig(
      progress: ReaderProgressConfig.discrete(
        current: currentIndex + 1,
        total: total,
        previousTooltip: nav?.previousTooltip,
        nextTooltip: nav?.nextTooltip,
        nextIcon: nav?.nextIcon ?? Icons.skip_next,
        previousEnabled: nav?.hasPrevious ?? false,
        nextEnabled: nav?.hasNext ?? false,
        interactionLocked: _isSliderCommitInFlight,
        onPrevious: nav?.onPrevious,
        onNext: nav?.onNext,
        onChangeStart: (value) => _onProgressChangeStart(value, total),
        onChanged: (value) => _onProgressChanged(value, total),
        onChangeEnd: (value) => _onProgressChangeEnd(
          sliderValue: value,
          preferences: preferences,
          total: total,
        ),
      ),
      actions: _withMenuDismiss(_capability.bottomActions(context)),
    );
  }

  /// 按动作策略收起 overlay 菜单。
  ///
  /// 默认动作会关闭菜单；模式轮询等需要连续操作的动作可以显式保留菜单。
  List<ReaderToolbarAction> _withMenuDismiss(
    List<ReaderToolbarAction> actions,
  ) {
    return actions
        .map(
          (action) => ReaderToolbarAction(
            id: action.id,
            icon: action.icon,
            label: action.label,
            enabled: action.enabled,
            dismissMenu: action.dismissMenu,
            onPressed: () {
              if (action.dismissMenu) {
                _overlayController.hideMenu();
              }
              action.onPressed();
            },
          ),
        )
        .toList(growable: false);
  }

  Future<void> _popReader([Object? result]) async {
    final route = ModalRoute.of(context);
    _exitFlushed = true;
    _exitFlushFuture ??= Future<void>.sync(_capability.onExit);
    // Every back action waits for the same preparation. A repeated toolbar tap
    // must neither reveal an unprepared body nor pop its route afterwards.
    await _exitFlushFuture;
    if (!mounted ||
        ModalRoute.of(context) != route ||
        !(route?.isCurrent ?? false)) {
      return;
    }
    Navigator.of(context).pop(result);
  }

  Widget _buildContentLayer({
    required BuildContext context,
    required ReaderContent content,
    required ContinuousImageReaderMode mode,
    required ReaderPreferences preferences,
    required ReaderEngineContext engineContext,
    required bool hasPreviousChapter,
  }) {
    final background = _backgroundColor(preferences);
    final chromePalette = const ReaderChromePaletteResolver().resolve(
      Theme.of(context),
    );
    final hint = _capability.topHint(engineContext);
    return Column(
      children: [
        if (hint != null)
          Container(
            width: double.infinity,
            color: chromePalette.chromeBackground,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Text(
              hint,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: chromePalette.onChromeVariant),
            ),
          ),
        Expanded(
          child: ColoredBox(
            color: background,
            child: mode == ContinuousImageReaderMode.vertical
                ? _buildVertical(
                    content,
                    preferences,
                    engineContext,
                    hasPreviousChapter: hasPreviousChapter,
                  )
                : _buildPaged(
                    content,
                    preferences,
                    hasPreviousChapter: hasPreviousChapter,
                  ),
          ),
        ),
      ],
    );
  }

  void _onOverlayVisibilityChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  void _onVerticalReaderZoomStateChanged(bool isZoomed) {
    if (_zoomGate.value == isZoomed) {
      return;
    }
    _setZoomGate(isZoomed, paged: false);
    _recordReaderDiagnostic(
      type: isZoomed
          ? ContinuousImageDiagnosticEventType.zoomActivated
          : ContinuousImageDiagnosticEventType.zoomDeactivated,
      index: _lastKnownIndex,
      mode: ReaderModePreference.vertical,
      status: isZoomed ? 'active' : 'inactive',
      result: isZoomed ? 'zoomed' : 'resting',
    );
  }

  void _onPagedImageZoomStateChanged(int imageIndex, bool isZoomed) {
    if (_activePagedIndex.value != imageIndex || _zoomGate.value == isZoomed) {
      return;
    }
    _setZoomGate(isZoomed, paged: true);
    _recordReaderDiagnostic(
      type: isZoomed
          ? ContinuousImageDiagnosticEventType.zoomActivated
          : ContinuousImageDiagnosticEventType.zoomDeactivated,
      index: imageIndex,
      status: isZoomed ? 'active' : 'inactive',
      result: isZoomed ? 'zoomed' : 'resting',
    );
  }

  void _setZoomGate(bool isZoomed, {required bool paged}) {
    if (isZoomed) _previousBoundaryPull = null;
    if (paged && isZoomed) {
      _holdPagedScrollForZoom();
    } else {
      _releasePagedZoomScrollHold();
    }
    _zoomGate.value = isZoomed;
  }

  void _holdPagedScrollForZoom() {
    final controller = _pageController;
    if (_pagedZoomScrollHold != null ||
        controller == null ||
        !controller.hasClients) {
      return;
    }
    _pagedZoomScrollHold = controller.position.hold(() {
      _pagedZoomScrollHold = null;
    });
  }

  void _releasePagedZoomScrollHold() {
    final hold = _pagedZoomScrollHold;
    _pagedZoomScrollHold = null;
    hold?.cancel();
  }

  void _hideReaderMenuForContentMotion() {
    if (!_overlayController.isMenuVisible || _isSliderCommitInFlight) {
      return;
    }
    _overlayController.hideMenu();
  }

  void _pulsePageIndicator() {
    _pageIndicatorDimTimer?.cancel();
    if (!mounted || !_pageIndicatorVisible) {
      _pageIndicatorDimTimer = null;
      return;
    }
    // Scroll notifications must never rebuild the reader's lazy rows just
    // to highlight chrome; repeated true values do not notify listeners.
    _pageIndicatorHighlighted.value = true;
    _pageIndicatorDimTimer = Timer(const Duration(milliseconds: 900), () {
      if (!mounted) {
        return;
      }
      _pageIndicatorDimTimer = null;
      _pageIndicatorHighlighted.value = false;
    });
  }

  void _recordReaderDiagnostic({
    required ContinuousImageDiagnosticEventType type,
    String? ownerId,
    String? itemId,
    int? index,
    String? source,
    ReaderModePreference? mode,
    int? generation,
    int? targetIndex,
    String? status,
    String? result,
    String? preloadKind,
    bool? applied,
    int? elapsedMs,
    double? correctionDelta,
    String message = '',
  }) {
    final recorder = _capability.diagnosticRecorder;
    if (!recorder.enabled) {
      return;
    }
    final content = _capability.content;
    final logicalIndex = index ?? _lastKnownIndex;
    final resolvedItemId =
        itemId ??
        (logicalIndex >= 0 && logicalIndex < content.items.length
            ? content.items[logicalIndex].id
            : '-');
    try {
      recorder.recordContinuousImage(
        ContinuousImageDiagnosticEvent(
          time: DateTime.now(),
          type: type,
          itemId: resolvedItemId,
          ownerId: ownerId ?? content.ownerId,
          index: logicalIndex,
          source: source,
          readerKind: _capability.readerKind.name,
          mode: (mode ?? _diagnosticMode).name,
          generation: generation,
          targetIndex: targetIndex,
          status: status,
          result: result,
          preloadKind: preloadKind,
          applied: applied,
          elapsedMs: elapsedMs,
          correctionDelta: correctionDelta,
          message: message,
        ),
      );
    } catch (_) {
      // Diagnostics must never alter reader interaction or cache behavior.
    }
  }
}

class _ReaderVerticalTrailingSpec {
  const _ReaderVerticalTrailingSpec({this.itemCount = 0, this.indexedBuilder})
    : builder = null;

  const _ReaderVerticalTrailingSpec.single(this.builder)
    : itemCount = builder == null ? 0 : 1,
      indexedBuilder = null;

  final WidgetBuilder? builder;
  final int itemCount;
  final IndexedWidgetBuilder? indexedBuilder;
}
