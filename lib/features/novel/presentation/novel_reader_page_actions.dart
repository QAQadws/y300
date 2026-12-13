part of 'novel_reader_page.dart';

extension _NovelReaderPageActions on _NovelReaderPageState {
  // Only an explicit user choice changes and persists the reading mode.
  Future<void> _chooseScrollMode(NovelReaderController controller) async {
    final state = ref.read(novelReaderControllerProvider(_args));
    if (state.isLoading) return;
    final current = state.value;
    if (current == null ||
        current.preferences.flowMode == NovelReaderFlowMode.vertical) {
      return;
    }
    final next = current.persistedPreferences.copyWith(
      flowMode: NovelReaderFlowMode.vertical,
    );
    final coordinator = _displayPreferencesCoordinatorFor(controller);
    coordinator.begin(
      preferences: current.preferences,
      persistedPreferences: current.persistedPreferences,
    );
    await coordinator.commitImmediately(
      next,
      onFailure: () {
        if (!mounted) return;
        _showReaderSnackBar(
          AppLocalizations.of(context).novelReturnToScrollFailed,
        );
      },
    );
  }

  Future<T> _runWithReaderSemanticsSuspended<T>(
    Future<T> Function() action,
  ) async {
    await _saveVisibleProgressNow(reason: 'reader_overlay');
    _suspendReaderSemantics();
    try {
      return await action();
    } finally {
      _resumeReaderSemantics();
    }
  }

  Future<void> _runWithSourceReadingSuspended(
    Future<void> Function() action,
  ) async {
    final args = _args;
    final provider = novelReaderControllerProvider(args);
    final controller = ref.read(provider.notifier);
    final current = ref.read(provider).asData?.value;
    if (current == null) return;
    final identity = _readerSurfaceIdentity(current);
    try {
      await _saveVisibleProgressNow(reason: 'before_source_reading');
    } catch (_) {
      if (mounted && _isCurrentReaderSurface(identity)) {
        _showReaderSnackBar(
          AppLocalizations.of(context).novelSaveReadingProgressFailed,
        );
      }
      return;
    }
    if (!mounted ||
        _args != args ||
        !identical(ref.read(provider.notifier), controller) ||
        !_isCurrentReaderSurface(identity)) {
      return;
    }
    final handoff = controller.beginSourceReadingHandoff();
    if (handoff == null) return;
    _suspendReaderSemantics();
    try {
      // Publish the covered semantics and retired navigation proof before a
      // native source route mounts its own HTML semantics tree.
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      await action();
    } finally {
      try {
        if (mounted &&
            _args == args &&
            identical(ref.read(provider.notifier), controller)) {
          await controller.acceptSourceReadingReturn(handoff);
        }
      } catch (_) {
        // A failed refresh must leave the old producer retired, not overwrite
        // a source position using the stale snapshot during route exit.
        if (mounted) {
          _showReaderSnackBar(
            AppLocalizations.of(context).novelSaveReadingProgressFailed,
          );
        }
      } finally {
        _resumeReaderSemantics();
      }
    }
  }

  void _suspendReaderSemantics() {
    if (!mounted) {
      _readerSemanticsSuspendCount += 1;
      return;
    }
    _setPageState(() {
      _readerSemanticsSuspendCount += 1;
    });
    _syncReadingVisibility();
  }

  void _resumeReaderSemantics() {
    if (_readerSemanticsSuspendCount == 0) {
      return;
    }
    if (!mounted) {
      _readerSemanticsSuspendCount -= 1;
      return;
    }
    _setPageState(() {
      _readerSemanticsSuspendCount -= 1;
    });
    _syncReadingVisibility();
  }

