import 'dart:async';

import 'package:flutter/material.dart';

import '../../../test_support/localized_test_app.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:y300/app/theme/app_theme.dart';
import 'package:y300/core/network/yamibo_forum_transport_providers.dart';
import 'package:y300/features/library_shared/presentation/reader/reader.dart';
import 'package:y300/features/library_shared/domain/models/reader_corner_dock_side.dart';
import 'package:y300/features/library_shared/presentation/reader/reader_corner_dock.dart';
import 'package:y300/features/library_shared/data/providers/library_state_providers.dart';
import 'package:y300/features/novel/data/models/novel_models.dart';
import 'package:y300/features/novel/data/providers/novel_providers.dart';
import 'package:y300/features/novel/domain/models/novel_reader_marks.dart';
import 'package:y300/features/novel/presentation/novel_reader_page.dart';
import 'package:y300/features/thread/presentation/thread_detail_page.dart';
import 'package:y300/core/network/api_result.dart';
import 'package:y300/features/thread/domain/repositories/thread_post_locator.dart';
import 'package:y300/features/thread/domain/models/thread_post_target.dart';
import 'package:y300/l10n/app_localizations.dart';

import '../test_support/novel_reader_page_test_support.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets(
    'NovelReaderPage source reading locates the current chapter PID',
    (tester) async {
      final locator = ReaderPostLocator(tid: '100');
      await tester.pumpWidget(
        buildNovelReaderTestApp(
          repository: FakeNovelRepository(),
          threadRepository: NovelFakeThreadRepository(targetPid: '5001'),
          threadPostLocator: locator,
        ),
      );
      await tester.pumpAndSettle();

      await showReaderMenu(tester);
      final openThread = find.byKey(
        const Key('shared-reader-top-action-open-thread'),
      );
      expect(
        find.byKey(const Key('shared-reader-bottom-action-open-thread')),
        findsNothing,
      );
      await tester.tap(openThread);
      await tester.pumpAndSettle();

      expect(find.byType(ThreadDetailPage), findsOneWidget);
      final detail = tester.widget<ThreadDetailPage>(
        find.byType(ThreadDetailPage),
      );
      expect(
        (detail.tid, detail.targetPid, detail.initialPage),
        ('100', '5001', 2),
      );
      expect(detail.landing, ThreadPostLanding.top);
      expect(detail.bodyReadingObserver, isNull);
      expect(locator.calls, 1);
    },
  );

  testWidgets('vertical chapter action opens body end and preserves position', (
    tester,
  ) async {
    final repository = FakeNovelRepository(
      firstParagraphs: List.generate(40, (index) => '第 $index 段正文。'),
    );
    final locator = ReaderPostLocator(tid: '100');
    await tester.pumpWidget(
      buildNovelReaderTestApp(
        repository: repository,
        threadRepository: NovelFakeThreadRepository(targetPid: '5001'),
        threadPostLocator: locator,
      ),
    );
    await tester.pumpAndSettle();
    final scrollable = find.descendant(
      of: find.byKey(const Key('novel-reader-paragraph-list')),
      matching: find.byType(Scrollable),
    );
    final position = tester.state<ScrollableState>(scrollable).position;
    await tester.drag(scrollable, const Offset(0, -300));
    await tester.pumpAndSettle();
    final before = position.pixels;
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    final action = find.byKey(
      const Key('novel-reader-chapter-interactions-button'),
    );
    expect(
      tester.widget<ReaderCornerDock>(find.byType(ReaderCornerDock)).visible,
      isTrue,
    );
    expect(action, findsOneWidget);
    final atAction = position.pixels;
    expect(atAction, greaterThanOrEqualTo(before));
    await tester.tap(action);
    await tester.pumpAndSettle();
    final detail = tester.widget<ThreadDetailPage>(
      find.byType(ThreadDetailPage),
    );
    expect(
      (detail.tid, detail.targetPid, detail.landing),
      ('100', '5001', ThreadPostLanding.bodyEnd),
    );
    expect(locator.calls, 1);
    Navigator.of(tester.element(find.byType(ThreadDetailPage))).pop();
    await tester.pumpAndSettle();
    expect(position.pixels, closeTo(atAction, 0.01));
  });

  testWidgets('paged final-page action returns to the same page', (
    tester,
  ) async {
    final repository = FakeNovelRepository(
      preferences: NovelReaderPreferences.defaults().copyWith(
        flowMode: NovelReaderFlowMode.pagedLtr,
      ),
    );
    final locator = ReaderPostLocator(tid: '100');
    await tester.pumpWidget(
      buildNovelReaderTestApp(
        repository: repository,
        threadRepository: NovelFakeThreadRepository(targetPid: '5001'),
        threadPostLocator: locator,
      ),
    );
    await tester.pumpAndSettle();
    final indicator = find.byKey(const Key('novel-reader-page-indicator-text'));
    final before = tester.widget<Text>(indicator).data;
    final action = find.byKey(
      const Key('novel-reader-chapter-interactions-button'),
    );
    expect(action, findsOneWidget);
    expect(
      tester.getRect(action).bottom,
      lessThan(tester.getRect(indicator).top),
    );
    await tester.tap(action);
    await tester.pumpAndSettle();
    final detail = tester.widget<ThreadDetailPage>(
      find.byType(ThreadDetailPage),
    );
    expect(
      (detail.tid, detail.targetPid, detail.landing),
      ('100', '5001', ThreadPostLanding.bodyEnd),
    );
    Navigator.of(tester.element(find.byType(ThreadDetailPage))).pop();
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(indicator).data, before);
    expect(locator.calls, 1);
  });

  testWidgets('display switch hides only the dock without rebuilding pages', (
    tester,
  ) async {
    final dockRepository = FakeNovelChapterDockRepository();
    await tester.pumpWidget(
      buildNovelReaderTestApp(
        repository: FakeNovelRepository(
          preferences: NovelReaderPreferences.defaults().copyWith(
            flowMode: NovelReaderFlowMode.pagedLtr,
          ),
        ),
        dockRepository: dockRepository,
      ),
    );
    await tester.pumpAndSettle();
    const buttonKey = Key('novel-reader-chapter-interactions-button');
    expect(find.byKey(buttonKey), findsOneWidget);
    final page = tester.element(
      find.byKey(const Key('novel-reader-paged-page-session')),
    );
    final pageSize = page.size;
    final pagePadding = MediaQuery.paddingOf(page);
    final indicator = tester
        .widget<Text>(find.byKey(const Key('novel-reader-page-indicator-text')))
        .data;

    await showReaderMenu(tester);
    expect(page.size, pageSize);
    expect(MediaQuery.paddingOf(page), pagePadding);
    await tester.tap(
      find.byKey(const Key('shared-reader-bottom-action-display')),
    );
    await tester.pumpAndSettle();
    const switchKey = Key('novel-reader-chapter-interactions-dock-switch');
    await tester.ensureVisible(find.byKey(switchKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(switchKey));
    await tester.pumpAndSettle();
    expect(dockRepository.current.enabled, isFalse);
    Navigator.of(
      tester.element(
        find.byKey(const Key('novel-reader-display-settings-sheet')),
      ),
    ).pop();
    await tester.pumpAndSettle();

    expect(find.byKey(buttonKey).hitTestable(), findsNothing);
    expect(
      tester.element(find.byKey(const Key('novel-reader-paged-page-session'))),
      same(page),
    );
    expect(
      tester
          .widget<Text>(
            find.byKey(const Key('novel-reader-page-indicator-text')),
          )
          .data,
      indicator,
    );
    await showReaderMenu(tester);
    expect(
      find.byKey(const Key('shared-reader-bottom-action-chapter-interactions')),
      findsOneWidget,
    );
  });

  testWidgets('novel dock long press snaps left without changing thread side', (
    tester,
  ) async {
    final dockRepository = FakeNovelChapterDockRepository();
    await tester.pumpWidget(
      buildNovelReaderTestApp(
        repository: FakeNovelRepository(
          preferences: NovelReaderPreferences.defaults().copyWith(
            flowMode: NovelReaderFlowMode.pagedLtr,
          ),
        ),
        dockRepository: dockRepository,
      ),
    );
    await tester.pumpAndSettle();
    final action = find.byKey(
      const Key('novel-reader-chapter-interactions-button'),
    );
    final initial = tester.getCenter(action);
    final gesture = await tester.startGesture(initial);
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveBy(const Offset(-650, -50));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(dockRepository.current.side, ReaderCornerDockSide.left);
    expect(tester.getCenter(action).dx, lessThan(initial.dx));
  });

  testWidgets('failed novel dock move restores the saved side', (tester) async {
    final dockRepository = FakeNovelChapterDockRepository(failSave: true);
    await tester.pumpWidget(
      buildNovelReaderTestApp(
        repository: FakeNovelRepository(
          preferences: NovelReaderPreferences.defaults().copyWith(
            flowMode: NovelReaderFlowMode.pagedLtr,
          ),
        ),
        dockRepository: dockRepository,
      ),
    );
    await tester.pumpAndSettle();
    final action = find.byKey(
      const Key('novel-reader-chapter-interactions-button'),
    );
    final initial = tester.getCenter(action);
    final gesture = await tester.startGesture(initial);
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveBy(const Offset(-650, -50));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(dockRepository.current.side, ReaderCornerDockSide.right);
    expect(tester.getCenter(action).dx, initial.dx);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('vertical dock tolerates small reversals near the chapter end', (
    tester,
  ) async {
    await tester.pumpWidget(
      buildNovelReaderTestApp(
        repository: FakeNovelRepository(
          firstParagraphs: List.generate(40, (i) => '第 $i 段正文。'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final scrollable = find.descendant(
      of: find.byKey(const Key('novel-reader-paragraph-list')),
      matching: find.byType(Scrollable),
    );
    final position = tester.state<ScrollableState>(scrollable).position;
    final action = find.byKey(
      const Key('novel-reader-chapter-interactions-button'),
    );
    expect(action.hitTestable(), findsNothing);
    for (final (distance, visible) in [
      (0.8, false),
      (0.7, true),
      (0.77, true),
      (0.73, true),
      (0.8, true),
      (0.9, false),
      (0.8, false),
    ]) {
      // Lazy slivers may refine their estimated maximum while scrolling.
      final target =
          position.maxScrollExtent - position.viewportDimension * distance;
      position.jumpTo(target);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(action.hitTestable(), visible ? findsOneWidget : findsNothing);
      expect(position.pixels, closeTo(target, 0.01));
      expect(tester.takeException(), isNull);
    }
    await tester.pumpAndSettle();
  });

  testWidgets('chapter menu action coalesces taps and targets current pid', (
    tester,
  ) async {
    final locator = ReaderPostLocator(tid: '100', pid: '5002')
      ..pending = Completer<ApiResult<ThreadPostLocation>>();
    await tester.pumpWidget(
      buildNovelReaderTestApp(
        repository: FakeNovelRepository.threeEpisodes(),
        initialEpisodeId: 'novel:49:100:5002',
        threadRepository: NovelFakeThreadRepository(targetPid: '5002'),
        threadPostLocator: locator,
      ),
    );
    await tester.pumpAndSettle();
    await showReaderMenu(tester);
    final action = find.byKey(
      const Key('shared-reader-bottom-action-chapter-interactions'),
    );
    expect(
      find.byKey(const Key('shared-reader-top-action-chapter-interactions')),
      findsNothing,
    );
    expect(
      tester.getCenter(action).dx,
      lessThan(
        tester
            .getCenter(
              find.byKey(const Key('shared-reader-bottom-action-catalog')),
            )
            .dx,
      ),
    );
    final onPressed = tester.widget<ReaderToolButton>(action).onPressed;
    onPressed();
    onPressed();
    await tester.pump();
    expect(locator.calls, 1);
    locator.pending!.complete(locator.location);
    await tester.pumpAndSettle();
    final detail = tester.widget<ThreadDetailPage>(
      find.byType(ThreadDetailPage),
    );
    expect(
      (detail.tid, detail.targetPid, detail.landing),
      ('100', '5002', ThreadPostLanding.bodyEnd),
    );
  });

  testWidgets('chapter change discards late interactions location', (
    tester,
  ) async {
    final locator = ReaderPostLocator(tid: '100')
      ..pending = Completer<ApiResult<ThreadPostLocation>>();
    await tester.pumpWidget(
      buildNovelReaderTestApp(
        repository: FakeNovelRepository.threeEpisodes(),
        threadPostLocator: locator,
        threadRepository: NovelFakeThreadRepository(targetPid: '5001'),
      ),
    );
    await tester.pumpAndSettle();
    await showReaderMenu(tester);
    await tester.tap(
      find.byKey(const Key('shared-reader-bottom-action-chapter-interactions')),
    );
    await tester.pump();
    expect(locator.calls, 1);
    await showReaderMenu(tester);
    await tester.tap(
      find.byKey(const Key('shared-reader-bottom-action-catalog')),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(find.text('第2章').last);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('第2章').last);
    await tester.pumpAndSettle();
    locator.pending!.complete(locator.location);
    await tester.pumpAndSettle();
    expect(find.byType(ThreadDetailPage), findsNothing);
    expect(novelReaderText('第三段。'), findsOneWidget);
  });

  testWidgets('invalid chapter pid hides dedicated actions', (tester) async {
    final original = FakeNovelRepository();
    final episode = original.episodes.first;
    final repository = FakeNovelRepository(
      episodes: [
        NovelEpisodeItem(
          episodeId: episode.episodeId,
          novelId: episode.novelId,
          sourceTid: episode.sourceTid,
          episodeTitle: episode.episodeTitle,
          orderIndex: episode.orderIndex,
        ),
      ],
    );
    await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
    await tester.pumpAndSettle();
    expect(
      find
          .byKey(const Key('novel-reader-chapter-interactions-button'))
          .hitTestable(),
      findsNothing,
    );
    await showReaderMenu(tester);
    expect(
      find.byKey(const Key('shared-reader-bottom-action-chapter-interactions')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('shared-reader-top-action-open-thread')),
      findsOneWidget,
    );
  });

  testWidgets('NovelReaderPage back button saves progress before pop', (
    tester,
  ) async {
    final repository = FakeNovelRepository(
      firstParagraphs: List<String>.generate(30, (index) => '第一章段落 $index'),
    );
    await tester.pumpWidget(
      LocalizedTestApp(
        home: ProviderScope(
          overrides: [
            novelRepositoryProvider.overrideWithValue(repository),
            novelReaderPreferencesRepositoryProvider.overrideWithValue(
              FakeNovelReaderPreferencesRepository(repository),
            ),
            forumImageRefererProvider.overrideWithValue(
              'https://bbs.yamibo.com/',
            ),
            libraryStateRepositoryProvider.overrideWithValue(
              MemoryLibraryStateRepository(),
            ),
          ],
          child: const NovelReaderPage(
            novelId: 'novel:49:100',
            initialEpisodeId: 'novel:49:100:5001',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.drag(
      find.byKey(const Key('novel-reader-paragraph-list')),
      const Offset(0, -220),
    );
    await tester.pump();
    await showReaderMenu(tester);

    await tester.tap(find.byKey(const Key('shared-reader-top-back-button')));
    await tester.pumpAndSettle();

    expect(repository.lastSavedOffset, greaterThan(0));
  });

  testWidgets('NovelReaderPage system pop saves progress before pop', (
    tester,
  ) async {
    final repository = FakeNovelRepository(
      firstParagraphs: List<String>.generate(30, (index) => '第一章段落 $index'),
    );
    await tester.pumpWidget(
      LocalizedTestApp(
        home: ProviderScope(
          overrides: [
            novelRepositoryProvider.overrideWithValue(repository),
            novelReaderPreferencesRepositoryProvider.overrideWithValue(
              FakeNovelReaderPreferencesRepository(repository),
            ),
            forumImageRefererProvider.overrideWithValue(
              'https://bbs.yamibo.com/',
            ),
            libraryStateRepositoryProvider.overrideWithValue(
              MemoryLibraryStateRepository(),
            ),
          ],
          child: const NovelReaderPage(
            novelId: 'novel:49:100',
            initialEpisodeId: 'novel:49:100:5001',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.drag(
      find.byKey(const Key('novel-reader-paragraph-list')),
      const Offset(0, -220),
    );
    await tester.pump();

    final navigator = Navigator.of(
      tester.element(find.byType(NovelReaderPage)),
    );
    navigator.maybePop();
    await tester.pumpAndSettle();

    expect(repository.lastSavedOffset, greaterThan(0));
  });

  testWidgets('NovelReaderPage flushes progress when app goes inactive', (
    tester,
  ) async {
    final repository = FakeNovelRepository(
      firstParagraphs: List<String>.generate(30, (index) => '第一章段落 $index'),
    );
    await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
    await tester.pumpAndSettle();

    await tester.drag(
      find.byKey(const Key('novel-reader-paragraph-list')),
      const Offset(0, -220),
    );
    await tester.pump();

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();

    expect(repository.lastSavedOffset, greaterThan(0));
  });

  testWidgets('NovelReaderPage opens thread links from reader document', (
    tester,
  ) async {
    await tester.pumpWidget(
      buildNovelReaderTestApp(
        repository: FakeNovelRepository(
          firstRawHtml:
              '<p><a href="forum.php?mod=viewthread&amp;tid=200">跳转原帖</a></p>',
          firstParagraphs: const <String>['跳转原帖'],
        ),
        threadRepository: NovelFakeThreadRepository(),
      ),
    );
    await tester.pumpAndSettle();

    final linkText = novelReaderText('跳转原帖');
    await tester.tapAt(tester.getTopLeft(linkText) + const Offset(8, 8));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));

    expect(find.byType(ThreadDetailPage), findsOneWidget);
  });

  for (final flowMode in [
    NovelReaderFlowMode.vertical,
    NovelReaderFlowMode.pagedLtr,
  ]) {
    testWidgets('reader external links are copied in ${flowMode.name}', (
      tester,
    ) async {
      const url = 'https://elsewhere.test/read?a=1&a=2#section';
      final clipboard = NovelTestClipboardWriter();
      final launcher = FakeForumWebViewExternalLauncher();
      await tester.pumpWidget(
        buildNovelReaderTestApp(
          repository: FakeNovelRepository(
            preferences: NovelReaderPreferences.defaults().copyWith(
              flowMode: flowMode,
            ),
            firstRawHtml: '<p><a href="https://elsewhere.test/read?a=1&amp;a=2#section">External link</a></p>',
            firstParagraphs: const ['External link'],
          ),
          clipboardWriter: clipboard,
          externalLauncher: launcher,
        ),
      );
      if (flowMode == NovelReaderFlowMode.vertical) {
        await tester.pumpAndSettle();
      } else {
        await pumpPagedCacheReady(tester);
      }
      await tester.tapAt(
        tester.getTopLeft(novelReaderText('External link')) +
            const Offset(8, 8),
      );
      await tester.pumpAndSettle();
      expect(clipboard.writes, [url]);
      expect(launcher.opened, isEmpty);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(NovelReaderPage)),
      );
      expect(find.text(l10n.linkCopied), findsOneWidget);
      expect(find.byType(ThreadDetailPage), findsNothing);
    });
  }

  testWidgets('reader keeps the existing same-site non-thread fallback', (
    tester,
  ) async {
    const url = 'https://bbs.yamibo.com/misc.php?mod=tag&id=28';
    final clipboard = NovelTestClipboardWriter();
    final launcher = FakeForumWebViewExternalLauncher();
    await tester.pumpWidget(
      buildNovelReaderTestApp(
        repository: FakeNovelRepository(
          firstRawHtml: '<p><a href="https://bbs.yamibo.com/misc.php?mod=tag&amp;id=28">Forum tag</a></p>',
          firstParagraphs: const ['Forum tag'],
        ),
        clipboardWriter: clipboard,
        externalLauncher: launcher,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tapAt(
      tester.getTopLeft(novelReaderText('Forum tag')) + const Offset(8, 8),
    );
    await tester.pumpAndSettle();
    expect(launcher.opened, [Uri.parse(url)]);
    expect(clipboard.writes, isEmpty);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('reader discards late copy feedback after changing chapters', (
    tester,
  ) async {
    final clipboard = NovelTestClipboardWriter()..pending = Completer<void>();
    await tester.pumpWidget(
      buildNovelReaderTestApp(
        repository: FakeNovelRepository(
          firstRawHtml:
              '<p><a href="https://elsewhere.test/read">External link</a></p>',
          firstParagraphs: const ['External link'],
        ),
        clipboardWriter: clipboard,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tapAt(
      tester.getTopLeft(novelReaderText('External link')) + const Offset(8, 8),
    );
    await tester.pump();
    expect(clipboard.writes, ['https://elsewhere.test/read']);
    await showReaderMenu(tester);
    await tester.tap(
      find.byKey(const Key('shared-reader-bottom-action-catalog')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('第2章').last);
    await tester.pumpAndSettle();
    clipboard.pending!.complete();
    await tester.pumpAndSettle();
    expect(novelReaderText('第三段。'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final filtered in [false, true]) {
    testWidgets(
      'reader floor link preserves identity and return position filtered=$filtered',
      (tester) async {
        final locator = ReaderPostLocator();
        final repository = FakeNovelRepository(
          firstRawHtml:
              '<p><a href="forum.php?mod=viewthread&amp;tid=200&amp;page=4${filtered ? '&amp;authorid=10&amp;ordertype=1' : ''}#pid5001">Target floor</a></p>'
              '${List.filled(80, '<p>Chapter body.</p>').join()}',
          firstParagraphs: const ['Target floor'],
        );
        await tester.pumpWidget(
          buildNovelReaderTestApp(
            repository: repository,
            threadRepository: NovelFakeThreadRepository(targetPid: '5001'),
            threadPostLocator: locator,
          ),
        );
        await tester.pumpAndSettle();
        final scrollable = find.descendant(
          of: find.byKey(const Key('novel-reader-paragraph-list')),
          matching: find.byType(Scrollable),
        );
        final position = tester.state<ScrollableState>(scrollable).position;
        final before = position.pixels;
        await tester.tapAt(
          tester.getTopLeft(novelReaderText('Target floor')) +
              const Offset(8, 8),
        );
        await tester.pumpAndSettle();
        final page = tester.widget<ThreadDetailPage>(
          find.byType(ThreadDetailPage),
        );
        expect(page.tid, '200');
        expect(page.targetPid, '5001');
        expect(page.initialPage, filtered ? 2 : 4);
        expect(locator.calls, filtered ? 1 : 0);
        Navigator.of(tester.element(find.byType(ThreadDetailPage))).pop();
        await tester.pumpAndSettle();
        expect(position.pixels, closeTo(before, 0.01));
        expect(find.byType(NovelReaderPage), findsOneWidget);
      },
    );
  }

  testWidgets(
    'reader double click opens once and chapter switch discards late location',
    (tester) async {
      final locator = ReaderPostLocator()
        ..pending = Completer<ApiResult<ThreadPostLocation>>();
      await tester.pumpWidget(
        buildNovelReaderTestApp(
          repository: FakeNovelRepository(
            firstRawHtml: '<p><a href="forum.php?mod=redirect&amp;goto=findpost&amp;ptid=200&amp;pid=5001">Target floor</a></p>',
            firstParagraphs: const ['Target floor'],
          ),
          threadPostLocator: locator,
          threadRepository: NovelFakeThreadRepository(targetPid: '5001'),
        ),
      );
      await tester.pumpAndSettle();
      final point =
          tester.getTopLeft(novelReaderText('Target floor')) +
          const Offset(8, 8);
      await tester.tapAt(point);
      await tester.tapAt(point);
      await tester.pump();
      expect(locator.calls, 1);
      await showReaderMenu(tester);
      await tester.tap(
        find.byKey(const Key('shared-reader-bottom-action-catalog')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('第2章').last);
      await tester.pumpAndSettle();
      locator.pending!.complete(locator.location);
      await tester.pumpAndSettle();
      expect(find.byType(ThreadDetailPage), findsNothing);
      expect(novelReaderText('第三段。'), findsOneWidget);
    },
  );

  testWidgets('NovelReaderPage toggles episode bookmark', (tester) async {
    final repository = FakeNovelRepository.threeEpisodes();
    await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
    await tester.pumpAndSettle();

    await showReaderMenu(tester);
    await tester.tap(
      find.byKey(const Key('shared-reader-top-action-bookmark')),
    );
    await tester.pumpAndSettle();

    expect(
      repository.bookmarks.map((bookmark) => bookmark.bookmarkId),
      contains('episode-bookmark:novel:49:100:5001'),
    );
  });

  testWidgets(
    'reader feedback follows the menu, safe area and chapter button',
    (tester) async {
      const safeBottom = 24.0;
      final padding = FakeViewPadding(
        bottom: safeBottom * tester.view.devicePixelRatio,
      );
      tester.view.padding = padding;
      tester.view.viewPadding = padding;
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);
      await tester.pumpWidget(
        buildNovelReaderTestApp(
          repository: FakeNovelRepository(
            firstParagraphs: List.generate(40, (i) => '第 $i 段正文。'),
          ),
          theme: AppTheme.light(),
        ),
      );
      await tester.pumpAndSettle();
      final list = find.byKey(const Key('novel-reader-paragraph-list'));
      final position = tester
          .state<ScrollableState>(
            find.descendant(of: list, matching: find.byType(Scrollable)),
          )
          .position;
      position.jumpTo(64);
      await tester.pumpAndSettle();
      final viewport = tester.getRect(list);
      final offset = position.pixels;

      await showReaderMenu(tester);
      await tester.tap(
        find.byKey(const Key('shared-reader-top-action-bookmark')),
      );
      await tester.pumpAndSettle();
      final feedback = find.descendant(
        of: find.byType(SnackBar),
        matching: find.byType(Material),
      );
      final menu = find.byKey(const Key('shared-reader-bottom-overlay-panel'));
      expect(
        tester.getBottomLeft(feedback).dy,
        closeTo(tester.getTopLeft(menu).dy - 10, 0.01),
      );
      expect(tester.getRect(list), viewport);
      expect(position.pixels, offset);

      final screenBottom = tester.getBottomLeft(find.byType(Scaffold)).dy;
      final topBar = find.byKey(const Key('shared-reader-top-overlay-bar'));
      final overlay = tester
          .widget<ReaderOverlayScaffold>(find.byType(ReaderOverlayScaffold))
          .controller!;
      void expectMenusInSync() {
        final top = tester.getRect(topBar);
        final bottom = tester.getRect(menu);
        final topFraction = top.bottom / top.height;
        final bottomFraction = (screenBottom - bottom.top) / bottom.height;
        expect(topFraction, inExclusiveRange(0, 1));
        expect(bottomFraction, closeTo(topFraction, 0.001));
        expect(
          tester.getBottomLeft(feedback).dy,
          closeTo(bottom.top - 10, 0.01),
        );
      }

      overlay.hideMenu();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expectMenusInSync();
      overlay.showMenu();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      expectMenusInSync();
      overlay.hideMenu();
      await tester.pumpAndSettle();
      expect(
        tester.getBottomLeft(feedback).dy,
        closeTo(screenBottom - safeBottom - 10, 0.01),
      );
      expect(tester.getRect(list), viewport);
      expect(position.pixels, offset);

      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
      final button = find.byKey(
        const Key('novel-reader-chapter-interactions-button'),
      );
      expect(button.hitTestable(), findsOneWidget);
      expect(
        tester.getBottomLeft(feedback).dy,
        closeTo(tester.getTopLeft(button).dy - 10, 0.01),
      );
    },
  );

  testWidgets('NovelReaderPage catalog shows bookmark badge', (tester) async {
    final repository = FakeNovelRepository.threeEpisodes();
    repository.bookmarks.add(
      NovelReaderBookmark(
        bookmarkId: 'episode-bookmark:novel:49:100:5001',
        novelId: 'novel:49:100',
        episodeId: 'novel:49:100:5001',
        anchor: const NovelReaderTextAnchor(episodeId: 'novel:49:100:5001'),
        title: '第1章',
        snippet: '章节书签',
        createdAt: DateTime(2026, 6, 8),
        updatedAt: DateTime(2026, 6, 8),
      ),
    );
    await tester.pumpWidget(buildNovelReaderTestApp(repository: repository));
    await tester.pumpAndSettle();

    await showReaderMenu(tester);
    await tester.tap(
      find.byKey(const Key('shared-reader-bottom-action-catalog')),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('novel-reader-chapter-bookmark-novel:49:100:5001')),
      findsOneWidget,
    );
  });

  testWidgets('NovelReaderPage has no duplicate chapter cache action', (
    tester,
  ) async {
    await tester.pumpWidget(
      buildNovelReaderTestApp(repository: FakeNovelRepository()),
    );
    await tester.pumpAndSettle();

    await showReaderMenu(tester);

    expect(
      find.byKey(const Key('shared-reader-bottom-action-cache')),
      findsNothing,
    );
    expect(find.text('缓存'), findsNothing);
  });

  testWidgets('NovelReaderPage renders hydrated repository content', (
    tester,
  ) async {
    await tester.pumpWidget(
      buildNovelReaderTestApp(
        repository: FakeNovelRepository(
          firstRawHtml: '<h2>水合标题</h2><p>水合正文。</p>',
          firstParagraphs: const <String>['水合标题', '水合正文。'],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(novelReaderText('水合标题'), findsOneWidget);
    expect(novelReaderText('水合正文。'), findsOneWidget);
    expect(
      find.byKey(const Key('novel-reader-html-document-view')),
      findsOneWidget,
    );
  });

  testWidgets('NovelReaderPage error view can update the work', (tester) async {
    final repository = FakeNovelRepository(
      contentsByEpisodeId: const <String, NovelChapterContent>{},
    );
    final updateService = RecordingNovelChapterUpdateService();
    await tester.pumpWidget(
      buildNovelReaderTestApp(
        repository: repository,
        chapterUpdateService: updateService,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('novel-reader-error-view')), findsOneWidget);
    await tester.tap(find.byKey(const Key('novel-reader-error-update-work')));
    await tester.pumpAndSettle();

    expect(updateService.novelIds, <String>['novel:49:100']);
    expect(find.text('更新作品'), findsOneWidget);
  });

  testWidgets(
    'NovelReaderPage large document build delay still enters reader',
    (tester) async {
      final repository = FakeNovelRepository(
        firstRawHtml: '<p>${List<String>.filled(15000, '文').join()}</p>',
        firstParagraphs: const <String>['大章节正文'],
      );
      final documentBuildService = DelayedNovelReaderDocumentBuildService(
        const Duration(milliseconds: 120),
      );

      await tester.pumpWidget(
        buildNovelReaderTestApp(
          repository: repository,
          documentBuildService: documentBuildService,
        ),
      );
      await tester.pump();

      expect(
        find.byKey(const Key('novel-reader-delayed-loading-indicator')),
        findsNothing,
      );

      await tester.pump(const Duration(milliseconds: 140));
      await tester.pump();

      expect(
        find.byKey(const Key('novel-reader-paragraph-list')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('novel-reader-html-document-view')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'NovelReaderPage chapter sheet updates bookmark badge after late hydration',
    (tester) async {
      final repository = FakeNovelRepository.threeEpisodes();
      final hydrationService =
          ControlledNovelReaderSupplementalHydrationService();

      await tester.pumpWidget(
        buildNovelReaderTestApp(
          repository: repository,
          supplementalHydrationService: hydrationService,
        ),
      );
      await tester.pumpAndSettle();

      await showReaderMenu(tester);
      await tester.tap(
        find.byKey(const Key('shared-reader-bottom-action-catalog')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(
          const Key('novel-reader-chapter-bookmark-novel:49:100:5001'),
        ),
        findsNothing,
      );

      hydrationService.completeBookmarks(<NovelReaderBookmark>[
        NovelReaderBookmark(
          bookmarkId: 'episode-bookmark:novel:49:100:5001',
          novelId: 'novel:49:100',
          episodeId: 'novel:49:100:5001',
          anchor: const NovelReaderTextAnchor(episodeId: 'novel:49:100:5001'),
          title: '章节书签',
          snippet: '章节书签',
          createdAt: DateTime(2026, 6, 8),
          updatedAt: DateTime(2026, 6, 8),
        ),
      ]);
      hydrationService.completeNovelTitle('测试小说');
      await tester.pumpAndSettle();

      expect(
        find.byKey(
          const Key('novel-reader-chapter-bookmark-novel:49:100:5001'),
        ),
        findsOneWidget,
      );
    },
  );
}
