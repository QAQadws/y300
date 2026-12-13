import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:y300/app/theme/app_theme.dart';
import 'package:y300/app/theme/app_theme_family.dart';
import 'package:y300/features/library_shared/presentation/reader/reader.dart';
import 'package:y300/features/novel/data/models/novel_models.dart';
import 'package:y300/features/novel/presentation/novel_reader_page.dart';
import 'package:y300/features/novel/presentation/controllers/novel_reader_controller.dart';
import 'package:y300/l10n/app_localizations.dart';

import '../test_support/novel_reader_page_test_support.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('NovelReaderPage opens catalog and switches chapter', (
    tester,
  ) async {
    final repository = FakeNovelRepository(
      chapterLoadDelay: const Duration(milliseconds: 120),
    );
    await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
    await tester.pumpAndSettle();

    await showReaderMenu(tester);
    await tester.tap(
      find.byKey(const Key('shared-reader-bottom-action-catalog')),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('novel-reader-chapter-list-sheet')),
      findsOneWidget,
    );
    expect(find.text('当前'), findsOneWidget);

    await tester.tap(
      find.byKey(const Key('novel-reader-chapter-novel:49:100:5002')),
    );
    await tester.pump();

    expect(
      find.byKey(const Key('novel-reader-delayed-loading-indicator')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('novel-reader-delayed-loading-surface')),
      findsOneWidget,
    );

    await tester.pump(const Duration(milliseconds: 140));
    await tester.pumpAndSettle();

    expect(novelReaderText('第三段。'), findsOneWidget);
    expect(novelReaderText('第一段。'), findsNothing);
    expect(repository.savedProgressEpisodeIds, contains('novel:49:100:5001'));
  });

  testWidgets(
    'NovelReaderPage catalog searches chapters and shows empty state',
    (tester) async {
      final repository = FakeNovelRepository.threeEpisodes();
      await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
      await tester.pumpAndSettle();

      await showReaderMenu(tester);
      await tester.tap(
        find.byKey(const Key('shared-reader-bottom-action-catalog')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('novel-reader-chapter-search-field')),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const Key('novel-reader-chapter-search-field')),
        '第3章',
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('novel-reader-chapter-novel:49:100:5003')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('novel-reader-chapter-novel:49:100:5001')),
        findsNothing,
      );

      await tester.enterText(
        find.byKey(const Key('novel-reader-chapter-search-field')),
        '5002',
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('novel-reader-chapter-novel:49:100:5002')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('novel-reader-chapter-novel:49:100:5003')),
        findsNothing,
      );

      await tester.enterText(
        find.byKey(const Key('novel-reader-chapter-search-field')),
        '不存在',
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('novel-reader-chapter-search-empty')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'NovelReaderPage catalog marks the newly readable chapter as recent',
    (tester) async {
      final repository = FakeNovelRepository.threeEpisodes(
        readingProgress: NovelReadingProgress(
          novelId: 'novel:49:100',
          episodeId: 'novel:49:100:5003',
          scrollOffset: 120,
          updatedAt: DateTime(2026, 6, 1),
        ),
      );
      await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
      await tester.pumpAndSettle();

      await showReaderMenu(tester);
      await tester.tap(
        find.byKey(const Key('shared-reader-bottom-action-catalog')),
      );
      await tester.pumpAndSettle();

      final l10n = AppLocalizations.of(
        tester.element(find.byType(NovelReaderPage)),
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('novel-reader-chapter-novel:49:100:5001')),
          matching: find.textContaining(l10n.libraryChapterLastRead),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('NovelReaderPage catalog opens near current chapter', (
    tester,
  ) async {
    final repository = FakeNovelRepository.manyEpisodes(
      count: 20,
      currentIndex: 14,
    );
    await tester.pumpWidget(
      buildNovelReaderTestApp(
        repository: repository,
        initialEpisodeId: 'novel:49:100:5015',
      ),
    );
    await tester.pumpAndSettle();

    await showReaderMenu(tester);
    await tester.tap(
      find.byKey(const Key('shared-reader-bottom-action-catalog')),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('novel-reader-chapter-novel:49:100:5015')),
      findsOneWidget,
    );
    expect(find.text('当前'), findsOneWidget);
    expect(
      find.byKey(const Key('novel-reader-chapter-novel:49:100:5001')),
      findsNothing,
    );
  });

  testWidgets('NovelReaderPage bottom menu shows progress and chapter nav', (
    tester,
  ) async {
    final repository = FakeNovelRepository.threeEpisodes();
    await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
    await tester.pumpAndSettle();

    await showReaderMenu(tester);
    expect(
      find.byKey(const Key('shared-reader-progress-slider')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('shared-reader-prev-button')), findsOneWidget);
    expect(find.byKey(const Key('shared-reader-next-button')), findsOneWidget);
    final verticalSlider = tester.widget<Slider>(
      find.byKey(const Key('shared-reader-progress-slider')),
    );
    expect(verticalSlider.divisions, isNull);
    expect(find.text('0%'), findsOneWidget);
    expect(find.text('100%'), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(
            find.byKey(const Key('shared-reader-prev-button')),
          )
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<IconButton>(
            find.byKey(const Key('shared-reader-next-button')),
          )
          .onPressed,
      isNotNull,
    );
    expect(
      find.byKey(const Key('shared-reader-bottom-action-bookmark')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('shared-reader-top-action-bookmark')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('shared-reader-bottom-action-catalog')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('shared-reader-bottom-action-display')),
      findsOneWidget,
    );
  });

  testWidgets('vertical progress slider seeks once on release', (tester) async {
    final repository = FakeNovelRepository(
      firstParagraphs: List<String>.generate(30, (index) => '滚动进度段落 $index'),
    );
    await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
    await tester.pumpAndSettle();
    await showReaderMenu(tester);

    final slider = tester.widget<Slider>(
      find.byKey(const Key('shared-reader-progress-slider')),
    );
    slider.onChangeStart?.call(0.5);
    slider.onChanged?.call(0.5);
    slider.onChangeEnd?.call(0.5);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(repository.lastSavedOffset, greaterThan(0));
    expect(repository.readingProgress?.progressPercent, closeTo(0.5, 0.01));
  });

  testWidgets('NovelReaderPage chapter loading uses one neutral indicator', (
    tester,
  ) async {
    final theme = AppTheme.dark();
    final repository = FakeNovelRepository.threeEpisodes(
      chapterLoadDelay: const Duration(milliseconds: 420),
    );
    await tester.pumpWidget(
      buildNovelReaderTestApp(repository: repository, theme: theme),
    );
    await tester.pumpAndSettle();

    await showReaderMenu(tester);
    await tester.tap(
      find.byKey(const Key('shared-reader-bottom-action-catalog')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('novel-reader-chapter-novel:49:100:5002')),
    );
    await tester.pump();

    expect(find.byKey(const Key('novel-reader-transition-mask')), findsNothing);
    expect(
      find.byKey(const Key('novel-reader-delayed-loading-surface')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('novel-reader-delayed-loading-indicator')),
      findsNothing,
    );

    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.byKey(const Key('novel-reader-delayed-loading-indicator')),
      findsOneWidget,
    );
    final surface = tester.widget<ColoredBox>(
      find.byKey(const Key('novel-reader-delayed-loading-surface')),
    );
    expect(surface.color, theme.scaffoldBackgroundColor);

    await tester.pump(const Duration(milliseconds: 140));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('novel-reader-delayed-loading-indicator')),
      findsNothing,
    );
  });

  testWidgets(
    'NovelReaderPage reader chrome uses shared palette in dark theme',
    (tester) async {
      final theme = AppTheme.dark();
      final palette = const ReaderChromePaletteResolver().resolve(theme);
      final repository = FakeNovelRepository();
      await tester.pumpWidget(
        buildNovelReaderTestApp(repository: repository, theme: theme),
      );
      await tester.pumpAndSettle();

      final topBar = tester.widget<Material>(
        find.byKey(const Key('shared-reader-top-overlay-bar')),
      );
      final bottomPanel = tester.widget<Material>(
        find.byKey(const Key('shared-reader-bottom-overlay-panel')),
      );

      expect(topBar.color, palette.chromeBackground);
      expect(bottomPanel.color, palette.chromeBackground);
    },
  );

  testWidgets('NovelReaderPage follows application family and brightness', (
    tester,
  ) async {
    final repository = FakeNovelRepository(
      preferences: NovelReaderPreferences.defaults().copyWith(
        flowMode: NovelReaderFlowMode.vertical,
      ),
      firstParagraphs: List<String>.generate(
        30,
        (index) => '主题同步阅读位置段落 $index',
      ),
    );
    final moonWhite = AppTheme.build(
      family: AppThemeFamily.moonWhite,
      brightness: Brightness.light,
    );
    final themeNotifier = ValueNotifier<ThemeData>(moonWhite);
    addTearDown(themeNotifier.dispose);
    await tester.pumpWidget(
      buildNovelReaderTestApp(
        repository: repository,
        themeListenable: themeNotifier,
      ),
    );
    await tester.pumpAndSettle();

    var background = tester.widget<ColoredBox>(
      find.byKey(const Key('novel-reader-background')),
    );
    expect(background.color, moonWhite.scaffoldBackgroundColor);
    final readerList = find.byKey(const Key('novel-reader-paragraph-list'));
    await tester.drag(readerList, const Offset(0, -160));
    await tester.pumpAndSettle();
    final offsetBeforeThemeChange = tester
        .state<ScrollableState>(
          find.descendant(of: readerList, matching: find.byType(Scrollable)),
        )
        .position
        .pixels;

    final plumPurple = AppTheme.build(
      family: AppThemeFamily.plumPurple,
      brightness: Brightness.dark,
    );
    themeNotifier.value = plumPurple;
    await tester.pumpAndSettle();

    background = tester.widget<ColoredBox>(
      find.byKey(const Key('novel-reader-background')),
    );
    expect(background.color, plumPurple.scaffoldBackgroundColor);
    final offsetAfterThemeChange = tester
        .state<ScrollableState>(
          find.descendant(of: readerList, matching: find.byType(Scrollable)),
        )
        .position
        .pixels;
    expect(offsetAfterThemeChange, closeTo(offsetBeforeThemeChange, 0.01));
  });

  testWidgets(
    'NovelReaderPage chapter switch failure reveals old content and shows snackbar',
    (tester) async {
      final repository = FakeNovelRepository.threeEpisodes(
        failedEpisodeIds: const <String>{'novel:49:100:5002'},
        chapterLoadDelay: const Duration(milliseconds: 120),
      );
      await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
      await tester.pumpAndSettle();

      await showReaderMenu(tester);
      await tester.tap(
        find.byKey(const Key('shared-reader-bottom-action-catalog')),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const Key('novel-reader-chapter-novel:49:100:5002')),
      );
      await tester.pump();

      expect(
        find.byKey(const Key('novel-reader-transition-mask')),
        findsNothing,
      );
      expect(novelReaderText('第一段。'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 140));
      await tester.pumpAndSettle();

      expect(novelReaderText('第一段。'), findsOneWidget);
      expect(novelReaderText('第三段。'), findsNothing);
      expect(find.text('章节切换失败，已保留当前章节'), findsOneWidget);
      expect(
        find.byKey(const Key('novel-reader-delayed-loading-indicator')),
        findsNothing,
      );
    },
  );

  testWidgets('NovelReaderPage display sheet applies theme changes live', (
    tester,
  ) async {
    final repository = FakeNovelRepository(
      preferences: NovelReaderPreferences.defaults().copyWith(
        flowMode: NovelReaderFlowMode.vertical,
        themePreset: NovelReaderThemePreset.light,
      ),
    );
    await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
    await tester.pumpAndSettle();

    await showReaderMenu(tester);
    await tester.tap(
      find.byKey(const Key('shared-reader-bottom-action-display')),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('novel-theme-sepia')), findsOneWidget);
    expect(find.byKey(const Key('novel-theme-follow-app')), findsOneWidget);
    expect(
      find.byKey(const Key('novel-reader-display-settings-sheet')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('novel-reader-flow-mode-control')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('novel-reader-page-padding-slider')),
      findsOneWidget,
    );
    await tester.ensureVisible(find.byKey(const Key('novel-theme-sepia')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('novel-theme-sepia')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    expect(repository.latestPreferences?.themeMode, 'sepia');
    expect(
      repository.latestPreferences?.themePreset,
      NovelReaderThemePreset.sepia,
    );
    expect(repository.upsertPreferencesCallCount, 1);
  });

  testWidgets('NovelReaderPage display sheet uses equal height choices', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 780);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = FakeNovelRepository();
    await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
    await tester.pumpAndSettle();

    await showReaderMenu(tester, tapPosition: const Offset(180, 300));
    await tester.tap(
      find.byKey(const Key('shared-reader-bottom-action-display')),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('novel-reader-flow-mode-control')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('novel-reader-conversion-mode-control')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('novel-reader-safe-area-switch')),
      findsOneWidget,
    );
    const themeKeys = <Key>[
      Key('novel-theme-follow-app'),
      Key('novel-theme-light'),
      Key('novel-theme-sepia'),
      Key('novel-theme-dark'),
    ];
    final widgets = tester.allWidgets.toList(growable: false);
    final optionIndices = themeKeys
        .map((key) => widgets.indexWhere((widget) => widget.key == key))
        .toList(growable: false);
    expect(optionIndices.every((index) => index >= 0), isTrue);
    expect(optionIndices, orderedEquals(optionIndices.toList()..sort()));
    for (final key in themeKeys) {
      final option = tester.widget<Semantics>(
        find.descendant(
          of: find.byKey(key),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Semantics && widget.properties.selected != null,
          ),
        ),
      );
      expect(
        option.properties.selected,
        key == const Key('novel-theme-follow-app'),
      );
    }
    final buttons = find.descendant(
      of: find.byKey(const Key('novel-reader-display-settings-sheet')),
      matching: find.byType(OutlinedButton),
    );
    expect(buttons, findsNWidgets(10));
    final heights = [
      for (final element in buttons.evaluate())
        tester.getSize(find.byWidget(element.widget)).height,
    ];
    expect(heights.toSet(), hasLength(1));
    expect(find.text('分页 LTR'), findsOneWidget);
    expect(find.text('分页 RTL'), findsOneWidget);
    expect(find.byKey(const Key('novel-reader-paged-page-view')), findsNothing);
    expect(
      find.byKey(const Key('novel-reader-paragraph-list')),
      findsOneWidget,
    );
    expect(repository.latestPreferences, isNull);
  });

  testWidgets('NovelReaderPage display sheet persists font size while open', (
    tester,
  ) async {
    final repository = FakeNovelRepository();
    await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
    await tester.pumpAndSettle();

    await showReaderMenu(tester);
    await tester.tap(
      find.byKey(const Key('shared-reader-bottom-action-display')),
    );
    await tester.pumpAndSettle();

    await tester.drag(
      find.descendant(
        of: find.byKey(const Key('novel-reader-font-size-slider')),
        matching: find.byType(Slider),
      ),
      const Offset(120, 0),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    expect(repository.latestPreferences, isNotNull);
    expect(repository.latestPreferences?.fontSize, isNot(18.5));
    expect(repository.upsertPreferencesCallCount, 1);
  });

  testWidgets('NovelReaderPage persists the safe area display switch', (
    tester,
  ) async {
    final repository = FakeNovelRepository();
    await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
    await tester.pumpAndSettle();

    await showReaderMenu(tester);
    await tester.tap(
      find.byKey(const Key('shared-reader-bottom-action-display')),
    );
    await tester.pumpAndSettle();

    final safeAreaSwitch = tester.widget<SwitchListTile>(
      find.byKey(const Key('novel-reader-safe-area-switch')),
    );
    expect(safeAreaSwitch.value, isTrue);

    await tester.ensureVisible(
      find.byKey(const Key('novel-reader-safe-area-switch')),
    );
    await tester.tap(find.byKey(const Key('novel-reader-safe-area-switch')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    expect(repository.latestPreferences?.safeAreaEnabled, isFalse);
    expect(repository.upsertPreferencesCallCount, 1);
  });

  testWidgets(
    'NovelReaderPage display sheet barrier dismiss keeps applied settings',
    (tester) async {
      final repository = FakeNovelRepository(
        preferences: NovelReaderPreferences.defaults().copyWith(
          flowMode: NovelReaderFlowMode.vertical,
          themePreset: NovelReaderThemePreset.light,
        ),
      );
      await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
      await tester.pumpAndSettle();

      await showReaderMenu(tester);
      await tester.tap(
        find.byKey(const Key('shared-reader-bottom-action-display')),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('novel-theme-sepia')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('novel-theme-sepia')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      expect(
        repository.latestPreferences?.themePreset,
        NovelReaderThemePreset.sepia,
      );

      await tester.tapAt(const Offset(24, 24));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('novel-reader-display-settings-sheet')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('novel-reader-paged-page-view')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('novel-reader-paragraph-list')),
        findsOneWidget,
      );
      expect(
        repository.latestPreferences?.themePreset,
        NovelReaderThemePreset.sepia,
      );
      expect(repository.upsertPreferencesCallCount, 1);
    },
  );

  testWidgets('dismissing display settings flushes before the save debounce', (
    tester,
  ) async {
    final repository = FakeNovelRepository(
      preferences: NovelReaderPreferences.defaults().copyWith(
        flowMode: NovelReaderFlowMode.vertical,
        themePreset: NovelReaderThemePreset.light,
      ),
    );
    final preferencesRepository = ControlledPagePreferencesRepository(
      repository,
    );
    await tester.pumpWidget(
      buildNovelReaderTestApp(
        repository: repository,
        preferencesRepository: preferencesRepository,
      ),
    );
    await tester.pumpAndSettle();
    await showReaderMenu(tester);
    await tester.tap(
      find.byKey(const Key('shared-reader-bottom-action-display')),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('novel-theme-sepia')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('novel-theme-sepia')));
    await tester.pump();
    expect(preferencesRepository.saves, isEmpty);

    await tester.tapAt(const Offset(24, 24));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    expect(
      find.byKey(const Key('novel-reader-display-settings-sheet')),
      findsNothing,
    );
    expect(preferencesRepository.saves, hasLength(1));
    expect(repository.latestPreferences, isNull);
    preferencesRepository.saves.single.complete();
    await tester.pumpAndSettle();
    expect(
      repository.latestPreferences?.themePreset,
      NovelReaderThemePreset.sepia,
    );
    expect(repository.upsertPreferencesCallCount, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a failed active save after dismissal rolls back and reports localized error',
    (tester) async {
      final repository = FakeNovelRepository(
        preferences: NovelReaderPreferences.defaults().copyWith(
          flowMode: NovelReaderFlowMode.vertical,
          themePreset: NovelReaderThemePreset.light,
        ),
      );
      final preferencesRepository = ControlledPagePreferencesRepository(
        repository,
      );
      await tester.pumpWidget(
        buildNovelReaderTestApp(
          repository: repository,
          preferencesRepository: preferencesRepository,
        ),
      );
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(NovelReaderPage));
      final container = ProviderScope.containerOf(context, listen: false);
      const args = NovelReaderArgs(
        novelId: 'novel:49:100',
        episodeId: 'novel:49:100:5001',
      );
      final provider = novelReaderControllerProvider(args);
      final initial = container.read(provider).value!;
      final failureText = AppLocalizations.of(context)
          .novelSaveDisplaySettingsFailed;
      await showReaderMenu(tester);
      await tester.tap(
        find.byKey(const Key('shared-reader-bottom-action-display')),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('novel-theme-sepia')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('novel-theme-sepia')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(preferencesRepository.saves, hasLength(1));
      await tester.tapAt(const Offset(24, 24));
      await tester.pumpAndSettle();
      expect(preferencesRepository.saves, hasLength(1));
      preferencesRepository.saves.single.fail();
      await tester.pumpAndSettle();

      final state = container.read(provider).value!;
      expect(state.preferences, initial.persistedPreferences);
      expect(state.persistedPreferences, initial.persistedPreferences);
      expect(state.progressSnapshot, initial.progressSnapshot);
      expect(find.text(failureText), findsOneWidget);
      expect(repository.latestPreferences, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('reader rebuild retires the old sheet preview and save timers', (
    tester,
  ) async {
    final repository = FakeNovelRepository(
      preferences: NovelReaderPreferences.defaults().copyWith(
        flowMode: NovelReaderFlowMode.vertical,
        themePreset: NovelReaderThemePreset.light,
      ),
    );
    final preferencesRepository = ControlledPagePreferencesRepository(
      repository,
    );
    await tester.pumpWidget(
      buildNovelReaderTestApp(
        repository: repository,
        preferencesRepository: preferencesRepository,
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
    await showReaderMenu(tester);
    await tester.tap(
      find.byKey(const Key('shared-reader-bottom-action-display')),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('novel-theme-sepia')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('novel-theme-sepia')));
    await tester.tap(find.byKey(const Key('novel-theme-dark')));
    container.invalidate(provider);
    final rebuilt = await container.read(provider.future);
    final nextPreview = rebuilt.preferences.copyWith(fontSize: 24);
    container.read(provider.notifier).previewPreferences(nextPreview);
    await tester.pump(const Duration(milliseconds: 600));
    expect(preferencesRepository.saves, isEmpty);
    expect(container.read(provider).value!.preferences, nextPreview);

    // The sheet still holds callbacks from the retired coordinator.
    await tester.tap(find.byKey(const Key('novel-theme-light')));
    await tester.pump(const Duration(milliseconds: 600));
    expect(preferencesRepository.saves, isEmpty);
    expect(container.read(provider).value!.preferences, nextPreview);
    await tester.tapAt(const Offset(24, 24));
    await tester.pumpAndSettle();
    expect(preferencesRepository.saves, isEmpty);
    expect(
      container.read(provider).value!.persistedPreferences,
      rebuilt.persistedPreferences,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'reader rebuild isolates a late save failure from the new preview',
    (tester) async {
      final repository = FakeNovelRepository(
        preferences: NovelReaderPreferences.defaults().copyWith(
          flowMode: NovelReaderFlowMode.vertical,
          themePreset: NovelReaderThemePreset.light,
        ),
      );
      final preferencesRepository = ControlledPagePreferencesRepository(
        repository,
      );
      await tester.pumpWidget(
        buildNovelReaderTestApp(
          repository: repository,
          preferencesRepository: preferencesRepository,
        ),
      );
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(NovelReaderPage));
      final failureText = AppLocalizations.of(context)
          .novelSaveDisplaySettingsFailed;
      final container = ProviderScope.containerOf(context, listen: false);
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
      await tester.ensureVisible(find.byKey(const Key('novel-theme-sepia')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('novel-theme-sepia')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(preferencesRepository.saves, hasLength(1));
      container.invalidate(provider);
      final rebuilt = await container.read(provider.future);
      final nextPreview = rebuilt.preferences.copyWith(fontSize: 24);
      container.read(provider.notifier).previewPreferences(nextPreview);
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(24, 24));
      await tester.pumpAndSettle();
      preferencesRepository.saves.single.fail();
      await tester.pumpAndSettle();

      final state = container.read(provider).value!;
      expect(state.preferences, nextPreview);
      expect(state.persistedPreferences, rebuilt.persistedPreferences);
      expect(state.progressSnapshot, rebuilt.progressSnapshot);
      expect(preferencesRepository.saves, hasLength(1));
      expect(find.text(failureText), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'latest baseline choice survives a successful save from the retired reader',
    (tester) async {
      final repository = FakeNovelRepository(
        preferences: NovelReaderPreferences.defaults().copyWith(
          flowMode: NovelReaderFlowMode.vertical,
          themePreset: NovelReaderThemePreset.light,
        ),
      );
      final original = repository.preferences;
      final preferencesRepository = ControlledPagePreferencesRepository(
        repository,
      );
      await tester.pumpWidget(
        buildNovelReaderTestApp(
          repository: repository,
          preferencesRepository: preferencesRepository,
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
      await showReaderMenu(tester);
      await tester.tap(
        find.byKey(const Key('shared-reader-bottom-action-display')),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('novel-theme-sepia')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('novel-theme-sepia')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(preferencesRepository.saves, hasLength(1));
      container.invalidate(provider);
      final rebuilt = await container.read(provider.future);
      expect(rebuilt.persistedPreferences, original);
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(24, 24));
      await tester.pumpAndSettle();

      await showReaderMenu(tester);
      await tester.tap(
        find.byKey(const Key('shared-reader-bottom-action-display')),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('novel-theme-dark')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('novel-theme-dark')));
      await tester.tap(find.byKey(const Key('novel-theme-light')));
      await tester.pump();
      await tester.tapAt(const Offset(24, 24));
      await tester.pumpAndSettle();
      expect(preferencesRepository.saves, hasLength(1));

      preferencesRepository.saves.first.complete();
      await tester.pumpAndSettle();
      expect(preferencesRepository.saves, hasLength(2));
      expect(repository.preferences.themePreset, NovelReaderThemePreset.sepia);
      preferencesRepository.saves.last.complete();
      await tester.pumpAndSettle();
      expect(repository.preferences, original);
      expect(container.read(provider).value!.preferences, original);
      expect(container.read(provider).value!.persistedPreferences, original);
      expect(repository.upsertPreferencesCallCount, 2);
      expect(tester.takeException(), isNull);
    },
  );
}