  Future<void> _showChapterListSheet(
    NovelReaderViewState viewState,
    NovelReaderController controller,
  ) async {
    await controller.refreshReadingState();
    await _runWithReaderSemanticsSuspended(() async {
      final selected = await showModalBottomSheet<_NovelReaderCatalogSelection>(
        context: context,
        builder: (context) => Consumer(
          builder: (context, ref, _) {
            final latest =
                ref.watch(novelReaderControllerProvider(_args)).value ??
                viewState;
            return NovelReaderChapterListSheet(
              viewState: latest,
              onToggleReadState:
                  ref.read(novelReadingStateRepositoryProvider) == null
                  ? null
                  : (episodeId, isRead) async {
                      try {
                        await controller.setChapterRead(episodeId, isRead);
                      } catch (_) {
                        if (mounted) {
                          _showReaderSnackBar(
                            AppLocalizations.of(this.context)
                                .libraryDetailReadStateUpdateFailed,
                          );
                        }
                      }
                    },
            );
          },
        ),
      );
      if (selected == null ||
          (!selected.fromBeginning &&
              selected.episode.episodeId ==
                  viewState.currentEpisode.episodeId)) {
        return;
      }
      if (!mounted) {
        return;
      }
      await _openDifferentEpisode(
        () => selected.fromBeginning
            ? controller.openEpisodeFromBeginning(selected.episode.episodeId)
            : controller.openEpisodeFromCatalog(selected.episode.episodeId),
      );
    });
  }

