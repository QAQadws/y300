import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:y300/features/novel/domain/models/novel_rich_block_text.dart';
import 'package:y300/features/novel/data/models/novel_models.dart';
import 'package:y300/features/novel/domain/models/novel_episode_open_policy.dart';
import 'package:y300/features/novel/domain/models/novel_reader_anchor_format.dart';
import 'package:y300/features/novel/domain/models/novel_reader_marks.dart';
import 'package:y300/features/novel/presentation/controllers/novel_reader_controller.dart';
import 'package:y300/features/novel/presentation/models/novel_reader_pagination_position.dart';
import 'package:y300/features/novel/presentation/models/novel_reader_transition_state.dart';

import '../test_support/novel_reader_controller_test_support.dart';

void main() {
  test(
    'openEpisodeFromCatalog restores an unfinished target chapter',
    () async {
      final targetProgress = NovelReadingProgress(
        novelId: 'novel:49:100',
        episodeId: 'novel:49:100:5002',
        scrollOffset: 88,
        updatedAt: DateTime(2026, 6, 1),
      );
      final repository = NRCControllerNovelRepository(
        readingProgress: targetProgress,
      );
      final container = nrcBuildContainer(repository: repository);
      addTearDown(container.dispose);
      const args = NovelReaderArgs(
        novelId: 'novel:49:100',
        episodeId: 'novel:49:100:5001',
      );
      final provider = novelReaderControllerProvider(args);
      final subscription = nrcKeepReaderAlive(container, args);
      addTearDown(subscription.close);

      final initial = await container.read(provider.future);
      expect(initial.currentEpisode.episodeId, 'novel:49:100:5001');
      expect(initial.currentOffset, 0);

      final controller = container.read(provider.notifier);
      await controller.openEpisodeFromCatalog('novel:49:100:5002');

      final state = await container.read(provider.future);
      expect(state.currentEpisode.episodeId, 'novel:49:100:5002');
      expect(state.currentOffset, 88);
      expect(repository.readingProgress, same(targetProgress));
      expect(repository.savedProgressEpisodeIds, isEmpty);
    },
  );

  test(
    'chapter transition never inherits the source pagination page',
    () async {
      final repository = NRCControllerNovelRepository(
        preferences: NovelReaderPreferences.defaults().copyWith(
          flowMode: NovelReaderFlowMode.pagedLtr,
        ),
      );
      final container = nrcBuildContainer(repository: repository);
      addTearDown(container.dispose);
      const args = NovelReaderArgs(
        novelId: 'novel:49:100',
        episodeId: 'novel:49:100:5001',
      );
      final provider = novelReaderControllerProvider(args);
      final subscription = nrcKeepReaderAlive(container, args);
      addTearDown(subscription.close);

      await container.read(provider.future);
      final controller = container.read(provider.notifier);
      nrcMarkReadingSurfaceReady(controller);
      controller.onPagedPositionChanged(
        const NovelReaderPaginationPosition(
          episodeId: 'novel:49:100:5001',
          paginationKey: 'source-layout',
          pageIndex: 4,
          pageCount: 6,
          hasUserNavigated: true,
          anchor: NovelReaderTextAnchor(
            episodeId: 'novel:49:100:5001',
            nodeId: 'source-node',
          ),
        ),
      );
      await controller.saveCurrentProgressNow(
        container.read(provider).value!.progressSnapshot,
      );

      await controller.openEpisodeFromCatalog('novel:49:100:5002');
      final target = container.read(provider).value!;
      expect(target.currentEpisode.episodeId, 'novel:49:100:5002');
      expect(target.progressSnapshot.pageIndex, 0);
      expect(target.progressSnapshot.pageCount, isNull);
      expect(target.progressSnapshot.paginationKey, isNull);
      expect(target.progressSnapshot.anchorNodeId, isNull);
    },
  );

  test(
    'initial start policy ignores the matching persisted progress',
    () async {
      final repository = NRCControllerNovelRepository(
        readingProgress: NovelReadingProgress(
          novelId: 'novel:49:100',
          episodeId: 'novel:49:100:5002',
          scrollOffset: 320,
          updatedAt: DateTime(2026, 7, 21),
          progressPercent: 0.75,
        ),
      );
      final progressCommitter = NRCFakeNovelReaderProgressCommitter();
      final container = nrcBuildContainer(
        repository: repository,
        progressCommitter: progressCommitter,
      );
      addTearDown(container.dispose);
      const args = NovelReaderArgs(
        novelId: 'novel:49:100',
        episodeId: 'novel:49:100:5002',
        openPolicy: NovelEpisodeOpenPolicy.startAtBeginning,
      );
      final subscription = nrcKeepReaderAlive(container, args);
      addTearDown(subscription.close);

      final state = await container.read(
        novelReaderControllerProvider(args).future,
      );

      expect(state.progressSnapshot.scrollOffset, 0);
      expect(state.progressSnapshot.progressPercent, 0);
      expect(progressCommitter.flushCallCount, 0);

      final controller = container.read(
        novelReaderControllerProvider(args).notifier,
      );
      controller.updateReadingVisibility(frontmost: true, resumed: true);
      await controller.onVerticalContentReady('novel:49:100:5002');
      expect(progressCommitter.flushCallCount, 0);
      await controller.onVerticalContentReady(
        'novel:49:100:5002',
        bodySnapshot: state.progressSnapshot.copyWith(
          isProgressPercentValid: true,
          percentBasis: NovelProgressPercentBasis.bodyGeometryV1,
        ),
      );

      expect(progressCommitter.flushCallCount, 1);
      expect(
        progressCommitter.latestFlushedSnapshot?.episodeId,
        args.episodeId,
      );
      expect(progressCommitter.latestFlushedSnapshot?.progressPercent, 0);
    },
  );

  test(
    'initial build publishes critical state before supplemental completes',
    () async {
      final repository = NRCControllerNovelRepository();
      final bootstrapService = NRCControlledNovelReaderBootstrapService(
        initialCritical: nrcCriticalBootstrap(episodeId: 'novel:49:100:5001'),
      );
      final hydrationService =
          NRCControlledNovelReaderSupplementalHydrationService();
      final container = nrcBuildContainer(
        repository: repository,
        bootstrapService: bootstrapService,
        supplementalHydrationService: hydrationService,
      );
      addTearDown(container.dispose);
      const args = NovelReaderArgs(
        novelId: 'novel:49:100',
        episodeId: 'novel:49:100:5001',
      );
      final provider = novelReaderControllerProvider(args);
      final subscription = nrcKeepReaderAlive(container, args);
      addTearDown(subscription.close);

      final state = await container.read(provider.future);

      expect(state.currentEpisode.episodeId, 'novel:49:100:5001');
      expect(state.isHydratingSupplemental, isTrue);
      expect(state.novel, isNull);
      expect(state.bookmarks, isEmpty);

      hydrationService.completeInitialBookmarks(
        nrcSupplementalBookmarks(episodeId: 'novel:49:100:5001'),
      );
      await Future<void>.delayed(Duration.zero);
      var hydrated = container.read(provider).value!;
      expect(hydrated.bookmarks, isNotEmpty);
      expect(hydrated.currentEpisodeBookmarks, isNotEmpty);
      expect(hydrated.novel, isNull);

      hydrationService.completeInitialNovel(nrcSupplementalNovel());
      await Future<void>.delayed(Duration.zero);

      hydrated = container.read(provider).value!;
      expect(hydrated.isHydratingSupplemental, isFalse);
      expect(hydrated.novel?.title, '测试小说');
    },
  );

  test('openEpisodeFromCatalog keeps old content and sets switching transition before critical resolves', () async {
    final repository = NRCControllerNovelRepository();
    final bootstrapService = NRCControlledNovelReaderBootstrapService(
      initialCritical: nrcCriticalBootstrap(episodeId: 'novel:49:100:5001'),
    );
    final hydrationService =
        NRCControlledNovelReaderSupplementalHydrationService();
    final container = nrcBuildContainer(
      repository: repository,
      bootstrapService: bootstrapService,
      supplementalHydrationService: hydrationService,
    );
    addTearDown(container.dispose);
    const args = NovelReaderArgs(
      novelId: 'novel:49:100',
      episodeId: 'novel:49:100:5001',
    );
    final provider = novelReaderControllerProvider(args);
    final subscription = nrcKeepReaderAlive(container, args);
    addTearDown(subscription.close);

    await container.read(provider.future);
    hydrationService.completeInitialBookmarks(
      nrcSupplementalBookmarks(episodeId: 'novel:49:100:5001'),
    );
    hydrationService.completeInitialNovel(nrcSupplementalNovel());
    await Future<void>.delayed(Duration.zero);

    final future = container
        .read(provider.notifier)
        .openEpisodeFromCatalog('novel:49:100:5002');
    await Future<void>.delayed(Duration.zero);
    final transitioning = container.read(provider).value!;

    expect(container.read(provider).isLoading, isFalse);
    expect(transitioning.currentEpisode.episodeId, 'novel:49:100:5001');
    expect(
      transitioning.transition?.kind,
      NovelReaderTransitionKind.switchingEpisode,
    );
    expect(transitioning.transition?.targetEpisodeId, 'novel:49:100:5002');

    bootstrapService.completeEpisodeCritical(
      'novel:49:100:5002',
      nrcCriticalBootstrap(
        episodeId: 'novel:49:100:5002',
        paragraphText: '第二章正文。',
      ),
    );
    final didSucceed = await future;

    expect(didSucceed, isTrue);
    final switched = container.read(provider).value!;
    expect(switched.currentEpisode.episodeId, 'novel:49:100:5002');
    expect(switched.transition, isNull);
    expect(switched.searchKeyword, isEmpty);
    expect(switched.searchResults, isEmpty);
    expect(switched.currentSearchIndex, -1);
    expect(switched.isHydratingSupplemental, isTrue);
  });

  test(
    'openEpisodeFromCatalog failure keeps old chapter and clears transition',
    () async {
      final repository = NRCControllerNovelRepository();
      final bootstrapService = NRCControlledNovelReaderBootstrapService(
        initialCritical: nrcCriticalBootstrap(episodeId: 'novel:49:100:5001'),
      );
      bootstrapService.failEpisodeCritical(
        'novel:49:100:5002',
        StateError('critical failed'),
      );
      final container = nrcBuildContainer(
        repository: repository,
        bootstrapService: bootstrapService,
      );
      addTearDown(container.dispose);
      const args = NovelReaderArgs(
        novelId: 'novel:49:100',
        episodeId: 'novel:49:100:5001',
      );
      final provider = novelReaderControllerProvider(args);
      final subscription = nrcKeepReaderAlive(container, args);
      addTearDown(subscription.close);

      await container.read(provider.future);

      final didSucceed = await container
          .read(provider.notifier)
          .openEpisodeFromCatalog('novel:49:100:5002');

      expect(didSucceed, isFalse);
      final state = container.read(provider).value!;
      expect(state.currentEpisode.episodeId, 'novel:49:100:5001');
      expect(state.transition, isNull);
    },
  );

  test('stale supplemental does not override newer chapter state', () async {
    final repository = NRCControllerNovelRepository();
    final bootstrapService = NRCControlledNovelReaderBootstrapService(
      initialCritical: nrcCriticalBootstrap(episodeId: 'novel:49:100:5001'),
    );
    final hydrationService =
        NRCControlledNovelReaderSupplementalHydrationService();
    final container = nrcBuildContainer(
      repository: repository,
      bootstrapService: bootstrapService,
      supplementalHydrationService: hydrationService,
    );
    addTearDown(container.dispose);
    const args = NovelReaderArgs(
      novelId: 'novel:49:100',
      episodeId: 'novel:49:100:5001',
    );
    final provider = novelReaderControllerProvider(args);
    final subscription = nrcKeepReaderAlive(container, args);
    addTearDown(subscription.close);

    await container.read(provider.future);

    final switchFuture = container
        .read(provider.notifier)
        .openEpisodeFromCatalog('novel:49:100:5002');
    bootstrapService.completeEpisodeCritical(
      'novel:49:100:5002',
      nrcCriticalBootstrap(
        episodeId: 'novel:49:100:5002',
        paragraphText: '第二章正文。',
      ),
    );
    await switchFuture;

    hydrationService.completeInitialBookmarks(
      nrcSupplementalBookmarks(episodeId: 'novel:49:100:5001'),
    );
    hydrationService.completeInitialNovel(
      nrcSupplementalNovel(novelTitle: '旧章节小说'),
    );
    await Future<void>.delayed(Duration.zero);

    final state = container.read(provider).value!;
    expect(state.currentEpisode.episodeId, 'novel:49:100:5002');
    expect(state.novel, isNull);
  });

  test('supplemental phase failure does not block later phases', () async {
    final repository = NRCControllerNovelRepository();
    final bootstrapService = NRCControlledNovelReaderBootstrapService(
      initialCritical: nrcCriticalBootstrap(episodeId: 'novel:49:100:5001'),
    );
    final hydrationService =
        NRCControlledNovelReaderSupplementalHydrationService();
    hydrationService.failInitialBookmarks(StateError('bookmark failed'));
    final container = nrcBuildContainer(
      repository: repository,
      bootstrapService: bootstrapService,
      supplementalHydrationService: hydrationService,
    );
    addTearDown(container.dispose);
    const args = NovelReaderArgs(
      novelId: 'novel:49:100',
      episodeId: 'novel:49:100:5001',
    );
    final provider = novelReaderControllerProvider(args);
    final subscription = nrcKeepReaderAlive(container, args);
    addTearDown(subscription.close);

    await container.read(provider.future);
    hydrationService.completeInitialNovel(nrcSupplementalNovel());
    await Future<void>.delayed(Duration.zero);

    final state = container.read(provider).value!;
    expect(state.bookmarks, isEmpty);
    expect(state.novel?.title, '测试小说');
    expect(state.isHydratingSupplemental, isFalse);
  });

  test('updateWork failure keeps old content and avoids AsyncError', () async {
    final repository = NRCControllerNovelRepository();
    final updateService = NRCRecordingNovelChapterUpdateService();
    final bootstrapService = NRCControlledNovelReaderBootstrapService(
      initialCritical: nrcCriticalBootstrap(episodeId: 'novel:49:100:5001'),
    );
    bootstrapService.failEpisodeCritical(
      'novel:49:100:5001',
      StateError('refresh failed'),
    );
    final container = nrcBuildContainer(
      repository: repository,
      bootstrapService: bootstrapService,
      chapterUpdateService: updateService,
    );
    addTearDown(container.dispose);
    const args = NovelReaderArgs(
      novelId: 'novel:49:100',
      episodeId: 'novel:49:100:5001',
    );
    final provider = novelReaderControllerProvider(args);
    final subscription = nrcKeepReaderAlive(container, args);
    addTearDown(subscription.close);

    await container.read(provider.future);

    final didSucceed = await container.read(provider.notifier).updateWork();

    expect(didSucceed, isFalse);
    expect(updateService.novelIds, <String>['novel:49:100']);
    expect(container.read(provider).hasError, isFalse);
    final state = container.read(provider).value!;
    expect(state.currentEpisode.episodeId, 'novel:49:100:5001');
    expect(state.transition, isNull);
  });

  test('searchInCurrentChapter updates search results and selection', () async {
    final repository = NRCControllerNovelRepository();
    repository.contentsByEpisodeId['novel:49:100:5001'] = nrcContent(
      'novel:49:100:5001',
      '关键词在这里。关键词再次出现。',
    );
    final container = nrcBuildContainer(repository: repository);
    addTearDown(container.dispose);
    const args = NovelReaderArgs(
      novelId: 'novel:49:100',
      episodeId: 'novel:49:100:5001',
    );
    final provider = novelReaderControllerProvider(args);
    final subscription = nrcKeepReaderAlive(container, args);
    addTearDown(subscription.close);

    await container.read(provider.future);
    container.read(provider.notifier).searchInCurrentChapter('关键词');
    final state = container.read(provider).value!;

    expect(state.searchResults, hasLength(2));
    expect(state.currentSearchIndex, 0);
    container
        .read(provider.notifier)
        .selectSearchResult(state.searchResults.last.resultId);
    expect(container.read(provider).value!.currentSearchIndex, 1);
  });

  test('bookmark actions persist and reload state', () async {
    final repository = NRCControllerNovelRepository();
    final container = nrcBuildContainer(repository: repository);
    addTearDown(container.dispose);
    const args = NovelReaderArgs(
      novelId: 'novel:49:100',
      episodeId: 'novel:49:100:5001',
    );
    final provider = novelReaderControllerProvider(args);
    final subscription = nrcKeepReaderAlive(container, args);
    addTearDown(subscription.close);

    await container.read(provider.future);
    await container.read(provider.notifier).toggleCurrentEpisodeBookmark();
    expect(container.read(provider).value!.hasCurrentEpisodeBookmark, isTrue);

    await container
        .read(provider.notifier)
        .addBookmarkAtCurrentPosition(
          const NovelReaderTextAnchor(
            episodeId: 'novel:49:100:5001',
            nodeId: 'node-0',
          ),
        );
    var state = container.read(provider).value!;
    expect(state.currentEpisodeBookmarks.length, 2);

    final positionBookmark = state.currentEpisodeBookmarks.firstWhere(
      (bookmark) => bookmark.bookmarkId.startsWith('reader-bookmark:'),
    );
    await container
        .read(provider.notifier)
        .removeBookmark(positionBookmark.bookmarkId);
    state = container.read(provider).value!;
    expect(state.currentEpisodeBookmarks.length, 1);
  });

  test(
    'bookmark snippets use exact rune coordinates and preserve whole graphemes',
    () async {
      const family = '👩‍👩‍👧‍👦';
      final repository = NRCControllerNovelRepository();
      repository.contentsByEpisodeId['novel:49:100:5001'] = nrcContent(
        'novel:49:100:5001',
        '  😀前文$family'
            '后文${'正文' * 30}',
      );
      final container = nrcBuildContainer(repository: repository);
      addTearDown(container.dispose);
      const args = NovelReaderArgs(
        novelId: 'novel:49:100',
        episodeId: 'novel:49:100:5001',
      );
      final provider = novelReaderControllerProvider(args);
      final subscription = nrcKeepReaderAlive(container, args);
      addTearDown(subscription.close);
      final loaded = await container.read(provider.future);
      final block = loaded.document.blocks.first;
      final text = block.novelPlainText;
      final familyStart = text.indexOf(family);
      expect(familyStart, greaterThanOrEqualTo(0));
      final anchor = NovelReaderTextAnchor(
        episodeId: args.episodeId,
        nodeId: block.anchorId,
        textOffset: text.substring(0, familyStart).runes.length + 2,
        formatVersion: 1,
        textIdentity: NovelReaderAnchorFormat.textIdentity(text),
      );
      final controller = container.read(provider.notifier);
      void expectPreservedAnchor(NovelReaderTextAnchor expected) {
        final actual = repository.bookmarks.last.anchor;
        expect(actual.episodeId, expected.episodeId);
        expect(actual.nodeId, expected.nodeId);
        expect(actual.textOffset, expected.textOffset);
        expect(actual.formatVersion, expected.formatVersion);
        expect(actual.textIdentity, expected.textIdentity);
        expect(actual.pageIndex, expected.pageIndex);
        expect(actual.scrollOffset, expected.scrollOffset);
        expect(actual.progressPercent, expected.progressPercent);
        expect(actual.isProgressPercentValid, expected.isProgressPercentValid);
      }

      await controller.addBookmarkAtCurrentPosition(anchor);
      expect(repository.bookmarks.last.snippet, contains(family));
      expect(repository.bookmarks.last.snippet, isNot(contains('😀前文')));
      expectPreservedAnchor(anchor);
      for (final unknown in [
        anchor.copyWith(formatVersion: 37),
        anchor.copyWith(textIdentity: 'different source text'),
      ]) {
        await controller.addBookmarkAtCurrentPosition(unknown);
        expect(repository.bookmarks.last.snippet, startsWith('😀前文'));
        expectPreservedAnchor(unknown);
      }
    },
  );
}
