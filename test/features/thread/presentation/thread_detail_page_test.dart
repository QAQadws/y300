import 'dart:async';

import 'package:flutter/material.dart';

import '../../../test_support/localized_test_app.dart';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:y300/app/theme/app_theme.dart';

import 'package:y300/core/network/api_result.dart';
import 'package:y300/features/cache/data/providers/image_cache_providers.dart';
import 'package:yamibo_forum_client/yamibo_forum_client_contracts.dart'
    hide ThreadPostRatingsRepository;
import 'package:y300/core/network/yamibo_forum_client_provider.dart';
import 'package:y300/core/network/yamibo/yamibo_session_snapshot.dart';
import 'package:y300/core/network/yamibo/yamibo_session_store.dart';

import 'package:y300/features/thread/data/services/thread_post_locator.dart';
import 'package:y300/features/thread/domain/models/thread_post_target.dart';
import 'package:y300/features/thread/presentation/thread_detail_controller.dart';
import 'package:y300/features/thread/presentation/html_rendering/thread_post_html_first_body.dart';
import 'package:y300/features/thread/presentation/thread_detail_page.dart';
import 'package:y300/features/thread/presentation/thread_detail_state.dart';
import 'package:y300/features/thread/presentation/widgets/thread_detail_theme.dart';
import 'package:y300/features/thread/presentation/widgets/thread_detail_widgets.dart';
import 'package:y300/features/forum/presentation/widgets/forum_display_theme.dart';
import 'package:y300/l10n/app_localizations.dart';
import 'package:y300/shared/widgets/forum_cached_avatar.dart';

