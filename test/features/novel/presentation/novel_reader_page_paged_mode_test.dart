import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:y300/features/library_shared/presentation/reader/reader.dart';
import 'package:y300/features/novel/data/models/novel_models.dart';
import 'package:y300/features/novel/presentation/novel_reader_page.dart';
import 'package:y300/features/novel/presentation/controllers/novel_reader_controller.dart';
import 'package:y300/features/novel/presentation/widgets/novel_reader_html_paged_surface.dart';

import '../test_support/novel_reader_page_test_support.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('NovelReaderPage renders the paged LTR default', (tester) async {
    final repository = FakeNovelRepository(
      preferences: NovelReaderPreferences.defaults(),
      firstParagraphs: List<String>.generate(
        12,
        (index) => '首屏分页段落 $index ${List<String>.filled(60, '正文').join()}',
      ),
    );
    await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('novel-reader-paragraph-list')), findsNothing);
    expect(
      find.byKey(const Key('novel-reader-html-document-view')),
      findsNothing,
    );
    expect(find.byKey(const Key('novel-reader-paged-surface')), findsOneWidget);
    expect(
      find.byKey(const Key('novel-reader-paged-page-view')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('novel-reader-page-indicator-text')),
      findsOneWidget,
    );
    final contentInset = tester.widget<Padding>(
      find.byKey(const ValueKey<String>('novel-reader-paged-content-inset-0')),
    );
    expect(
      (contentInset.padding as EdgeInsets).bottom,
      greaterThan(18),
      reason: 'The page indicator reserves only its compact text footprint.',
    );
    final indicatorText = tester.widget<Text>(
      find.byKey(const Key('novel-reader-page-indicator-text')),
    );
    expect(indicatorText.style?.fontSize, 11);
    expect(
      find.ancestor(
        of: find.byKey(const Key('novel-reader-page-indicator-text')),
        matching: find.byType(DecoratedBox),
      ),
      findsNothing,
    );
    expect(
      tester
          .getBottomLeft(
            find.byKey(const ValueKey<String>('novel-reader-paged-page-0')),
          )
          .dy,
      lessThanOrEqualTo(
        tester
            .getTopLeft(find.byKey(const Key('novel-reader-page-indicator')))
            .dy,
      ),
    );

    await showReaderMenu(tester);
    final pagedSlider = tester.widget<Slider>(
      find.byKey(const Key('shared-reader-progress-slider')),
    );
    expect(pagedSlider.divisions, isNotNull);
    expect(find.text('计算中'), findsNothing);
    pagedSlider.onChangeStart?.call(pagedSlider.max);
    pagedSlider.onChanged?.call(pagedSlider.max);
    pagedSlider.onChangeEnd?.call(pagedSlider.max);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(repository.readingProgress?.pageIndex, pagedSlider.max.toInt());
    expect(repository.readingProgress?.pageCount, pagedSlider.max.toInt() + 1);
  });

  testWidgets(
    'explicit scroll mode choice persists across reader reconstruction',
    (tester) async {
      final repository = FakeNovelRepository(
        preferences: NovelReaderPreferences.defaults().copyWith(
          flowMode: NovelReaderFlowMode.pagedLtr,
        ),
      );
      await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
      await tester.pumpAndSettle();

      final surface = tester.widget<NovelReaderHtmlPagedSurface>(
        find.byType(NovelReaderHtmlPagedSurface),
      );
      final savesBeforeChoice = repository.upsertPreferencesCallCount;
      expect(repository.preferences.flowMode, NovelReaderFlowMode.pagedLtr);

      // The surface exposes this callback only for an explicit user action.
      // Exercise its page coordinator and durable preferences repository.
      surface.onChooseScrollMode!();
      await tester.pumpAndSettle();

      expect(repository.upsertPreferencesCallCount, savesBeforeChoice + 1);
      expect(
        repository.latestPreferences?.flowMode,
        NovelReaderFlowMode.vertical,
      );
      expect(repository.preferences.flowMode, NovelReaderFlowMode.vertical);
      expect(
        find.byKey(const Key('novel-reader-html-document-view')),
        findsOneWidget,
      );
      expect(find.byType(NovelReaderHtmlPagedSurface), findsNothing);
      surface.onChooseScrollMode!();
      await tester.pumpAndSettle();
      expect(repository.upsertPreferencesCallCount, savesBeforeChoice + 1);
      expect(repository.preferences.flowMode, NovelReaderFlowMode.vertical);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
      await tester.pumpAndSettle();

      expect(repository.upsertPreferencesCallCount, savesBeforeChoice + 1);
      expect(repository.preferences.flowMode, NovelReaderFlowMode.vertical);
      expect(
        find.byKey(const Key('novel-reader-html-document-view')),
        findsOneWidget,
      );
      expect(find.byType(NovelReaderHtmlPagedSurface), findsNothing);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(NovelReaderPage)),
        listen: false,
      );
      const args = NovelReaderArgs(
        novelId: 'novel:49:100',
        episodeId: 'novel:49:100:5001',
      );
      expect(
        container
            .read(novelReaderControllerProvider(args))
            .value!
            .currentEpisode
            .episodeId,
        surface.episode.episodeId,
      );
    },
  );

  testWidgets('retired scroll mode choice cannot save another chapter mode', (
    tester,
  ) async {
    final repository = FakeNovelRepository.threeEpisodes(
      preferences: NovelReaderPreferences.defaults().copyWith(
        flowMode: NovelReaderFlowMode.pagedLtr,
      ),
    );
    await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
    await tester.pumpAndSettle();
    final oldSurface = tester.widget<NovelReaderHtmlPagedSurface>(
      find.byType(NovelReaderHtmlPagedSurface),
    );
    final oldChoice = oldSurface.onChooseScrollMode!;
    final container = ProviderScope.containerOf(
      tester.element(find.byType(NovelReaderPage)),
      listen: false,
    );
    const args = NovelReaderArgs(
      novelId: 'novel:49:100',
      episodeId: 'novel:49:100:5001',
    );
    final controller = container.read(
      novelReaderControllerProvider(args).notifier,
    );
    expect(
      await tester.runAsync(
        () => controller.openEpisodeFromCatalog('novel:49:100:5002'),
      ),
      isTrue,
    );
    await tester.pumpAndSettle();
    final currentSurface = tester.widget<NovelReaderHtmlPagedSurface>(
      find.byType(NovelReaderHtmlPagedSurface),
    );
    expect(currentSurface.episode.episodeId, 'novel:49:100:5002');
    final savesBeforeLateCallback = repository.upsertPreferencesCallCount;

    oldChoice();
    await tester.pumpAndSettle();

    expect(repository.upsertPreferencesCallCount, savesBeforeLateCallback);
    expect(repository.preferences.flowMode, NovelReaderFlowMode.pagedLtr);
    expect(
      tester
          .widget<NovelReaderHtmlPagedSurface>(
            find.byType(NovelReaderHtmlPagedSurface),
          )
          .episode
          .episodeId,
      'novel:49:100:5002',
    );
  });

  testWidgets(
    'old scroll mode choices are inert after same chapter mode and layout changes',
    (tester) async {
      final repository = FakeNovelRepository(
        preferences: NovelReaderPreferences.defaults().copyWith(
          flowMode: NovelReaderFlowMode.pagedLtr,
        ),
      );
      await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
      await tester.pumpAndSettle();
      final oldLtrSurface = tester.widget<NovelReaderHtmlPagedSurface>(
        find.byType(NovelReaderHtmlPagedSurface),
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
      final initial = container.read(provider).value!;
      final chapterLoads = List<String>.of(repository.chapterLoadEpisodeIds);
      final rtl = initial.preferences.copyWith(
        flowMode: NovelReaderFlowMode.pagedRtl,
      );
      await controller.commitPreferences(rtl);
      final savesAfterModeChange = repository.upsertPreferencesCallCount;
      final progressAfterModeChange = container
          .read(provider)
          .value!
          .progressSnapshot;

      // The provider changed before the page rebuilt; the captured choice must
      // inspect that live surface rather than the widget still on screen.
      oldLtrSurface.onChooseScrollMode!();
      expect(
        container.read(provider).value!.progressSnapshot,
        progressAfterModeChange,
      );
      await tester.pumpAndSettle();

      expect(repository.upsertPreferencesCallCount, savesAfterModeChange);
      expect(repository.preferences, rtl);
      expect(container.read(provider).value!.preferences, rtl);
      final oldRtlSurface = tester.widget<NovelReaderHtmlPagedSurface>(
        find.byType(NovelReaderHtmlPagedSurface),
      );
      expect(oldRtlSurface.preferences, rtl);
      final relayout = rtl.copyWith(fontSize: rtl.fontSize + 2);
      await controller.commitPreferences(relayout);
      final savesAfterLayoutChange = repository.upsertPreferencesCallCount;
      final progressAfterLayoutChange = container
          .read(provider)
          .value!
          .progressSnapshot;

      oldRtlSurface.onChooseScrollMode!();
      expect(
        container.read(provider).value!.progressSnapshot,
        progressAfterLayoutChange,
      );
      await tester.pumpAndSettle();

      expect(repository.upsertPreferencesCallCount, savesAfterLayoutChange);
      expect(repository.preferences, relayout);
      final current = container.read(provider).value!;
      expect(current.preferences, relayout);
      expect(
        current.currentEpisode.episodeId,
        initial.currentEpisode.episodeId,
      );
      expect(repository.chapterLoadEpisodeIds, chapterLoads);
      expect(
        tester
            .widget<NovelReaderHtmlPagedSurface>(
              find.byType(NovelReaderHtmlPagedSurface),
            )
            .preferences,
        relayout,
      );
    },
  );

  testWidgets('NovelReaderPage persists paged mode across reconstruction', (
    tester,
  ) async {
    final repository = FakeNovelRepository(
      firstParagraphs: List<String>.generate(
        12,
        (index) => '持久化分页段落 $index ${List<String>.filled(60, '正文').join()}',
      ),
    );
    await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
    await tester.pumpAndSettle();

    await showReaderMenu(tester);
    await tester.tap(
      find.byKey(const Key('shared-reader-bottom-action-display')),
    );
    await tester.pumpAndSettle();
    final pagedLtr = find.byKey(
      const ValueKey<String>('reader-segment-分页 LTR'),
    );
    await tester.ensureVisible(pagedLtr);
    await tester.tap(pagedLtr);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    expect(repository.preferences.flowMode, NovelReaderFlowMode.pagedLtr);
    expect(
      find.byKey(const Key('novel-reader-paged-page-view')),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('novel-reader-paragraph-list')), findsNothing);
    expect(
      find.byKey(const Key('novel-reader-paged-page-view')),
      findsOneWidget,
    );
  });

  testWidgets('NovelReaderPage restores a visible page for the same layout', (
    tester,
  ) async {
    final repository = FakeNovelRepository(
      preferences: NovelReaderPreferences.defaults().copyWith(
        flowMode: NovelReaderFlowMode.pagedLtr,
      ),
      firstParagraphs: List<String>.generate(
        36,
        (index) => '持久化分页段落 $index ${List<String>.filled(120, '正文').join()}',
      ),
    );
    await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
    await tester.pumpAndSettle();

    final pageViewFinder = find.byKey(
      const Key('novel-reader-paged-page-view'),
    );
    await tester.drag(pageViewFinder, const Offset(-700, 0));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 260));

    final savedIndex = repository.readingProgress?.pageIndex;
    expect(savedIndex, greaterThan(0));
    expect(repository.readingProgress?.paginationKey, isNotNull);
    expect(repository.readingProgress?.anchorNodeId, isNotNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
    await tester.pumpAndSettle();

    expect(find.textContaining('${savedIndex! + 1} /'), findsOneWidget);
  });

  testWidgets('NovelReaderPage turns paged LTR content from side taps', (
    tester,
  ) async {
    final repository = FakeNovelRepository(
      preferences: NovelReaderPreferences.defaults().copyWith(
        flowMode: NovelReaderFlowMode.pagedLtr,
      ),
      firstParagraphs: List<String>.generate(
        36,
        (index) => '点击翻页段落 $index ${List<String>.filled(120, '正文').join()}',
      ),
    );
    await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
    await tester.pumpAndSettle();

    expect(find.textContaining('1 /'), findsOneWidget);
    await tester.tapAt(const Offset(720, 300));
    await tester.pump(
      ReaderPagedTurnMotion.tapConfirmationDelay -
          const Duration(milliseconds: 1),
    );
    expect(find.textContaining('1 /'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(ReaderPagedTurnMotion.animationDuration);
    await tester.pumpAndSettle();
    expect(find.textContaining('2 /'), findsOneWidget);

    await tapPagedReaderZone(tester, const Offset(80, 300));
    expect(find.textContaining('1 /'), findsOneWidget);
  });

  testWidgets('NovelReaderPage reverses side tap mapping in paged RTL', (
    tester,
  ) async {
    final repository = FakeNovelRepository(
      preferences: NovelReaderPreferences.defaults().copyWith(
        flowMode: NovelReaderFlowMode.pagedRtl,
      ),
      firstParagraphs: List<String>.generate(
        36,
        (index) => 'RTL 点击段落 $index ${List<String>.filled(120, '正文').join()}',
      ),
    );
    await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
    await tester.pumpAndSettle();

    await tapPagedReaderZone(tester, const Offset(80, 300));
    expect(find.textContaining('2 /'), findsOneWidget);

    await tapPagedReaderZone(tester, const Offset(720, 300));
    expect(find.textContaining('1 /'), findsOneWidget);
  });

  testWidgets('NovelReaderPage center tap still toggles paged chrome only', (
    tester,
  ) async {
    final repository = FakeNovelRepository(
      preferences: NovelReaderPreferences.defaults().copyWith(
        flowMode: NovelReaderFlowMode.pagedLtr,
      ),
      firstParagraphs: List<String>.generate(
        20,
        (index) => '菜单段落 $index ${List<String>.filled(80, '正文').join()}',
      ),
    );
    await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
    await tester.pumpAndSettle();

    await showReaderMenu(tester);

    final topGate = tester.widget<IgnorePointer>(
      find.byKey(const Key('shared-reader-top-overlay-hit-test-gate')),
    );
    expect(topGate.ignoring, isFalse);
    expect(find.textContaining('1 /'), findsOneWidget);
  });

  testWidgets('NovelReaderPage side taps continue across chapter boundaries', (
    tester,
  ) async {
    final repository = FakeNovelRepository.threeEpisodes(
      preferences: NovelReaderPreferences.defaults().copyWith(
        flowMode: NovelReaderFlowMode.pagedLtr,
      ),
    );
    await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
    await tester.pumpAndSettle();

    expect(novelReaderText('第一段。'), findsOneWidget);
    await tapPagedReaderZone(tester, const Offset(720, 300));
    expect(novelReaderText('第三段。'), findsOneWidget);

    await tapPagedReaderZone(tester, const Offset(80, 300));
    expect(novelReaderText('第一段。'), findsOneWidget);
  });

  testWidgets(
    'NovelReaderPage exposes paged semantics and mounts nearby pages only',
    (tester) async {
      final repository = FakeNovelRepository(
        preferences: NovelReaderPreferences.defaults().copyWith(
          flowMode: NovelReaderFlowMode.pagedLtr,
        ),
        firstParagraphs: List<String>.generate(
          40,
          (index) => '语义分页段落 $index ${List<String>.filled(120, '正文').join()}',
        ),
      );
      await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
      await tester.pumpAndSettle();

      final semantics = tester.getSemantics(
        find.byKey(const Key('novel-reader-paged-semantics')),
      );
      expect(semantics.label, contains('第 1 页'));
      final mountedPages = find
          .byWidgetPredicate((widget) {
            final key = widget.key;
            return key is ValueKey<String> &&
                key.value.startsWith('novel-reader-paged-page-');
          })
          .evaluate()
          .length;
      expect(mountedPages, lessThan(6));
    },
  );

  testWidgets('NovelReaderPage vertical mode does not bind paged view', (
    tester,
  ) async {
    final repository = FakeNovelRepository(
      firstParagraphs: List<String>.generate(
        18,
        (index) => '滚动段落 $index ${List<String>.filled(70, '正文').join()}',
      ),
    );
    await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('novel-reader-paragraph-list')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('novel-reader-paged-page-view')), findsNothing);

    await tester.tapAt(const Offset(720, 300));
    await tester.pumpAndSettle();

    expect(repository.readingProgress?.pageIndex ?? 0, 0);
  });

  testWidgets('NovelReaderPage keeps logical first page in RTL mode', (
    tester,
  ) async {
    final repository = FakeNovelRepository(
      preferences: NovelReaderPreferences.defaults().copyWith(
        flowMode: NovelReaderFlowMode.pagedRtl,
      ),
      firstParagraphs: List<String>.generate(
        8,
        (index) => 'RTL 分页段落 $index ${List<String>.filled(48, '正文').join()}',
      ),
    );
    await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
    await tester.pumpAndSettle();

    final pageView = tester.widget<PageView>(
      find.byKey(const Key('novel-reader-paged-page-view')),
    );
    expect(pageView.reverse, isTrue);
    expect(find.textContaining('1 /'), findsOneWidget);
  });

  testWidgets('NovelReaderPage constrains wide content column', (tester) async {
    final repository = FakeNovelRepository(
      preferences: NovelReaderPreferences.defaults().copyWith(
        flowMode: NovelReaderFlowMode.vertical,
        contentMaxWidth: 360,
      ),
    );
    await tester.binding.setSurfaceSize(const Size(900, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
    await tester.pumpAndSettle();

    final padding = tester
        .widget<SliverPadding>(
          find.byKey(const Key('novel-reader-content-column')),
        )
        .padding
        .resolve(TextDirection.ltr);
    final width =
        tester
            .getSize(find.byKey(const Key('novel-reader-paragraph-list')))
            .width -
        padding.horizontal;

    expect(width, lessThanOrEqualTo(360));
  });

  testWidgets('NovelReaderPage does not duplicate chapter title in body', (
    tester,
  ) async {
    final repository = FakeNovelRepository();
    await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('novel-reader-inline-chapter-title')),
      findsNothing,
    );
    expect(novelReaderText('第一段。'), findsOneWidget);
  });

  testWidgets('NovelReaderPage next chapter transition opens next episode', (
    tester,
  ) async {
    final repository = FakeNovelRepository.threeEpisodes();
    await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('novel-reader-next-chapter-transition')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('novel-reader-next-chapter-button')));
    await tester.pumpAndSettle();

    expect(novelReaderText('第三段。'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 250));
    expect(repository.readingProgress?.episodeId, 'novel:49:100:5002');
    expect(repository.readingProgress?.scrollOffset, 0);
    expect(repository.readingProgress?.progressPercent, 0);
  });

  testWidgets('NovelReaderPage turns chapters repeatedly by paged overscroll', (
    tester,
  ) async {
    // The gesture used to work exactly once per visit to the reader: the entry
    // request armed by the first turn was never retired, so it kept reporting a
    // turn as in flight forever.
    final repository = FakeNovelRepository.threeEpisodes(
      preferences: NovelReaderPreferences.defaults().copyWith(
        flowMode: NovelReaderFlowMode.pagedLtr,
      ),
    );
    await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
    await tester.pumpAndSettle();

    expect(novelReaderText('第一段。'), findsOneWidget);

    final pageView = find.byKey(const Key('novel-reader-paged-page-view'));
    await tester.drag(pageView, const Offset(-200, 0));
    await tester.pumpAndSettle();

    expect(novelReaderText('第三段。'), findsOneWidget);

    await tester.drag(pageView, const Offset(-200, 0));
    await tester.pumpAndSettle();

    expect(novelReaderText('第五段。'), findsOneWidget);
    expect(repository.readingProgress?.episodeId, 'novel:49:100:5003');
  });

  testWidgets(
    'NovelReaderPage paged overscroll returns to the previous chapter',
    (tester) async {
      final repository = FakeNovelRepository.threeEpisodes(
        preferences: NovelReaderPreferences.defaults().copyWith(
          flowMode: NovelReaderFlowMode.pagedLtr,
        ),
      );
      await tester.pumpWidget(
        buildNovelReaderTestApp(
          repository: repository,
          initialEpisodeId: 'novel:49:100:5002',
        ),
      );
      await tester.pumpAndSettle();

      expect(novelReaderText('第三段。'), findsOneWidget);

      final pageView = find.byKey(const Key('novel-reader-paged-page-view'));
      await tester.drag(pageView, const Offset(200, 0));
      await tester.pumpAndSettle();

      expect(novelReaderText('第一段。'), findsOneWidget);

      // And forward again from there, proving neither direction latches.
      await tester.drag(pageView, const Offset(-200, 0));
      await tester.pumpAndSettle();

      expect(novelReaderText('第三段。'), findsOneWidget);
    },
  );

  testWidgets('NovelReaderPage hides next chapter transition on last episode', (
    tester,
  ) async {
    final repository = FakeNovelRepository.threeEpisodes();
    await tester.pumpWidget(
      buildNovelReaderTestApp(
        repository: repository,
        initialEpisodeId: 'novel:49:100:5003',
      ),
    );
    await tester.pumpAndSettle();

    expect(novelReaderText('第五段。'), findsOneWidget);
    await showReaderMenu(tester);
    expect(find.byKey(const Key('shared-reader-prev-button')), findsOneWidget);
    expect(find.byKey(const Key('shared-reader-next-button')), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(
            find.byKey(const Key('shared-reader-prev-button')),
          )
          .onPressed,
      isNotNull,
    );
    expect(
      tester
          .widget<IconButton>(
            find.byKey(const Key('shared-reader-next-button')),
          )
          .onPressed,
      isNull,
    );
    expect(
      find.byKey(const Key('novel-reader-next-chapter-transition')),
      findsNothing,
    );
  });
}
