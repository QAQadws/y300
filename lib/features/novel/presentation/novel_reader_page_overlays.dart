part of 'novel_reader_page.dart';

class NovelReaderChapterListSheet extends StatefulWidget {
  const NovelReaderChapterListSheet({
    super.key,
    required this.viewState,
    this.onToggleReadState,
  });

  final NovelReaderViewState viewState;
  final Future<void> Function(String episodeId, bool isRead)? onToggleReadState;

  static const double itemExtent = 72;

  @override
  State<NovelReaderChapterListSheet> createState() =>
      _NovelReaderChapterListSheetState();
}

class _NovelReaderChapterListSheetState
    extends State<NovelReaderChapterListSheet> {
  late final ScrollController _scrollController;
  String _keyword = '';

  NovelReaderViewState get viewState => widget.viewState;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollToCurrentEpisode();
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final filteredEpisodes = _filteredEpisodes();
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.72,
        ),
        child: Column(
          key: const Key('novel-reader-chapter-list-sheet'),
          children: [
            ReaderSheetTitle(title: l10n.novelCatalog),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                key: const Key('novel-reader-chapter-search-field'),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: l10n.novelSearchChapters,
                  isDense: true,
                ),
                onChanged: (value) {
                  setState(() {
                    _keyword = value.trim();
                  });
                },
              ),
            ),
            Expanded(
              child: filteredEpisodes.isEmpty
                  ? Center(
                      key: const Key('novel-reader-chapter-search-empty'),
                      child: Text(l10n.novelNoMatchingChapters),
                    )
                  : ListView.builder(
                      controller: _keyword.isEmpty ? _scrollController : null,
                      itemExtent: _chapterItemExtent(context),
                      itemCount: filteredEpisodes.length,
                      itemBuilder: (context, index) {
                        final episode = filteredEpisodes[index];
                        return NovelReaderCatalogRow(
                          episode: filteredEpisodes[index],
                          currentEpisodeId: viewState.currentEpisode.episodeId,
                          readingProgress: viewState.readingProgress,
                          progressSnapshot: viewState.progressSnapshot,
                          bookmarkEpisodeIds: viewState.bookmarkEpisodeIds,
                          readingState: viewState.readingState,
                          onTap: () =>
                              Navigator.of(context)
                                  .pop(_NovelReaderCatalogSelection(episode)),
                          onLongPress: () async {
                            final fromBeginning =
                                await showModalBottomSheet<bool>(
                                  context: context,
                                  builder: (context) => SafeArea(
                                    child: ListTile(
                                      leading: const Icon(Icons.restart_alt),
                                      title: Text(
                                        AppLocalizations.of(context)
                                            .libraryDetailStartFromBeginning,
                                      ),
                                      onTap: () =>
                                          Navigator.of(context).pop(true),
                                    ),
                                  ),
                                );
                            if (mounted && fromBeginning == true) {
                              Navigator.of(this.context).pop(
                                _NovelReaderCatalogSelection(
                                  episode,
                                  fromBeginning: true,
                                ),
                              );
                            }
                          },
                          onToggleReadState: widget.onToggleReadState == null
                              ? null
                              : () => widget.onToggleReadState!(
                                  episode.episodeId,
                                  viewState
                                          .readingState
                                          ?.episodeStates[episode.episodeId]
                                          ?.isRead !=
                                      true,
                                ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  void _scrollToCurrentEpisode() {
    if (!mounted || _keyword.isNotEmpty || !_scrollController.hasClients) {
      return;
    }
    final offset = _currentEpisodeInitialOffset();
    final max = _scrollController.position.maxScrollExtent;
    if (max <= 0) {
      return;
    }
    _scrollController.jumpTo(offset.clamp(0.0, max).toDouble());
  }

  double _currentEpisodeInitialOffset() {
    final currentIndex = viewState.currentEpisodeIndex;
    if (currentIndex <= 0) {
      return 0;
    }
    final anchoredIndex = currentIndex <= 2 ? 0 : currentIndex - 2;
    return anchoredIndex * _chapterItemExtent(context);
  }

  double _chapterItemExtent(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    final title = textTheme.bodyLarge;
    final subtitle = textTheme.bodyMedium;
    // Keep fixed-extent navigation, with room for a wrapping progress subtitle
    // under accessibility scaling instead of clipping it inside a 72px row.
    return math.max(
      NovelReaderChapterListSheet.itemExtent,
      16 +
          scaler.scale(title?.fontSize ?? 16) * (title?.height ?? 1.5) +
          2 *
              scaler.scale(subtitle?.fontSize ?? 14) *
              (subtitle?.height ?? 1.5),
    );
  }

  List<NovelEpisodeItem> _filteredEpisodes() {
    final keyword = _keyword.toLowerCase();
    if (keyword.isEmpty) {
      return viewState.episodes;
    }
    return viewState.episodes
        .where((episode) {
          return episode.episodeTitle.toLowerCase().contains(keyword) ||
              (episode.datelineText ?? '').toLowerCase().contains(keyword) ||
              (episode.sourcePid ?? '').toLowerCase().contains(keyword);
        })
        .toList(growable: false);
  }
}

class _NovelReaderCatalogSelection {
  const _NovelReaderCatalogSelection(
    this.episode, {
    this.fromBeginning = false,
  });
  final NovelEpisodeItem episode;
  final bool fromBeginning;
}

class NovelReaderNextChapterTransition extends StatelessWidget {
  const NovelReaderNextChapterTransition({
    super.key,
    required this.nextEpisode,
    required this.onPressed,
  });

  final NovelEpisodeItem nextEpisode;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Center(
      key: const Key('novel-reader-next-chapter-transition'),
      child: OutlinedButton.icon(
        key: const Key('novel-reader-next-chapter-button'),
        onPressed: onPressed,
        icon: const Icon(Icons.arrow_forward),
        label: Text(
          l10n.novelNextChapter(
            NovelTextResolver.chapterTitle(
              l10n,
              nextEpisode.episodeTitle,
              nextEpisode.sourceTid,
            ),
          ),
        ),
      ),
    );
  }
}

class NovelReaderErrorView extends StatelessWidget {
  const NovelReaderErrorView({
    super.key,
    required this.error,
    required this.onRetry,
    required this.onUpdateWork,
    required this.onOpenThread,
  });

  final Object error;
  final VoidCallback onRetry;
  final VoidCallback onUpdateWork;
  final VoidCallback onOpenThread;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          key: const Key('novel-reader-error-view'),
          padding: const EdgeInsets.all(24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.menu_book_outlined, size: 42),
                  const SizedBox(height: 16),
                  Text(
                    l10n.novelChapterUnavailable,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    NovelTextResolver.readerFailure(l10n, error),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 20),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    alignment: WrapAlignment.center,
                    children: [
                      FilledButton.icon(
                        key: const Key('novel-reader-error-retry'),
                        onPressed: onRetry,
                        icon: const Icon(Icons.refresh),
                        label: Text(l10n.commonRetry),
                      ),
                      OutlinedButton.icon(
                        key: const Key('novel-reader-error-update-work'),
                        onPressed: onUpdateWork,
                        icon: const Icon(Icons.sync),
                        label: Text(l10n.novelUpdateWork),
                      ),
                      OutlinedButton.icon(
                        key: const Key('novel-reader-error-open-thread'),
                        onPressed: onOpenThread,
                        icon: const Icon(Icons.open_in_new),
                        label: Text(l10n.novelOpenSourceThread),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