import '../test_support/thread_detail_page_test_support.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('ThreadDetailPage', () {
    for (final change in ['completed', 'identity']) {
      for (final succeeds in [true, false]) {
        testWidgets(
          'append reconciles post loads after $change success=$succeeds',
          (tester) async {
            final append = Completer<ApiResult<ThreadDetailData>>();
            Future<ApiResult<ThreadDetailData>> readPage(
              String tid,
              int page,
            ) async {
              if (page == 2) return append.future;
              return ApiSuccess(threadPostLoadingTestData(tid, page));
            }

            final repository = FakeThreadRepository(readPage);
            final ratings = ControlledThreadPostRatingsRepository();
            final comments = FakePagedCommentsRepository(
              (query) async => DataReadSuccess(
                data: ThreadPostCommentsPage(
                  tid: query.tid,
                  pid: query.pid,
                  page: query.page,
                  comments: const [
                    ThreadPostCommentEntry(
                      author: 'test',
                      message: 'private continuation',
                      dateline: '',
                      commentId: '901',
                    ),
                  ],
                  nextPage: null,
                ),
                capabilities: commentsCapabilities,
                metadata: const DataReadMetadata.network(),
              ),
            );
            final sessions = YamiboSessionStore();
            await tester.pumpWidget(
              buildThreadDetailTestApp(
                repository,
                postRatingsRepository: ratings,
                additionalOverrides: [
                  yamiboForumClientProvider.overrideWithValue(
                    clientWithPagedComments(comments),
                  ),
                  yamiboSessionStoreProvider.overrideWithValue(sessions),
                ],
              ),
            );
            await tester.pumpAndSettle();
            final container = ProviderScope.containerOf(
              tester.element(find.byType(ThreadDetailPage)),
            );
            const args = ThreadDetailArgs(tid: '100', subject: '测试主题');
            final controller = container.read(
              threadDetailControllerProvider(args).notifier,
            );
            final post = container
                .read(threadDetailControllerProvider(args))
                .requireValue
                .posts
                .first;
            Future<void> loadChildren() async {
              final ratingLoad = controller.loadAllRatings(post);
              ratings.completeSuccess();
              await ratingLoad;
              await controller.loadMoreComments(post);
            }

            if (change == 'identity') await loadChildren();
            final loadingMore = controller.loadMore();
            if (change == 'completed') {
              await loadChildren();
            } else {
              sessions.saveExtracted(
                YamiboSessionSnapshot(
                  isLoggedIn: true,
                  uid: 'new-owner',
                  username: 'test',
                  formhash: '',
                  updatedAt: DateTime(2026, 1, 1),
                  source: 'test',
                ),
              );
            }
            final latest = container
                .read(threadDetailControllerProvider(args))
                .requireValue;
            if (change == 'identity') expect(latest.commentsByPostId, isEmpty);
            append.complete(
              succeeds
                  ? ApiSuccess(threadPostLoadingTestData('100', 2))
                  : const ApiFailure(
                      ApiError(
                        type: ApiErrorType.network,
                        message: 'append failure',
                      ),
                    ),
            );
            await loadingMore;
            await tester.pumpAndSettle();
            final result = container
                .read(threadDetailControllerProvider(args))
                .requireValue;
            expect(result.ratingsByPostId, same(latest.ratingsByPostId));
            expect(result.commentsByPostId, same(latest.commentsByPostId));
            expect(
              result.ratingsByPostId['200']!.status,
              ThreadPostRatingsLoadStatus.loaded,
            );
            expect(result.commentsByPostId.isEmpty, change == 'identity');
          },
        );
      }
    }

    testWidgets(
      'provider rebuild retires both old loaders and creates fresh owners',
      (tester) async {
        final ratings = ControlledThreadPostRatingsRepository();
        final pendingComments =
            Completer<
              DataReadResult<
                ThreadPostCommentsPage,
                ThreadPostCommentsReadCapabilities
              >
            >();
        final comments = FakePagedCommentsRepository(
          (query) => pendingComments.future,
        );
        final repository = FakeThreadRepository(
          (String tid, int page) async =>
              ApiSuccess(threadPostLoadingTestData(tid, page)),
        );
        await tester.pumpWidget(
          buildThreadDetailTestApp(
            repository,
            postRatingsRepository: ratings,
            additionalOverrides: [
              yamiboForumClientProvider.overrideWithValue(
                clientWithPagedComments(comments),
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();
        final container = ProviderScope.containerOf(
          tester.element(find.byType(ThreadDetailPage)),
        );
        const args = ThreadDetailArgs(tid: '100', subject: '测试主题');
        final controller = container.read(
          threadDetailControllerProvider(args).notifier,
        );
        final post = container
            .read(threadDetailControllerProvider(args))
            .requireValue
            .posts
            .first;
        final oldRating = controller.loadAllRatings(post);
        final oldComments = controller.loadMoreComments(post);
        container.invalidate(threadDetailControllerProvider(args));
        await tester.pumpAndSettle();
        ratings.completeSuccess();
        pendingComments.complete(
          DataReadSuccess(
            data: const ThreadPostCommentsPage(
              tid: '100',
              pid: '200',
              page: 2,
              comments: [],
              nextPage: null,
            ),
            capabilities: commentsCapabilities,
            metadata: const DataReadMetadata.network(),
          ),
        );
        await Future.wait([oldRating, oldComments]);
        final replaced = container
            .read(threadDetailControllerProvider(args))
            .requireValue;
        expect(replaced.ratingsByPostId, isEmpty);
        expect(replaced.commentsByPostId, isEmpty);
        final current = container.read(
          threadDetailControllerProvider(args).notifier,
        );
        await current.loadAllRatings(replaced.posts.first);
        await current.loadMoreComments(replaced.posts.first);
        expect(ratings.loadCount, 2);
        expect(comments.queries, hasLength(2));
        expect(
          container
              .read(threadDetailControllerProvider(args))
              .requireValue
              .ratingsByPostId['200']!
              .status,
          ThreadPostRatingsLoadStatus.loaded,
        );
      },
    );

    testWidgets('late reading close cannot pop a rebound thread owner', (
      tester,
    ) async {
      final repository = FakeThreadRepository(
        (String tid, int page) async => ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '33',
            subject: 'bound',
            author: 'Author',
            replies: 0,
            views: 1,
            currentPage: page,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: '200',
                author: 'Author',
                authorId: '10',
                message: '<p>body</p>',
                number: 1,
                isFirst: true,
                dateline: '',
              ),
            ],
          ),
        ),
      );
      final oldObserver = ReadingLifecycleObserver();
      final nextObserver = ReadingLifecycleObserver();
      var observer = oldObserver;
      var tid = '100';
      StateSetter? changeRoute;
      await tester.pumpWidget(
        buildThreadDetailTestApp(
          repository,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                key: const Key('reading-test-home'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => StatefulBuilder(
                      builder: (context, setState) {
                        changeRoute = setState;
                        return ThreadDetailPage(
                          key: const Key('reading-owner'),
                          tid: tid,
                          targetPid: '200',
                          bodyReadingObserver: observer,
                        );
                      },
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('reading-test-home')));
      await tester.pumpAndSettle();
      final gate = Completer<void>();
      oldObserver.flushGate = gate;
      await tester.tap(find.byType(BackButton));
      await tester.pump();
      expect(oldObserver.flushCalls, greaterThan(0));
      changeRoute!(() {
        observer = nextObserver;
        tid = '101';
      });
      await tester.pumpAndSettle();
      gate.complete();
      await tester.pumpAndSettle();
      expect(
        tester.widget<ThreadDetailPage>(find.byType(ThreadDetailPage)).tid,
        '101',
      );
      expect(nextObserver.retired, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('bound system back flushes before retiring the reading route', (
      tester,
    ) async {
      final repository = FakeThreadRepository(
        (String tid, int page) async =>
            ApiSuccess(threadNavigationTestData(page, pid: '200')),
      );
      final observer = ReadingLifecycleObserver();
      await tester.pumpWidget(
        buildThreadDetailTestApp(
          repository,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                key: const Key('reading-test-home'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ThreadDetailPage(
                      tid: '100',
                      targetPid: '200',
                      bodyReadingObserver: observer,
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('reading-test-home')));
      await tester.pumpAndSettle();
      final gate = Completer<void>();
      observer.flushGate = gate;
      final back = tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byType(ThreadDetailPage), findsOneWidget);
      expect(observer.retired, isFalse);
      gate.complete();
      await back;
      await tester.pumpAndSettle();
      expect(find.byType(ThreadDetailPage), findsNothing);
      expect(observer.retired, isTrue);
    });

    testWidgets('empty interaction hint belongs only to body-end target', (
      tester,
    ) async {
      final state = ThreadDetailPageState.initial(tid: '100', subject: 'Title')
          .copyWith(
            posts: [
              ThreadPost(
                pid: '200',
                author: 'Alice',
                authorId: '10',
                message: '<p>Body</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          );
      Widget content(ThreadPostLanding landing) => ProviderScope(
        overrides: [
          imageCacheServiceProvider.overrideWithValue(NoopImageCacheService()),
        ],
        child: LocalizedTestApp(
          home: Scaffold(
            body: ThreadDetailContent(
              state: state,
              targetPid: '200',
              landing: landing,
              imageReferer:
                  'https://bbs.example.test/forum.php?mod=viewthread&tid=100',
              onLoadPreviousPage: () {},
              onLoadNextPage: () {},
              onLoadPageNumber: (_) {},
              onOpenAuthorProfile: (_) {},
              onOpenCommentAuthorProfile: (_) {},
              onCopyActionUrl: (_, _) {},
              onOpenPostLink: (_) {},
              onOpenPostActions: (_) {},
              onTogglePollOption: (_, _) {},
              onSubmitPollVote: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpWidget(content(ThreadPostLanding.bodyEnd));
      await tester.pump();
      final l10n = AppLocalizations.of(
        tester.element(find.byType(ThreadDetailContent)),
      );
      expect(find.text(l10n.threadInteractionsEmpty), findsOneWidget);
      await tester.pumpWidget(content(ThreadPostLanding.top));
      await tester.pump();
      expect(find.text(l10n.threadInteractionsEmpty), findsNothing);
    });

    testWidgets(
      'target recovery invalidates a same-page snapshot and commits only verified history',
      (tester) async {
        final cache = FakeNativePageCacheInvalidationService();
        final history = RecordingHistoryVisitRecorder();
        final locator = FakeThreadPostLocator(
          const ThreadPostLocation(tid: '100', pid: '200', page: 2, url: ''),
        );
        final repository = FakeThreadRepository.withQuery((
          tid,
          page,
          query,
        ) async {
          expect(query, isEmpty);
          return ApiSuccess(
            threadNavigationTestData(
              page,
              pid: cache.invalidatedThreadIds.isEmpty || page == 3
                  ? '199'
                  : '200',
            ),
          );
        });
        await tester.pumpWidget(
          buildThreadDetailTestApp(
            repository,
            threadPostLocator: locator,
            pageCacheInvalidationService: cache,
            historyVisitRecorder: history,
            home: const ThreadDetailPage(
              tid: '100',
              initialPage: 2,
              targetPid: '200',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(repository.queryHistory, hasLength(2));
        expect(cache.invalidatedThreadIds, ['100']);
        expect(locator.calls, 1);
        expect(find.byKey(const Key('thread-post-card-200')), findsOneWidget);
        expect(history.drafts, hasLength(1));
        final container = ProviderScope.containerOf(
          tester.element(find.byType(ThreadDetailPage)),
        );
        await container
            .read(
              threadDetailControllerProvider(
                const ThreadDetailArgs(
                  tid: '100',
                  initialPage: 2,
                  targetPid: '200',
                ),
              ).notifier,
            )
            .loadPage(3);
        await tester.pumpAndSettle();
        expect(locator.calls, 1);
        expect(repository.queryHistory, hasLength(3));
        expect(find.byKey(const Key('thread-post-card-199')), findsOneWidget);
      },
    );

    testWidgets('body-end target consumes the initial detail handoff once', (
      tester,
    ) async {
      final handoff = PageHandoff();
      final history = RecordingHistoryVisitRecorder();
      final repository = HandoffThreadRepository(handoff);
      await tester.pumpWidget(
        buildThreadDetailTestApp(
          repository,
          historyVisitRecorder: history,
          home: ThreadDetailPage(
            tid: '100',
            initialPage: 3,
            targetPid: '200',
            landing: ThreadPostLanding.bodyEnd,
            initialHandoff: handoff,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(repository.handoffReads, 1);
      expect(repository.ordinaryReads, 0);
      expect(
        find.byKey(const Key('thread-post-body-entry-200')),
        findsOneWidget,
      );
      expect(history.drafts, hasLength(1));
    });

    testWidgets(
      'unconfirmed target stops, retry is bounded and home requires user action',
      (tester) async {
        final history = RecordingHistoryVisitRecorder();
        final locator = FakeThreadPostLocator(
          const ThreadPostLocation(tid: '100', pid: '200', page: 3, url: ''),
        );
        final repository = FakeThreadRepository(
          (tid, page) async =>
              ApiSuccess(threadNavigationTestData(page, pid: '199')),
        );
        await tester.pumpWidget(
          buildThreadDetailTestApp(
            repository,
            threadPostLocator: locator,
            historyVisitRecorder: history,
            home: const ThreadDetailPage(
              tid: '100',
              initialPage: 9,
              targetPid: '200',
            ),
          ),
        );
        await tester.pumpAndSettle();
        final l10n = AppLocalizations.of(
          tester.element(find.byType(ThreadDetailPage)),
        );
        expect(find.text(l10n.threadPostTargetUnconfirmed), findsOneWidget);
        expect(repository.queryHistory, hasLength(2));
        expect(history.drafts, isEmpty);
        await tester.tap(find.byKey(const Key('thread-detail-retry-button')));
        await tester.pumpAndSettle();
        expect(repository.queryHistory, hasLength(4));
        expect(locator.calls, 2);
        expect(history.drafts, isEmpty);
        await tester.tap(find.text(l10n.threadPostOpenHome));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<ThreadDetailPage>(find.byType(ThreadDetailPage))
              .targetPid,
          isNull,
        );
        expect(history.drafts, hasLength(1));
        expect(locator.calls, 2);
      },
    );

    testWidgets(
      'target network failure never relocates or exposes raw payload',
      (tester) async {
        final locator = FakeThreadPostLocator(null);
        final history = RecordingHistoryVisitRecorder();
        final repository = FakeThreadRepository(
          (tid, page) async => const ApiFailure<ThreadDetailData>(
            ApiError(
              type: ApiErrorType.network,
              message: 'private server payload',
            ),
          ),
        );
        await tester.pumpWidget(
          buildThreadDetailTestApp(
            repository,
            threadPostLocator: locator,
            historyVisitRecorder: history,
            home: const ThreadDetailPage(
              tid: '100',
              initialPage: 9,
              targetPid: '200',
            ),
          ),
        );
        await tester.pumpAndSettle();
        final l10n = AppLocalizations.of(
          tester.element(find.byType(ThreadDetailPage)),
        );
        expect(find.text(l10n.threadPostLocationNetworkFailed), findsOneWidget);
        expect(find.textContaining('private server payload'), findsNothing);
        expect(repository.queryHistory, hasLength(1));
        expect(locator.calls, 0);
        expect(history.drafts, isEmpty);
      },
    );

    testWidgets('cold entry keeps the title anchored until content is ready', (
      tester,
    ) async {
      final result = Completer<ApiResult<ThreadDetailData>>();
      final repository = FakeThreadRepository((tid, page) => result.future);
      final history = RecordingHistoryVisitRecorder();
      await tester.pumpWidget(
        buildThreadDetailTestApp(
          repository,
          historyVisitRecorder: history,
          home: const ThreadDetailPage(
            tid: '100',
            subject: '测试主题',
            initialForumName: 'fixture-forum',
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(ThreadDetailLoading), findsOneWidget);
      expect(find.text('fixture-forum'), findsOneWidget);
      expect(find.text('测试主题'), findsOneWidget);
      expect(find.byType(ThreadPostHtmlFirstBody), findsNothing);
      expect(find.byType(ForumCachedAvatar), findsNothing);
      expect(history.drafts, isEmpty);
      final titleRect = tester.getRect(find.text('测试主题'));
      final titleStyle = tester.widget<Text>(find.text('测试主题')).style;
      final statusFinder = find.byKey(const Key('thread-detail-loading-label'));
      final statusRect = tester.getRect(statusFinder);
      expect(
        find.descendant(
          of: find.byType(ThreadDetailLoading),
          matching: find.byType(DecoratedBox),
        ),
        findsNothing,
      );

      await tester.pump(const Duration(milliseconds: 299));
      expect(find.byType(LinearProgressIndicator), findsNothing);
      await tester.pump(const Duration(milliseconds: 1));
      expect(
        find.byKey(const Key('thread-detail-loading-progress')),
        findsOneWidget,
      );
      final l10n = AppLocalizations.of(
        tester.element(find.byType(ThreadDetailLoading)),
      );
      final status = tester.widget<Text>(
        find.byKey(const Key('thread-detail-loading-label')),
      );
      expect(status.data, l10n.threadDetailLoading);
      expect(status.style!.color!.a, greaterThan(0));
      expect(tester.getRect(find.text('测试主题')), titleRect);
      expect(tester.getRect(statusFinder), statusRect);

      result.complete(
        ApiSuccess(
          threadDetailTestData(
            tid: '100',
            posts: [
              threadTestPost(
                pid: 'entry-p1',
                author: 'fixture-user',
                authorId: '1',
                number: 1,
                isFirst: true,
                message: '<p>fixture-body</p>',
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ThreadDetailLoading), findsNothing);
      expect(
        find.byKey(const Key('thread-post-card-entry-p1')),
        findsOneWidget,
      );
      expect(tester.getRect(find.text('测试主题')), titleRect);
      expect(tester.widget<Text>(find.text('测试主题')).style, titleStyle);
      expect(repository.queryHistory, hasLength(1));
      expect(history.drafts, hasLength(1));
    });

    testWidgets('multiline entry title keeps its layout when content loads', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final subject = List.filled(3, '這是一個很長的測試標題').join();
      final result = Completer<ApiResult<ThreadDetailData>>();
      final repository = FakeThreadRepository((tid, page) => result.future);
      await tester.pumpWidget(
        buildThreadDetailTestApp(
          repository,
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.6)),
              child: ThreadDetailPage(tid: '100', subject: subject),
            ),
          ),
        ),
      );
      await tester.pump();
      final titleFinder = find.text(subject);
      final titleRect = tester.getRect(titleFinder);
      final titleStyle = tester.widget<Text>(titleFinder).style;
      List<Rect> lineBoxes() => tester
          .renderObject<RenderParagraph>(titleFinder)
          .getBoxesForSelection(
            TextSelection(baseOffset: 0, extentOffset: subject.length),
          )
          .map((box) => box.toRect())
          .toList();
      final linesBefore = lineBoxes();
      expect(linesBefore.length, greaterThan(1));
      result.complete(
        ApiSuccess(
          threadDetailTestData(
            tid: '100',
            subject: subject,
            posts: [
              threadTestPost(
                pid: 'multiline-p1',
                author: 'fixture-user',
                authorId: '1',
                number: 1,
                isFirst: true,
                message: '<p>fixture-body</p>',
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ThreadDetailLoading), findsNothing);
      expect(tester.getRect(titleFinder), titleRect);
      expect(tester.widget<Text>(titleFinder).style, titleStyle);
      expect(lineBoxes(), linesBefore);
      expect(repository.queryHistory, hasLength(1));
    });

    for (final initialSubject in ['', 'fixture-old-title']) {
      testWidgets(
        'loaded title replaces ${initialSubject.isEmpty ? 'missing' : 'outdated'} route title',
        (tester) async {
          final result = Completer<ApiResult<ThreadDetailData>>();
          final repository = FakeThreadRepository((tid, page) => result.future);
          await tester.pumpWidget(
            buildThreadDetailTestApp(
              repository,
              home: ThreadDetailPage(tid: '100', subject: initialSubject),
            ),
          );
          if (initialSubject.isEmpty) {
            expect(
              find.byKey(const Key('thread-detail-first-post-summary')),
              findsNothing,
            );
          } else {
            expect(find.text(initialSubject), findsOneWidget);
          }
          result.complete(
            ApiSuccess(
              threadDetailTestData(
                tid: '100',
                subject: 'fixture-current-title',
                posts: [
                  threadTestPost(
                    pid: 'updated-title-p1',
                    author: 'fixture-user',
                    authorId: '1',
                    number: 1,
                    isFirst: true,
                    message: '<p>fixture-body</p>',
                  ),
                ],
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('fixture-current-title'), findsOneWidget);
          expect(find.byType(ThreadDetailLoading), findsNothing);
          if (initialSubject.isNotEmpty) {
            expect(find.text(initialSubject), findsNothing);
          }
          expect(repository.queryHistory, hasLength(1));
        },
      );
    }

    testWidgets('fast entry does not wait for the loading indicator', (
      tester,
    ) async {
      final result = Completer<ApiResult<ThreadDetailData>>();
      final repository = FakeThreadRepository((tid, page) => result.future);
      await tester.pumpWidget(buildThreadDetailTestApp(repository));
      await tester.pump(const Duration(milliseconds: 40));
      result.complete(
        ApiSuccess(
          threadDetailTestData(
            tid: '100',
            posts: [
              threadTestPost(
                pid: 'fast-p1',
                author: 'fixture-user',
                authorId: '1',
                number: 1,
                isFirst: true,
                message: '<p>fixture-body</p>',
              ),
            ],
          ),
        ),
      );
      await waitForThreadEntry(tester);
      expect(find.byType(ThreadDetailLoading), findsNothing);
      expect(find.byKey(const Key('thread-post-card-fast-p1')), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        find.byKey(const Key('thread-detail-loading-progress')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'fast network entry fades in while fast snapshot cache appears immediately',
      (tester) async {
        double readEntryOpacity() => tester
            .widget<Opacity>(
              find.byKey(const Key('thread-detail-entry-content')),
            )
            .opacity;

        // 1. Fast network response (< 300ms) fades in without flashing loading.
        final networkResult = Completer<ApiResult<ThreadDetailData>>();
        final networkRepository = FakeThreadRepository(
          (tid, page) => networkResult.future,
          metadata: const DataReadMetadata.network(),
        );
        await tester.pumpWidget(buildThreadDetailTestApp(networkRepository));
        await tester.pump(const Duration(milliseconds: 180));
        networkResult.complete(
          ApiSuccess(
            threadDetailTestData(
              tid: '100',
              posts: [
                threadTestPost(
                  pid: 'net-fast-p1',
                  author: 'fixture-user',
                  authorId: '1',
                  number: 1,
                  isFirst: true,
                  message: '<p>fixture-network-body</p>',
                ),
              ],
            ),
          ),
        );
        // Pump in 16ms frames until reveal starts; the first non-zero opacity
        // must be strictly in (0, 1), proving a real fade-in occurred.
        var firstNonZeroNetworkOpacity = 0.0;
        for (var i = 0; i < 20 && firstNonZeroNetworkOpacity == 0.0; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(find.byType(LinearProgressIndicator), findsNothing);
          firstNonZeroNetworkOpacity = readEntryOpacity();
        }
        expect(firstNonZeroNetworkOpacity, inExclusiveRange(0, 1));
        await tester.pumpAndSettle();
        expect(find.byType(LinearProgressIndicator), findsNothing);
        expect(find.byType(ThreadDetailLoading), findsNothing);
        expect(
          find.byKey(const Key('thread-post-card-net-fast-p1')),
          findsOneWidget,
        );

        // 2. Fast fresh snapshot cache (< 300ms) reveals immediately without fade.
        final cacheResult = Completer<ApiResult<ThreadDetailData>>();
        final cacheRepository = FakeThreadRepository(
          (tid, page) => cacheResult.future,
          metadata: const DataReadMetadata(
            origin: DataReadOrigin.freshSnapshot,
            freshness: DataReadFreshness.freshCache,
          ),
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(buildThreadDetailTestApp(cacheRepository));
        await tester.pump(const Duration(milliseconds: 80));
        cacheResult.complete(
          ApiSuccess(
            threadDetailTestData(
              tid: '100',
              posts: [
                threadTestPost(
                  pid: 'cache-fast-p1',
                  author: 'fixture-user',
                  authorId: '1',
                  number: 1,
                  isFirst: true,
                  message: '<p>fixture-cache-body</p>',
                ),
              ],
            ),
          ),
        );
        var firstNonZeroCacheOpacity = 0.0;
        for (var i = 0; i < 20 && firstNonZeroCacheOpacity == 0.0; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          firstNonZeroCacheOpacity = readEntryOpacity();
        }
        expect(firstNonZeroCacheOpacity, 1);
        expect(find.byType(ThreadDetailLoading), findsNothing);
        expect(
          find.byKey(const Key('thread-post-card-cache-fast-p1')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'back navigation stays available while a cold read is pending',
      (tester) async {
        final result = Completer<ApiResult<ThreadDetailData>>();
        final repository = FakeThreadRepository((tid, page) => result.future);
        final history = RecordingHistoryVisitRecorder();
        await tester.pumpWidget(
          buildThreadDetailTestApp(
            repository,
            historyVisitRecorder: history,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  key: const Key('fixture-open-thread'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          const ThreadDetailPage(tid: '100', subject: '测试主题'),
                    ),
                  ),
                  child: const Text('fixture-list-entry'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const Key('fixture-open-thread')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byType(ThreadDetailLoading), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.byType(ThreadDetailPage), findsNothing);
        expect(find.byKey(const Key('fixture-open-thread')), findsOneWidget);
        result.complete(
          ApiSuccess(
            threadDetailTestData(
              tid: '100',
              posts: [
                threadTestPost(
                  pid: 'late-entry',
                  author: 'fixture-user',
                  authorId: '1',
                  number: 1,
                  isFirst: true,
                  message: '<p>fixture-body</p>',
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(ThreadDetailLoading), findsNothing);
        expect(history.drafts, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'failure and retry preserve the title and restart the status delay',
      (tester) async {
        final first = Completer<ApiResult<ThreadDetailData>>();
        final retry = Completer<ApiResult<ThreadDetailData>>();
        var requests = 0;
        final repository = FakeThreadRepository((tid, page) {
          return ++requests == 1 ? first.future : retry.future;
        });
        await tester.pumpWidget(buildThreadDetailTestApp(repository));
        final titleRect = tester.getRect(find.text('测试主题'));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(LinearProgressIndicator), findsOneWidget);
        first.complete(
          const ApiFailure(
            ApiError(type: ApiErrorType.network, message: 'fixture-failure'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(ThreadDetailLoading), findsNothing);
        expect(find.byType(LinearProgressIndicator), findsNothing);
        expect(tester.getRect(find.text('测试主题')), titleRect);
        expect(
          tester
              .getTopLeft(find.byKey(const Key('thread-detail-retry-button')))
              .dy,
          greaterThan(titleRect.bottom),
        );
        await tester.tap(find.byKey(const Key('thread-detail-retry-button')));
        await tester.pump();
        expect(find.byType(ThreadDetailLoading), findsOneWidget);
        expect(tester.getRect(find.text('测试主题')), titleRect);
        expect(find.byType(LinearProgressIndicator), findsNothing);
        await tester.pump(const Duration(milliseconds: 299));
        expect(find.byType(LinearProgressIndicator), findsNothing);
        await tester.pump(const Duration(milliseconds: 1));
        expect(find.byType(LinearProgressIndicator), findsOneWidget);
        retry.complete(
          ApiSuccess(
            threadDetailTestData(
              tid: '100',
              posts: [
                threadTestPost(
                  pid: 'retry-p1',
                  author: 'fixture-user',
                  authorId: '1',
                  number: 1,
                  isFirst: true,
                  message: '<p>fixture-body</p>',
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(ThreadDetailLoading), findsNothing);
        expect(
          find.byKey(const Key('thread-post-card-retry-p1')),
          findsOneWidget,
        );
        expect(requests, 2);
        expect(tester.getRect(find.text('测试主题')), titleRect);
      },
    );

    testWidgets('unexpected read errors offer retry instead of an empty page', (
      tester,
    ) async {
      Future<ApiResult<ThreadDetailData>> load(String tid, int page) async {
        throw StateError('private-fixture-error');
      }

      final repository = FakeThreadRepository(load);
      await tester.pumpWidget(buildThreadDetailTestApp(repository));
      await tester.pumpAndSettle();
      expect(find.byType(ThreadDetailLoading), findsNothing);
      expect(
        find.byKey(const Key('thread-detail-retry-button')),
        findsOneWidget,
      );
      expect(find.textContaining('private-fixture-error'), findsNothing);
      expect(find.text('测试主题'), findsOneWidget);
    });

    test('light chip background follows forum list thread tag chip', () {
      final theme = AppTheme.light();
      final detailPalette = ThreadDetailNativePalette.resolve(theme);
      final displayPalette = ForumDisplayThemePalette.resolve(theme);

      expect(
        detailPalette.chipBackground,
        displayPalette.surfaceContainerHigh.withValues(alpha: 0.42),
      );
    });

    test('dark content accent uses a readable color-scheme role', () {
      final theme = AppTheme.dark();
      final palette = ThreadDetailNativePalette.resolve(theme);

      expect(palette.accent, theme.colorScheme.primary);
      expect(palette.onAccent, theme.colorScheme.onPrimary);
      expect(palette.accent, isNot(theme.appBarTheme.backgroundColor));
      expect(
        contrastRatio(palette.accent, palette.panelBackground),
        greaterThanOrEqualTo(4.5),
      );
    });

    testWidgets('uses initial forum name before parsed thread detail arrives', (
      tester,
    ) async {
      final repository = FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          threadDetailTestData(
            tid: tid,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message: '<p>缓存正文</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: threadDetailTestOverrides(repository),
          child: const LocalizedTestApp(
            home: ThreadDetailPage(
              tid: '100',
              subject: '测试主题',
              initialForumName: '公告区',
            ),
          ),
        ),
      );

      await tester.pump();

      expect(appBarTitleText('公告区'), findsOneWidget);
      expect(appBarTitleText('帖子详情'), findsNothing);

      await tester.pumpAndSettle();

      expect(find.byKey(const Key('thread-post-card-p1')), findsOneWidget);
      expect(appBarTitleText('公告区'), findsOneWidget);
    });
  });
}
