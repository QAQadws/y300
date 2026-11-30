import 'dart:async';

import 'package:flutter/material.dart';

import '../../../test_support/localized_test_app.dart';

import 'package:intl/date_symbol_data_local.dart' as date_symbol_data;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:y300/app/theme/app_theme.dart';
import 'package:y300/features/history/domain/models/history_models.dart';
import 'package:y300/features/history/domain/services/history_clock.dart';
import 'package:y300/features/history/presentation/controllers/history_controller.dart';
import 'package:y300/features/history/presentation/history_page.dart';
import 'package:y300/features/history/presentation/widgets/history_thumbnail.dart';
import 'package:y300/l10n/app_localizations_zh.dart';
import 'package:y300/shared/widgets/inline_search_app_bar.dart';

import '../test_support/history_test_support.dart';

void main() {
  final now = DateTime.utc(2026, 7, 16, 12);
  final zh = AppLocalizationsZh();

  setUpAll(date_symbol_data.initializeDateFormatting);

  testWidgets('history keeps search and rows steady during delayed reads', (
    tester,
  ) async {
    final repository = _DelayedHistoryRepository(_fixtures(now));
    final controller = buildHistoryController(repository, pageSize: 2);
    addTearDown(controller.dispose);
    addTearDown(repository.dispose);
    await tester.pumpWidget(_testApp(controller: controller, now: now));

    final search = find.byKey(const Key('history-search-button'));
    final searchPosition = tester.getCenter(search);
    expect(find.text(zh.historyLoading), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pump(const Duration(milliseconds: 180));
    expect(find.text(zh.historyLoading), findsOneWidget);

    repository.firstPage.complete();
    await tester.pumpAndSettle();
    expect(find.text(zh.historyLoading), findsNothing);
    expect(tester.getCenter(search), searchPosition);
    final row = find.text('论坛帖子');
    final rowPosition = tester.getTopLeft(row);

    final append = controller.loadMore();
    await tester.pump();
    expect(find.text(zh.historyLoadingMore), findsNothing);
    await tester.pump(const Duration(milliseconds: 180));
    expect(find.text(zh.historyLoadingMore), findsOneWidget);
    expect(tester.getTopLeft(row), rowPosition);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    repository.nextPage.complete();
    await append;
    await tester.pumpAndSettle();
    expect(find.text(zh.historyLoadingMore), findsNothing);
    expect(find.text('小说作品'), findsOneWidget);
    expect(tester.getTopLeft(row), rowPosition);
  });

  testWidgets('can undo a deleted blog record with traditional labels', (
    tester,
  ) async {
    final entry = _blogFixture(now);
    final repository = MemoryHistoryRepository([entry]);
    final controller = buildHistoryController(repository);
    final zhTw = AppLocalizationsZhTw();
    addTearDown(controller.dispose);
    addTearDown(repository.dispose);
    await tester.pumpWidget(
      _testApp(
        controller: controller,
        now: now,
        locale: const Locale('zh', 'TW'),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey<String>('history-entry-delete-blog:101:23')),
    );
    await tester.pumpAndSettle();
    expect(find.text(entry.title), findsNothing);
    expect(find.text(zhTw.historyDeleted), findsOneWidget);
    expect(find.text(zhTw.historyUndoDelete), findsOneWidget);
    await tester.tap(find.byType(SnackBarAction));
    await tester.pumpAndSettle();

    expect(find.text(entry.title), findsOneWidget);
    expect((await repository.query(const HistoryQuery())).items.single, entry);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failed blog deletion keeps its row without offering undo', (
    tester,
  ) async {
    final entry = _blogFixture(now);
    final repository = MemoryHistoryRepository([entry])..failDelete = true;
    final controller = buildHistoryController(repository);
    addTearDown(controller.dispose);
    addTearDown(repository.dispose);
    await tester.pumpWidget(_testApp(controller: controller, now: now));
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey<String>('history-entry-delete-blog:101:23')),
    );
    await tester.pumpAndSettle();

    expect(find.text(entry.title), findsOneWidget);
    expect(find.text(zh.historyDeleteFailed), findsOneWidget);
    expect(find.byType(SnackBarAction), findsNothing);
    expect((await repository.query(const HistoryQuery())).items.single, entry);
  });

  testWidgets(
    'a failed blog restoration stays deleted and reports a safe error',
    (tester) async {
      final entry = _blogFixture(now);
      final repository = MemoryHistoryRepository([entry])..failRestore = true;
      final controller = buildHistoryController(repository);
      addTearDown(controller.dispose);
      addTearDown(repository.dispose);
      await tester.pumpWidget(_testApp(controller: controller, now: now));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('history-entry-delete-blog:101:23')),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(SnackBarAction));
      await tester.pumpAndSettle();

      expect(find.text(entry.title), findsNothing);
      expect(find.text(zh.historyRestoreFailed), findsOneWidget);
      expect(find.textContaining('Bad state'), findsNothing);
      expect((await repository.query(const HistoryQuery())).items, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('clearing all records invalidates an earlier blog undo action', (
    tester,
  ) async {
    final entry = _blogFixture(now);
    final repository = MemoryHistoryRepository([entry, ..._fixtures(now)]);
    final controller = buildHistoryController(repository);
    addTearDown(controller.dispose);
    addTearDown(repository.dispose);
    await tester.pumpWidget(_testApp(controller: controller, now: now));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('history-entry-delete-blog:101:23')),
    );
    await tester.pumpAndSettle();
    final oldUndo = tester.widget<SnackBarAction>(find.byType(SnackBarAction));

    await tester.tap(find.byKey(const Key('history-clear-all-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(zh.commonClear));
    await tester.pumpAndSettle();
    oldUndo.onPressed();
    await tester.pumpAndSettle();

    expect(find.byType(SnackBarAction), findsNothing);
    expect(find.byKey(const Key('history-empty')), findsOneWidget);
    expect((await repository.query(const HistoryQuery())).items, isEmpty);
  });

  testWidgets(
    'blog undo callbacks expire when the controller changes or closes',
    (tester) async {
      final entry = _blogFixture(now);
      final firstRepository = MemoryHistoryRepository([entry]);
      final firstController = buildHistoryController(firstRepository);
      final nextRepository = MemoryHistoryRepository([entry]);
      final nextController = buildHistoryController(nextRepository);
      addTearDown(firstController.dispose);
      addTearDown(nextController.dispose);
      addTearDown(firstRepository.dispose);
      addTearDown(nextRepository.dispose);
      await tester.pumpWidget(_testApp(controller: firstController, now: now));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('history-entry-delete-blog:101:23')),
      );
      await tester.pumpAndSettle();
      final oldUndo = tester.widget<SnackBarAction>(
        find.byType(SnackBarAction),
      );

      await tester.pumpWidget(_testApp(controller: nextController, now: now));
      await tester.pumpAndSettle();
      oldUndo.onPressed();
      await tester.pumpAndSettle();
      expect(
        (await firstRepository.query(const HistoryQuery())).items,
        isEmpty,
      );
      expect(
        (await nextRepository.query(const HistoryQuery())).items.single,
        entry,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('history-entry-delete-blog:101:23')),
      );
      await tester.pumpAndSettle();
      final closingUndo = tester.widget<SnackBarAction>(
        find.byType(SnackBarAction),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      closingUndo.onPressed();
      await tester.pumpAndSettle();

      expect((await nextRepository.query(const HistoryQuery())).items, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'opens and searches blog records using localized author context',
    (tester) async {
      final entry = historyEntry(
        type: HistoryTargetType.blog,
        id: '101:23',
        title: '日志原文',
        contextLabel: '作者原名',
        visitedAt: now,
      );
      final repository = MemoryHistoryRepository([entry]);
      final controller = buildHistoryController(repository);
      final opened = <HistoryTargetKey>[];
      final zhTw = AppLocalizationsZhTw();
      addTearDown(controller.dispose);
      addTearDown(repository.dispose);
      await tester.binding.setSurfaceSize(const Size(320, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _testApp(
          controller: controller,
          now: now,
          locale: const Locale('zh', 'TW'),
          textScale: 2,
          onOpenEntry: (context, entry) async {
            opened.add(entry.target);
            return const HistoryOpenSuccess();
          },
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(entry.title), findsOneWidget);
      expect(
        find.textContaining(zhTw.historyBlogAuthor(entry.contextLabel)),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(
        find.byKey(const ValueKey<String>('history-entry-open-blog:101:23')),
      );
      await tester.pump();
      expect(opened, [entry.target]);

      await tester.tap(find.byKey(const Key('history-search-button')));
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('history-search-input')),
        entry.contextLabel,
      );
      await tester.pumpAndSettle();
      expect(find.text(entry.title), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('renders fixture rows across responsive themes and text scales', (
    tester,
  ) async {
    final cases = <({Size size, ThemeData theme, double scale})>[
      (size: const Size(320, 700), theme: AppTheme.light(), scale: 2),
      (size: const Size(360, 760), theme: AppTheme.dark(), scale: 1.3),
      (size: const Size(900, 800), theme: AppTheme.light(), scale: 1),
    ];
    for (final testCase in cases) {
      await tester.binding.setSurfaceSize(testCase.size);
      final repository = MemoryHistoryRepository(_fixtures(now));
      final controller = buildHistoryController(repository);

      await tester.pumpWidget(
        _testApp(
          controller: controller,
          now: now,
          theme: testCase.theme,
          textScale: testCase.scale,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('history-page')), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('history-day-2026-07-16')),
        findsOneWidget,
      );
      expect(find.text('论坛帖子'), findsOneWidget);
      expect(find.text('漫画作品'), findsOneWidget);
      expect(find.text('小说作品'), findsOneWidget);
      expect(find.byTooltip(zh.historyDelete), findsNWidgets(3));
      final openThread = find.byKey(
        const ValueKey<String>('history-entry-open-thread:100'),
      );
      final deleteThread = find.byKey(
        const ValueKey<String>('history-entry-delete-thread:100'),
      );
      expect(
        find.descendant(of: openThread, matching: deleteThread),
        findsOneWidget,
      );
      final surface = tester.widget<Material>(
        find.byKey(const ValueKey<String>('history-entry-surface-thread:100')),
      );
      expect(surface.borderRadius, BorderRadius.circular(12));
      expect(surface.clipBehavior, Clip.antiAlias);
      expect(find.byType(Divider), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      await repository.dispose();
    }
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets(
    'opens, searches, deletes silently, and clears with confirmation',
    (tester) async {
      final repository = MemoryHistoryRepository(_fixtures(now));
      final controller = buildHistoryController(repository);
      final opened = <HistoryTargetKey>[];
      addTearDown(controller.dispose);
      addTearDown(repository.dispose);

      await tester.pumpWidget(
        _testApp(
          controller: controller,
          now: now,
          onOpenEntry: (context, entry) async {
            opened.add(entry.target);
            return const HistoryOpenSuccess();
          },
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('history-entry-open-thread:100')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('history-entry-open-comic:comic:1')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('history-entry-open-novel:novel:1')),
      );
      await tester.pump();
      expect(opened, const <HistoryTargetKey>[
        HistoryTargetKey(type: HistoryTargetType.thread, id: '100'),
        HistoryTargetKey(type: HistoryTargetType.comic, id: 'comic:1'),
        HistoryTargetKey(type: HistoryTargetType.novel, id: 'novel:1'),
      ]);

      await tester.tap(
        find.byKey(
          const ValueKey<String>('history-entry-delete-comic:comic:1'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('漫画作品'), findsNothing);
      expect(find.text('已删除记录'), findsNothing);
      expect(find.text('撤销'), findsNothing);

      await tester.tap(find.byKey(const Key('history-search-button')));
      await tester.pump();
      expect(find.byType(InlineSearchAppBar), findsOneWidget);
      final searchField = find.byKey(const Key('history-search-input'));
      final field = tester.widget<TextField>(searchField);
      expect(field.focusNode?.hasFocus, isTrue);
      await tester.enterText(searchField, '不存在');
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('history-search-empty')), findsOneWidget);
      expect(find.text(zh.historyNoResults), findsOneWidget);

      await tester.tap(find.byKey(const Key('history-search-clear')));
      await tester.pumpAndSettle();
      expect(field.controller?.text, isEmpty);
      expect(field.focusNode?.hasFocus, isTrue);
      expect(find.text('论坛帖子'), findsOneWidget);

      await tester.enterText(searchField, '不存在');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('history-search-close')));
      await tester.pumpAndSettle();
      expect(find.text('论坛帖子'), findsOneWidget);

      await tester.tap(find.byKey(const Key('history-clear-all-button')));
      await tester.pumpAndSettle();
      expect(find.text(zh.historyClearAllTitle), findsOneWidget);
      expect(find.text(zh.historyClearAllBody), findsOneWidget);
      await tester.tap(find.text(zh.commonCancel));
      await tester.pumpAndSettle();
      expect(find.text('论坛帖子'), findsOneWidget);

      await tester.tap(find.byKey(const Key('history-clear-all-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(zh.commonClear));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('history-empty')), findsOneWidget);
      expect(find.byKey(const Key('history-clear-all-button')), findsNothing);
    },
  );

  testWidgets('renders fixed history controls in traditional Chinese', (
    tester,
  ) async {
    final repository = MemoryHistoryRepository(_fixtures(now));
    final controller = buildHistoryController(repository);
    final zhTw = AppLocalizationsZhTw();
    addTearDown(controller.dispose);
    addTearDown(repository.dispose);

    await tester.pumpWidget(
      _testApp(
        controller: controller,
        now: now,
        locale: const Locale('zh', 'TW'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(zhTw.historyTitle), findsOneWidget);
    expect(find.byTooltip(zhTw.historySearchOpen), findsOneWidget);
    expect(find.byTooltip(zhTw.historyDelete), findsNWidgets(3));
    expect(
      find.byKey(const ValueKey<String>('history-day-2026-07-16')),
      findsOneWidget,
    );
  });

  testWidgets('shows initial error and retries without replacing the page', (
    tester,
  ) async {
    final repository = MemoryHistoryRepository(_fixtures(now))
      ..failNextQuery = true;
    final controller = buildHistoryController(repository);
    addTearDown(controller.dispose);
    addTearDown(repository.dispose);

    await tester.pumpWidget(_testApp(controller: controller, now: now));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('history-error')), findsOneWidget);
    await tester.tap(find.byKey(const Key('history-retry')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('history-error')), findsNothing);
    expect(find.text('论坛帖子'), findsOneWidget);
  });

  testWidgets('offers source-thread recovery for a removed local work', (
    tester,
  ) async {
    final repository = MemoryHistoryRepository(_fixtures(now));
    final controller = buildHistoryController(repository);
    final opened = <HistoryTargetKey>[];
    addTearDown(controller.dispose);
    addTearDown(repository.dispose);

    await tester.pumpWidget(
      _testApp(
        controller: controller,
        now: now,
        onOpenEntry: (context, entry) async {
          opened.add(entry.target);
          if (entry.target.type == HistoryTargetType.comic) {
            return const HistoryOpenUnavailable(
              code: HistoryOpenUnavailableCode.localWorkRemoved,
              targetType: HistoryTargetType.comic,
              fallbackTid: '000527325',
            );
          }
          return const HistoryOpenSuccess();
        },
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey<String>('history-entry-open-comic:comic:1')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      find.text(zh.historyWorkUnavailable(zh.historyTypeComic)),
      findsOneWidget,
    );
    expect(find.text(zh.historyOpenSourceThread), findsOneWidget);
    expect(opened, const <HistoryTargetKey>[
      HistoryTargetKey(type: HistoryTargetType.comic, id: 'comic:1'),
    ]);

    await tester.tap(find.byType(SnackBarAction));
    await tester.pump();

    expect(opened, const <HistoryTargetKey>[
      HistoryTargetKey(type: HistoryTargetType.comic, id: 'comic:1'),
      HistoryTargetKey(type: HistoryTargetType.thread, id: '527325'),
    ]);
    expect(find.text('漫画作品'), findsOneWidget);
  });

  testWidgets('offers deleting an unavailable record without a source thread', (
    tester,
  ) async {
    final repository = MemoryHistoryRepository(_fixtures(now));
    final controller = buildHistoryController(repository);
    addTearDown(controller.dispose);
    addTearDown(repository.dispose);

    await tester.pumpWidget(
      _testApp(
        controller: controller,
        now: now,
        onOpenEntry: (context, entry) async {
          return const HistoryOpenUnavailable(
            code: HistoryOpenUnavailableCode.localWorkRemoved,
            targetType: HistoryTargetType.novel,
          );
        },
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey<String>('history-entry-open-novel:novel:1')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(zh.historyDelete), findsOneWidget);

    await tester.tap(find.byType(SnackBarAction));
    await tester.pumpAndSettle();

    expect(find.text('小说作品'), findsNothing);
    expect(find.text('已删除记录'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('localizes open failures and shows only a safe detail', (
    tester,
  ) async {
    final repository = MemoryHistoryRepository(_fixtures(now));
    final controller = buildHistoryController(repository);
    addTearDown(controller.dispose);
    addTearDown(repository.dispose);

    await tester.pumpWidget(
      _testApp(
        controller: controller,
        now: now,
        onOpenEntry: (context, entry) async {
          return HistoryOpenFailure(
            error: StateError(
              'request https://example.test/?formhash=secret failed',
            ),
          );
        },
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey<String>('history-entry-open-thread:100')),
    );
    await tester.pump();

    expect(
      find.text(zh.historyOpenFailedDetail('Bad state: request [url] failed')),
      findsOneWidget,
    );
    expect(find.textContaining('secret'), findsNothing);
  });

  testWidgets('keeps search state while a reopened visit moves to the top', (
    tester,
  ) async {
    final entries = <HistoryEntry>[
      historyEntry(
        type: HistoryTargetType.comic,
        id: 'comic:newer',
        title: '漫画甲',
        visitedAt: now,
      ),
      historyEntry(
        type: HistoryTargetType.comic,
        id: 'comic:older',
        title: '漫画乙',
        visitedAt: now.subtract(const Duration(minutes: 1)),
      ),
    ];
    final repository = MemoryHistoryRepository(entries);
    final controller = buildHistoryController(repository);
    addTearDown(controller.dispose);
    addTearDown(repository.dispose);

    await tester.pumpWidget(
      _testApp(
        controller: controller,
        now: now,
        onOpenEntry: (context, entry) async {
          unawaited(
            Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (routeContext) => Scaffold(
                  body: Center(
                    child: FilledButton(
                      onPressed: () async {
                        await repository.recordVisit(
                          historyEntry(
                            type: entry.target.type,
                            id: entry.target.id,
                            title: entry.title,
                            visitedAt: now.add(const Duration(minutes: 1)),
                          ),
                        );
                        if (routeContext.mounted) {
                          Navigator.of(routeContext).pop();
                        }
                      },
                      child: const Text('完成访问'),
                    ),
                  ),
                ),
              ),
            ),
          );
          return const HistoryOpenSuccess();
        },
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('history-search-button')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('history-search-input')), '漫画');
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(
        const ValueKey<String>('history-entry-open-comic:comic:older'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('完成访问'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('history-search-input')), findsOneWidget);
    final input = tester.widget<TextField>(
      find.byKey(const Key('history-search-input')),
    );
    expect(input.controller?.text, '漫画');
    expect(
      tester.getTopLeft(find.text('漫画乙')).dy,
      lessThan(tester.getTopLeft(find.text('漫画甲')).dy),
    );
  });
}

class _DelayedHistoryRepository extends MemoryHistoryRepository {
  _DelayedHistoryRepository(super.initial);

  final firstPage = Completer<void>();
  final nextPage = Completer<void>();

  @override
  Future<HistoryQueryPage> query(HistoryQuery query) async {
    await (query.cursor == null ? firstPage.future : nextPage.future);
    return super.query(query);
  }
}

Widget _testApp({
  required HistoryController controller,
  required DateTime now,
  Locale locale = const Locale('zh'),
  ThemeData? theme,
  double textScale = 1,
  HistoryEntryOpenCallback? onOpenEntry,
}) {
  return ProviderScope(
    child: LocalizedTestApp(
      locale: locale,
      theme: theme ?? AppTheme.light(),
      builder: (context, child) {
        return MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        );
      },
      home: HistoryPage(
        controller: controller,
        clock: _FixedHistoryClock(now),
        onOpenEntry:
            onOpenEntry ?? (context, entry) async => const HistoryOpenSuccess(),
        thumbnailBuilder: (context, entry) {
          return SizedBox(
            key: ValueKey<String>('fixture-thumbnail-${entry.target}'),
            width: HistoryThumbnail.width,
            height: HistoryThumbnail.height,
          );
        },
      ),
    ),
  );
}

List<HistoryEntry> _fixtures(DateTime now) {
  return <HistoryEntry>[
    historyEntry(
      type: HistoryTargetType.thread,
      id: '100',
      title: '论坛帖子',
      contextLabel: '综合区',
      visitedAt: now,
      page: 2,
    ),
    historyEntry(
      type: HistoryTargetType.comic,
      id: 'comic:1',
      title: '漫画作品',
      contextLabel: '第 12 话',
      visitedAt: now.subtract(const Duration(minutes: 1)),
      sourceTid: '527325',
    ),
    historyEntry(
      type: HistoryTargetType.novel,
      id: 'novel:1',
      title: '小说作品',
      contextLabel: '上次阅读',
      visitedAt: now.subtract(const Duration(minutes: 2)),
    ),
  ];
}

HistoryEntry _blogFixture(DateTime now) {
  return historyEntry(
    type: HistoryTargetType.blog,
    id: '101:23',
    title: '日志原文',
    contextLabel: '作者原名',
    visitedAt: now,
  );
}

class _FixedHistoryClock implements HistoryClock {
  const _FixedHistoryClock(this.value);

  final DateTime value;

  @override
  DateTime now() => value;
}