  void _scheduleFontReferenceRepair(
    NovelReaderViewState viewState,
    NovelReaderController controller,
  ) {
    if (!identical(_fontRepairOwner, controller)) {
      _fontRepairOwner = controller;
      _fontRepairId = null;
    }
    final resolution = viewState.fontResolution;
    if (resolution.failure == null &&
        viewState.persistedPreferences.fontFamily == viewState.bodyFont.id) {
      _fontRepairId = null;
      return;
    }
    final unavailable =
        resolution.failure == FontLibraryFailure.notFound ||
        resolution.failure == FontLibraryFailure.invalidFont ||
        resolution.failure == FontLibraryFailure.unsupportedFormat;
    if (!unavailable ||
        viewState.persistedPreferences.fontFamily != resolution.requestedId ||
        _fontRepairId == resolution.requestedId) {
      return;
    }
    _fontRepairId = resolution.requestedId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !identical(
            ref.read(novelReaderControllerProvider(_args).notifier),
            controller,
          )) {
        return;
      }
      final latest = ref
          .read(novelReaderControllerProvider(_args))
          .asData
          ?.value;
      if (latest == null ||
          latest.fontResolution.failure == null ||
          latest.fontResolution.requestedId != resolution.requestedId ||
          latest.persistedPreferences.fontFamily != resolution.requestedId) {
        return;
      }
      // Repairs share the existing preference write barrier. A failed repair
      // is attempted once, so storage failure cannot produce a save/reflow loop.
      final coordinator = _displayPreferencesCoordinatorFor(controller);
      unawaited(
        coordinator.repairPersistedFontReference(
          () => controller.repairPersistedFontReference(
            resolution.requestedId,
            isCurrent: () =>
                mounted &&
                identical(
                  ref.read(novelReaderControllerProvider(_args).notifier),
                  controller,
                ),
          ),
        ),
      );
      _showReaderSnackBar(
        resolution.failure == FontLibraryFailure.notFound
            ? AppLocalizations.of(context).fontSelectorNotFound
            : AppLocalizations.of(context).fontSelectorInvalidFont,
      );
    });
  }

  Future<void> _showDisplaySettingsSheet(
    NovelReaderViewState viewState,
    NovelReaderController controller,
  ) async {
    if (ref.read(novelReaderControllerProvider(_args)).isLoading) return;
    _overlayController.hideMenu();
    final maxSheetHeight = MediaQuery.sizeOf(context).height * 0.5;
    final coordinator = _displayPreferencesCoordinatorFor(controller);
    coordinator.begin(
      preferences: viewState.editablePreferences,
      persistedPreferences: viewState.persistedPreferences,
    );
    await _runWithReaderSemanticsSuspended(() async {
      await showModalBottomSheet<void>(
        context: context,
        constraints: BoxConstraints(maxHeight: maxSheetHeight),
        builder: (context) => NovelReaderDisplaySettingsSheet(
          initialPreferences: viewState.editablePreferences,
          onPreferencesChanged: coordinator.change,
          fontPreviewStyle: _typographyResolver
              .resolve(
                preferences: viewState.preferences,
                resolvedFont: viewState.bodyFont,
                theme: Theme.of(this.context),
                palette: _themeResolver.resolve(
                  preferences: viewState.preferences,
                  theme: Theme.of(this.context),
                ),
              )
              .body,
        ),
      );
      if (!mounted) {
        return;
      }
      await coordinator.flush();
    });
  }

  NovelReaderDisplayPreferencesCoordinator _displayPreferencesCoordinatorFor(
    NovelReaderController controller,
  ) {
    if (identical(_displayPreferencesOwner, controller)) {
      return _displayPreferencesCoordinator!;
    }
    _retireDisplayPreferencesCoordinator();
    _displayPreferencesOwner = controller;
    return _displayPreferencesCoordinator =
        NovelReaderDisplayPreferencesCoordinator(
          preview: controller.previewPreferences,
          commit: controller.commitPreferences,
          revertPreview: controller.revertPreferencePreview,
          precedingCommit: _displayCommitTail,
          onFailure: () {
            if (!mounted) return;
            _showReaderSnackBar(
              AppLocalizations.of(context).novelSaveDisplaySettingsFailed,
            );
          },
        );
  }

  void _retireDisplayPreferencesCoordinator() {
    final coordinator = _displayPreferencesCoordinator;
    if (coordinator != null) _displayCommitTail = coordinator.dispose();
    _displayPreferencesCoordinator = null;
    _displayPreferencesOwner = null;
  }

  Future<void> _toggleEpisodeBookmark(NovelReaderViewState viewState) async {
    final controller = ref.read(novelReaderControllerProvider(_args).notifier);
    await controller.toggleCurrentEpisodeBookmark();
    if (!mounted) {
      return;
    }
    final latest = ref.read(novelReaderControllerProvider(_args)).value;
    final isBookmarked =
        latest?.hasCurrentEpisodeBookmark ??
        !viewState.hasCurrentEpisodeBookmark;
    final l10n = AppLocalizations.of(context);
    _showReaderSnackBar(
      isBookmarked ? l10n.novelBookmarkAdded : l10n.novelBookmarkRemoved,
    );
  }

  Future<void> _openSourceThread(NovelReaderViewState viewState) async {
    final identity = _readerSurfaceIdentity(viewState);
    final episode = viewState.currentEpisode;
    final target = ThreadPostTarget(
      tid: episode.sourceTid,
      pid: episode.sourcePid ?? '',
    );
    await _runWithSourceReadingSuspended(() async {
      if (!_isCurrentReaderSurface(identity)) return;
      if (!target.isValid) {
        // A missing PID cannot prove which body belongs to this chapter.
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => ThreadDetailPage(
              tid: episode.sourceTid,
              subject: _novelTitle(viewState),
            ),
          ),
        );
        return;
      }
      await launchNovelSourceThreadRoute(
        context: context,
        session: _postRouteSession,
        resolver: ref.read(threadPostRouteResolverProvider),
        target: target,
        isCurrent: () => _isCurrentReaderSurface(identity),
        readingContext: NovelSourceReadingContext(
          novelId: widget.novelId,
          initialEpisodeId: episode.episodeId,
          chapters: viewState.episodes.map(
            (chapter) => NovelSourceReadingChapter(
              episodeId: chapter.episodeId,
              sourceTid: chapter.sourceTid,
              sourcePid: chapter.sourcePid,
            ),
          ),
        ),
        createAdapter: ref.read(novelSourceReadingAdapterFactoryProvider),
        subject: _novelTitle(viewState),
      );
    });
  }

  ThreadPostTarget? _chapterInteractionsTarget(NovelReaderViewState viewState) {
    final target = ThreadPostTarget(
      tid: viewState.currentEpisode.sourceTid,
      pid: viewState.currentEpisode.sourcePid ?? '',
      landing: ThreadPostLanding.bodyEnd,
    );
    return target.isValid ? target : null;
  }

  Future<void> _openChapterInteractions(String surfaceIdentity) async {
    _cancelPendingReaderTap();
    if (!_isCurrentReaderSurface(surfaceIdentity)) {
      return;
    }
    final viewState = ref
        .read(novelReaderControllerProvider(_args))
        .asData
        ?.value;
    final target = viewState == null
        ? null
        : _chapterInteractionsTarget(viewState);
    if (target == null) return;
    if (_chapterInteractionsPendingOwner == surfaceIdentity &&
        _chapterInteractionsPendingTarget == target) {
      return;
    }
    if (_chapterInteractionsPendingOwner == surfaceIdentity) {
      _postRouteSession.invalidate();
    }
    _setPageState(() {
      _chapterInteractionsPendingOwner = surfaceIdentity;
      _chapterInteractionsPendingTarget = target;
    });
    _overlayController.hideMenu();
    try {
      await _runWithSourceReadingSuspended(() async {
        if (!_isCurrentReaderSurface(surfaceIdentity)) return;
        final current = ref
            .read(novelReaderControllerProvider(_args))
            .asData
            ?.value;
        if (current == null || _chapterInteractionsTarget(current) != target) {
          return;
        }
        if (!mounted) return;
        await launchThreadPostRoute(
          context: context,
          session: _postRouteSession,
          resolver: ref.read(threadPostRouteResolverProvider),
          target: target,
          subject: NovelTextResolver.chapterTitle(
            AppLocalizations.of(context),
            current.currentEpisode.episodeTitle,
            current.currentEpisode.sourceTid,
          ),
          isCurrent: () {
            if (!_isCurrentReaderSurface(surfaceIdentity)) return false;
            final latest = ref
                .read(novelReaderControllerProvider(_args))
                .asData
                ?.value;
            return latest != null &&
                _chapterInteractionsTarget(latest) == target;
          },
        );
      });
    } finally {
      if (mounted &&
          _chapterInteractionsPendingOwner == surfaceIdentity &&
          _chapterInteractionsPendingTarget == target) {
        _setPageState(() {
          _chapterInteractionsPendingOwner = null;
          _chapterInteractionsPendingTarget = null;
        });
      }
    }
  }

  String _imageRefererFor(NovelReaderViewState viewState) {
    final tid = viewState.currentEpisode.sourceTid.trim();
    if (tid.isEmpty) {
      return AppConfig.siteBaseUrl;
    }
    final page = viewState.currentEpisode.sourcePage;
    return Uri.parse(AppConfig.siteBaseUrl)
        .replace(
          path: '/forum.php',
          queryParameters: <String, String>{
            'mod': 'viewthread',
            'tid': tid,
            'mobile': '2',
            if (page != null && page > 1) 'page': page.toString(),
          },
        )
        .toString();
  }

  Future<void> _openFallbackSourceThread() async {
    final viewState = ref.read(novelReaderControllerProvider(_args)).value;
    if (viewState != null) {
      await _openSourceThread(viewState);
      return;
    }
    final tid =
        _sourceTidFromId(widget.initialEpisodeId) ??
        _sourceTidFromId(widget.novelId) ??
        widget.novelId;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ThreadDetailPage(tid: tid, subject: widget.novelId),
      ),
    );
  }

  Future<void> _openReaderLink(
    NovelReaderLink link,
    ForumWebViewExternalLauncher externalLauncher,
  ) async {
    final destination = const YamiboForumLinkResolver().resolve(link.url);
    if (destination?.kind == YamiboForumLinkKind.threadPost) {
      final owner = _postRouteOwner;
      await launchThreadPostRoute(
        context: context,
        session: _postRouteSession,
        resolver: ref.read(threadPostRouteResolverProvider),
        target: ThreadPostTarget.fromLink(
          tid: destination!.tid ?? '',
          pid: destination.pid ?? '',
          sourceUri: destination.uri,
          pageHint: destination.page,
        ),
        subject: link.text,
        isCurrent: () => owner != null && _isCurrentReaderSurface(owner),
      );
      return;
    }
    _postRouteSession.invalidate();
    if (destination?.kind == YamiboForumLinkKind.thread) {
      final tid = destination?.tid;
      if (tid != null && tid.trim().isNotEmpty) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => ThreadDetailPage(tid: tid, subject: link.text),
          ),
        );
        return;
      }
    }
    final tid = link.tid;
    if (tid != null && tid.trim().isNotEmpty) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ThreadDetailPage(tid: tid, subject: link.text),
        ),
      );
      return;
    }
    if (destination?.kind == YamiboForumLinkKind.external) {
      final owner = _postRouteOwner;
      final sourceRoute = ModalRoute.of(context);
      await copyLinkWithFeedback(
        context,
        url: destination!.uri.toString(),
        writeText: ref.read(clipboardTextWriterProvider).writeText,
        isCurrent: () =>
            owner != null &&
            _isCurrentReaderSurface(owner) &&
            sourceRoute?.isCurrent != false,
      );
      return;
    }
    final uri = Uri.tryParse(link.url);
    if (uri == null) {
      return;
    }
    final launched = await externalLauncher.launch(uri);
    if (!mounted || launched) {
      return;
    }
    _showReaderSnackBar(AppLocalizations.of(context).novelLinkOpenFailed);
  }

  Future<void> _openHtmlReaderImage(ThreadImageOpenRequest request) async {
    if (request.continuousImages.isEmpty) {
      final entry = request.initialEntry;
      if (entry != null) {
        await _copyNovelImageUrl(entry.url);
      }
      return;
    }
    await _runWithReaderSemanticsSuspended(() async {
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ThreadImageReaderPage(
            request: request,
            imageReferer: ref.read(forumImageRefererProvider),
          ),
        ),
      );
    });
  }

  Future<void> _copyNovelImageUrl(String url) async {
    final value = url.trim();
    if (value.isEmpty) {
      return;
    }
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) {
      return;
    }
    _showReaderSnackBar(AppLocalizations.of(context).novelImageLinkCopied);
  }

  void _showReaderSnackBar(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  Future<void> _updateWorkFromErrorView() async {
    final didSucceed = await ref
        .read(novelReaderControllerProvider(_args).notifier)
        .updateWork();
    if (!mounted || didSucceed) {
      return;
    }
    _showReaderSnackBar(AppLocalizations.of(context).novelWorkUpdateFailed);
  }

  String _novelTitle(NovelReaderViewState viewState) {
    final title = viewState.novel?.title.trim();
    if (title != null && title.isNotEmpty) {
      return title;
    }
    final episodeTitle = viewState.currentEpisode.episodeTitle.trim();
    if (episodeTitle.isNotEmpty) {
      return episodeTitle;
    }
    return NovelTextResolver.workTitle(
      AppLocalizations.of(context),
      '',
      widget.novelId,
    );
  }

  String? _sourceTidFromId(String value) {
    final parts = value.split(':');
    if (parts.length >= 3 && parts.first == 'novel') {
      final tid = parts[2].trim();
      return tid.isEmpty ? null : tid;
    }
    return null;
  }

  double _safeContentMaxWidth(NovelReaderTypography typography) {
    return typography.contentMaxWidth < 160 ? 160 : typography.contentMaxWidth;
  }
}
