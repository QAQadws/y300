import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:y300/features/fonts/fonts.dart';
import 'package:y300/features/novel/data/models/novel_models.dart';
import 'package:y300/features/novel/presentation/controllers/novel_reader_controller.dart';

import '../test_support/novel_reader_controller_test_support.dart';

void main() {
  group('imported novel fonts', () {
    late NRCFontRepositoryForNovel fonts;
    late NRCDelayedFontRuntime runtime;
    late FontLibraryService fontService;
    late NRCControllerNovelRepository repository;
    late ProviderContainer container;
    const args = NovelReaderArgs(
      novelId: 'novel:49:100',
      episodeId: 'novel:49:100:5001',
    );
    final provider = novelReaderControllerProvider(args);

    setUp(() {
      fonts = NRCFontRepositoryForNovel();
      runtime = NRCDelayedFontRuntime();
      fontService = FontLibraryService(
        repository: fonts,
        runtimeLoader: runtime,
      );
      repository = NRCControllerNovelRepository();
      container = nrcBuildContainer(
        repository: repository,
        fontService: fontService,
      );
      final subscription = nrcKeepReaderAlive(container, args);
      addTearDown(subscription.close);
    });

    tearDown(() async {
      container.dispose();
      fontService.dispose();
      await fonts.dispose();
    });

    test(
      'cold start waits for the persisted font before publishing text',
      () async {
        repository.preferences = repository.preferences.copyWith(
          fontFamily: fonts.firstId,
        );
        final gate = runtime.block(fonts.firstId);
        final loading = container.read(provider.future);
        await runtime.started(fonts.firstId);
        expect(container.read(provider).isLoading, isTrue);
        gate.complete(FontIdentity.runtimeFamily(fonts.firstId));
        final loaded = await loading;
        expect(loaded.preferences.fontFamily, fonts.firstId);
        expect(
          loaded.bodyFont.fontFamily,
          FontIdentity.runtimeFamily(fonts.firstId),
        );
      },
    );

    test('a later preview supersedes an older font still loading', () async {
      final loaded = await container.read(provider.future);
      final controller = container.read(provider.notifier);
      final gate = runtime.block(fonts.firstId);
      controller.previewPreferences(
        loaded.preferences.copyWith(fontFamily: fonts.firstId),
      );
      await runtime.started(fonts.firstId);
      expect(container.read(provider).value!.bodyFont.isSystem, isTrue);
      controller.previewPreferences(
        loaded.preferences.copyWith(fontFamily: fonts.secondId),
      );
      await Future<void>.delayed(Duration.zero);
      expect(container.read(provider).value!.bodyFont.id, fonts.secondId);
      gate.complete(FontIdentity.runtimeFamily(fonts.firstId));
      await Future<void>.delayed(Duration.zero);
      expect(
        container.read(provider).value!.preferences.fontFamily,
        fonts.secondId,
      );
      expect(container.read(provider).value!.bodyFont.id, fonts.secondId);
    });

    test(
      'older save cannot publish over a newer pending font preview',
      () async {
        final loaded = await container.read(provider.future);
        final controller = container.read(provider.notifier);
        final firstGate = runtime.block(fonts.firstId);
        final secondGate = runtime.block(fonts.secondId);
        final first = loaded.preferences.copyWith(fontFamily: fonts.firstId);
        controller.previewPreferences(first);
        final saving = controller.commitPreferences(first);
        await runtime.started(fonts.firstId);
        controller.previewPreferences(
          loaded.preferences.copyWith(fontFamily: fonts.secondId),
        );
        await runtime.started(fonts.secondId);
        firstGate.complete(FontIdentity.runtimeFamily(fonts.firstId));
        await saving;
        expect(container.read(provider).value!.bodyFont.isSystem, isTrue);
        secondGate.complete(FontIdentity.runtimeFamily(fonts.secondId));
        await Future<void>.delayed(Duration.zero);
        expect(container.read(provider).value!.bodyFont.id, fonts.secondId);
      },
    );

    test(
      'deleted active font falls back without altering the reading snapshot',
      () async {
        repository.preferences = repository.preferences.copyWith(
          fontFamily: fonts.firstId,
        );
        final loaded = await container.read(provider.future);
        await fontService.deleteFont(fonts.firstId);
        await Future<void>.delayed(Duration.zero);
        final latest = container.read(provider).value!;
        expect(latest.bodyFont.isSystem, isTrue);
        expect(latest.preferences.fontFamily, FontIdentity.system);
        expect(latest.fontResolution.failure, FontLibraryFailure.notFound);
        expect(latest.fontResolution.requestedId, fonts.firstId);
        expect(latest.progressSnapshot, loaded.progressSnapshot);
        expect(identical(latest.document, loaded.document), isTrue);
      },
    );

    test(
      'missing saved font retains unrelated preferences on system fallback',
      () async {
        repository.preferences = repository.preferences.copyWith(
          fontFamily: fonts.firstId,
          fontSize: 23,
          lineHeight: 1.9,
        );
        await fontService.deleteFont(fonts.firstId);
        final loaded = await container.read(provider.future);
        expect(loaded.bodyFont.isSystem, isTrue);
        expect(loaded.preferences.fontSize, 23);
        expect(loaded.preferences.lineHeight, 1.9);
        expect(loaded.fontResolution.failure, FontLibraryFailure.notFound);
        await container
            .read(provider.notifier)
            .commitPreferences(loaded.preferences);
        expect(repository.preferences.fontFamily, FontIdentity.system);
        expect(repository.preferences.fontSize, 23);
      },
    );

    test(
      'catalog repair retries a temporarily unavailable saved font',
      () async {
        repository.preferences = repository.preferences.copyWith(
          fontFamily: fonts.firstId,
        );
        fonts.failReads = true;
        final loaded = await container.read(provider.future);
        expect(loaded.bodyFont.isSystem, isTrue);
        expect(loaded.persistedPreferences.fontFamily, fonts.firstId);
        expect(loaded.fontResolution.failure, FontLibraryFailure.storage);
        fonts.failReads = false;
        fonts.announceChange();
        await Future<void>.delayed(Duration.zero);
        expect(container.read(provider).value!.bodyFont.id, fonts.firstId);
        expect(
          container.read(provider).value!.preferences.fontFamily,
          fonts.firstId,
        );
      },
    );

    test('chapter navigation retires a pending font preview', () async {
      final loaded = await container.read(provider.future);
      final controller = container.read(provider.notifier);
      final gate = runtime.block(fonts.firstId);
      controller.previewPreferences(
        loaded.preferences.copyWith(fontFamily: fonts.firstId),
      );
      await runtime.started(fonts.firstId);
      await controller.openEpisodeFromCatalog('novel:49:100:5002');
      gate.complete(FontIdentity.runtimeFamily(fonts.firstId));
      await Future<void>.delayed(Duration.zero);
      final latest = container.read(provider).value!;
      expect(latest.currentEpisode.episodeId, 'novel:49:100:5002');
      expect(latest.bodyFont.isSystem, isTrue);
      expect(latest.preferences.fontFamily, FontIdentity.system);
    });
  });

  test('NovelReaderViewState derives episode boundaries', () {
    final episodes = nrcEpisodes();

    final first = nrcViewState(
      episodes: episodes,
      currentEpisode: episodes.first,
    );
    expect(first.currentEpisodeIndex, 0);
    expect(first.previousEpisode, isNull);
    expect(first.nextEpisode?.episodeId, episodes[1].episodeId);
    expect(first.hasPreviousEpisode, isFalse);
    expect(first.hasNextEpisode, isTrue);

    final middle = nrcViewState(
      episodes: episodes,
      currentEpisode: episodes[1],
    );
    expect(middle.currentEpisodeIndex, 1);
    expect(middle.previousEpisode?.episodeId, episodes.first.episodeId);
    expect(middle.nextEpisode?.episodeId, episodes.last.episodeId);
    expect(middle.hasPreviousEpisode, isTrue);
    expect(middle.hasNextEpisode, isTrue);

    final last = nrcViewState(
      episodes: episodes,
      currentEpisode: episodes.last,
    );
    expect(last.currentEpisodeIndex, 2);
    expect(last.previousEpisode?.episodeId, episodes[1].episodeId);
    expect(last.nextEpisode, isNull);
    expect(last.hasPreviousEpisode, isTrue);
    expect(last.hasNextEpisode, isFalse);
  });

  test('NovelReaderController loads readingProgress into state', () async {
    final progress = NovelReadingProgress(
      novelId: 'novel:49:100',
      episodeId: 'novel:49:100:5002',
      scrollOffset: 88,
      updatedAt: DateTime(2026, 6, 1),
      anchorFormatVersion: 37,
      anchorTextIdentity: '  unsupported identity  ',
      isProgressPercentValid: false,
    );
    final repository = NRCControllerNovelRepository(readingProgress: progress);
    final container = nrcBuildContainer(repository: repository);
    addTearDown(container.dispose);
    const args = NovelReaderArgs(
      novelId: 'novel:49:100',
      episodeId: 'novel:49:100:5002',
    );
    final subscription = nrcKeepReaderAlive(container, args);
    addTearDown(subscription.close);

    final state = await container.read(
      novelReaderControllerProvider(args).future,
    );

    expect(state.readingProgress?.episodeId, 'novel:49:100:5002');
    expect(state.currentOffset, 88);
    expect(state.progressSnapshot.anchorFormatVersion, 37);
    expect(
      state.progressSnapshot.anchorTextIdentity,
      '  unsupported identity  ',
    );
    expect(state.progressSnapshot.isProgressPercentValid, isFalse);
  });

  test('NovelReaderController exposes the persisted paged preference as effective mode', () async {
    final repository = NRCControllerNovelRepository(
      preferences: NovelReaderPreferences.defaults().copyWith(
        flowMode: NovelReaderFlowMode.pagedRtl,
      ),
    );
    final container = nrcBuildContainer(repository: repository);
    addTearDown(container.dispose);
    const args = NovelReaderArgs(
      novelId: 'novel:49:100',
      episodeId: 'novel:49:100:5001',
    );
    final subscription = nrcKeepReaderAlive(container, args);
    addTearDown(subscription.close);

    final state = await container.read(
      novelReaderControllerProvider(args).future,
    );

    expect(state.persistedPreferences.flowMode, NovelReaderFlowMode.pagedRtl);
    expect(state.effectivePreferences.flowMode, NovelReaderFlowMode.pagedRtl);
    expect(state.progressSnapshot.flowMode, NovelReaderFlowMode.pagedRtl);
  });

  test(
    'NovelReaderController exposes paged LTR for new-reader defaults',
    () async {
      final repository = NRCControllerNovelRepository(
        preferences: NovelReaderPreferences.defaults(),
      );
      final container = nrcBuildContainer(repository: repository);
      addTearDown(container.dispose);
      const args = NovelReaderArgs(
        novelId: 'novel:49:100',
        episodeId: 'novel:49:100:5001',
      );
      final subscription = nrcKeepReaderAlive(container, args);
      addTearDown(subscription.close);

      final state = await container.read(
        novelReaderControllerProvider(args).future,
      );

      expect(state.persistedPreferences.flowMode, NovelReaderFlowMode.pagedLtr);
      expect(state.effectivePreferences.flowMode, NovelReaderFlowMode.pagedLtr);
      expect(state.progressSnapshot.flowMode, NovelReaderFlowMode.pagedLtr);
    },
  );

  test(
    'NovelReaderController previewPreferences only updates effective state',
    () async {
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

      final initial = await container.read(provider.future);
      final next = initial.persistedPreferences.copyWith(
        themePreset: NovelReaderThemePreset.sepia,
        flowMode: NovelReaderFlowMode.pagedLtr,
      );

      container.read(provider.notifier).previewPreferences(next);
      final state = container.read(provider).value!;

      expect(state.persistedPreferences, initial.persistedPreferences);
      expect(state.effectivePreferences, next);
      expect(state.progressSnapshot.flowMode, NovelReaderFlowMode.vertical);
      expect(repository.latestPreferences, isNull);
      expect(repository.upsertPreferencesCallCount, 0);
    },
  );

  test(
    'NovelReaderController commitPreferences persists once and syncs state',
    () async {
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

      final initial = await container.read(provider.future);
      final next = initial.persistedPreferences.copyWith(
        themePreset: NovelReaderThemePreset.dark,
      );

      container.read(provider.notifier).previewPreferences(next);
      await container.read(provider.notifier).commitPreferences(next);
      final state = container.read(provider).value!;

      expect(repository.latestPreferences, next);
      expect(repository.upsertPreferencesCallCount, 1);
      expect(state.persistedPreferences, next);
      expect(state.effectivePreferences, next);
    },
  );

  test(
    'NovelReaderController revertPreferencePreview rolls back effective state',
    () async {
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

      final initial = await container.read(provider.future);
      final next = initial.persistedPreferences.copyWith(
        flowMode: NovelReaderFlowMode.pagedLtr,
      );

      container.read(provider.notifier).previewPreferences(next);
      container.read(provider.notifier).revertPreferencePreview();
      final state = container.read(provider).value!;

      expect(state.persistedPreferences, initial.persistedPreferences);
      expect(state.effectivePreferences, initial.persistedPreferences);
      expect(
        state.progressSnapshot.flowMode,
        initial.persistedPreferences.flowMode,
      );
      expect(repository.upsertPreferencesCallCount, 0);
    },
  );

  test('late preference save preserves a newer preview and progress', () async {
    final repository = NRCControllerNovelRepository();
    final preferencesRepository = NRCDelayedPreferencesRepository(repository);
    final container = nrcBuildContainer(
      repository: repository,
      preferencesRepository: preferencesRepository,
    );
    addTearDown(container.dispose);
    const args = NovelReaderArgs(
      novelId: 'novel:49:100',
      episodeId: 'novel:49:100:5001',
    );
    final provider = novelReaderControllerProvider(args);
    final subscription = nrcKeepReaderAlive(container, args);
    addTearDown(subscription.close);
    final initial = await container.read(provider.future);
    final controller = container.read(provider.notifier);
    final first = initial.preferences.copyWith(fontSize: 20);
    final latest = first.copyWith(fontSize: 24);
    controller.previewPreferences(first);
    final commit = controller.commitPreferences(first);
    controller.previewPreferences(latest);
    preferencesRepository.saveGate.complete();
    await commit;

    final state = container.read(provider).value!;
    expect(state.persistedPreferences, first);
    expect(state.effectivePreferences, latest);
    expect(state.progressSnapshot, initial.progressSnapshot);
    expect(state.document, initial.document);
  });

  test(
    'preference save finishing after disposal does not use disposed ref',
    () async {
      final repository = NRCControllerNovelRepository();
      final preferencesRepository = NRCDelayedPreferencesRepository(repository);
      final container = nrcBuildContainer(
        repository: repository,
        preferencesRepository: preferencesRepository,
      );
      const args = NovelReaderArgs(
        novelId: 'novel:49:100',
        episodeId: 'novel:49:100:5001',
      );
      final provider = novelReaderControllerProvider(args);
      final subscription = nrcKeepReaderAlive(container, args);
      final initial = await container.read(provider.future);
      final next = initial.preferences.copyWith(fontSize: 24);
      final commit = container.read(provider.notifier).commitPreferences(next);
      subscription.close();
      container.dispose();
      preferencesRepository.saveGate.complete();

      await expectLater(commit, completes);
      expect(repository.latestPreferences, next);
    },
  );

  test('an old save cannot mutate a rebuilt reader generation', () async {
    final repository = NRCControllerNovelRepository();
    final preferencesRepository = NRCDelayedPreferencesRepository(repository);
    final container = nrcBuildContainer(
      repository: repository,
      preferencesRepository: preferencesRepository,
    );
    addTearDown(container.dispose);
    const args = NovelReaderArgs(
      novelId: 'novel:49:100',
      episodeId: 'novel:49:100:5001',
    );
    final provider = novelReaderControllerProvider(args);
    final subscription = nrcKeepReaderAlive(container, args);
    addTearDown(subscription.close);
    final initial = await container.read(provider.future);
    final first = initial.preferences.copyWith(fontSize: 20);
    final commit = container.read(provider.notifier).commitPreferences(first);
    container.invalidate(provider);
    final rebuilt = await container.read(provider.future);
    final latest = rebuilt.preferences.copyWith(fontSize: 24);
    container.read(provider.notifier).previewPreferences(latest);
    preferencesRepository.saveGate.complete();
    await commit;

    final state = container.read(provider).value!;
    expect(state.persistedPreferences, rebuilt.persistedPreferences);
    expect(state.effectivePreferences, latest);
    expect(state.document, rebuilt.document);
    expect(state.progressSnapshot, rebuilt.progressSnapshot);
  });

  test(
    'equal baseline is saved when an old write finished after rebuild',
    () async {
      final repository = NRCControllerNovelRepository();
      final preferencesRepository = NRCDelayedPreferencesRepository(repository);
      final container = nrcBuildContainer(
        repository: repository,
        preferencesRepository: preferencesRepository,
      );
      addTearDown(container.dispose);
      const args = NovelReaderArgs(
        novelId: 'novel:49:100',
        episodeId: 'novel:49:100:5001',
      );
      final provider = novelReaderControllerProvider(args);
      final subscription = nrcKeepReaderAlive(container, args);
      addTearDown(subscription.close);
      final initial = await container.read(provider.future);
      final oldCommit = container
          .read(provider.notifier)
          .commitPreferences(initial.preferences.copyWith(fontSize: 20));
      container.invalidate(provider);
      final rebuilt = await container.read(provider.future);
      preferencesRepository.saveGate.complete();
      await oldCommit;
      expect(repository.preferences, isNot(rebuilt.persistedPreferences));

      await container
          .read(provider.notifier)
          .commitPreferences(rebuilt.persistedPreferences);
      expect(repository.preferences, rebuilt.persistedPreferences);
      expect(repository.upsertPreferencesCallCount, 2);
      await container
          .read(provider.notifier)
          .commitPreferences(rebuilt.persistedPreferences);
      expect(repository.upsertPreferencesCallCount, 2);
    },
  );

  test('conversion preview switches document and rendering together and save reuses it', () async {
    final repository = NRCControllerNovelRepository();
    final builder = NRCControlledConversionDocumentBuildService();
    final container = nrcBuildContainer(
      repository: repository,
      documentBuildService: builder,
    );
    addTearDown(container.dispose);
    const args = NovelReaderArgs(
      novelId: 'novel:49:100',
      episodeId: 'novel:49:100:5001',
    );
    final provider = novelReaderControllerProvider(args);
    final subscription = nrcKeepReaderAlive(container, args);
    addTearDown(subscription.close);
    final initial = await container.read(provider.future);
    final controller = container.read(provider.notifier);
    final next = initial.preferences.copyWith(
      conversionMode: NovelReaderConversionMode.toTraditional,
    );

    controller.previewPreferences(next);
    final commit = controller.commitPreferences(next);
    final waiting = container.read(provider).value!;
    expect(waiting.preferences, next);
    expect(
      waiting.renderPreferences.conversionMode,
      NovelReaderConversionMode.none,
    );
    expect(waiting.document, same(initial.document));
    expect(repository.upsertPreferencesCallCount, 0);
    expect(builder.requests, hasLength(1));

    builder.completeAt(0);
    await commit;
    final converted = container.read(provider).value!;
    expect(converted.renderPreferences, next);
    expect(converted.document.textConversionIdentity, next.conversionMode.name);
    expect(converted.progressSnapshot, same(initial.progressSnapshot));
    expect(repository.upsertPreferencesCallCount, 1);
    await controller.commitPreferences(next);
    expect(container.read(provider).value!.document, same(converted.document));
    expect(builder.requests, hasLength(1));
    expect(repository.upsertPreferencesCallCount, 1);
  });

  test(
    'returning to persisted conversion retires a pending conversion commit',
    () async {
      final repository = NRCControllerNovelRepository();
      final builder = NRCControlledConversionDocumentBuildService();
      final container = nrcBuildContainer(
        repository: repository,
        documentBuildService: builder,
      );
      addTearDown(container.dispose);
      const args = NovelReaderArgs(
        novelId: 'novel:49:100',
        episodeId: 'novel:49:100:5001',
      );
      final provider = novelReaderControllerProvider(args);
      final subscription = nrcKeepReaderAlive(container, args);
      addTearDown(subscription.close);
      final initial = await container.read(provider.future);
      final controller = container.read(provider.notifier);
      final next = initial.preferences.copyWith(
        conversionMode: NovelReaderConversionMode.toTraditional,
      );
      controller.previewPreferences(next);
      final pendingCommit = controller.commitPreferences(next);
      controller.previewPreferences(initial.preferences);
      await controller.commitPreferences(initial.preferences);
      builder.completeAt(0);
      await pendingCommit;
      final state = container.read(provider).value!;
      expect(state.document, same(initial.document));
      expect(state.renderPreferences, initial.preferences);
      expect(state.persistedPreferences, initial.preferences);
      expect(repository.upsertPreferencesCallCount, 0);
    },
  );

  test(
    'out of order conversion previews keep the latest selected document',
    () async {
      final repository = NRCControllerNovelRepository();
      final builder = NRCControlledConversionDocumentBuildService();
      final container = nrcBuildContainer(
        repository: repository,
        documentBuildService: builder,
      );
      addTearDown(container.dispose);
      const args = NovelReaderArgs(
        novelId: 'novel:49:100',
        episodeId: 'novel:49:100:5001',
      );
      final provider = novelReaderControllerProvider(args);
      final subscription = nrcKeepReaderAlive(container, args);
      addTearDown(subscription.close);
      final initial = await container.read(provider.future);
      final controller = container.read(provider.notifier);
      controller.previewPreferences(
        initial.preferences.copyWith(
          conversionMode: NovelReaderConversionMode.toTraditional,
        ),
      );
      final latest = initial.preferences.copyWith(
        conversionMode: NovelReaderConversionMode.toSimplified,
      );
      controller.previewPreferences(latest);
      builder.completeAt(1);
      await Future<void>.delayed(Duration.zero);
      final converted = container.read(provider).value!;
      expect(converted.renderPreferences, latest);
      builder.completeAt(0);
      await Future<void>.delayed(Duration.zero);
      expect(
        container.read(provider).value!.document,
        same(converted.document),
      );
      await controller.commitPreferences(latest);
      expect(builder.requests, hasLength(2));
      expect(repository.latestPreferences, latest);
    },
  );

  test(
    'failed conversion keeps readable content and does not persist its mode',
    () async {
      final repository = NRCControllerNovelRepository();
      final builder = NRCControlledConversionDocumentBuildService();
      final container = nrcBuildContainer(
        repository: repository,
        documentBuildService: builder,
      );
      addTearDown(container.dispose);
      const args = NovelReaderArgs(
        novelId: 'novel:49:100',
        episodeId: 'novel:49:100:5001',
      );
      final provider = novelReaderControllerProvider(args);
      final subscription = nrcKeepReaderAlive(container, args);
      addTearDown(subscription.close);
      final initial = await container.read(provider.future);
      final controller = container.read(provider.notifier);
      final next = initial.preferences.copyWith(
        conversionMode: NovelReaderConversionMode.toTraditional,
      );
      controller.previewPreferences(next);
      final commit = controller.commitPreferences(next);
      final failure = expectLater(commit, throwsStateError);
      builder.failAt(0);
      await failure;
      controller.revertPreferencePreview();
      expect(container.read(provider).value!.document, same(initial.document));
      expect(
        container.read(provider).value!.renderPreferences,
        initial.preferences,
      );
      expect(repository.upsertPreferencesCallCount, 0);
    },
  );

  test('conversion save crossing a chapter transition does not replace its document or preview', () async {
    final repository = NRCControllerNovelRepository();
    final preferencesRepository = NRCDelayedPreferencesRepository(repository);
    final builder = NRCControlledConversionDocumentBuildService();
    final bootstrap = NRCSequenceNovelReaderBootstrapService();
    bootstrap.completeAt(
      0,
      nrcCriticalBootstrap(episodeId: 'novel:49:100:5001'),
    );
    final container = nrcBuildContainer(
      repository: repository,
      preferencesRepository: preferencesRepository,
      documentBuildService: builder,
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
    final initial = await container.read(provider.future);
    final controller = container.read(provider.notifier);
    final next = initial.preferences.copyWith(
      conversionMode: NovelReaderConversionMode.toTraditional,
    );
    final commit = controller.commitPreferences(next);
    builder.completeAt(0);
    await Future<void>.delayed(Duration.zero);
    expect(repository.upsertPreferencesCallCount, 1);
    final transition = controller.openEpisodeFromCatalog('novel:49:100:5002');
    bootstrap.completeAt(
      1,
      nrcCriticalBootstrap(
        episodeId: 'novel:49:100:5002',
        paragraphText: '第二章当前正文。',
      ),
    );
    expect(await transition, isTrue);
    final current = container.read(provider).value!;
    preferencesRepository.saveGate.complete();
    await commit;
    final state = container.read(provider).value!;
    expect(state.document, same(current.document));
    expect(state.effectivePreferences, current.effectivePreferences);
    expect(state.renderPreferences, current.renderPreferences);
    expect(state.progressSnapshot, same(current.progressSnapshot));
    expect(repository.latestPreferences, next);
  });

  test('returning to the original mode after a completed preview restores source text', () async {
    final repository = NRCControllerNovelRepository();
    final builder = NRCControlledConversionDocumentBuildService();
    final container = nrcBuildContainer(
      repository: repository,
      documentBuildService: builder,
    );
    addTearDown(container.dispose);
    const args = NovelReaderArgs(
      novelId: 'novel:49:100',
      episodeId: 'novel:49:100:5001',
    );
    final provider = novelReaderControllerProvider(args);
    final subscription = nrcKeepReaderAlive(container, args);
    addTearDown(subscription.close);
    final initial = await container.read(provider.future);
    final controller = container.read(provider.notifier);
    controller.previewPreferences(
      initial.preferences.copyWith(
        conversionMode: NovelReaderConversionMode.toTraditional,
      ),
    );
    builder.completeAt(0);
    await Future<void>.delayed(Duration.zero);
    expect(
      container.read(provider).value!.renderPreferences.conversionMode,
      NovelReaderConversionMode.toTraditional,
    );
    await controller.commitPreferences(initial.persistedPreferences);
    await Future<void>.delayed(Duration.zero);
    final state = container.read(provider).value!;
    expect(state.renderPreferences, initial.preferences);
    expect(state.document.plainText, initial.document.plainText);
    expect(
      state.document.textConversionIdentity,
      NovelReaderConversionMode.none.name,
    );
    expect(repository.upsertPreferencesCallCount, 0);
  });

  for (final returnToOriginal in [false, true]) {
    test(
      returnToOriginal
          ? 'late converted document cannot replace a new session of the same episode'
          : 'late converted document cannot replace the next episode',
      () async {
        final repository = NRCControllerNovelRepository();
        final builder = NRCControlledConversionDocumentBuildService();
        final bootstrap = NRCSequenceNovelReaderBootstrapService();
        bootstrap.completeAt(
          0,
          nrcCriticalBootstrap(episodeId: 'novel:49:100:5001'),
        );
        final container = nrcBuildContainer(
          repository: repository,
          bootstrapService: bootstrap,
          documentBuildService: builder,
        );
        addTearDown(container.dispose);
        const args = NovelReaderArgs(
          novelId: 'novel:49:100',
          episodeId: 'novel:49:100:5001',
        );
        final provider = novelReaderControllerProvider(args);
        final subscription = nrcKeepReaderAlive(container, args);
        addTearDown(subscription.close);
        final initial = await container.read(provider.future);
        final controller = container.read(provider.notifier);
        final next = initial.preferences.copyWith(
          conversionMode: NovelReaderConversionMode.toTraditional,
        );
        controller.previewPreferences(next);
        final commit = controller.commitPreferences(next);
        await Future<void>.delayed(Duration.zero);
        expect(bootstrap.contexts, hasLength(1));
        expect(builder.requests, hasLength(1));
        final transition = controller.openEpisodeFromCatalog(
          'novel:49:100:5002',
        );
        bootstrap.completeAt(
          1,
          nrcCriticalBootstrap(
            episodeId: 'novel:49:100:5002',
            paragraphText: '第二章当前正文。',
            preferences: next,
          ),
        );
        expect(await transition, isTrue);
        if (returnToOriginal) {
          final returnTransition = controller.openEpisodeFromCatalog(
            'novel:49:100:5001',
          );
          bootstrap.completeAt(
            2,
            nrcCriticalBootstrap(
              episodeId: 'novel:49:100:5001',
              paragraphText: '第一章新会话正文。',
              preferences: next,
            ),
          );
          expect(await returnTransition, isTrue);
        }
        final current = container.read(provider).value!;
        builder.completeAt(0);
        await commit;

        final state = container.read(provider).value!;
        expect(state.currentEpisode, current.currentEpisode);
        expect(state.currentContent, current.currentContent);
        expect(state.document, current.document);
        expect(state.progressSnapshot, current.progressSnapshot);
      },
    );
  }

  test(
    'NovelReaderController preview and commit are no-op for equal preferences',
    () async {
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

      final initial = await container.read(provider.future);

      container
          .read(provider.notifier)
          .previewPreferences(initial.effectivePreferences);
      await container
          .read(provider.notifier)
          .commitPreferences(initial.persistedPreferences);
      final state = container.read(provider).value!;

      expect(state.persistedPreferences, initial.persistedPreferences);
      expect(state.effectivePreferences, initial.effectivePreferences);
      expect(repository.upsertPreferencesCallCount, 0);
    },
  );
}
