import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:y300/features/novel/data/models/novel_models.dart';
import 'package:y300/features/novel/presentation/novel_reader_page.dart';
import 'package:y300/features/novel/presentation/controllers/novel_reader_controller.dart';
import 'package:y300/features/novel/presentation/widgets/novel_reader_html_document_view.dart';
import 'package:y300/features/novel/presentation/widgets/novel_reader_html_paged_surface.dart';
import 'package:y300/l10n/app_localizations.dart';

import '../test_support/novel_reader_page_test_support.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  for (final flowMode in [
    NovelReaderFlowMode.pagedLtr,
    NovelReaderFlowMode.pagedRtl,
  ]) {
    testWidgets(
      'middle conversion in ${flowMode.name} preserves the visible point across consecutive previews and keeps persisted progress',
      (tester) async {
        const channel = MethodChannel('flutter_open_chinese_convert');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          final arguments = call.arguments as List<Object?>;
          final text = arguments.first as String;
          return arguments[1] == 't2s'
              ? text.replaceAll('臺', '台')
              : text.replaceAll('台', '臺');
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final paragraphs = ['開頭：${List.filled(1000, '臺正文').join()}。'];
        final repository = FakeNovelRepository(
          preferences: NovelReaderPreferences.defaults().copyWith(
            flowMode: flowMode,
          ),
          firstParagraphs: paragraphs,
          firstRawHtml: paragraphs.map((text) => '<p>$text</p>').join(),
        );
        await tester.pumpWidget(
          buildNovelReaderTestApp(repository: repository),
        );
        await pumpPagedCacheReady(tester);
        final surfaces = find.byType(NovelReaderHtmlPagedSurface);
        for (var turn = 0; turn < 3; turn++) {
          expect(
            tester
                .widget<NovelReaderHtmlPagedSurface>(surfaces)
                .navigationController!
                .turnNext(),
            isTrue,
          );
          await tester.pumpAndSettle();
        }
        await tester.pump(const Duration(milliseconds: 300));
        final container = ProviderScope.containerOf(
          tester.element(find.byType(NovelReaderPage)),
          listen: false,
        );
        const args = NovelReaderArgs(
          novelId: 'novel:49:100',
          episodeId: 'novel:49:100:5001',
        );
        final provider = novelReaderControllerProvider(args);
        final controller = container.read(provider.notifier);
        final original = tester
            .widget<NovelReaderHtmlPagedSurface>(surfaces)
            .conversionPosition!;
        expect(original.anchor.textOffset, greaterThan(0));
        final saved = container.read(provider).value!.progressSnapshot;
        expect(saved.pageIndex, greaterThan(0));
        final persisted = repository.readingProgress!;
        final chapterLoads = List<String>.of(repository.chapterLoadEpisodeIds);
        for (final mode in [
          NovelReaderConversionMode.toSimplified,
          NovelReaderConversionMode.toTraditional,
          NovelReaderConversionMode.none,
        ]) {
          controller.previewPreferences(
            container
                .read(provider)
                .value!
                .preferences
                .copyWith(conversionMode: mode),
          );
          for (var frame = 0; frame < 200; frame++) {
            await tester.pump(const Duration(milliseconds: 16));
            final surface = tester.widget<NovelReaderHtmlPagedSurface>(
              surfaces,
            );
            if (surface.conversionPosition?.conversionIdentity == mode.name &&
                find
                    .byKey(const Key('novel-reader-paged-page-view'))
                    .evaluate()
                    .isNotEmpty) {
              break;
            }
          }
          final converted = tester
              .widget<NovelReaderHtmlPagedSurface>(surfaces)
              .conversionPosition!;
          expect(converted.conversionIdentity, mode.name);
          expect(converted.anchor.nodeId, original.anchor.nodeId);
          expect(converted.anchor.textOffset, original.anchor.textOffset);
          expect(
            novelProgressFields(
              container.read(provider).value!.progressSnapshot,
            ),
            novelProgressFields(saved),
          );
          expect(
            repository.readingProgress!.anchorTextIdentity,
            persisted.anchorTextIdentity,
          );
          expect(
            repository.readingProgress!.anchorTextOffset,
            persisted.anchorTextOffset,
          );
          final body = tester.element(
            find.byKey(const Key('novel-reader-paged-page-view')),
          );
          for (var frame = 0; frame < 30; frame++) {
            await tester.pump(const Duration(milliseconds: 16));
            expect(
              tester.element(
                find.byKey(const Key('novel-reader-paged-page-view')),
              ),
              same(body),
            );
          }
          expect(container.read(provider).value!.progressSnapshot, saved);
        }
        expect(repository.chapterLoadEpisodeIds, chapterLoads);
        expect(
          tester
              .widget<NovelReaderHtmlPagedSurface>(surfaces)
              .navigationController!
              .turnNext(),
          isTrue,
        );
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 300));
        expect(container.read(provider).value!.progressSnapshot, isNot(saved));
        expect(
          repository.readingProgress!.pageIndex,
          greaterThan(saved.pageIndex),
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final flowMode in [
    NovelReaderFlowMode.vertical,
    NovelReaderFlowMode.pagedLtr,
    NovelReaderFlowMode.pagedRtl,
  ]) {
    testWidgets(
      'conversion in ${flowMode.name} keeps content while pending and does not reload after save',
      (tester) async {
        const channel = MethodChannel('flutter_open_chinese_convert');
        final nativeCalls = <MethodCall>[];
        final conversionGate = Completer<void>();
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          nativeCalls.add(call);
          await conversionGate.future;
          return ((call.arguments as List<Object?>).first as String).replaceAll(
            '臺',
            '台',
          );
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final repository = FakeNovelRepository(
          preferences: NovelReaderPreferences.defaults().copyWith(
            flowMode: flowMode,
          ),
          firstRawHtml: '<p>臺正文第一段。</p><p>臺正文第二段。</p>',
          firstParagraphs: ['臺回退第一段。', '臺回退第二段。'],
        );
        final preferenceStore = ControlledPagePreferencesRepository(repository);
        await tester.pumpWidget(
          buildNovelReaderTestApp(
            repository: repository,
            preferencesRepository: preferenceStore,
          ),
        );
        if (flowMode == NovelReaderFlowMode.vertical) {
          await pumpVerticalReaderReady(tester);
        } else {
          await pumpPagedCacheReady(tester);
        }
        final body = find.byKey(
          Key(
            flowMode == NovelReaderFlowMode.vertical
                ? 'novel-reader-html-document-view'
                : 'novel-reader-paged-page-view',
          ),
        );
        final initialBody = tester.element(body);
        final container = ProviderScope.containerOf(
          tester.element(find.byType(NovelReaderPage)),
          listen: false,
        );
        const args = NovelReaderArgs(
          novelId: 'novel:49:100',
          episodeId: 'novel:49:100:5001',
        );
        final provider = novelReaderControllerProvider(args);
        await showReaderMenu(tester);
        await tester.tap(
          find.byKey(const Key('shared-reader-bottom-action-display')),
        );
        await tester.pumpAndSettle();
        final l10n = AppLocalizations.of(
          tester.element(find.byType(NovelReaderPage)),
        );
        final option = find.descendant(
          of: find.byKey(const Key('novel-reader-conversion-mode-control')),
          matching: find.text(l10n.novelConversionSimplified),
        );
        await tester.ensureVisible(option);
        await tester.tap(option);
        await tester.pump(const Duration(milliseconds: 650));
        expect(tester.element(body), same(initialBody));
        expect(
          container.read(provider).value!.renderPreferences.conversionMode,
          NovelReaderConversionMode.none,
        );
        expect(preferenceStore.saves, isEmpty);
        expect(nativeCalls, hasLength(1));

        conversionGate.complete();
        if (flowMode == NovelReaderFlowMode.vertical) {
          await pumpVerticalReaderReady(tester);
        } else {
          await pumpPagedCacheReady(tester);
        }
        expect(
          container.read(provider).value!.document.plainText,
          contains('台正文'),
        );
        expect(
          container.read(provider).value!.renderPreferences.conversionMode,
          NovelReaderConversionMode.toSimplified,
        );
        expect(nativeCalls, hasLength(2));
        final convertedDocument = container.read(provider).value!.document;
        final convertedBody = tester.element(body);
        final convertedText = tester.element(novelReaderText('台正文第一段。').first);
        expect(preferenceStore.saves, hasLength(1));
        preferenceStore.saves.single.complete();
        for (var frame = 0; frame < 20; frame++) {
          await tester.pump(const Duration(milliseconds: 60));
          expect(tester.element(body), same(convertedBody));
          expect(
            tester.element(novelReaderText('台正文第一段。').first),
            same(convertedText),
          );
          expect(
            find.byKey(const Key('novel-reader-html-loading')),
            findsNothing,
          );
          expect(
            find.byKey(const Key('novel-reader-paged-layout-loading')),
            findsNothing,
          );
          expect(
            find.byKey(const Key('novel-reader-delayed-loading-surface')),
            findsNothing,
          );
        }
        expect(
          container.read(provider).value!.document,
          same(convertedDocument),
        );
        expect(repository.chapterLoadEpisodeIds, ['novel:49:100:5001']);
        expect(nativeCalls, hasLength(2));
        expect(
          repository.latestPreferences?.conversionMode,
          NovelReaderConversionMode.toSimplified,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  }

  testWidgets(
    'reader session caches survive a paged scroll paged mode round trip',
    (tester) async {
      final repository = FakeNovelRepository(
        preferences: NovelReaderPreferences.defaults().copyWith(
          flowMode: NovelReaderFlowMode.pagedLtr,
        ),
        firstRawHtml: '<p><span style="font-style:italic">会话缓存正文。</span><ruby>保护<rt>reading</rt></ruby></p>',
      );
      await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
      await pumpPagedCacheReady(tester);
      final initialSurface = tester.widget<NovelReaderHtmlPagedSurface>(
        find.byType(NovelReaderHtmlPagedSurface),
      );
      final caches = pagedSurfaceCaches(initialSurface);
      expect(caches, everyElement(isNotNull));
      expectPagedCachesOpen(initialSurface);
      final planCount = initialSurface.paginationCache!.length;
      final preparedCount = initialSurface.preparedChapterCache!.length;
      expect(planCount, greaterThan(0));
      expect(preparedCount, greaterThan(0));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(NovelReaderPage)),
        listen: false,
      );
      const args = NovelReaderArgs(
        novelId: 'novel:49:100',
        episodeId: 'novel:49:100:5001',
      );
      final provider = novelReaderControllerProvider(args);
      final controller = container.read(provider.notifier);
      final preferences = container.read(provider).value!.preferences;

      controller.previewPreferences(
        preferences.copyWith(flowMode: NovelReaderFlowMode.vertical),
      );
      await tester.pumpAndSettle();
      expect(find.byType(NovelReaderHtmlPagedSurface), findsNothing);
      expect(find.byType(NovelReaderHtmlDocumentView), findsOneWidget);
      expectPagedCachesOpen(initialSurface);
      expect(initialSurface.paginationCache!.length, planCount);
      expect(
        initialSurface.preparedChapterCache!.length,
        greaterThanOrEqualTo(preparedCount),
      );

      controller.previewPreferences(preferences);
      await pumpPagedCacheReady(tester);
      final returnedSurface = tester.widget<NovelReaderHtmlPagedSurface>(
        find.byType(NovelReaderHtmlPagedSurface),
      );
      expect(pagedSurfaceCaches(returnedSurface), orderedEquals(caches));
      expectPagedCachesOpen(returnedSurface);
      expect(returnedSurface.paginationCache!.length, planCount);
      expect(
        returnedSurface.preparedChapterCache!.length,
        greaterThanOrEqualTo(preparedCount),
      );
      expect(
        find.byKey(const Key('novel-reader-paged-page-view')),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expectPagedCachesClosed(returnedSurface);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'motion preview retains the ready page and its current position',
    (tester) async {
      final paragraphs = [List.filled(1000, '阅读正文').join()];
      final repository = FakeNovelRepository(
        preferences: NovelReaderPreferences.defaults(),
        firstParagraphs: paragraphs,
        firstRawHtml: '<p>${paragraphs.single}</p>',
      );
      await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
      await pumpPagedCacheReady(tester);
      final surfaces = find.byType(NovelReaderHtmlPagedSurface);
      final first = tester.widget<NovelReaderHtmlPagedSurface>(surfaces);
      expect(first.navigationController!.turnNext(), isTrue);
      await tester.pumpAndSettle();
      final pageFinder = find.byKey(const Key('novel-reader-paged-page-view'));
      final pageController = tester.widget<PageView>(pageFinder).controller!;
      final planCount = first.paginationCache!.length;
      final container = ProviderScope.containerOf(
        tester.element(find.byType(NovelReaderPage)),
      );
      const args = NovelReaderArgs(
        novelId: 'novel:49:100',
        episodeId: 'novel:49:100:5001',
      );
      final provider = novelReaderControllerProvider(args);
      final controller = container.read(provider.notifier);
      controller.previewPreferences(
        container
            .read(provider)
            .value!
            .preferences
            .copyWith(
              pageEffect: NovelReaderPageEffect.staggered,
              pageSpeed: NovelReaderPageSpeed.relaxed,
            ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<PageView>(pageFinder).controller,
        same(pageController),
      );
      expect(pageController.page, 1);
      expect(first.paginationCache!.length, planCount);
      expect(
        find.byKey(const Key('novel-reader-delayed-loading-indicator')),
        findsNothing,
      );
      final current = tester.widget<NovelReaderHtmlPagedSurface>(surfaces);
      expect(current.navigationController!.turnNext(), isTrue);
      await tester.pumpAndSettle();
      expect(pageController.page, 2);
      expect(container.read(provider).value!.progressSnapshot.pageIndex, 2);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'display sheet applies and saves margins, page effect and speed',
    (tester) async {
      final repository = FakeNovelRepository(
        preferences: NovelReaderPreferences.defaults(),
      );
      await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
      await pumpPagedCacheReady(tester);
      await showReaderMenu(tester);
      await tester.tap(
        find.byKey(const Key('shared-reader-bottom-action-display')),
      );
      await tester.pumpAndSettle();
      final margin = find.byKey(const Key('novel-reader-page-padding-slider'));
      await tester.ensureVisible(margin);
      final slider = tester.widget<Slider>(
        find.descendant(of: margin, matching: find.byType(Slider)),
      );
      slider.onChanged!(24);
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(
        tester.element(find.byType(NovelReaderPage)),
      );
      for (final (key, label) in [
        ('novel-reader-page-effect-control', l10n.novelPageEffectStaggered),
        ('novel-reader-page-speed-control', l10n.novelPageSpeedRelaxed),
      ]) {
        final choice = find.descendant(
          of: find.byKey(Key(key)),
          matching: find.text(label),
        );
        await tester.ensureVisible(choice);
        await tester.pumpAndSettle();
        await tester.tap(choice);
        await tester.pumpAndSettle();
      }
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      expect(repository.latestPreferences!.pagePadding, 24);
      expect(
        repository.latestPreferences!.pageEffect,
        NovelReaderPageEffect.staggered,
      );
      expect(
        repository.latestPreferences!.pageSpeed,
        NovelReaderPageSpeed.relaxed,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'reader argument rebinding retires old session caches on the same Page',
    (tester) async {
      final repository = FakeNovelRepository(
        preferences: NovelReaderPreferences.defaults(),
      );
      final episode = ValueNotifier('novel:49:100:5001');
      addTearDown(episode.dispose);
      await tester.pumpWidget(
        buildNovelReaderTestApp(
          repository: repository,
          home: ValueListenableBuilder<String>(
            valueListenable: episode,
            builder: (_, episodeId, _) => NovelReaderPage(
              novelId: 'novel:49:100',
              initialEpisodeId: episodeId,
            ),
          ),
        ),
      );
      await pumpPagedCacheReady(tester);
      final pageElement = tester.element(find.byType(NovelReaderPage));
      final container = ProviderScope.containerOf(pageElement, listen: false);
      const oldArgs = NovelReaderArgs(
        novelId: 'novel:49:100',
        episodeId: 'novel:49:100:5001',
      );
      const newArgs = NovelReaderArgs(
        novelId: 'novel:49:100',
        episodeId: 'novel:49:100:5002',
      );
      final oldController = container.read(
        novelReaderControllerProvider(oldArgs).notifier,
      );
      final oldSurface = tester.widget<NovelReaderHtmlPagedSurface>(
        find.byType(NovelReaderHtmlPagedSurface),
      );
      final oldCaches = pagedSurfaceCaches(oldSurface);
      expect(oldSurface.paginationCache!.length, greaterThan(0));

      episode.value = newArgs.episodeId;
      await pumpPagedCacheReady(tester);
      expect(tester.element(find.byType(NovelReaderPage)), same(pageElement));
      expect(
        container.read(novelReaderControllerProvider(newArgs).notifier),
        isNot(same(oldController)),
      );
      expectPagedCachesClosed(oldSurface);
      final currentSurface = tester.widget<NovelReaderHtmlPagedSurface>(
        find.byType(NovelReaderHtmlPagedSurface),
      );
      expect(currentSurface.episode.episodeId, newArgs.episodeId);
      final currentCaches = pagedSurfaceCaches(currentSurface);
      for (var index = 0; index < currentCaches.length; index++) {
        expect(currentCaches[index], isNot(same(oldCaches[index])));
      }
      expectPagedCachesOpen(currentSurface);
      expect(currentSurface.paginationCache!.length, greaterThan(0));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expectPagedCachesClosed(currentSurface);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('short paged chapter starts preparing during route entrance', (
    tester,
  ) async {
    final repository = FakeNovelRepository(
      preferences: NovelReaderPreferences.defaults().copyWith(
        flowMode: NovelReaderFlowMode.pagedLtr,
      ),
    );
    late BuildContext hostContext;
    await tester.pumpWidget(
      buildNovelReaderTestApp(
        repository: repository,
        home: Builder(
          builder: (context) {
            hostContext = context;
            return const SizedBox();
          },
        ),
      ),
    );
    final route = PageRouteBuilder<void>(
      transitionDuration: const Duration(seconds: 1),
      pageBuilder: (_, _, _) => const NovelReaderPage(
        novelId: 'novel:49:100',
        initialEpisodeId: 'novel:49:100:5001',
      ),
    );
    unawaited(Navigator.of(hostContext).push(route));
    for (var frame = 0; frame < 12; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(
        find.byKey(const Key('novel-reader-delayed-loading-indicator')),
        findsNothing,
      );
    }
    expect(route.animation!.status, AnimationStatus.forward);
    expect(
      find.byKey(const Key('novel-reader-paged-page-view')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('novel-reader-delayed-loading-surface')),
      findsNothing,
    );
    await tester.pumpAndSettle();
  });

  for (final (fraction, chunked) in [
    (0.5, false),
    (1.0, false),
    (0.5, true),
    (1.0, true),
  ]) {
    testWidgets(
      'vertical resume $fraction chunks=$chunked reveals only its settled position',
      (tester) async {
        final repository = FakeNovelRepository(
          firstRawHtml: chunked
              ? List.generate(
                  400,
                  (index) => 'fixture-$index ${'正文保留🙂' * 12}<br><br>',
                ).join()
              : null,
          firstParagraphs: List.generate(
            80,
            (index) => 'fixture $index ${'正文' * (index < 10 ? 2 : 20)}',
          ),
          readingProgress: NovelReadingProgress(
            novelId: 'novel:49:100',
            episodeId: 'novel:49:100:5001',
            scrollOffset: 10,
            progressPercent: fraction,
            updatedAt: DateTime(2026),
          ),
        );
        final originalProgress = repository.readingProgress;
        final originalSaveCount = repository.savedProgressOffsets.length;
        await tester.pumpWidget(
          buildNovelReaderTestApp(repository: repository),
        );
        double? firstVisibleOffset;
        var visibleFrames = 0;
        for (var frame = 0; frame < 300 && visibleFrames < 20; frame++) {
          // The semantic document can be built on a real worker isolate.
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
          await tester.pump(const Duration(milliseconds: 16));
          final finder = find.descendant(
            of: find.byKey(const Key('novel-reader-paragraph-list')),
            matching: find.byType(Scrollable),
          );
          if (finder.evaluate().isEmpty ||
              find
                  .byKey(const Key('novel-reader-delayed-loading-surface'))
                  .evaluate()
                  .isNotEmpty) {
            continue;
          }
          final position = tester.state<ScrollableState>(finder).position;
          if (fraction == 1) {
            expect(position.pixels, closeTo(position.maxScrollExtent, 1));
          } else {
            // HTML margins are separate sliver children. Their active-range
            // average can change the lazy total-height estimate even when the
            // visible position is settled; it is not an exact chapter height.
            expect(
              position.pixels,
              greaterThan(originalProgress!.scrollOffset),
            );
            expect(position.pixels, lessThan(position.maxScrollExtent));
          }
          expect(position.isScrollingNotifier.value, isFalse);
          firstVisibleOffset ??= position.pixels;
          expect(position.pixels, closeTo(firstVisibleOffset, 0.01));
          visibleFrames++;
        }
        expect(visibleFrames, 20);
        expect(firstVisibleOffset, isNotNull);
        expect(firstVisibleOffset, greaterThan(0));
        expect(repository.readingProgress, same(originalProgress));
        expect(repository.savedProgressOffsets, hasLength(originalSaveCount));
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('NovelReaderPage shows immersive menu from center tap', (
    tester,
  ) async {
    await tester.pumpWidget(
      buildNovelReaderTestApp(repository: FakeNovelRepository()),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('novel-reader-paragraph-list')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('novel-reader-episode-selector')),
      findsNothing,
    );

    var topGate = tester.widget<IgnorePointer>(
      find.byKey(const Key('shared-reader-top-overlay-hit-test-gate')),
    );
    expect(topGate.ignoring, isTrue);

    await showReaderMenu(tester);

    topGate = tester.widget<IgnorePointer>(
      find.byKey(const Key('shared-reader-top-overlay-hit-test-gate')),
    );
    expect(topGate.ignoring, isFalse);
    expect(find.text('测试小说'), findsOneWidget);
    final subtitle = tester.widget<Text>(
      find.byKey(const Key('shared-reader-top-subtitle')),
    );
    expect(subtitle.data, '第1章');
  });

  testWidgets('NovelReaderPage hides menu after content scroll', (
    tester,
  ) async {
    await tester.pumpWidget(
      buildNovelReaderTestApp(
        repository: FakeNovelRepository(
          firstParagraphs: List<String>.generate(30, (index) => '第一章段落 $index'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await showReaderMenu(tester);

    var topGate = tester.widget<IgnorePointer>(
      find.byKey(const Key('shared-reader-top-overlay-hit-test-gate')),
    );
    expect(topGate.ignoring, isFalse);

    await tester.drag(
      find.byKey(const Key('novel-reader-paragraph-list')),
      const Offset(0, -180),
    );
    await tester.pump();

    topGate = tester.widget<IgnorePointer>(
      find.byKey(const Key('shared-reader-top-overlay-hit-test-gate')),
    );
    expect(topGate.ignoring, isTrue);
  });

  testWidgets(
    'NovelReaderPage first drag does not get reset by restore logic',
    (tester) async {
      await tester.pumpWidget(
        buildNovelReaderTestApp(
          repository: FakeNovelRepository(
            firstParagraphs: List<String>.generate(
              30,
              (index) => '第一章段落 $index',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final list = find.byKey(const Key('novel-reader-paragraph-list'));
      final scrollable = find.descendant(
        of: list,
        matching: find.byType(Scrollable),
      );
      expect(scrollable, findsOneWidget);

      await tester.drag(list, const Offset(0, -80));
      await tester.pumpAndSettle();

      final scrollableState = tester.state<ScrollableState>(scrollable);
      final firstOffset = scrollableState.position.pixels;
      expect(firstOffset, greaterThan(0));

      await tester.drag(list, const Offset(0, -80));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('novel-reader-paragraph-list')),
        findsOneWidget,
      );
      expect(scrollableState.position.pixels, greaterThan(firstOffset));
    },
  );

  testWidgets(
    'NovelReaderPage restores vertical progress after HTML content is ready',
    (tester) async {
      final repository = FakeNovelRepository(
        firstParagraphs: List<String>.generate(
          60,
          (index) => '第一章恢复测试段落 $index',
        ),
        readingProgress: NovelReadingProgress(
          novelId: 'novel:49:100',
          episodeId: 'novel:49:100:5001',
          scrollOffset: 320,
          updatedAt: DateTime(2026, 7, 21),
          progressPercent: 0.25,
        ),
      );

      await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
      await tester.pumpAndSettle();

      final scrollable = find.descendant(
        of: find.byKey(const Key('novel-reader-paragraph-list')),
        matching: find.byType(Scrollable),
      );
      final position = tester.state<ScrollableState>(scrollable).position;

      expect(position.maxScrollExtent, greaterThan(320));
      final expectedOffset = position.maxScrollExtent * 0.25;
      expect(position.pixels, closeTo(expectedOffset, 0.01));
      // Passive layout restoration preserves the original persisted record.
      await tester.pump(const Duration(seconds: 1));
      expect(repository.readingProgress?.scrollOffset, 320);
    },
  );

  testWidgets(
    'old vertical callbacks cannot project into a rebuilt provider before paint',
    (tester) async {
      final repository = FakeNovelRepository(
        firstParagraphs: List.generate(
          80,
          (index) => '恢复隔离正文 $index ${'正文' * 12}',
        ),
      );
      await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
      await pumpVerticalReaderReady(tester);
      final oldHtml = tester.widget<NovelReaderHtmlDocumentView>(
        find.byType(NovelReaderHtmlDocumentView),
      );
      final oldPosition = verticalPosition(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(NovelReaderPage)),
        listen: false,
      );
      const args = NovelReaderArgs(
        novelId: 'novel:49:100',
        episodeId: 'novel:49:100:5001',
      );
      final provider = novelReaderControllerProvider(args);
      repository.readingProgress = NovelReadingProgress(
        novelId: args.novelId,
        episodeId: args.episodeId,
        scrollOffset: 444,
        progressPercent: 0.4,
        updatedAt: DateTime(2026),
      );
      container.invalidate(provider);
      final rebuilt = (await tester.runAsync(
        () => container.read(provider.future),
      ))!;

      // Provider state has changed, while the old viewport has not rebuilt yet.
      oldPosition.jumpTo(60);
      oldHtml.onContentReady?.call();
      oldHtml.onContentTerminal?.call();
      expect(
        container.read(provider).value!.progressSnapshot,
        rebuilt.progressSnapshot,
      );
      expect(
        container.read(provider).value!.readingProgress,
        rebuilt.readingProgress,
      );

      await pumpVerticalReaderReady(tester);
      final position = verticalPosition(tester);
      expect(position.pixels, closeTo(position.maxScrollExtent * 0.4, 1));
      expect(
        find.byKey(const Key('novel-reader-delayed-loading-surface')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'failed vertical chapter switch restores the visible offset and resumes progress',
    (tester) async {
      final repository = FakeNovelRepository.threeEpisodes(
        firstParagraphs: List.generate(
          80,
          (index) => '失败恢复正文 $index ${'正文' * 12}',
        ),
        failedEpisodeIds: const {'novel:49:100:5002'},
        chapterLoadDelay: const Duration(milliseconds: 120),
      );
      await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
      await pumpVerticalReaderReady(tester);
      final failure = AppLocalizations.of(
        tester.element(find.byType(NovelReaderPage)),
      ).novelChapterSwitchFailed;
      await tester.drag(
        find.byKey(const Key('novel-reader-paragraph-list')),
        const Offset(0, -260),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 250));
      final before = verticalPosition(tester).pixels;
      expect(before, greaterThan(0));
      repository.savedProgressOffsets.clear();

      await showReaderMenu(tester);
      await tester.tap(find.byKey(const Key('shared-reader-next-button')));
      await tester.pumpAndSettle();
      expect(verticalPosition(tester).pixels, closeTo(before, 0.01));
      expect(find.text(failure), findsOneWidget);
      expect(
        find.byKey(const Key('novel-reader-delayed-loading-surface')),
        findsNothing,
      );
      expect(repository.savedProgressOffsets, everyElement(greaterThan(0)));

      await tester.drag(
        find.byKey(const Key('novel-reader-paragraph-list')),
        const Offset(0, -120),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 250));
      final after = verticalPosition(tester).pixels;
      expect(after, greaterThan(before));
      expect(repository.readingProgress?.scrollOffset, closeTo(after, 0.01));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'returning to the same chapter does not revive its old ready callback',
    (tester) async {
      final repository = FakeNovelRepository.threeEpisodes(
        firstParagraphs: List.generate(
          80,
          (index) => '往返隔离正文 $index ${'正文' * 12}',
        ),
      );
      final committer = ControlledPageProgressCommitter(
        repository,
        forwardScheduledCommits: true,
      );
      await tester.pumpWidget(
        buildNovelReaderTestApp(
          repository: repository,
          progressCommitter: committer,
        ),
      );
      await pumpVerticalReaderReady(tester);
      await tester.drag(
        find.byKey(const Key('novel-reader-paragraph-list')),
        const Offset(0, -260),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 250));
      expect(verticalPosition(tester).pixels, greaterThan(0));
      expect(repository.readingProgress?.scrollOffset, greaterThan(0));
      final oldHtml = tester.widget<NovelReaderHtmlDocumentView>(
        find.byType(NovelReaderHtmlDocumentView),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(NovelReaderPage)),
        listen: false,
      );
      const args = NovelReaderArgs(
        novelId: 'novel:49:100',
        episodeId: 'novel:49:100:5001',
      );
      final provider = novelReaderControllerProvider(args);
      final controller = container.read(provider.notifier);
      committer.autoCompleteFlushes = true;
      // Withdraw the old producer while replacing the chapter twice. The
      // stale callbacks must not revive that retired surface afterwards.
      controller.updateReadingVisibility(frontmost: false, resumed: true);
      expect(
        await tester.runAsync(
          () => controller.openEpisodeFromCatalog('novel:49:100:5002'),
        ),
        isTrue,
      );
      expect(
        await tester.runAsync(
          () => controller.openEpisodeFromCatalog('novel:49:100:5001'),
        ),
        isTrue,
      );
      controller.updateReadingVisibility(frontmost: true, resumed: true);
      final flushesBeforeLateCallback = committer.flushes.length;
      oldHtml.onContentReady?.call();
      oldHtml.onContentTerminal?.call();
      expect(committer.flushes, hasLength(flushesBeforeLateCallback));

      await pumpVerticalReaderReady(tester);
      for (final flush in committer.flushes) {
        flush.complete();
      }
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 250));
      expect(verticalPosition(tester).pixels, greaterThan(0));
      expect(
        container.read(provider).value!.progressSnapshot.scrollOffset,
        greaterThan(0),
      );
      expect(repository.readingProgress?.scrollOffset, greaterThan(0));
      expect(
        container.read(provider).value!.currentEpisode.episodeId,
        'novel:49:100:5001',
      );
      expect(
        find.byKey(const Key('novel-reader-delayed-loading-surface')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('late pre-switch flush cannot advance a different chapter', (
    tester,
  ) async {
    final repository = FakeNovelRepository.threeEpisodes();
    final committer = ControlledPageProgressCommitter(repository);
    await tester.pumpWidget(
      buildNovelReaderTestApp(
        repository: repository,
        progressCommitter: committer,
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(NovelReaderPage)),
      listen: false,
    );
    const args = NovelReaderArgs(
      novelId: 'novel:49:100',
      episodeId: 'novel:49:100:5001',
    );
    final provider = novelReaderControllerProvider(args);
    committer.flushes.clear();
    committer.autoCompleteFlushes = false;
    await showReaderMenu(tester);
    await tester.tap(find.byKey(const Key('shared-reader-next-button')));
    await tester.pump();
    expect(committer.flushes, hasLength(1));
    // A covered producer loses save authority. A newer navigation can replace
    // the surface while the page still awaits its older flush.
    container
        .read(provider.notifier)
        .updateReadingVisibility(frontmost: false, resumed: true);
    expect(
      await container
          .read(provider.notifier)
          .openEpisodeFromCatalog('novel:49:100:5002'),
      isTrue,
    );
    container
        .read(provider.notifier)
        .updateReadingVisibility(frontmost: true, resumed: true);
    await tester.pumpAndSettle();
    committer.flushes.first.complete();
    await tester.pumpAndSettle();
    for (final flush in committer.flushes) {
      flush.complete();
    }
    await tester.pumpAndSettle();

    expect(
      container.read(provider).value!.currentEpisode.episodeId,
      'novel:49:100:5002',
    );
    expect(
      repository.chapterLoadEpisodeIds,
      isNot(contains('novel:49:100:5003')),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'disposed page does not switch after its progress flush completes',
    (tester) async {
      final repository = FakeNovelRepository.threeEpisodes();
      final committer = ControlledPageProgressCommitter(repository);
      await tester.pumpWidget(
        buildNovelReaderTestApp(
          repository: repository,
          progressCommitter: committer,
        ),
      );
      await tester.pumpAndSettle();
      committer.flushes.clear();
      committer.autoCompleteFlushes = false;
      await showReaderMenu(tester);
      await tester.tap(find.byKey(const Key('shared-reader-next-button')));
      await tester.pump();
      expect(committer.flushes, hasLength(1));
      await tester.pumpWidget(const SizedBox());
      committer.flushes.first.complete();
      await tester.pumpAndSettle();
      expect(
        repository.chapterLoadEpisodeIds,
        isNot(contains('novel:49:100:5002')),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('late failed chapter switch stays silent on a newer chapter', (
    tester,
  ) async {
    final repository = FakeNovelRepository.threeEpisodes(
      failedEpisodeIds: const {'novel:49:100:5002'},
    );
    final chapterGate = Completer<void>();
    repository.chapterLoadGates['novel:49:100:5002'] = chapterGate;
    await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(NovelReaderPage));
    final failure = AppLocalizations.of(context).novelChapterSwitchFailed;
    final container = ProviderScope.containerOf(context, listen: false);
    const args = NovelReaderArgs(
      novelId: 'novel:49:100',
      episodeId: 'novel:49:100:5001',
    );
    final provider = novelReaderControllerProvider(args);
    await showReaderMenu(tester);
    await tester.tap(find.byKey(const Key('shared-reader-next-button')));
    await tester.pump();
    await tester.pump();
    expect(repository.chapterLoadEpisodeIds, contains('novel:49:100:5002'));

    expect(
      await container
          .read(provider.notifier)
          .openEpisodeFromCatalog('novel:49:100:5003'),
      isTrue,
    );
    await tester.pumpAndSettle();
    chapterGate.complete();
    await tester.pumpAndSettle();
    expect(
      container.read(provider).value!.currentEpisode.episodeId,
      'novel:49:100:5003',
    );
    expect(find.text(failure), findsNothing);
    expect(
      find.byKey(const Key('novel-reader-delayed-loading-surface')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('old vertical seek completion cannot unlock a newer seek', (
    tester,
  ) async {
    final repository = FakeNovelRepository(
      firstParagraphs: List.generate(
        80,
        (index) => '定位隔离正文 $index ${'正文' * 12}',
      ),
    );
    final committer = ControlledPageProgressCommitter(repository);
    await tester.pumpWidget(
      buildNovelReaderTestApp(
        repository: repository,
        progressCommitter: committer,
      ),
    );
    await pumpVerticalReaderReady(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(NovelReaderPage)),
      listen: false,
    );
    const args = NovelReaderArgs(
      novelId: 'novel:49:100',
      episodeId: 'novel:49:100:5001',
    );
    final provider = novelReaderControllerProvider(args);
    committer.flushes.clear();
    committer.autoCompleteFlushes = false;
    await showReaderMenu(tester);
    tester
        .widget<Slider>(find.byKey(const Key('shared-reader-progress-slider')))
        .onChangeEnd!(0.2);
    await tester.pump();
    expect(committer.flushes, hasLength(1));

    container.invalidate(provider);
    await tester.runAsync(() => container.read(provider.future));
    await pumpVerticalReaderReady(tester);
    await showReaderMenu(tester);
    tester
        .widget<Slider>(find.byKey(const Key('shared-reader-progress-slider')))
        .onChangeEnd!(0.7);
    await tester.pump();
    expect(committer.flushes.last.snapshot.progressPercent, closeTo(0.7, 0.01));
    // A new readable bootstrap may also queue zero before the seek. Release
    // that older revision while keeping the new seek's save blocked.
    for (final flush in committer.flushes.skip(1)) {
      if (flush.snapshot.progressPercent == 0) flush.complete();
    }
    committer.flushes.first.complete();
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<AbsorbPointer>(
            find
                .ancestor(
                  of: find.byKey(const Key('shared-reader-progress-slider')),
                  matching: find.byType(AbsorbPointer),
                )
                .first,
          )
          .absorbing,
      isTrue,
    );
    expect(
      container.read(provider).value!.progressSnapshot.progressPercent,
      closeTo(0.7, 0.01),
    );

    committer.flushes.last.complete();
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<AbsorbPointer>(
            find
                .ancestor(
                  of: find.byKey(const Key('shared-reader-progress-slider')),
                  matching: find.byType(AbsorbPointer),
                )
                .first,
          )
          .absorbing,
      isFalse,
    );
    expect(repository.readingProgress?.progressPercent, closeTo(0.7, 0.01));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'vertical progress survives exit and a new continue-reading session',
    (tester) async {
      final repository = FakeNovelRepository(
        firstParagraphs: List<String>.generate(
          60,
          (index) => '第一章往返测试段落 $index',
        ),
      );
      await tester.pumpWidget(
        buildNovelReaderTestApp(
          repository: repository,
          home: const NovelReaderRoundTripHost(),
        ),
      );

      await tester.tap(find.byKey(const Key('open-novel-from-beginning')));
      await tester.pumpAndSettle();
      await showReaderMenu(tester);
      final firstSlider = tester.widget<Slider>(
        find.byKey(const Key('shared-reader-progress-slider')),
      );
      firstSlider.onChangeStart?.call(0.59);
      firstSlider.onChanged?.call(0.59);
      firstSlider.onChangeEnd?.call(0.59);
      await tester.pumpAndSettle();

      expect(repository.readingProgress?.progressPercent, closeTo(0.59, 0.01));
      final savedOffset = repository.readingProgress!.scrollOffset;
      expect(savedOffset, greaterThan(0));

      await tester.tap(find.byKey(const Key('shared-reader-top-back-button')));
      await tester.pumpAndSettle();
      expect(find.byType(NovelReaderPage), findsNothing);
      final saved = repository.readingProgress!;
      // Seeking lays out previously estimated sliver children. Exit records the
      // final visible position, whose percentage can refine from the slider's.
      expect(saved.progressPercent, closeTo(0.59, 0.01));
      final savedCount = repository.savedProgressOffsets.length;

      await tester.tap(find.byKey(const Key('continue-novel-reading')));
      await tester.pumpAndSettle();

      final scrollable = find.descendant(
        of: find.byKey(const Key('novel-reader-paragraph-list')),
        matching: find.byType(Scrollable),
      );
      final position = tester.state<ScrollableState>(scrollable).position;
      // The legacy repository port retains the existing whole-layout basis.
      expect(
        position.pixels,
        closeTo(position.maxScrollExtent * saved.progressPercent, 0.01),
      );
      expect(repository.readingProgress, same(saved));
      expect(repository.readingProgress!.updatedAt, saved.updatedAt);
      expect(repository.savedProgressOffsets, hasLength(savedCount));

      await showReaderMenu(tester);
      expect(find.text('59%'), findsOneWidget);
    },
  );
}
