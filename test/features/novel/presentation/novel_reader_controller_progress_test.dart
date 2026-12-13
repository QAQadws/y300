import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:y300/features/novel/data/models/novel_models.dart';
import 'package:y300/features/novel/domain/models/novel_episode_open_policy.dart';
import 'package:y300/features/novel/domain/models/novel_reader_marks.dart';
import 'package:y300/features/novel/domain/services/novel_reader_progress_policy.dart';
import 'package:y300/features/novel/presentation/controllers/novel_reader_controller.dart';
import 'package:y300/features/novel/presentation/models/novel_reader_page_fragment.dart';
import 'package:y300/features/novel/presentation/models/novel_reader_pagination_key.dart';
import 'package:y300/features/novel/presentation/models/novel_reader_pagination_plan.dart';
import 'package:y300/features/novel/presentation/models/novel_reader_pagination_position.dart';
import 'package:y300/features/novel/presentation/services/novel_reader_pagination_restore_policy.dart';
import 'package:y300/features/novel/presentation/services/novel_reader_progress_committer.dart';

import '../test_support/novel_reader_controller_test_support.dart';

void main() {
  test('NovelReaderController saveCurrentProgressNow flushes and syncs readingProgress', () async {
    final repository = NRCControllerNovelRepository();
    final progressCommitter = NRCFakeNovelReaderProgressCommitter();
    final container = nrcBuildContainer(
      repository: repository,
      progressCommitter: progressCommitter,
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
    const snapshot = NovelReaderProgressSnapshot(
      novelId: 'novel:49:100',
      episodeId: 'novel:49:100:5001',
      flowMode: NovelReaderFlowMode.vertical,
      scrollOffset: 42,
      pageIndex: 0,
      progressPercent: 0.5,
      anchorFormatVersion: 37,
      anchorTextIdentity: '  unsupported identity  ',
    );

    nrcMarkReadingSurfaceReady(container.read(provider.notifier));
    await container.read(provider.notifier).saveCurrentProgressNow(snapshot);

    final state = container.read(provider).value!;
    expect(progressCommitter.flushCallCount, 1);
    expect(progressCommitter.latestFlushedSnapshot, snapshot);
    expect(state.progressSnapshot, snapshot);
    expect(state.currentOffset, 42);
    expect(state.readingProgress?.episodeId, 'novel:49:100:5001');
    expect(state.readingProgress?.scrollOffset, 42);
    expect(state.readingProgress?.anchorFormatVersion, 37);
    expect(
      state.readingProgress?.anchorTextIdentity,
      '  unsupported identity  ',
    );
    expect(state.readingProgress?.isProgressPercentValid, isNull);
  });

  test(
    'progress flush rejects a snapshot from another novel or episode',
    () async {
      final repository = NRCControllerNovelRepository();
      final committer = NRCFakeNovelReaderProgressCommitter();
      final container = nrcBuildContainer(
        repository: repository,
        progressCommitter: committer,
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
      await Future<void>.delayed(Duration.zero);
      nrcMarkReadingSurfaceReady(container.read(provider.notifier));
      final initial = container.read(provider).value!;
      for (final identity in [
        (novelId: 'another-novel', episodeId: 'novel:49:100:5001'),
        (novelId: 'novel:49:100', episodeId: 'novel:49:100:5002'),
      ]) {
        await container
            .read(provider.notifier)
            .saveCurrentProgressNow(
              NovelReaderProgressSnapshot(
                novelId: identity.novelId,
                episodeId: identity.episodeId,
                flowMode: NovelReaderFlowMode.vertical,
                scrollOffset: 42,
                pageIndex: 0,
                progressPercent: 0.5,
              ),
            );
      }
      expect(committer.flushCallCount, 0);
      expect(container.read(provider).value, same(initial));
    },
  );

  for (final retirement in [
    'chapter',
    'return',
    'refresh',
    'refreshed',
    'dispose',
  ]) {
    test('a started progress flush does not project after $retirement', () async {
      final initialProgress = NovelReadingProgress(
        novelId: 'novel:49:100',
        episodeId: 'novel:49:100:5001',
        scrollOffset: 7,
        updatedAt: DateTime(2026, 6, 1),
      );
      final repository = NRCControllerNovelRepository(
        readingProgress: initialProgress,
      );
      final committer = NRCGatedProgressCommitter(repository);
      final bootstrap = retirement == 'refresh'
          ? NRCSequenceNovelReaderBootstrapService()
          : null;
      bootstrap?.completeAt(
        0,
        nrcCriticalBootstrap(
          episodeId: 'novel:49:100:5001',
          readingProgress: initialProgress,
          preferences: repository.preferences,
        ),
      );
      final container = nrcBuildContainer(
        repository: repository,
        progressCommitter: committer,
        bootstrapService: bootstrap,
      );
      var disposed = false;
      addTearDown(() {
        if (!disposed) container.dispose();
      });
      const args = NovelReaderArgs(
        novelId: 'novel:49:100',
        episodeId: 'novel:49:100:5001',
      );
      final provider = novelReaderControllerProvider(args);
      final subscription = nrcKeepReaderAlive(container, args);
      addTearDown(() {
        if (!disposed) subscription.close();
      });
      await container.read(provider.future);
      final controller = container.read(provider.notifier);
      const snapshot = NovelReaderProgressSnapshot(
        novelId: 'novel:49:100',
        episodeId: 'novel:49:100:5001',
        flowMode: NovelReaderFlowMode.vertical,
        scrollOffset: 42,
        pageIndex: 0,
        progressPercent: 0.5,
      );
      nrcMarkReadingSurfaceReady(controller);
      await controller.onScrollOffsetChanged(42, bodySnapshot: snapshot);
      final oldFlush = controller.saveCurrentProgressNow(snapshot);
      expect(committer.flushCallCount, 1);
      expect(container.read(provider).value!.currentOffset, 42);

      if (retirement == 'refresh') {
        container.invalidate(provider);
        final reloaded = container.read(provider.future);
        expect(container.read(provider.notifier), same(controller));
        expect(container.read(provider).isLoading, isTrue);
        await controller.saveCurrentProgressNow(snapshot);
        expect(
          committer.flushCallCount,
          1,
          reason: 'Loading has no active progress surface.',
        );
        committer.gate.complete();
        await oldFlush;
        expect(container.read(provider).isLoading, isTrue);
        bootstrap!.completeAt(
          1,
          nrcCriticalBootstrap(
            episodeId: 'novel:49:100:5001',
            readingProgress: initialProgress,
            preferences: repository.preferences,
          ),
        );
        final fresh = await reloaded;
        expect(fresh.currentOffset, 7);
        expect(fresh.readingProgress, same(initialProgress));
      } else if (retirement == 'dispose') {
        container.dispose();
        disposed = true;
        committer.gate.complete();
        await oldFlush;
      } else if (retirement == 'refreshed') {
        container.invalidate(provider);
        await container.read(provider.future);
        expect(container.read(provider.notifier), same(controller));
        await Future<void>.delayed(Duration.zero);
        final fresh = container.read(provider).value!;
        expect(fresh.currentOffset, 7);
        committer.gate.complete();
        await oldFlush;
        final after = container.read(provider).value!;
        expect(after.progressSnapshot, fresh.progressSnapshot);
        expect(after.currentOffset, fresh.currentOffset);
        expect(after.readingProgress, same(fresh.readingProgress));
      } else {
        // Retire eligibility before changing owner: a transition now waits
        // for any new eligible source flush, while this issued write remains
        // deliberately pending until after the target has been published.
        controller.updateReadingVisibility(frontmost: false, resumed: true);
        expect(await controller.openEpisode('novel:49:100:5002'), isTrue);
        if (retirement == 'return') {
          expect(await controller.openEpisode('novel:49:100:5001'), isTrue);
        }
        await Future<void>.delayed(Duration.zero);
        final fresh = container.read(provider).value!;
        committer.gate.complete();
        await oldFlush;
        final after = container.read(provider).value!;
        expect(after.currentEpisode.episodeId, fresh.currentEpisode.episodeId);
        expect(after.progressSnapshot, fresh.progressSnapshot);
        expect(after.currentOffset, fresh.currentOffset);
        expect(after.readingProgress, same(fresh.readingProgress));
      }
      // Cancellation retires UI ownership, not the already issued local write.
      expect(committer.committed, [snapshot]);
      expect(repository.readingProgress!.scrollOffset, 42);
    });
  }

  test('chapter transition waits for its eligible source flush', () async {
    final repository = NRCControllerNovelRepository();
    final committer = NRCGatedProgressCommitter(repository);
    final bootstrap = NRCSequenceNovelReaderBootstrapService();
    bootstrap.completeAt(
      0,
      nrcCriticalBootstrap(
        episodeId: 'novel:49:100:5001',
        preferences: repository.preferences,
      ),
    );
    final container = nrcBuildContainer(
      repository: repository,
      progressCommitter: committer,
      bootstrapService: bootstrap,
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
    final controller = container.read(provider.notifier);
    nrcMarkReadingSurfaceReady(controller);
    await controller.onScrollOffsetChanged(42, maxScrollExtent: 84);
    final sourceSnapshot = container.read(provider).value!.progressSnapshot;

    final transition = controller.openEpisode('novel:49:100:5002');
    await Future<void>.delayed(Duration.zero);
    expect(committer.flushCallCount, 1);
    expect(bootstrap.contexts, hasLength(1));
    expect(container.read(provider).value!.transition, isNull);
    expect(repository.savedProgressEpisodeIds, isEmpty);

    committer.gate.complete();
    await Future<void>.delayed(Duration.zero);
    expect(committer.committed, [sourceSnapshot]);
    expect(bootstrap.contexts, hasLength(2));
    expect(
      container.read(provider).value!.transition?.targetEpisodeId,
      'novel:49:100:5002',
    );
    bootstrap.completeAt(
      1,
      nrcCriticalBootstrap(episodeId: 'novel:49:100:5002'),
    );
    expect(await transition, isTrue);
    expect(
      container.read(provider).value!.currentEpisode.episodeId,
      'novel:49:100:5002',
    );
  });

  for (final dispose in [false, true]) {
    for (final fail in [false, true]) {
      test(
        'late chapter ${fail ? 'failure' : 'success'} is retired by ${dispose ? 'dispose' : 'same-notifier refresh'}',
        () async {
          final repository = NRCControllerNovelRepository();
          final bootstrap = NRCSequenceNovelReaderBootstrapService();
          bootstrap.completeAt(
            0,
            nrcCriticalBootstrap(episodeId: 'novel:49:100:5001'),
          );
          final container = nrcBuildContainer(
            repository: repository,
            bootstrapService: bootstrap,
          );
          var disposed = false;
          addTearDown(() {
            if (!disposed) container.dispose();
          });
          const args = NovelReaderArgs(
            novelId: 'novel:49:100',
            episodeId: 'novel:49:100:5001',
          );
          final provider = novelReaderControllerProvider(args);
          final subscription = nrcKeepReaderAlive(container, args);
          addTearDown(() {
            if (!disposed) subscription.close();
          });
          await container.read(provider.future);
          final controller = container.read(provider.notifier);
          final oldTransition = controller.openEpisode('novel:49:100:5002');
          await Future<void>.delayed(Duration.zero);
          expect(bootstrap.contexts, hasLength(2));
          expect(
            container.read(provider).value!.transition!.targetEpisodeId,
            'novel:49:100:5002',
          );
          NovelReaderViewState? fresh;
          if (dispose) {
            container.dispose();
            disposed = true;
          } else {
            bootstrap.completeAt(
              2,
              nrcCriticalBootstrap(episodeId: 'novel:49:100:5001'),
            );
            container.invalidate(provider);
            await container.read(provider.future);
            expect(container.read(provider.notifier), same(controller));
            await Future<void>.delayed(Duration.zero);
            fresh = container.read(provider).value!;
            expect(fresh.transition, isNull);
          }
          if (fail) {
            bootstrap.failAt(1, StateError('retired chapter load failed'));
          } else {
            bootstrap.completeAt(
              1,
              nrcCriticalBootstrap(episodeId: 'novel:49:100:5002'),
            );
          }
          expect(await oldTransition, isFalse);
          if (!dispose) {
            expect(container.read(provider).value, same(fresh));
            expect(
              container.read(provider).value!.currentEpisode.episodeId,
              'novel:49:100:5001',
            );
          }
        },
      );
    }
  }

  for (final dispose in [false, true]) {
    for (final fail in [false, true]) {
      test(
        'error-view update ${fail ? 'failure' : 'success'} is retired by ${dispose ? 'dispose' : 'same-notifier refresh'}',
        () async {
          final bootstrap = NRCSequenceNovelReaderBootstrapService();
          bootstrap.failAt(0, StateError('initial chapter unavailable'));
          final updates = NRCGatedNovelChapterUpdateService();
          final container = nrcBuildContainer(
            repository: NRCControllerNovelRepository(),
            bootstrapService: bootstrap,
            chapterUpdateService: updates,
          );
          var disposed = false;
          addTearDown(() {
            if (!disposed) container.dispose();
          });
          const args = NovelReaderArgs(
            novelId: 'novel:49:100',
            episodeId: 'novel:49:100:5001',
          );
          final provider = novelReaderControllerProvider(args);
          final subscription = nrcKeepReaderAlive(container, args);
          addTearDown(() {
            if (!disposed) subscription.close();
          });
          await expectLater(container.read(provider.future), throwsStateError);
          expect(container.read(provider).hasError, isTrue);
          final controller = container.read(provider.notifier);
          final oldUpdate = controller.updateWork();
          expect(updates.started, 1);
          expect(container.read(provider).isLoading, isTrue);
          expect(bootstrap.contexts, hasLength(1));
          NovelReaderViewState? fresh;
          if (dispose) {
            container.dispose();
            disposed = true;
          } else {
            bootstrap.completeAt(
              1,
              nrcCriticalBootstrap(episodeId: 'novel:49:100:5001'),
            );
            container.invalidate(provider);
            await container.read(provider.future);
            expect(container.read(provider.notifier), same(controller));
            await Future<void>.delayed(Duration.zero);
            fresh = container.read(provider).value!;
          }
          updates.complete(fail: fail);
          expect(await oldUpdate, isFalse);
          expect(
            bootstrap.contexts,
            hasLength(dispose ? 1 : 2),
            reason: 'A retired update must not start another bootstrap.',
          );
          if (!dispose) {
            expect(container.read(provider).value, same(fresh));
            expect(container.read(provider).hasError, isFalse);
          }
        },
      );
    }
  }

  for (final fail in [false, true]) {
    test(
      'active error-view update preserves its ${fail ? 'failure' : 'success'} result',
      () async {
        final bootstrap = NRCSequenceNovelReaderBootstrapService();
        bootstrap.failAt(0, StateError('initial chapter unavailable'));
        bootstrap.completeAt(
          1,
          nrcCriticalBootstrap(episodeId: 'novel:49:100:5001'),
        );
        final updates = NRCGatedNovelChapterUpdateService();
        final container = nrcBuildContainer(
          repository: NRCControllerNovelRepository(),
          bootstrapService: bootstrap,
          chapterUpdateService: updates,
        );
        addTearDown(container.dispose);
        const args = NovelReaderArgs(
          novelId: 'novel:49:100',
          episodeId: 'novel:49:100:5001',
        );
        final provider = novelReaderControllerProvider(args);
        final subscription = nrcKeepReaderAlive(container, args);
        addTearDown(subscription.close);
        await expectLater(container.read(provider.future), throwsStateError);
        final update = container.read(provider.notifier).updateWork();
        expect(container.read(provider).isLoading, isTrue);
        updates.complete(fail: fail);
        expect(await update, !fail);
        expect(bootstrap.contexts, hasLength(fail ? 1 : 2));
        if (fail) {
          expect(container.read(provider).error, isA<StateError>());
        } else {
          expect(
            container.read(provider).value!.currentEpisode.episodeId,
            'novel:49:100:5001',
          );
          expect(container.read(provider).hasError, isFalse);
        }
      },
    );
  }

  test(
    'NovelReaderController onScrollOffsetChanged schedules progress update',
    () async {
      final repository = NRCControllerNovelRepository();
      final progressCommitter = NRCFakeNovelReaderProgressCommitter();
      final container = nrcBuildContainer(
        repository: repository,
        progressCommitter: progressCommitter,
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
      await container
          .read(provider.notifier)
          .onScrollOffsetChanged(24, maxScrollExtent: 120);

      final state = container.read(provider).value!;
      expect(state.currentOffset, 24);
      expect(state.progressSnapshot.scrollOffset, 24);
      expect(progressCommitter.scheduleCallCount, 1);
      expect(progressCommitter.flushCallCount, 0);
      expect(repository.readingProgress, isNull);
    },
  );

  test(
    'NovelReaderController persists only the reported paged position',
    () async {
      final repository = NRCControllerNovelRepository(
        preferences: NovelReaderPreferences.defaults().copyWith(
          flowMode: NovelReaderFlowMode.pagedLtr,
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
        episodeId: 'novel:49:100:5001',
      );
      final subscription = nrcKeepReaderAlive(container, args);
      addTearDown(subscription.close);

      final provider = novelReaderControllerProvider(args);
      await container.read(provider.future);
      container
          .read(provider.notifier)
          .onPagedPositionChanged(
            const NovelReaderPaginationPosition(
              episodeId: 'novel:49:100:5001',
              paginationKey: 'layout-v1',
              pageIndex: 2,
              pageCount: 5,
              anchor: NovelReaderTextAnchor(
                episodeId: 'novel:49:100:5001',
                nodeId: 'node-2',
                textOffset: 14,
                formatVersion: 1,
                textIdentity: 'semantic-text-v1',
              ),
            ),
          );

      final state = container.read(provider).value!;
      expect(state.progressSnapshot.pageIndex, 2);
      expect(state.progressSnapshot.pageCount, 5);
      expect(state.progressSnapshot.paginationKey, 'layout-v1');
      expect(state.progressSnapshot.anchorNodeId, 'node-2');
      expect(state.progressSnapshot.anchorTextOffset, 14);
      expect(state.progressSnapshot.anchorFormatVersion, 1);
      expect(state.progressSnapshot.anchorTextIdentity, 'semantic-text-v1');
      expect(state.progressSnapshot.progressPercent, 0.4);
      expect(state.progressSnapshot.isProgressPercentValid, isTrue);
      expect(progressCommitter.scheduleCallCount, 1);
    },
  );

  test('progress committer persists metadata-only changes and deduplicates repeats', () async {
    final repository = NRCControllerNovelRepository();
    final committer = DefaultNovelReaderProgressCommitter(
      repository: repository,
    );
    addTearDown(committer.cancel);
    const baseline = NovelReaderProgressSnapshot(
      novelId: 'novel:49:100',
      episodeId: 'novel:49:100:5001',
      flowMode: NovelReaderFlowMode.pagedLtr,
      scrollOffset: 0,
      pageIndex: 2,
      anchorNodeId: 'node-2',
      anchorTextOffset: 14,
      anchorFormatVersion: 37,
      anchorTextIdentity: '  unsupported identity  ',
      progressPercent: 0.4,
    );
    for (final changed in <NovelReaderProgressSnapshot>[
      baseline.copyWith(anchorFormatVersion: 1),
      baseline.copyWith(anchorTextIdentity: 'semantic-text-v1'),
      baseline.copyWith(isProgressPercentValid: false),
    ]) {
      await committer.flush(baseline);
      final savesBeforeChange = repository.savedProgressEpisodeIds.length;
      await committer.flush(changed);
      await committer.flush(changed.copyWith());

      expect(repository.savedProgressEpisodeIds.length, savesBeforeChange + 1);
      expect(
        repository.readingProgress?.anchorFormatVersion,
        changed.anchorFormatVersion,
      );
      expect(
        repository.readingProgress?.anchorTextIdentity,
        changed.anchorTextIdentity,
      );
      expect(
        repository.readingProgress?.isProgressPercentValid,
        changed.isProgressPercentValid,
      );
    }
  });

  for (final version in [0, 1, 37]) {
    test(
      'passive compatibility restore version $version preserves the row until user confirmation',
      () async {
        final original = NovelReadingProgress(
          novelId: 'novel:49:100',
          episodeId: 'novel:49:100:5001',
          scrollOffset: 0,
          updatedAt: DateTime(2026, 10, 4),
          flowMode: NovelReaderFlowMode.pagedLtr,
          pageIndex: 8,
          pageCount: 10,
          anchorNodeId: 'node-8',
          anchorTextOffset: 777,
          anchorFormatVersion: version,
          anchorTextIdentity: version == 0 ? null : '  old identity  ',
          paginationKey: 'old-layout',
          progressPercent: 0.8,
          isProgressPercentValid: true,
        );
        final repository = NRCControllerNovelRepository(
          preferences: NovelReaderPreferences.defaults().copyWith(
            flowMode: NovelReaderFlowMode.pagedLtr,
          ),
          readingProgress: original,
        );
        final committer = DefaultNovelReaderProgressCommitter(
          repository: repository,
        );
        final container = nrcBuildContainer(
          repository: repository,
          progressCommitter: committer,
        );
        addTearDown(container.dispose);
        const args = NovelReaderArgs(
          novelId: 'novel:49:100',
          episodeId: 'novel:49:100:5001',
        );
        final provider = novelReaderControllerProvider(args);
        final subscription = nrcKeepReaderAlive(container, args);
        addTearDown(subscription.close);
        final loaded = await container.read(provider.future);
        final controller = container.read(provider.notifier);
        // Exit can precede the first surface report, so it is protected too.
        await controller.saveCurrentProgressNow(loaded.progressSnapshot);
        nrcMarkReadingSurfaceReady(controller);
        for (final isFinal in [false, true]) {
          controller.onPagedPositionChanged(
            NovelReaderPaginationPosition(
              episodeId: args.episodeId,
              paginationKey: 'new-layout',
              pageIndex: 1,
              pageCount: isFinal ? 5 : 2,
              isPageCountFinal: isFinal,
              isReadOnlyCompatibilityRestore: true,
              anchor: NovelReaderTextAnchor(
                episodeId: args.episodeId,
                nodeId: 'new-node',
                textOffset: 10,
                formatVersion: 1,
                textIdentity: 'new exact text',
              ),
            ),
          );
          final restored = container.read(provider).value!.progressSnapshot;
          expect(restored, loaded.progressSnapshot);
          await controller.saveCurrentProgressNow(restored);
        }
        expect(repository.savedProgressEpisodeIds, isEmpty);
        expect(repository.readingProgress, same(original));
        expect(container.read(provider).value!.readingProgress, same(original));

        controller.onPagedPositionChanged(
          NovelReaderPaginationPosition(
            episodeId: args.episodeId,
            paginationKey: 'new-layout',
            pageIndex: 2,
            pageCount: 5,
            hasUserNavigated: true,
            anchor: NovelReaderTextAnchor(
              episodeId: args.episodeId,
              nodeId: 'new-node',
              textOffset: 20,
              formatVersion: 1,
              textIdentity: 'new exact text',
            ),
          ),
        );
        await controller.saveCurrentProgressNow(
          container.read(provider).value!.progressSnapshot,
        );
        expect(repository.savedProgressEpisodeIds, [args.episodeId]);
        expect(repository.readingProgress?.anchorFormatVersion, 1);
        expect(
          repository.readingProgress?.anchorTextIdentity,
          'new exact text',
        );
        expect(repository.readingProgress?.anchorTextOffset, 20);
        expect(repository.readingProgress?.progressPercent, 0.4);
      },
    );
  }

  test(
    'a new paged chapter saves its first visible position without a page turn',
    () async {
      final repository = NRCControllerNovelRepository(
        preferences: NovelReaderPreferences.defaults().copyWith(
          flowMode: NovelReaderFlowMode.pagedLtr,
        ),
      );
      final committer = DefaultNovelReaderProgressCommitter(
        repository: repository,
      );
      final container = nrcBuildContainer(
        repository: repository,
        progressCommitter: committer,
      );
      addTearDown(container.dispose);
      const args = NovelReaderArgs(
        novelId: 'novel:49:100',
        episodeId: 'novel:49:100:5001',
      );
      final provider = novelReaderControllerProvider(args);
      final subscription = nrcKeepReaderAlive(container, args);
      addTearDown(subscription.close);
      final loaded = await container.read(provider.future);
      final controller = container.read(provider.notifier);
      await controller.saveCurrentProgressNow(loaded.progressSnapshot);
      expect(repository.savedProgressEpisodeIds, isEmpty);
      nrcMarkReadingSurfaceReady(controller);
      controller.onPagedPositionChanged(
        const NovelReaderPaginationPosition(
          episodeId: 'novel:49:100:5001',
          paginationKey: 'new-layout',
          pageIndex: 0,
          pageCount: 2,
          anchor: NovelReaderTextAnchor(
            episodeId: 'novel:49:100:5001',
            nodeId: 'node-0',
            formatVersion: 1,
            textIdentity: 'first text',
          ),
        ),
      );
      await controller.saveCurrentProgressNow(
        container.read(provider).value!.progressSnapshot,
      );
      expect(repository.savedProgressEpisodeIds, [args.episodeId]);
      expect(repository.readingProgress?.anchorFormatVersion, 1);
      expect(repository.readingProgress?.pageIndex, 0);
    },
  );

  test(
    'explicit paged fromBeginning commits its first reported position',
    () async {
      final repository = NRCControllerNovelRepository(
        preferences: NovelReaderPreferences.defaults().copyWith(
          flowMode: NovelReaderFlowMode.pagedLtr,
        ),
      );
      final committer = NRCFakeNovelReaderProgressCommitter();
      final container = nrcBuildContainer(
        repository: repository,
        progressCommitter: committer,
      );
      addTearDown(container.dispose);
      const args = NovelReaderArgs(
        novelId: 'novel:49:100',
        episodeId: 'novel:49:100:5001',
        openPolicy: NovelEpisodeOpenPolicy.startAtBeginning,
      );
      final provider = novelReaderControllerProvider(args);
      final subscription = nrcKeepReaderAlive(container, args);
      addTearDown(subscription.close);
      await container.read(provider.future);
      nrcMarkReadingSurfaceReady(container.read(provider.notifier));
      container
          .read(provider.notifier)
          .onPagedPositionChanged(
            const NovelReaderPaginationPosition(
              episodeId: 'novel:49:100:5001',
              paginationKey: 'new-layout',
              pageIndex: 0,
              pageCount: 2,
              anchor: NovelReaderTextAnchor(
                episodeId: 'novel:49:100:5001',
                nodeId: 'node-0',
                formatVersion: 1,
                textIdentity: 'first text',
              ),
            ),
          );
      await Future<void>.delayed(Duration.zero);
      expect(committer.flushCallCount, 1);
      expect(committer.latestFlushedSnapshot?.anchorFormatVersion, 1);
      expect(committer.latestFlushedSnapshot?.pageIndex, 0);
    },
  );

  test('a saved partial position reopens into a complete reflowed plan by its new anchor', () async {
    final repository = NRCControllerNovelRepository(
      preferences: NovelReaderPreferences.defaults().copyWith(
        flowMode: NovelReaderFlowMode.pagedLtr,
      ),
      readingProgress: NovelReadingProgress(
        novelId: 'novel:49:100',
        episodeId: 'novel:49:100:5001',
        scrollOffset: 0,
        updatedAt: DateTime(2026, 10, 4),
        flowMode: NovelReaderFlowMode.pagedLtr,
        pageIndex: 8,
        pageCount: 10,
        anchorNodeId: 'node-8',
        anchorFormatVersion: 1,
        anchorTextIdentity: 'semantic-text-v1',
        progressPercent: 0.8,
        isProgressPercentValid: true,
      ),
    );
    final committer = DefaultNovelReaderProgressCommitter(
      repository: repository,
    );
    final container = nrcBuildContainer(
      repository: repository,
      progressCommitter: committer,
    );
    addTearDown(container.dispose);
    const args = NovelReaderArgs(
      novelId: 'novel:49:100',
      episodeId: 'novel:49:100:5001',
    );
    final provider = novelReaderControllerProvider(args);
    final subscription = nrcKeepReaderAlive(container, args);
    addTearDown(subscription.close);
    final loaded = await container.read(provider.future);
    expect(loaded.progressSnapshot.progressPercent, 0.8);
    expect(loaded.progressSnapshot.isProgressPercentValid, isTrue);

    final controller = container.read(provider.notifier);
    nrcMarkReadingSurfaceReady(controller);
    controller.onPagedPositionChanged(
      const NovelReaderPaginationPosition(
        episodeId: 'novel:49:100:5001',
        paginationKey: 'layout-v1',
        pageIndex: 1,
        pageCount: 2,
        isPageCountFinal: false,
        hasUserNavigated: true,
        anchor: NovelReaderTextAnchor(
          episodeId: 'novel:49:100:5001',
          nodeId: 'node-2',
          textOffset: 14,
          formatVersion: 1,
          textIdentity: 'semantic-text-v1',
        ),
      ),
    );
    final partial = container.read(provider).value!.progressSnapshot;
    expect(partial.progressPercent, 0);
    expect(partial.isProgressPercentValid, isFalse);
    expect(partial.pageCount, isNull);
    await controller.saveCurrentProgressNow(partial);
    expect(repository.readingProgress?.isProgressPercentValid, isFalse);
    expect(repository.readingProgress?.progressPercent, 0);

    final reopened = nrcBuildContainer(repository: repository);
    addTearDown(reopened.dispose);
    final reopenedSubscription = nrcKeepReaderAlive(reopened, args);
    addTearDown(reopenedSubscription.close);
    final restored = await reopened.read(provider.future);
    expect(restored.progressSnapshot.anchorFormatVersion, 1);
    expect(restored.progressSnapshot.anchorTextIdentity, 'semantic-text-v1');
    expect(restored.progressSnapshot.anchorTextOffset, 14);
    expect(restored.progressSnapshot.progressPercent, 0);
    expect(restored.progressSnapshot.isProgressPercentValid, isFalse);
    expect(restored.progressSnapshot.pageCount, isNull);

    // Reflow changes both the page index for offset 14 and the layout key.
    // The reopened persisted snapshot must drive the real restore policy,
    // rather than independently reconstructing its expected metadata.
    const completeKey = NovelReaderPaginationKey(
      episodeId: 'novel:49:100:5001',
      contentHash: 'same-semantic-content',
      viewportWidthPx: 320,
      viewportHeightPx: 600,
      typographySignature: 'reflowed-type',
      themeSignature: 'theme',
      imageDimensionRevision: 1,
      rendererRevision: 19,
    );
    const boundaries = [0, 5, 10, 20, 30];
    const text = '0123456789abcdefghijklmnopqrst';
    final completePlan = NovelReaderPaginationPlan(
      key: completeKey,
      episodeId: args.episodeId,
      pages: [
        for (var index = 0; index < boundaries.length - 1; index++)
          NovelReaderPageFragment(
            index: index,
            html:
                '<p>${text.substring(boundaries[index], boundaries[index + 1])}</p>',
            startAnchor: NovelReaderTextAnchor(
              episodeId: args.episodeId,
              nodeId: 'node-2',
              textOffset: boundaries[index],
              formatVersion: 1,
              textIdentity: 'semantic-text-v1',
            ),
            endAnchor: NovelReaderTextAnchor(
              episodeId: args.episodeId,
              nodeId: 'node-2',
              textOffset: boundaries[index + 1],
              formatVersion: 1,
              textIdentity: 'semantic-text-v1',
            ),
            imageIndices: const [],
          ),
      ],
    );
    final reopenedSnapshot = restored.progressSnapshot;
    expect(reopenedSnapshot.pageIndex, 1);
    expect(
      reopenedSnapshot.paginationKey,
      isNot(completeKey.layoutFingerprint),
    );
    const restorePolicy = NovelReaderPaginationRestorePolicy();
    final resolution = restorePolicy.resolveAvailablePage(
      plan: completePlan,
      snapshot: reopenedSnapshot,
      isPlanComplete: true,
    );
    expect(resolution, isNotNull);
    expect(resolution!.pageIndex, 2);
    expect(resolution.isReadOnlyCompatibilityRestore, isFalse);
    expect(completePlan.pages[resolution.pageIndex].html, '<p>abcdefghij</p>');
    // The previous valid percentage would select a different page. Keeping
    // it alongside the new anchor would therefore regress this round trip.
    expect(
      restorePolicy
          .resolveInitialPage(
            plan: completePlan,
            snapshot: loaded.progressSnapshot,
          )
          .pageIndex,
      3,
    );
    expect(reopenedSnapshot.anchorTextOffset, 14);
    expect(reopenedSnapshot.isProgressPercentValid, isFalse);
  });

  test('NovelReaderController dispose cancels progress committer', () async {
    final repository = NRCControllerNovelRepository();
    final progressCommitter = NRCFakeNovelReaderProgressCommitter();
    final container = nrcBuildContainer(
      repository: repository,
      progressCommitter: progressCommitter,
    );
    const args = NovelReaderArgs(
      novelId: 'novel:49:100',
      episodeId: 'novel:49:100:5001',
    );
    final subscription = nrcKeepReaderAlive(container, args);

    await container.read(novelReaderControllerProvider(args).future);
    subscription.close();
    container.dispose();

    expect(progressCommitter.cancelCallCount, 1);
  });
}
