import 'dart:async';
import 'dart:io' as io;

import 'package:flutter/material.dart';

import '../../../test_support/localized_test_app.dart';

import 'package:flutter/rendering.dart'
    show RenderAspectRatio, RenderParagraph, ScrollCacheExtent;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' as riverpod_misc;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:y300/app/localization/app_server_content_conversion_provider.dart';
import 'package:y300/app/theme/app_theme.dart';
import 'package:y300/features/auth/application/auth_session_controller.dart';
import 'package:y300/features/profile/data/providers/profile_read_providers.dart';
import 'package:y300/features/profile/presentation/user_profile_page.dart';
import 'package:y300/features/auth/application/verified_session_owner.dart';

import '../../profile/test_support/profile_repository_fixture.dart';

import 'package:y300/core/data_source/api_result_data_read_adapter.dart';
import 'package:y300/core/media/device_memory_profile.dart';
import 'package:y300/core/network/api_result.dart';
import 'package:y300/core/network/cookie_store.dart';
import 'package:y300/core/network/webview_cookie_sync_service.dart';
import 'package:y300/features/cache/data/providers/image_cache_providers.dart';
import 'package:y300/features/cache/domain/models/forum_image_load_spec.dart';
import 'package:y300/features/cache/domain/models/forum_image_dimensions.dart';
import 'package:y300/features/cache/domain/services/forum_image_dimension_index.dart';
import 'package:y300/features/cache/domain/models/image_cache_models.dart';
import 'package:yamibo_forum_client/yamibo_forum_client_contracts.dart'
    hide ThreadPostRatingsRepository;
import 'package:yamibo_forum_client/yamibo_forum_client.dart' as forum_client;
import 'package:y300/core/network/yamibo_forum_client_provider.dart';
import 'package:y300/core/network/yamibo/yamibo_session_snapshot.dart';
import 'package:y300/core/network/yamibo/yamibo_session_store.dart';
import 'package:y300/features/cache/domain/services/forum_image_precache_service.dart';
import 'package:y300/features/cache/domain/services/image_cache_service.dart';
import 'package:y300/features/cache/presentation/widgets/cached_library_image.dart';
import 'package:y300/features/cache/domain/services/native_page_cache_invalidation_service.dart';
import 'package:y300/features/favorites/data/providers/favorite_directory_providers.dart';
import 'package:y300/features/forum/presentation/webview/forum_webview_driver.dart';
import 'package:y300/features/forum/presentation/webview/forum_webview_page.dart';
import 'package:y300/features/history/data/providers/history_providers.dart';
import 'package:y300/features/history/domain/models/history_models.dart';
import 'package:y300/features/history/domain/services/history_diagnostic_recorder.dart';
import 'package:y300/features/history/domain/services/history_visit_recorder.dart';
import 'package:y300/features/composer_shared/domain/repositories/composer_draft_repository.dart';
import 'package:y300/features/composer_shared/data/services/composer_image_picker.dart';
import 'package:y300/features/composer_shared/data/providers/composer_providers.dart';
import 'package:y300/features/composer_shared/domain/models/composer_attachment_models.dart';
import 'package:y300/features/composer_shared/domain/models/composer_draft_models.dart';
import 'package:y300/features/composer_shared/domain/services/composer_image_upload_coordinator.dart';

import '../../../support/favorite_command_test_support.dart';

import 'package:y300/features/novel/data/models/novel_models.dart';
import 'package:y300/features/novel/data/providers/novel_providers.dart';
import 'package:y300/features/novel/data/repositories/novel_repository.dart';
import 'package:y300/features/novel/domain/models/novel_reader_marks.dart';
import 'package:y300/features/reader_shared/domain/continuous_image/continuous_image.dart';
import 'package:y300/features/reader_shared/domain/rich_text/text_conversion/text_converter.dart';
import 'package:y300/features/reader_shared/domain/rich_text/text_conversion/text_converter_factory.dart';
import 'package:y300/features/reader_shared/domain/rich_text/text_conversion/text_conversion_mode.dart';
import 'package:y300/features/reply/data/providers/reply_providers.dart';
import 'package:y300/features/tags/data/repositories/forum_tag_repository.dart';
import 'package:y300/features/tags/data/providers/tag_providers.dart';
import 'package:y300/features/tags/domain/forum_tag_lookup.dart';
import 'package:y300/features/tags/domain/forum_tag_models.dart';
import 'package:y300/features/thread/data/providers/thread_favorite_providers.dart';
import 'package:y300/features/thread/data/providers/thread_interaction_providers.dart';
import 'package:y300/features/thread/data/services/thread_post_locator.dart';
import 'package:y300/features/thread/data/repositories/thread_post_ratings_repository.dart';
import 'package:y300/features/thread/data/providers/thread_repository_providers.dart';
import 'package:y300/features/thread/domain/models/thread_favorite_models.dart';
import 'package:y300/features/thread/domain/models/thread_image_open_models.dart';
import 'package:y300/features/thread/domain/models/thread_image_reader_exit_result.dart';
import 'package:y300/features/thread/domain/models/thread_post_target.dart';
import 'package:y300/features/thread/domain/services/thread_favorite_action_service.dart';
import 'package:y300/features/thread/presentation/thread_detail_controller.dart';
import 'package:y300/features/content_rendering_shared/content_rendering.dart';
import 'package:y300/features/thread/presentation/html_rendering/thread_post_html_first_body.dart';
import 'package:y300/features/thread/presentation/thread_image_reader_page.dart';
import 'package:y300/features/thread/presentation/thread_detail_page.dart';
import 'package:y300/features/thread/presentation/thread_detail_state.dart';
import 'package:y300/features/thread/presentation/widgets/thread_detail_theme.dart';
import 'package:y300/features/thread/presentation/widgets/thread_detail_widgets.dart';
import 'package:y300/features/forum/presentation/widgets/forum_display_theme.dart';
import 'package:y300/l10n/app_localizations.dart';
import 'package:y300/shared/widgets/app_popup_menu.dart';
import 'package:y300/shared/widgets/forum_cached_avatar.dart';
import 'package:y300/shared/widgets/forum_default_avatar.dart';
import 'package:y300/shared/widgets/forum_content_spacing.dart';
import 'package:y300/shared/widgets/forum_native_surface.dart';
import 'package:y300/shared/widgets/forum_pull_to_refresh.dart';
import 'package:y300/features/thread/domain/contracts/thread_body_reading_observer.dart';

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
              return ApiSuccess(_postLoadingTestData(tid, page));
            }

            final repository = _FakeThreadRepository(readPage);
            final ratings = _ControlledThreadPostRatingsRepository();
            final comments = _FakePagedCommentsRepository(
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
              _buildTestApp(
                repository,
                postRatingsRepository: ratings,
                additionalOverrides: [
                  yamiboForumClientProvider.overrideWithValue(
                    _clientWithPagedComments(comments),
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
                  ? ApiSuccess(_postLoadingTestData('100', 2))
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
        final ratings = _ControlledThreadPostRatingsRepository();
        final pendingComments =
            Completer<
              DataReadResult<
                ThreadPostCommentsPage,
                ThreadPostCommentsReadCapabilities
              >
            >();
        final comments = _FakePagedCommentsRepository(
          (query) => pendingComments.future,
        );
        final repository = _FakeThreadRepository(
          (String tid, int page) async =>
              ApiSuccess(_postLoadingTestData(tid, page)),
        );
        await tester.pumpWidget(
          _buildTestApp(
            repository,
            postRatingsRepository: ratings,
            additionalOverrides: [
              yamiboForumClientProvider.overrideWithValue(
                _clientWithPagedComments(comments),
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
      final repository = _FakeThreadRepository(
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
      final oldObserver = _ReadingLifecycleObserver();
      final nextObserver = _ReadingLifecycleObserver();
      var observer = oldObserver;
      var tid = '100';
      StateSetter? changeRoute;
      await tester.pumpWidget(
        _buildTestApp(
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
      final repository = _FakeThreadRepository(
        (String tid, int page) async =>
            ApiSuccess(_navigationData(page, pid: '200')),
      );
      final observer = _ReadingLifecycleObserver();
      await tester.pumpWidget(
        _buildTestApp(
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

    testWidgets(
      'loads one comment page, deduplicates IDs, and retries failure',
      (tester) async {
        final pending =
            Completer<
              DataReadResult<
                ThreadPostCommentsPage,
                ThreadPostCommentsReadCapabilities
              >
            >();
        var thirdAttempts = 0;
        final comments = _FakePagedCommentsRepository((query) async {
          if (query.page == 2) return pending.future;
          thirdAttempts++;
          if (thirdAttempts == 1) {
            return const DataReadFailure(
              kind: DataReadFailureKind.network,
              code: 'offline',
              diagnosticMessage: 'offline',
            );
          }
          if (thirdAttempts == 2) {
            return const DataReadFailure(
              kind: DataReadFailureKind.unauthorized,
              code: 'thread_post_comments_login_required',
              diagnosticMessage: 'thread_post_comments_login_required',
            );
          }
          if (thirdAttempts == 3) {
            return const DataReadFailure(
              kind: DataReadFailureKind.business,
              code: 'thread_post_comments_permission_denied',
              diagnosticMessage: 'thread_post_comments_permission_denied',
            );
          }
          return DataReadSuccess(
            data: const ThreadPostCommentsPage(
              tid: '100',
              pid: '200',
              page: 3,
              comments: [
                ThreadPostCommentEntry(
                  author: 'Carol',
                  message: 'Third page',
                  dateline: 'today',
                  commentId: '903',
                ),
              ],
              nextPage: null,
            ),
            capabilities: commentsCapabilities,
            metadata: const DataReadMetadata.network(),
          );
        });
        final client = _clientWithPagedComments(comments);
        final converter = _ThreadProjectionTestConverter(
          TextConversionMode.toTraditional,
        );
        final sessionStore = YamiboSessionStore()
          ..saveExtracted(
            YamiboSessionSnapshot(
              isLoggedIn: true,
              uid: '10',
              username: 'Alice',
              formhash: '',
              updatedAt: DateTime(2026, 1, 1),
              source: 'test',
            ),
          );
        final repository = _FakeThreadRepository(
          (String tid, int page) async => ApiSuccess(
            ThreadDetailData(
              tid: tid,
              fid: '33',
              subject: 'Comments',
              author: 'Alice',
              replies: 1,
              views: 1,
              currentPage: page,
              perPage: 20,
              posts: [
                ThreadPost(
                  pid: '200',
                  author: 'Alice',
                  authorId: '10',
                  message: '<p>Body</p>',
                  number: 1,
                  isFirst: true,
                  dateline: 'today',
                  commentNextPage: 2,
                  comments: const [
                    ThreadPostCommentEntry(
                      author: 'Alice',
                      message: 'First page',
                      dateline: 'today',
                      commentId: '901',
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
        await tester.pumpWidget(
          _buildTestApp(
            repository,
            additionalOverrides: [
              yamiboForumClientProvider.overrideWithValue(client),
              yamiboSessionStoreProvider.overrideWithValue(sessionStore),
              appServerContentConversionModeProvider.overrideWithValue(
                TextConversionMode.toTraditional,
              ),
              textConverterProvider.overrideWith((ref, mode) => converter),
            ],
          ),
        );
        await tester.pumpAndSettle();
        final l10n = AppLocalizations.of(
          tester.element(find.byType(ThreadDetailPage)),
        );
        expect(find.text(l10n.threadCommentLoadMore), findsOneWidget);
        await tester.tap(find.byKey(const Key('thread-comment-load-more')));
        await tester.pump();
        expect(comments.queries, hasLength(1));
        expect(find.text(l10n.threadCommentLoadingMore), findsOneWidget);
        pending.complete(
          DataReadSuccess(
            data: const ThreadPostCommentsPage(
              tid: '100',
              pid: '200',
              page: 2,
              comments: [
                ThreadPostCommentEntry(
                  author: 'Alice',
                  message: 'Duplicate',
                  dateline: 'today',
                  commentId: '901',
                ),
                ThreadPostCommentEntry(
                  author: 'Bob',
                  message: '软件内容',
                  dateline: 'today',
                  commentId: '902',
                ),
                ThreadPostCommentEntry(
                  author: 'Bob',
                  message: 'Duplicate again',
                  dateline: 'today',
                  commentId: '902',
                ),
              ],
              nextPage: 3,
            ),
            capabilities: commentsCapabilities,
            metadata: const DataReadMetadata.network(),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('軟體內容'), findsOneWidget);
        expect(find.text('Duplicate'), findsNothing);
        await tester.tap(find.byKey(const Key('thread-comment-load-more')));
        await tester.pumpAndSettle();
        expect(find.text('軟體內容'), findsOneWidget);
        expect(find.text(l10n.threadCommentRetry), findsOneWidget);
        expect(find.text(l10n.threadCommentLoadFailed), findsOneWidget);
        await tester.tap(find.byKey(const Key('thread-comment-load-more')));
        await tester.pumpAndSettle();
        expect(find.text(l10n.threadCommentLoginRequired), findsOneWidget);
        await tester.tap(find.byKey(const Key('thread-comment-load-more')));
        await tester.pumpAndSettle();
        expect(find.text(l10n.threadCommentPermissionDenied), findsOneWidget);
        await tester.tap(find.byKey(const Key('thread-comment-load-more')));
        await tester.pumpAndSettle();
        expect(comments.queries.map((query) => query.page), [2, 3, 3, 3, 3]);
        expect(find.text('Third page'), findsOneWidget);
        expect(find.byKey(const Key('thread-comment-load-more')), findsNothing);
        sessionStore.saveExtracted(
          YamiboSessionSnapshot(
            isLoggedIn: true,
            uid: '11',
            username: 'Bob',
            formhash: '',
            updatedAt: DateTime(2026, 1, 2),
            source: 'test',
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('軟體內容'), findsNothing);
        expect(find.text('Third page'), findsNothing);
        expect(find.text('First page'), findsOneWidget);
      },
    );
    testWidgets(
      'late comment page cannot attach to a replacement thread page',
      (tester) async {
        final pending =
            Completer<
              DataReadResult<
                ThreadPostCommentsPage,
                ThreadPostCommentsReadCapabilities
              >
            >();
        final comments = _FakePagedCommentsRepository((_) => pending.future);
        final repository = _FakeThreadRepository(
          (String tid, int page) async => ApiSuccess(
            ThreadDetailData(
              tid: tid,
              fid: '33',
              subject: 'Comments',
              author: 'Alice',
              replies: 1,
              views: 1,
              currentPage: page,
              perPage: 20,
              posts: [
                ThreadPost(
                  pid: page == 1 ? '200' : '201',
                  author: 'Alice',
                  authorId: '10',
                  message: '<p>Body</p>',
                  number: 1,
                  isFirst: true,
                  dateline: 'today',
                  commentNextPage: 2,
                ),
              ],
            ),
          ),
        );
        await tester.pumpWidget(
          _buildTestApp(
            repository,
            additionalOverrides: [
              yamiboForumClientProvider.overrideWithValue(
                _clientWithPagedComments(comments),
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
            .value!
            .posts
            .single;
        final loading = controller.loadMoreComments(post);
        await tester.pump();
        await controller.loadPage(2);
        pending.complete(
          DataReadSuccess(
            data: const ThreadPostCommentsPage(
              tid: '100',
              pid: '200',
              page: 2,
              comments: [
                ThreadPostCommentEntry(
                  author: 'Old',
                  message: 'Late',
                  dateline: 'today',
                  commentId: '902',
                ),
              ],
              nextPage: null,
            ),
            capabilities: commentsCapabilities,
            metadata: const DataReadMetadata.network(),
          ),
        );
        await loading;
        await tester.pumpAndSettle();
        final current = container
            .read(threadDetailControllerProvider(args))
            .value!;
        expect(current.posts.single.pid, '201');
        expect(current.commentsByPostId, isEmpty);
        expect(find.text('Late'), findsNothing);
      },
    );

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
          imageCacheServiceProvider.overrideWithValue(_NoopImageCacheService()),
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
        final cache = _FakeNativePageCacheInvalidationService();
        final history = _RecordingHistoryVisitRecorder();
        final locator = _FakeThreadPostLocator(
          const ThreadPostLocation(tid: '100', pid: '200', page: 2, url: ''),
        );
        final repository = _FakeThreadRepository((tid, page, query) async {
          expect(query, isEmpty);
          return ApiSuccess(
            _navigationData(
              page,
              pid: cache.invalidatedThreadIds.isEmpty || page == 3
                  ? '199'
                  : '200',
            ),
          );
        });
        await tester.pumpWidget(
          _buildTestApp(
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
      final handoff = _PageHandoff();
      final history = _RecordingHistoryVisitRecorder();
      final repository = _HandoffThreadRepository(handoff);
      await tester.pumpWidget(
        _buildTestApp(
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
        final history = _RecordingHistoryVisitRecorder();
        final locator = _FakeThreadPostLocator(
          const ThreadPostLocation(tid: '100', pid: '200', page: 3, url: ''),
        );
        final repository = _FakeThreadRepository(
          (tid, page) async => ApiSuccess(_navigationData(page, pid: '199')),
        );
        await tester.pumpWidget(
          _buildTestApp(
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
        final locator = _FakeThreadPostLocator(null);
        final history = _RecordingHistoryVisitRecorder();
        final repository = _FakeThreadRepository(
          (tid, page) async => const ApiFailure<ThreadDetailData>(
            ApiError(
              type: ApiErrorType.network,
              message: 'private server payload',
            ),
          ),
        );
        await tester.pumpWidget(
          _buildTestApp(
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
      final repository = _FakeThreadRepository((tid, page) => result.future);
      final history = _RecordingHistoryVisitRecorder();
      await tester.pumpWidget(
        _buildTestApp(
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
          _threadDetailData(
            tid: '100',
            posts: [
              _post(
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
      final repository = _FakeThreadRepository((tid, page) => result.future);
      await tester.pumpWidget(
        _buildTestApp(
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
          _threadDetailData(
            tid: '100',
            subject: subject,
            posts: [
              _post(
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
          final repository = _FakeThreadRepository(
            (tid, page) => result.future,
          );
          await tester.pumpWidget(
            _buildTestApp(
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
              _threadDetailData(
                tid: '100',
                subject: 'fixture-current-title',
                posts: [
                  _post(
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
      final repository = _FakeThreadRepository((tid, page) => result.future);
      await tester.pumpWidget(_buildTestApp(repository));
      await tester.pump(const Duration(milliseconds: 40));
      result.complete(
        ApiSuccess(
          _threadDetailData(
            tid: '100',
            posts: [
              _post(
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
      await _waitForThreadEntry(tester);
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
        final networkRepository = _FakeThreadRepository(
          (tid, page) => networkResult.future,
          metadata: const DataReadMetadata.network(),
        );
        await tester.pumpWidget(_buildTestApp(networkRepository));
        await tester.pump(const Duration(milliseconds: 180));
        networkResult.complete(
          ApiSuccess(
            _threadDetailData(
              tid: '100',
              posts: [
                _post(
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
        final cacheRepository = _FakeThreadRepository(
          (tid, page) => cacheResult.future,
          metadata: const DataReadMetadata(
            origin: DataReadOrigin.freshSnapshot,
            freshness: DataReadFreshness.freshCache,
          ),
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(_buildTestApp(cacheRepository));
        await tester.pump(const Duration(milliseconds: 80));
        cacheResult.complete(
          ApiSuccess(
            _threadDetailData(
              tid: '100',
              posts: [
                _post(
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
        final repository = _FakeThreadRepository((tid, page) => result.future);
        final history = _RecordingHistoryVisitRecorder();
        await tester.pumpWidget(
          _buildTestApp(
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
            _threadDetailData(
              tid: '100',
              posts: [
                _post(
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
        final repository = _FakeThreadRepository((tid, page) {
          return ++requests == 1 ? first.future : retry.future;
        });
        await tester.pumpWidget(_buildTestApp(repository));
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
            _threadDetailData(
              tid: '100',
              posts: [
                _post(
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

      final repository = _FakeThreadRepository(load);
      await tester.pumpWidget(_buildTestApp(repository));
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
        _contrastRatio(palette.accent, palette.panelBackground),
        greaterThanOrEqualTo(4.5),
      );
    });

    testWidgets('rating date uses the full row width on narrow screens', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(240, 400);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final theme = AppTheme.dark();
      final palette = ThreadDetailNativePalette.resolve(theme);

      await tester.pumpWidget(
        LocalizedTestApp(
          theme: theme,
          home: Scaffold(
            body: ThreadPostRatingRow(
              rating: const ThreadPostRating(
                userName: 'narrow-screen-user',
                score: '+2',
                reason: '评分理由',
                dateline: '2026-7-24 10:00',
              ),
              palette: palette,
            ),
          ),
        ),
      );

      final dateFinder = find.text('2026-7-24 10:00');
      final dateText = tester.widget<Text>(dateFinder);
      final dateParagraph = tester.renderObject<RenderParagraph>(dateFinder);
      expect(dateText.maxLines, isNull);
      expect(dateText.overflow, isNull);
      expect(dateParagraph.didExceedMaxLines, isFalse);
      expect(
        tester.getTopLeft(dateFinder).dy,
        greaterThan(tester.getTopLeft(find.text('+2')).dy),
      );
    });

    testWidgets(
      'quick scroll button drags and scrolls within the loaded page without fetching',
      (tester) async {
        var requestCount = 0;
        final repository = _FakeThreadRepository((tid, page, query) async {
          requestCount++;
          return ApiSuccess(
            _threadDetailData(
              tid: tid,
              posts: [
                _post(
                  pid: 'quick-scroll-post',
                  author: 'alice',
                  authorId: '1',
                  number: 1,
                  isFirst: true,
                  message: List<String>.generate(
                    160,
                    (index) => '<p>当前分页长正文第 $index 段</p>',
                  ).join(),
                ),
              ],
            ),
          );
        });

        await tester.pumpWidget(_buildTestApp(repository));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 360));
        await tester.pumpAndSettle();

        final button = find.byKey(
          const Key('thread-detail-quick-scroll-button'),
        );
        expect(button, findsOneWidget);
        final l10n = AppLocalizations.of(tester.element(button));
        expect(find.byTooltip(l10n.threadDetailScrollBottom), findsOneWidget);
        expect(requestCount, 1);

        final listFinder = find.byKey(const Key('thread-detail-list'));
        final list = tester.widget<ScrollView>(listFinder);
        final padding = list is ListView
            ? list.padding!
            : tester
                  .widget<SliverPadding>(
                    find.descendant(
                      of: listFinder,
                      matching: find.byType(SliverPadding),
                    ),
                  )
                  .padding;
        expect(
          padding.resolve(Directionality.of(tester.element(listFinder))).left,
          ForumContentSpacing.pageHorizontal,
        );
        final scrollController = list.controller!;
        expect(scrollController.position.pixels, 0);

        final originalCenter = tester.getCenter(button);
        final gesture = await tester.startGesture(originalCenter);
        await tester.pump(const Duration(milliseconds: 650));
        expect(
          find.byKey(const Key('thread-quick-scroll-drag-feedback')),
          findsOneWidget,
        );
        await gesture.moveTo(const Offset(100, 200));
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();
        expect(tester.getCenter(button).dx, lessThan(originalCenter.dx));
        expect(tester.getCenter(button).dy, originalCenter.dy);
        expect(scrollController.position.pixels, 0);
        expect(requestCount, 1);

        await tester.tap(button);
        await tester.pumpAndSettle();

        expect(
          scrollController.position.pixels,
          closeTo(scrollController.position.maxScrollExtent, 0.5),
        );
        expect(find.byTooltip(l10n.threadDetailScrollTop), findsOneWidget);
        expect(requestCount, 1);

        await tester.tap(button);
        await tester.pumpAndSettle();

        expect(
          scrollController.position.pixels,
          closeTo(scrollController.position.minScrollExtent, 0.5),
        );
        expect(find.byTooltip(l10n.threadDetailScrollBottom), findsOneWidget);
        expect(requestCount, 1);
      },
    );

    testWidgets('keeps rating preview on failure and retries inline', (
      tester,
    ) async {
      final ratingsRepository = _FakeThreadPostRatingsRepository(
        results: <ApiResult<ThreadPostRatingDetails>>[
          const ApiFailure<ThreadPostRatingDetails>(
            ApiError(type: ApiErrorType.network, message: '完整评分加载失败'),
          ),
          const ApiSuccess<ThreadPostRatingDetails>(
            ThreadPostRatingDetails(
              participantCount: 2,
              totalScoreText: '积分 +5 点',
              ratings: <ThreadPostRating>[
                ThreadPostRating(userName: '预览用户', score: '+2', reason: '预览理由'),
                ThreadPostRating(
                  userName: '完整评分用户',
                  score: '+3',
                  reason: '补充评分',
                ),
              ],
            ),
          ),
        ],
      );
      final repository = _FakeThreadRepository((tid, page, query) async {
        return ApiSuccess(
          _threadDetailData(
            tid: tid,
            posts: <ThreadPost>[
              _post(
                pid: '1',
                author: 'alice',
                authorId: '1',
                number: 1,
                isFirst: true,
                message: '<p>正文</p>',
                ratingSummary: const ThreadPostRatingSummary(
                  participantText: '参与人数 1',
                  scoreText: '积分 +2',
                  viewAllUrl: 'https://bbs.yamibo.com/forum.php?mod=misc&action=viewratings&tid=100&pid=1',
                  ratings: <ThreadPostRating>[
                    ThreadPostRating(
                      userName: '预览用户',
                      score: '+2',
                      reason: '预览理由',
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(
        _buildTestApp(repository, postRatingsRepository: ratingsRepository),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('thread-post-rating-body')));
      await tester.pumpAndSettle();

      expect(find.text('预览用户'), findsOneWidget);
      expect(find.text('预览理由'), findsOneWidget);
      expect(find.text('完整评分加载失败'), findsOneWidget);
      expect(find.text('完整评分用户'), findsNothing);
      expect(ratingsRepository.loadCount, 1);

      await tester.tap(
        find.byKey(const Key('thread-post-rating-retry-button')),
      );
      await tester.pumpAndSettle();

      expect(find.text('完整评分加载失败'), findsNothing);
      expect(find.text('完整评分用户'), findsOneWidget);
      expect(find.text('参与人数 2'), findsOneWidget);
      expect(ratingsRepository.loadCount, 2);
    });

    testWidgets('discards a rating response from an older page generation', (
      tester,
    ) async {
      final ratingsRepository = _ControlledThreadPostRatingsRepository();
      final repository = _FakeThreadRepository((tid, page, query) async {
        return ApiSuccess(
          _threadDetailData(
            tid: tid,
            posts: <ThreadPost>[
              _post(
                pid: '1',
                author: 'alice',
                authorId: '1',
                number: 1,
                isFirst: true,
                message: '<p>正文</p>',
                ratingSummary: const ThreadPostRatingSummary(
                  participantText: '参与人数 1',
                  scoreText: '积分 +2',
                  viewAllUrl: 'https://bbs.yamibo.com/forum.php?mod=misc&action=viewratings&tid=100&pid=1',
                  ratings: <ThreadPostRating>[
                    ThreadPostRating(
                      userName: '预览用户',
                      score: '+2',
                      reason: '预览理由',
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(
        _buildTestApp(repository, postRatingsRepository: ratingsRepository),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('thread-post-rating-body')));
      await tester.pump();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(ThreadDetailPage)),
      );
      const args = ThreadDetailArgs(tid: '100', subject: '测试主题');
      await container
          .read(threadDetailControllerProvider(args).notifier)
          .refresh();
      await tester.pump();

      ratingsRepository.completeSuccess();
      await tester.pumpAndSettle();

      expect(find.text('预览用户'), findsOneWidget);
      expect(find.text('完整评分用户'), findsNothing);
      expect(
        container
            .read(threadDetailControllerProvider(args))
            .value
            ?.ratingsByPostId,
        isEmpty,
      );
      expect(ratingsRepository.loadCount, 1);
    });

    testWidgets('pull to refresh reloads a short thread from network', (
      tester,
    ) async {
      // 只有一楼的帖子撑不满一屏。默认滚动物理会直接拒绝这种列表的拖拽，
      // 手势永远到不了 RefreshIndicator，所以这条用真实拖拽而不是直接调
      // onRefresh——它同时守住 ForumPullToRefresh.scrollPhysics 的接线。
      var callCount = 0;
      final repository = _FakeThreadRepository((tid, page, query) async {
        callCount++;
        return ApiSuccess(
          _threadDetailData(
            tid: tid,
            posts: <ThreadPost>[
              _post(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                number: 1,
                isFirst: true,
                message: '<p>第 $callCount 次加载</p>',
              ),
            ],
          ),
        );
      });
      final invalidationService = _FakeNativePageCacheInvalidationService();

      await tester.pumpWidget(
        _buildTestApp(
          repository,
          pageCacheInvalidationService: invalidationService,
        ),
      );
      await tester.pumpAndSettle();

      expect(callCount, 1);
      expect(_richTextContaining('第 1 次加载'), findsOneWidget);
      expect(
        tester
            .widget<ScrollView>(find.byKey(const Key('thread-detail-list')))
            .physics,
        ForumPullToRefresh.scrollPhysics,
      );

      await tester.fling(
        find.byKey(const Key('thread-detail-list')),
        const Offset(0, 320),
        1000,
      );
      await tester.pumpAndSettle();

      // 解析快照有 5 分钟新鲜期，不清缓存的话这次刷新会命中快照、看不到新回复。
      expect(invalidationService.invalidatedThreadIds, <String>['100']);
      expect(callCount, 2);
      expect(_richTextContaining('第 2 次加载'), findsOneWidget);
    });

    testWidgets('pull to refresh keeps the current page and filters', (
      tester,
    ) async {
      final requests = <({int page, Map<String, String> query})>[];
      final repository = _FakeThreadRepository((tid, page, query) async {
        requests.add((page: page, query: Map<String, String>.from(query)));
        return ApiSuccess(
          _threadDetailData(
            tid: tid,
            posts: <ThreadPost>[
              _post(
                pid: 'p$page',
                author: 'alice',
                authorId: '1',
                number: page,
                isFirst: page == 1,
                message: '<p>第 $page 页</p>',
              ),
            ],
            currentPage: page,
            lastPage: 3,
          ),
        );
      });

      await tester.pumpWidget(_buildTestApp(repository));
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(ThreadDetailPage)),
      );
      const args = ThreadDetailArgs(tid: '100', subject: '测试主题');
      final controller = container.read(
        threadDetailControllerProvider(args).notifier,
      );
      await controller.openOnlyAuthor();
      await tester.pumpAndSettle();
      await controller.loadPage(2);
      await tester.pumpAndSettle();

      final beforeRefresh = requests.last;
      expect(beforeRefresh.page, 2);
      expect(beforeRefresh.query, isNotEmpty);

      final indicator = tester.widget<RefreshIndicator>(
        find.byType(RefreshIndicator),
      );
      await indicator.onRefresh();
      await tester.pumpAndSettle();

      expect(requests.last.page, 2);
      expect(requests.last.query, beforeRefresh.query);
    });

    testWidgets('shows posts and switches thread pages', (tester) async {
      var callCount = 0;
      final ratingsRepository = _FakeThreadPostRatingsRepository();
      final repository = _FakeThreadRepository((tid, page, query) async {
        callCount++;
        if (page == 1) {
          return ApiSuccess(
            ThreadDetailData(
              tid: tid,
              fid: '2',
              typeid: '410',
              typeName: '理性探讨',
              forumName: '海域區',
              forumUrl:
                  'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=33',
              subject: '测试主题',
              author: 'alice',
              replies: 1,
              views: 12,
              currentPage: 1,
              lastPage: 2,
              nextPageUrl: 'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=100&page=2',
              reverseOrderUrl: 'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=100&ordertype=1',
              onlyAuthorUrl: 'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=100&authorid=1',
              favoriteUrl: 'https://bbs.yamibo.com/home.php?mod=spacecp&ac=favorite&type=thread&id=100',
              shareUrl: 'https://bbs.yamibo.com/home.php?mod=spacecp&ac=share&type=thread&id=100',
              homeUrl: 'https://bbs.yamibo.com/index.php',
              desktopUrl:
                  'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=100',
              perPage: 1,
              posts: [
                ThreadPost(
                  pid: 'p1',
                  author: 'alice',
                  authorId: '1',
                  message: '<p>第一条回复</p>',
                  number: 1,
                  isFirst: true,
                  dateline: 'today',
                  rateUrl:
                      'https://bbs.yamibo.com/forum.php?mod=misc&action=rate',
                  commentUrl: 'https://bbs.yamibo.com/forum.php?mod=misc&action=comment',
                  replyUrl:
                      'https://bbs.yamibo.com/forum.php?mod=post&action=reply',
                  comments: const <ThreadPostCommentEntry>[
                    ThreadPostCommentEntry(
                      author: '花実',
                      authorId: '231169',
                      avatarUrl: 'https://bbs.yamibo.com/uc_server/data/avatar/000/23/11/69_avatar_small.jpg',
                      message: '活该你日和你国同性恋权益烂的要死',
                      dateline: '2026-6-21 12:31',
                    ),
                  ],
                  ratingSummary: const ThreadPostRatingSummary(
                    participantText: '参与人数 1',
                    scoreText: '积分 +2',
                    viewAllUrl: 'https://bbs.yamibo.com/forum.php?mod=misc&action=viewratings&tid=100&pid=1',
                    ratings: <ThreadPostRating>[
                      ThreadPostRating(
                        userName: '子子子车',
                        userId: '736594',
                        score: '+ 2',
                        reason: '我很赞同',
                      ),
                    ],
                  ),
                  poll: const ThreadPoll(
                    isMultipleChoice: false,
                    summary: '单选投票 , 投票后结果可见, 共有 2 人参与投票',
                    participantCount: 2,
                    rulesText: '单选投票 , 投票后结果可见',
                    options: <ThreadPollOption>[
                      ThreadPollOption(id: '1', label: '选项A'),
                      ThreadPollOption(id: '2', label: '选项B'),
                    ],
                  ),
                ),
              ],
            ),
          );
        }

        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '2',
            subject: '测试主题',
            author: 'alice',
            replies: 1,
            views: 12,
            currentPage: 2,
            lastPage: 2,
            previousPageUrl: 'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=100&page=1',
            reverseOrderUrl: null,
            onlyAuthorUrl: null,
            shareUrl: 'https://bbs.yamibo.com/home.php?mod=spacecp&ac=share&type=thread&id=100',
            homeUrl: 'https://bbs.yamibo.com/index.php',
            desktopUrl: 'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=100&page=2',
            perPage: 1,
            posts: [
              ThreadPost(
                pid: 'p2',
                author: 'bob',
                authorId: '2',
                message: '<div>第二条回复</div>',
                number: 2,
                isFirst: false,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(
        _buildTestApp(repository, postRatingsRepository: ratingsRepository),
      );
      await tester.pump();
      await _waitForThreadEntry(tester);

      expect(find.byKey(const Key('thread-detail-list')), findsOneWidget);
      expect(find.text('海域區'), findsOneWidget);
      expect(_appBarTitleText('海域區'), findsOneWidget);
      expect(_appBarTitleText('测试主题'), findsNothing);
      expect(
        find.byKey(const Key('thread-detail-appbar-reply-button')),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.reply), findsOneWidget);
      expect(find.byIcon(Icons.star_border_outlined), findsOneWidget);
      expect(find.byKey(const Key('thread-detail-share-button')), findsNothing);
      expect(
        _centerDxOf(
          tester,
          find.byKey(const Key('thread-detail-favorite-button')),
        ),
        lessThan(
          _centerDxOf(
            tester,
            find.byKey(const Key('thread-detail-appbar-reply-button')),
          ),
        ),
      );
      expect(find.byKey(const Key('thread-detail-header-card')), findsNothing);
      expect(
        find.byKey(const Key('thread-detail-first-post-summary')),
        findsOneWidget,
      );
      expect(find.text('理性探讨'), findsNothing);
      expect(find.text('12'), findsOneWidget);
      expect(find.text('第 1 / 2 页'), findsNothing);
      expect(find.byKey(const Key('thread-post-card-p1')), findsOneWidget);
      expect(find.byType(ThreadPostCard), findsNothing);
      final postCard = tester.widget<Container>(
        find.byKey(const Key('thread-post-card-p1')),
      );
      final postCardDecoration = postCard.decoration as BoxDecoration;
      final detailPalette = ThreadDetailNativePalette.resolve(
        Theme.of(tester.element(find.byType(ThreadDetailPage))),
      );
      expect(
        postCardDecoration.boxShadow,
        ForumNativeSurfaceShadows.card(detailPalette.stateLayer),
      );
      expect(_richTextContaining('第一条回复'), findsOneWidget);
      expect(find.byKey(const Key('thread-poll-card')), findsOneWidget);
      expect(find.text('选项A'), findsOneWidget);
      final pollSubmitBeforeSelection = tester.widget<FilledButton>(
        find.byKey(const Key('thread-poll-submit-button')),
      );
      expect(pollSubmitBeforeSelection.onPressed, isNull);
      expect(find.byKey(const Key('thread-post-actions-p1')), findsNothing);
      expect(find.text('评分'), findsOneWidget);
      expect(find.text('点评'), findsOneWidget);
      expect(
        find.byKey(const Key('thread-post-comment-section')),
        findsOneWidget,
      );
      final pollCard = tester.widget<Container>(
        find.byKey(const Key('thread-poll-card')),
      );
      final pollCardDecoration = pollCard.decoration as BoxDecoration;
      expect(pollCardDecoration.color, detailPalette.panelBackground);
      expect(pollCardDecoration.border, isNull);
      final pollSummaryText = tester.widget<Text>(find.text('单选投票 , 投票后结果可见'));
      expect(pollSummaryText.style?.fontWeight, FontWeight.w400);
      final pollOptionText = tester.widget<Text>(find.text('选项A'));
      expect(pollOptionText.style?.fontWeight, FontWeight.w400);

      await tester.tap(find.byKey(const Key('thread-poll-header')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.text('选项A'), findsNothing);
      expect(find.byKey(const Key('thread-poll-submit-button')), findsNothing);
      expect(find.text('2项'), findsNothing);
      expect(find.text('2人'), findsNothing);

      await tester.tap(find.byKey(const Key('thread-poll-header')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.text('选项A'), findsOneWidget);
      expect(
        find.byKey(const Key('thread-poll-submit-button')),
        findsOneWidget,
      );
      final commentSection = tester.widget<Container>(
        find.byKey(const Key('thread-post-comment-section')),
      );
      final commentSectionDecoration =
          commentSection.decoration as BoxDecoration;
      expect(commentSectionDecoration.color, detailPalette.panelBackground);
      expect(find.text('花実'), findsOneWidget);
      expect(find.text('活该你日和你国同性恋权益烂的要死'), findsOneWidget);
      expect(find.text('2026-6-21 12:31'), findsOneWidget);
      expect(
        find.byKey(const Key('thread-post-rating-section')),
        findsOneWidget,
      );
      final ratingSection = tester.widget<Container>(
        find.byKey(const Key('thread-post-rating-section')),
      );
      final ratingSectionDecoration = ratingSection.decoration as BoxDecoration;
      expect(ratingSectionDecoration.color, detailPalette.panelBackground);
      expect(find.text('参与人数 1'), findsOneWidget);
      expect(find.text('积分 +2'), findsOneWidget);
      expect(find.text('子子子车'), findsOneWidget);
      expect(find.text('我很赞同'), findsOneWidget);
      expect(find.text('查看全部评分'), findsNothing);
      expect(
        find.byKey(const Key('thread-post-rating-load-all-indicator')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('thread-post-comment-header')),
          matching: find.byIcon(Icons.keyboard_arrow_down),
        ),
        findsNothing,
      );

      await tester.tap(find.byKey(const Key('thread-post-comment-header')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.text('花実'), findsNothing);
      expect(find.text('活该你日和你国同性恋权益烂的要死'), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const Key('thread-post-comment-section')),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('thread-post-comment-header')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.text('花実'), findsOneWidget);
      expect(find.text('活该你日和你国同性恋权益烂的要死'), findsOneWidget);

      await tester.tap(find.byKey(const Key('thread-post-rating-header')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.text('参与人数 1'), findsNothing);
      expect(find.text('积分 +2'), findsNothing);
      expect(find.text('子子子车'), findsNothing);
      expect(find.text('查看全部评分'), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const Key('thread-post-rating-section')),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('thread-post-rating-section')),
          matching: find.text('+2'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('thread-post-rating-header')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.text('参与人数 1'), findsOneWidget);
      expect(find.text('积分 +2'), findsOneWidget);
      expect(find.text('子子子车'), findsOneWidget);
      expect(find.text('查看全部评分'), findsNothing);
      await tester.tap(find.byKey(const Key('thread-post-rating-body')));
      await tester.tap(find.byKey(const Key('thread-post-rating-body')));
      await tester.pump();
      expect(
        find.byKey(const Key('thread-post-rating-loading-indicator')),
        findsOneWidget,
      );
      await tester.pumpAndSettle();
      expect(find.text('完整评分用户'), findsOneWidget);
      expect(find.text('2026-7-24 10:00'), findsOneWidget);
      expect(find.text('参与人数 2'), findsOneWidget);
      expect(find.text('积分 +5 点'), findsOneWidget);
      expect(ratingsRepository.loadCount, 1);

      await tester.tap(find.byKey(const Key('thread-post-rating-header')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('thread-post-rating-header')));
      await tester.pump();
      expect(find.text('完整评分用户'), findsOneWidget);
      expect(ratingsRepository.loadCount, 1);
      expect(find.byKey(const Key('thread-replies-header')), findsNothing);
      expect(find.text('全部回复'), findsNothing);
      expect(find.byKey(const Key('thread-reply-input')), findsNothing);
      expect(find.byKey(const Key('thread-reply-submit-button')), findsNothing);

      await tester.dragUntilVisible(
        find.byKey(const Key('thread-detail-load-more-button')),
        find.byKey(const Key('thread-detail-list')),
        const Offset(0, -260),
      );
      await tester.pump();
      expect(
        find.byKey(const Key('thread-detail-load-more-button')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('thread-detail-current-page-button')),
        findsOneWidget,
      );
      expect(find.text('下一页'), findsOneWidget);
      final detailPageButtonKeys = [
        const Key('thread-detail-previous-page-button'),
        const Key('thread-detail-current-page-button'),
        const Key('thread-detail-load-more-button'),
      ];
      for (final key in detailPageButtonKeys) {
        final pageButton = tester.widget<TextButton>(
          find.descendant(
            of: find.byKey(key),
            matching: find.byType(TextButton),
          ),
        );
        expect(
          pageButton.style?.backgroundColor?.resolve({}),
          detailPalette.chipBackground,
        );
      }
      await tester.tap(find.byKey(const Key('thread-detail-load-more-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));

      expect(_richTextContaining('第一条回复'), findsNothing);
      expect(_richTextContaining('第二条回复'), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(const Key('thread-post-card-p2'))).dy,
        lessThan(120),
      );
      expect(
        find.byKey(const Key('thread-detail-bottom-favorite-button')),
        findsNothing,
      );
      await tester.tap(find.byKey(const Key('thread-detail-more-menu')));
      await tester.pumpAndSettle();
      expect(find.text('返回首页'), findsOneWidget);
      expect(find.text('电脑版'), findsNothing);
      expect(callCount, 2);

      await tester.tap(find.text('倒序浏览'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(repository.queryHistory.last['ordertype'], '1');
      expect(_richTextContaining('第一条回复'), findsOneWidget);
      expect(callCount, 3);
    });

    testWidgets(
      'disables next-page button and avoids phantom page when hasMoreOverride is false despite replies count',
      (tester) async {
        final repository = _FakeThreadRepository((tid, page, query) async {
          return ApiSuccess(
            ThreadDetailData(
              tid: tid,
              fid: '2',
              forumName: '测试版块',
              subject: '只看楼主单页主题',
              author: 'alice',
              replies: 50,
              views: 300,
              currentPage: 1,
              lastPage: 1,
              hasMoreOverride: false,
              desktopUrl:
                  'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=$tid&page=1',
              perPage: 1,
              posts: <ThreadPost>[
                ThreadPost(
                  pid: 'single-p1',
                  author: 'alice',
                  authorId: '1',
                  message: '<p>唯一楼层正文</p>',
                  number: 1,
                  isFirst: true,
                  dateline: 'today',
                ),
              ],
            ),
          );
        });

        await tester.pumpWidget(_buildTestApp(repository));
        await tester.pump();
        await _waitForThreadEntry(tester);

        await tester.dragUntilVisible(
          find.byKey(const Key('thread-detail-load-more-button')),
          find.byKey(const Key('thread-detail-list')),
          const Offset(0, -260),
        );
        await tester.pump();

        final nextButton = tester.widget<TextButton>(
          find.descendant(
            of: find.byKey(const Key('thread-detail-load-more-button')),
            matching: find.byType(TextButton),
          ),
        );
        expect(nextButton.onPressed, isNull);
        expect(find.text('没有更多'), findsOneWidget);
        expect(find.text('下一页'), findsNothing);

        final currentPageButton = tester.widget<TextButton>(
          find.descendant(
            of: find.byKey(const Key('thread-detail-current-page-button')),
            matching: find.byType(TextButton),
          ),
        );
        expect(currentPageButton.onPressed, isNull);
        await tester.tap(
          find.byKey(const Key('thread-detail-current-page-button')),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('thread-detail-page-list')), findsNothing);
        expect(
          find.byKey(const Key('thread-detail-page-option-2')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'Phase 0 baseline commits non-empty posts then changes pages in place',
      (tester) async {
        final firstPageResult = Completer<ApiResult<ThreadDetailData>>();
        final historyRecorder = _RecordingHistoryVisitRecorder();
        final historyDiagnostics = _RecordingHistoryDiagnostics();
        var callCount = 0;
        final repository = _FakeThreadRepository((tid, page, query) async {
          callCount++;
          if (page == 1) {
            return firstPageResult.future;
          }
          return ApiSuccess(
            ThreadDetailData(
              tid: tid,
              fid: '2',
              forumName: '测试版块',
              subject: '测试主题',
              author: 'alice',
              replies: 2,
              views: 12,
              currentPage: 2,
              lastPage: 2,
              previousPageUrl: 'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=100&page=1',
              desktopUrl: 'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=100&page=2',
              perPage: 1,
              posts: <ThreadPost>[
                ThreadPost(
                  pid: 'phase0-p2',
                  author: 'bob',
                  authorId: '2',
                  message: '<p>第二页正文</p>',
                  number: 2,
                  isFirst: false,
                  dateline: 'today',
                ),
              ],
            ),
          );
        });

        await tester.pumpWidget(
          _buildTestApp(
            repository,
            historyVisitRecorder: historyRecorder,
            historyDiagnosticRecorder: historyDiagnostics,
          ),
        );
        await tester.pump();

        expect(find.byKey(const Key('thread-detail-list')), findsNothing);
        expect(callCount, 1);
        expect(historyRecorder.drafts, isEmpty);

        firstPageResult.complete(
          ApiSuccess<ThreadDetailData>(
            ThreadDetailData(
              tid: '100',
              fid: '2',
              forumName: '测试版块',
              subject: '测试主题',
              author: 'alice',
              replies: 2,
              views: 12,
              currentPage: 1,
              lastPage: 2,
              nextPageUrl: 'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=100&page=2',
              desktopUrl: 'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=100&page=1',
              perPage: 1,
              posts: <ThreadPost>[
                ThreadPost(
                  pid: 'phase0-p1',
                  author: 'alice',
                  authorId: '1',
                  message: '<p>第一页正文</p>',
                  number: 1,
                  isFirst: true,
                  dateline: 'today',
                  avatarUrl: 'https://bbs.yamibo.com/avatar/alice.jpg',
                ),
              ],
            ),
          ),
        );
        await tester.pump();
        await _waitForThreadEntry(tester);

        expect(find.byKey(const Key('thread-detail-list')), findsOneWidget);
        expect(
          find.byKey(const Key('thread-post-card-phase0-p1')),
          findsOneWidget,
        );
        expect(callCount, 1);
        expect(historyRecorder.drafts, hasLength(1));
        final draft = historyRecorder.drafts.single;
        expect(
          draft.target,
          const HistoryTargetKey(type: HistoryTargetType.thread, id: '100'),
        );
        expect(draft.title, '测试主题');
        expect(draft.forumName, '测试版块');
        expect(draft.page, 1);
        expect(draft.thumbnail, isNull);

        await tester.dragUntilVisible(
          find.byKey(const Key('thread-detail-load-more-button')),
          find.byKey(const Key('thread-detail-list')),
          const Offset(0, -260),
        );
        await tester.tap(
          find.byKey(const Key('thread-detail-load-more-button')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 260));

        expect(
          find.byKey(const Key('thread-post-card-phase0-p1')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('thread-post-card-phase0-p2')),
          findsOneWidget,
        );
        expect(callCount, 2);
        expect(historyRecorder.drafts, hasLength(1));

        final container = ProviderScope.containerOf(
          tester.element(find.byType(ThreadDetailPage)),
        );
        const args = ThreadDetailArgs(tid: '100', subject: '测试主题');
        await container
            .read(threadDetailControllerProvider(args).notifier)
            .refresh();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        expect(historyRecorder.drafts, hasLength(1));
        expect(
          historyDiagnostics.skipReasons,
          contains('route_session_duplicate'),
        );
      },
    );

    testWidgets(
      'page navigation transport failure retains posts and scroll position',
      (tester) async {
        final requestedPages = <int>[];
        Completer<ApiResult<ThreadDetailData>>? retryGate;
        final repository = _FakeThreadRepository((String tid, int page) async {
          requestedPages.add(page);
          if (page == 2) {
            if (retryGate != null) {
              return retryGate.future;
            }
            return const ApiFailure<ThreadDetailData>(
              ApiError(type: ApiErrorType.network, message: 'page 2 timeout'),
            );
          }
          return ApiSuccess<ThreadDetailData>(
            ThreadDetailData(
              tid: tid,
              fid: '33',
              forumName: '测试版块',
              subject: '测试主题',
              author: 'alice',
              replies: 20,
              views: 100,
              currentPage: 1,
              perPage: 10,
              lastPage: 2,
              nextPageUrl: 'https://bbs.yamibo.com/thread-100-2-1.html',
              posts: List<ThreadPost>.generate(
                12,
                (index) => ThreadPost(
                  pid: 'p${index + 1}',
                  author: 'user$index',
                  authorId: '${index + 1}',
                  message: '<p>第一页楼层内容 $index</p><p>填充高度段落</p>',
                  number: index + 1,
                  isFirst: index == 0,
                  dateline: 'today',
                ),
              ),
            ),
          );
        });

        await tester.pumpWidget(_buildTestApp(repository));
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(ThreadDetailPage)),
        );
        const args = ThreadDetailArgs(tid: '100', subject: '测试主题');

        final loadMore = find.byKey(
          const Key('thread-detail-load-more-button'),
        );
        final list = find.byKey(const Key('thread-detail-list'));
        await tester.dragUntilVisible(loadMore, list, const Offset(0, -320));
        await tester.pumpAndSettle();
        final scrollable = tester.state<ScrollableState>(
          find.descendant(of: list, matching: find.byType(Scrollable)).first,
        );
        final offsetBefore = scrollable.position.pixels;
        expect(offsetBefore, greaterThan(0));

        await tester.tap(loadMore);
        await tester.pumpAndSettle();

        final state = container
            .read(threadDetailControllerProvider(args))
            .value!;
        expect(requestedPages, <int>[1, 2]);
        expect(state.currentPage, 1);
        expect(state.posts, hasLength(12));
        expect(state.loadFailure, isNotNull);
        expect(
          find.byKey(const Key('thread-detail-page-load-failed')),
          findsOneWidget,
        );
        expect(scrollable.position.pixels, closeTo(offsetBefore, 0.5));

        retryGate = Completer<ApiResult<ThreadDetailData>>();
        final retrying = container
            .read(threadDetailControllerProvider(args).notifier)
            .loadNextPage();
        await tester.pump();
        final loadingState = container
            .read(threadDetailControllerProvider(args))
            .value!;
        expect(loadingState.isLoadingMore, isTrue);
        expect(loadingState.loadFailure, isNull);
        retryGate.complete(
          const ApiFailure<ThreadDetailData>(
            ApiError(type: ApiErrorType.network, message: 'page 2 timeout'),
          ),
        );
        await retrying;
        await tester.pumpAndSettle();
      },
    );

    for (final source in <String>['network', 'snapshot', 'document cache']) {
      testWidgets('records one visible visit from $source content', (
        tester,
      ) async {
        final historyRecorder = _RecordingHistoryVisitRecorder();
        final sourceId = source.replaceAll(' ', '-');
        final repository = _FakeThreadRepository((tid, page) async {
          return ApiSuccess(
            ThreadDetailData(
              tid: tid,
              fid: '2',
              forumName: '测试版块',
              subject: '$source 主题',
              author: 'alice',
              replies: 0,
              views: 1,
              currentPage: page,
              lastPage: 1,
              desktopUrl:
                  'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=$tid&page=$page',
              perPage: 20,
              posts: <ThreadPost>[
                ThreadPost(
                  pid: '$sourceId-p1',
                  author: 'alice',
                  authorId: '1',
                  message: '<p>可见正文</p>',
                  number: 1,
                  isFirst: true,
                  dateline: 'today',
                ),
              ],
            ),
          );
        });

        await tester.pumpWidget(
          _buildTestApp(repository, historyVisitRecorder: historyRecorder),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        expect(
          find.byKey(Key('thread-post-card-$sourceId-p1')),
          findsOneWidget,
        );
        expect(historyRecorder.drafts, hasLength(1));
        expect(historyRecorder.drafts.single.title, '$source 主题');
      });
    }

    testWidgets('failed initial load records only after retry succeeds', (
      tester,
    ) async {
      final historyRecorder = _RecordingHistoryVisitRecorder();
      var callCount = 0;
      final repository = _FakeThreadRepository((tid, page) async {
        callCount++;
        if (callCount == 1) {
          return const ApiFailure<ThreadDetailData>(
            ApiError(type: ApiErrorType.network, message: '加载失败'),
          );
        }
        return ApiSuccess(
          _threadDetailData(
            tid: tid,
            posts: <ThreadPost>[
              ThreadPost(
                pid: 'retry-p1',
                author: 'alice',
                authorId: '1',
                message: '<p>重试后的正文</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(
        _buildTestApp(repository, historyVisitRecorder: historyRecorder),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('thread-detail-retry-button')),
        findsOneWidget,
      );
      expect(historyRecorder.drafts, isEmpty);

      await tester.tap(find.byKey(const Key('thread-detail-retry-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(
        find.byKey(const Key('thread-post-card-retry-p1')),
        findsOneWidget,
      );
      expect(historyRecorder.drafts, hasLength(1));
    });

    testWidgets('history failures never replace visible thread content', (
      tester,
    ) async {
      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          _threadDetailData(
            tid: tid,
            posts: <ThreadPost>[
              ThreadPost(
                pid: 'history-failure-p1',
                author: 'alice',
                authorId: '1',
                message: '<p>正文仍然可见</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(
        _buildTestApp(
          repository,
          historyVisitRecorder: const _ThrowingHistoryVisitRecorder(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(
        find.byKey(const Key('thread-post-card-history-failure-p1')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('thread-detail-retry-button')), findsNothing);
    });

    testWidgets('late content after route disposal does not record', (
      tester,
    ) async {
      final result = Completer<ApiResult<ThreadDetailData>>();
      final historyRecorder = _RecordingHistoryVisitRecorder();
      final repository = _FakeThreadRepository((tid, page) => result.future);

      await tester.pumpWidget(
        _buildTestApp(repository, historyVisitRecorder: historyRecorder),
      );
      await tester.pump();
      expect(historyRecorder.drafts, isEmpty);

      await tester.pumpWidget(const LocalizedTestApp(home: SizedBox.shrink()));
      result.complete(
        ApiSuccess(
          _threadDetailData(
            tid: '100',
            posts: <ThreadPost>[
              ThreadPost(
                pid: 'late-p1',
                author: 'alice',
                authorId: '1',
                message: '<p>迟到正文</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(historyRecorder.drafts, isEmpty);
    });

    testWidgets('a new route records another visit to the same TID', (
      tester,
    ) async {
      final historyRecorder = _RecordingHistoryVisitRecorder();
      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          _threadDetailData(
            tid: tid,
            posts: <ThreadPost>[
              ThreadPost(
                pid: 'route-p1',
                author: 'alice',
                authorId: '1',
                message: '<p>路由正文</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(
        _buildTestApp(
          repository,
          historyVisitRecorder: historyRecorder,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  key: const Key('open-native-thread-route'),
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            const ThreadDetailPage(tid: '100', subject: '测试主题'),
                      ),
                    );
                  },
                  child: const Text('打开帖子'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('open-native-thread-route')));
      await tester.pumpAndSettle();
      expect(historyRecorder.drafts, hasLength(1));

      Navigator.of(tester.element(find.byType(ThreadDetailPage))).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('open-native-thread-route')));
      await tester.pumpAndSettle();

      expect(historyRecorder.drafts, hasLength(2));
      expect(
        historyRecorder.drafts.map((draft) => draft.target.id),
        everyElement('100'),
      );
    });

    testWidgets('uses HTML-first body renderer by default', (tester) async {
      final repository = _FakeThreadRepository((tid, page, query) async {
        return ApiSuccess(
          _threadDetailData(
            tid: tid,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message: '<p>默认旧正文</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(_buildTestApp(repository));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.byKey(const Key('thread-post-body-p1')), findsOneWidget);
      expect(find.byType(ThreadPostHtmlBody), findsOneWidget);
      expect(find.byType(ThreadPostHtmlFirstBody), findsOneWidget);
      expect(_richTextContaining('默认旧正文'), findsOneWidget);
    });

    testWidgets(
      'HTML-first diagnostic renderer keeps native poll footer separate',
      (tester) async {
        final repository = _FakeThreadRepository((tid, page, query) async {
          return ApiSuccess(
            _threadDetailData(
              tid: tid,
              posts: [
                ThreadPost(
                  pid: 'p1',
                  author: 'alice',
                  authorId: '1',
                  message:
                      '<p>HTML-first 正文</p>'
                      '<div class="showcollapse_box">'
                      '<div class="showcollapse_title">目录</div>'
                      '<div class="showcollapse_content">隐藏内容</div>'
                      '</div>',
                  number: 1,
                  isFirst: true,
                  dateline: 'today',
                  poll: const ThreadPoll(
                    isMultipleChoice: false,
                    summary: '单选投票',
                    options: <ThreadPollOption>[
                      ThreadPollOption(id: '1', label: '投票选项'),
                    ],
                  ),
                ),
              ],
            ),
          );
        });

        await tester.pumpWidget(_buildTestApp(repository));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        expect(
          find.byKey(const Key('thread-post-html-first-body-p1')),
          findsOneWidget,
        );
        expect(find.byType(ThreadPostHtmlFirstBody), findsOneWidget);
        expect(find.byKey(const Key('thread-poll-card')), findsOneWidget);
        expect(find.text('投票选项'), findsOneWidget);
        expect(_richTextContaining('HTML-first 正文'), findsOneWidget);
      },
    );

    testWidgets(
      'HTML-first theme changes reprepare colors without reloading the thread',
      (tester) async {
        var requestCount = 0;
        final repository = _FakeThreadRepository((tid, page, query) async {
          requestCount++;
          return ApiSuccess(
            _threadDetailData(
              tid: tid,
              posts: [
                ThreadPost(
                  pid: 'theme-p1',
                  author: 'alice',
                  authorId: '1',
                  message: '<font id="theme-body" color="black">正文</font>',
                  number: 1,
                  isFirst: true,
                  dateline: 'today',
                ),
              ],
            ),
          );
        });

        await tester.pumpWidget(
          _buildTestApp(repository, theme: AppTheme.dark()),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        final darkHtml = tester
            .widget<HtmlWidget>(
              find.byKey(const Key('forum-html-renderer-theme-p1')),
            )
            .html;
        final darkBody = const CsslibAuthorColorParser().parseOwn(
          html_parser.parseFragment(darkHtml).querySelector('#theme-body')!,
        );
        expect(darkBody.foreground?.toARGB32(), isNot(0xFF000000));
        expect(requestCount, 1);

        await tester.pumpWidget(
          _buildTestApp(repository, theme: AppTheme.light()),
        );
        await tester.pumpAndSettle();

        final lightHtml = tester
            .widget<HtmlWidget>(
              find.byKey(const Key('forum-html-renderer-theme-p1')),
            )
            .html;
        final lightBody = const CsslibAuthorColorParser().parseOwn(
          html_parser.parseFragment(lightHtml).querySelector('#theme-body')!,
        );
        expect(lightBody.foreground?.toARGB32(), 0xFF000000);
        expect(lightHtml, isNot(darkHtml));
        expect(requestCount, 1);
      },
    );

    testWidgets('HTML-first images use project cache requests', (tester) async {
      final imageCacheService = _RecordingImageCacheService();
      final repository = _FakeThreadRepository((tid, page, query) async {
        return ApiSuccess(
          _threadDetailData(
            tid: tid,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message:
                    '<p>HTML-first 图片</p>'
                    '<img src="data/attachment/forum/page-1.jpg" width="200" height="120">'
                    '<p>表情 <img src="static/image/smiley/comcom/2.gif" alt=""></p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(
        _buildTestApp(repository, imageCacheService: imageCacheService),
      );
      await _pumpThreadBodyUntil(tester, () {
        final roles = imageCacheService.requests.map((request) => request.role);
        return roles.contains(ImageCacheRole.threadInline) &&
            roles.contains(ImageCacheRole.remoteSmiley);
      });

      expect(
        imageCacheService.requests.map((request) => request.role),
        containsAll(<ImageCacheRole>[
          ImageCacheRole.threadInline,
          ImageCacheRole.remoteSmiley,
        ]),
      );
      final threadImage = imageCacheService.requests.firstWhere(
        (request) => request.role == ImageCacheRole.threadInline,
      );
      expect(threadImage.ownerType, ImageCacheOwnerType.thread);
      expect(threadImage.ownerId, '100');
      expect(threadImage.sourceUrl, contains('page-1.jpg'));

      final smiley = imageCacheService.requests.firstWhere(
        (request) => request.role == ImageCacheRole.remoteSmiley,
      );
      expect(smiley.ownerType, ImageCacheOwnerType.sticker);
      expect(smiley.effectiveRetentionClass, ImageRetentionClass.sticky);
      expect(smiley.sourceUrl, contains('static/image/smiley/comcom/2.gif'));
    });

    testWidgets(
      'HTML-first image taps open reader by readable sequence index',
      (tester) async {
        final repository = _FakeThreadRepository((tid, page, query) async {
          return ApiSuccess(
            _threadDetailData(
              tid: tid,
              posts: [
                ThreadPost(
                  pid: 'p1',
                  author: 'alice',
                  authorId: '1',
                  message:
                      '<img src="https://example.com/page-same.jpg">'
                      '<img src="https://example.com/page-same.jpg">'
                      '<p>表情 <img src="static/image/smiley/comcom/2.gif"></p>',
                  number: 1,
                  isFirst: true,
                  dateline: 'today',
                ),
              ],
            ),
          );
        });

        await tester.pumpWidget(
          _buildTestApp(
            repository,
            imageCacheService: _RecordingImageCacheService(),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        final secondImage = find.byKey(
          const Key('thread-post-html-first-readable-image-p1-1'),
        );
        await _tapVisibleTop(tester, secondImage);
        await _pumpThreadUiTransition(tester);

        expect(find.byType(ThreadImageReaderPage), findsOneWidget);
        expect(
          find.byKey(const Key('thread-image-reader-page-view')),
          findsOneWidget,
        );
      },
    );

    testWidgets('image reader return prepares the last read body image', (
      tester,
    ) async {
      final repository = _imageReturnRepository(_imageReturnMessage());
      await _openImageReturnReader(tester, repository);
      final origin = _imageReturnScrollable(tester).position.pixels;
      final viewportHeight = tester
          .getSize(
            find.byKey(const Key('thread-detail-list'), skipOffstage: false),
          )
          .height;

      await _readImageReturnPages(tester, 9);
      await tester.tapAt(
        tester.getCenter(
          find.byKey(const Key('shared-reader-center-tap-zone')),
        ),
      );
      await tester.pump(const Duration(milliseconds: 330));
      await tester.pump(const Duration(milliseconds: 260));
      await tester.tap(find.byKey(const Key('shared-reader-top-back-button')));
      await _pumpImageReturnTransition(tester);

      expect(find.byType(ThreadImageReaderPage), findsNothing);
      expect(
        tester.getTopLeft(_imageReturnBodyImage(9)).dy,
        closeTo(
          tester.getTopLeft(find.byKey(const Key('thread-detail-list'))).dy,
          1,
        ),
      );
      expect(
        _imageReturnScrollable(tester).position.pixels,
        greaterThan(origin + viewportHeight),
      );
    });

    testWidgets('image reader system return distinguishes duplicate URLs', (
      tester,
    ) async {
      final repository = _imageReturnRepository(
        _imageReturnMessage(duplicateFirstPair: true),
      );
      final reader = await _openImageReturnReader(tester, repository);
      expect(
        reader.request.group.entries[0].url,
        reader.request.group.entries[1].url,
      );

      await _readImageReturnPages(tester, 1);
      await tester.binding.handlePopRoute();
      await _pumpImageReturnTransition(tester);

      expect(find.byType(ThreadImageReaderPage), findsNothing);
      final viewportTop = tester
          .getTopLeft(find.byKey(const Key('thread-detail-list')))
          .dy;
      expect(
        tester.getTopLeft(_imageReturnBodyImage(1)).dy,
        closeTo(viewportTop, 1),
      );
      expect(
        tester.getTopLeft(_imageReturnBodyImage(0)).dy,
        lessThan(viewportTop - 100),
      );
    });

    testWidgets('image reader return without navigation preserves the origin', (
      tester,
    ) async {
      final repository = _imageReturnRepository(_imageReturnMessage());
      await _openImageReturnReader(tester, repository, initialIndex: 2);
      final origin = _imageReturnScrollable(tester).position.pixels;
      expect(origin, greaterThan(100));

      await tester.binding.handlePopRoute();
      await _pumpImageReturnTransition(tester);

      expect(find.byType(ThreadImageReaderPage), findsNothing);
      expect(
        _imageReturnScrollable(tester).position.pixels,
        closeTo(origin, 0.1),
      );
    });

    testWidgets('image reader return positions the body before route removal', (
      tester,
    ) async {
      final repository = _imageReturnRepository(_imageReturnMessage());
      final reader = await _openImageReturnReader(tester, repository);
      await _prepareImageReturn(tester, reader, _imageReturnResult(reader, 9));

      // The reader still covers the body: return must be ready before it is
      // removed, rather than exposing the old position for a visible frame.
      expect(find.byType(ThreadImageReaderPage), findsOneWidget);
      expect(
        tester.getTopLeft(_imageReturnBodyImage(9, skipOffstage: false)).dy,
        closeTo(
          tester
              .getTopLeft(
                find.byKey(
                  const Key('thread-detail-list'),
                  skipOffstage: false,
                ),
              )
              .dy,
          1,
        ),
      );

      await tester.binding.handlePopRoute();
      await _pumpImageReturnTransition(tester);
      expect(
        tester.getTopLeft(_imageReturnBodyImage(9)).dy,
        closeTo(
          tester.getTopLeft(find.byKey(const Key('thread-detail-list'))).dy,
          1,
        ),
      );
    });

    testWidgets('image reader return rejects malformed and unchanged targets', (
      tester,
    ) async {
      final repository = _imageReturnRepository(_imageReturnMessage());
      final reader = await _openImageReturnReader(
        tester,
        repository,
        initialIndex: 2,
      );
      final origin = _imageReturnScrollable(tester).position.pixels;
      final target = _imageReturnResult(reader, 9);
      final invalidResults = [
        _imageReturnResult(reader, 2),
        ThreadImageReaderExitResult(
          tid: 'other-thread',
          pid: target.pid,
          indexInPost: target.indexInPost,
          cacheKey: target.cacheKey,
          url: target.url,
        ),
        ThreadImageReaderExitResult(
          tid: target.tid,
          pid: 'missing-post',
          indexInPost: target.indexInPost,
          cacheKey: target.cacheKey,
          url: target.url,
        ),
        ThreadImageReaderExitResult(
          tid: target.tid,
          pid: target.pid,
          indexInPost: target.indexInPost,
          cacheKey: 'stale-image-key',
          url: target.url,
        ),
        ThreadImageReaderExitResult(
          tid: target.tid,
          pid: target.pid,
          indexInPost: target.indexInPost,
          cacheKey: target.cacheKey,
          url: 'https://example.com/changed.jpg',
        ),
        ThreadImageReaderExitResult(
          tid: target.tid,
          pid: target.pid,
          indexInPost: 999,
          cacheKey: target.cacheKey,
          url: target.url,
        ),
      ];
      for (final result in invalidResults) {
        await _prepareImageReturn(tester, reader, result);
        expect(
          _imageReturnScrollable(tester).position.pixels,
          closeTo(origin, 0.1),
        );
      }

      await tester.binding.handlePopRoute();
      await _pumpImageReturnTransition(tester);
      expect(
        _imageReturnScrollable(tester).position.pixels,
        closeTo(origin, 0.1),
      );
    });

    testWidgets(
      'image reader return preserves origin for a closed fold target',
      (tester) async {
        final repository = _imageReturnRepository(
          '<img src="https://example.com/visible.jpg">'
          '<div class="showcollapse_box">'
          '<div class="showcollapse_title">Hidden pages</div>'
          '<div class="showcollapse_content"><img src="https://example.com/hidden.jpg"></div>'
          '</div><p>After the fold</p>',
        );
        final reader = await _openImageReturnReader(tester, repository);
        expect(reader.request.group.entries, hasLength(2));
        expect(_imageReturnBodyImage(1, skipOffstage: false), findsNothing);
        final origin = _imageReturnScrollable(tester).position.pixels;

        await _prepareImageReturn(
          tester,
          reader,
          _imageReturnResult(reader, 1),
        );
        expect(
          _imageReturnScrollable(tester).position.pixels,
          closeTo(origin, 0.1),
        );
        await tester.binding.handlePopRoute();
        await _pumpImageReturnTransition(tester);
        expect(
          _imageReturnScrollable(tester).position.pixels,
          closeTo(origin, 0.1),
        );
        expect(_imageReturnBodyImage(1), findsNothing);
      },
    );

    testWidgets('image reader return rejects a refreshed source snapshot', (
      tester,
    ) async {
      var message = _imageReturnMessage();
      final repository = _FakeThreadRepository((tid, page, query) async {
        return ApiSuccess(
          _threadDetailData(tid: tid, posts: [_imageReturnPost(message)]),
        );
      });
      final reader = await _openImageReturnReader(tester, repository);
      final oldResult = _imageReturnResult(reader, 9);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ThreadDetailPage, skipOffstage: false)),
      );
      final controller = container.read(
        threadDetailControllerProvider(
          const ThreadDetailArgs(tid: '100', subject: '测试主题'),
        ).notifier,
      );
      message = _imageReturnMessage().replaceAll(
        'page-9.jpg',
        'replacement-9.jpg',
      );
      await controller.refresh();
      await _pumpImageReturnTransition(tester);
      final refreshedOrigin = _imageReturnScrollable(tester).position.pixels;

      await _prepareImageReturn(tester, reader, oldResult);
      expect(
        _imageReturnScrollable(tester).position.pixels,
        closeTo(refreshedOrigin, 0.1),
      );
      await tester.binding.handlePopRoute();
      await _pumpImageReturnTransition(tester);
      expect(find.byType(ThreadImageReaderPage), findsNothing);
      expect(
        _imageReturnScrollable(tester).position.pixels,
        closeTo(refreshedOrigin, 0.1),
      );
    });

    testWidgets('HTML-first smiley taps do not open image reader', (
      tester,
    ) async {
      final repository = _FakeThreadRepository((tid, page, query) async {
        return ApiSuccess(
          _threadDetailData(
            tid: tid,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message:
                    '<p>表情 <img src="static/image/smiley/comcom/2.gif"></p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(
        _buildTestApp(
          repository,
          imageCacheService: _RecordingImageCacheService(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(
        find.byKey(const Key('thread-post-html-first-readable-image-p1-0')),
        findsNothing,
      );
      expect(find.byType(ThreadImageReaderPage), findsNothing);
    });

    testWidgets('visible HTML-first images do not start a second predecode', (
      tester,
    ) async {
      final precacheService = _RecordingForumImagePrecacheService();
      final repository = _FakeThreadRepository((tid, page, query) async {
        return ApiSuccess(
          _threadDetailData(
            tid: tid,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message:
                    '<p>HTML-first 图片预热</p>'
                    '<img src="data/attachment/forum/page-1.jpg">'
                    '<p>表情 <img src="static/image/smiley/comcom/2.gif"></p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(
        _buildTestApp(repository, forumImagePrecacheService: precacheService),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(precacheService.decodedSpecs, isEmpty);
    });

    testWidgets('production HTML-first renderer avoids post-build predecode', (
      tester,
    ) async {
      final precacheService = _RecordingForumImagePrecacheService();
      final repository = _FakeThreadRepository((tid, page, query) async {
        return ApiSuccess(
          _threadDetailData(
            tid: tid,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message: '<img src="data/attachment/forum/page-1.jpg">',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(
        _buildTestApp(repository, forumImagePrecacheService: precacheService),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(precacheService.decodedSpecs, isEmpty);
    });

    testWidgets('long pressing app bar copies thread link', (tester) async {
      final copiedTexts = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            final data = Map<String, dynamic>.from(call.arguments as Map);
            copiedTexts.add(data['text'] as String);
          }
          return null;
        },
      );
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        );
      });

      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '33',
            forumName: '海域區',
            subject: '测试主题',
            author: 'alice',
            replies: 0,
            views: 1,
            currentPage: 1,
            lastPage: 1,
            desktopUrl:
                'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=100',
            perPage: 1,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message: '<p>第一条回复</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(_buildTestApp(repository));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      await tester.longPress(
        find.byKey(const Key('thread-detail-appbar-copy-link-area')),
      );
      await tester.pump();

      expect(copiedTexts, [
        'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=100',
      ]);
      expect(find.text('帖子链接已复制'), findsOneWidget);
    });

    testWidgets('default svg author avatar uses the local default asset', (
      tester,
    ) async {
      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          _threadDetailData(
            tid: tid,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                avatarUrl:
                    'https://bbs.yamibo.com/uc_server/data/avatar/noavatar.svg',
                message: '<p>正文</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(_buildTestApp(repository));
      await tester.pumpAndSettle();

      final avatar = find.byKey(const Key('thread-author-avatar-p1'));
      final image = tester.widget<CachedLibraryImage>(
        find.descendant(of: avatar, matching: find.byType(CachedLibraryImage)),
      );
      expect(image.request, isNull);
      expect(
        image.imageProviderOverride,
        isA<AssetImage>().having(
          (provider) => provider.assetName,
          'assetName',
          forumDefaultAvatarAsset,
        ),
      );
    });

    testWidgets('normal author avatar uses avatar cache request', (
      tester,
    ) async {
      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          _threadDetailData(
            tid: tid,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                avatarUrl: 'https://bbs.yamibo.com/uc_server/data/avatar/000/00/00/01_avatar_small.jpg',
                message: '<p>正文</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(_buildTestApp(repository));
      await tester.pump();
      await tester.pump();

      final avatarImage = tester.widget<CachedLibraryImage>(
        find.descendant(
          of: find.byKey(const Key('thread-author-avatar-p1')),
          matching: find.byType(CachedLibraryImage),
        ),
      );
      expect(avatarImage.request?.role, ImageCacheRole.avatar);
      expect(avatarImage.request?.ownerType, ImageCacheOwnerType.thread);
      expect(avatarImage.request?.ownerId, '1');
      expect(avatarImage.fadeInDuration, ForumCachedAvatar.fadeInDuration);
      expect(
        avatarImage.request?.sourceUrl,
        'https://bbs.yamibo.com/uc_server/data/avatar/000/00/00/01_avatar_small.jpg',
      );
    });

    testWidgets('does not predecode images from a distant built post', (
      tester,
    ) async {
      final imagePrecacheService = _RecordingForumImagePrecacheService();
      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          _threadDetailData(
            tid: tid,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message:
                    '<img file="data/attachment/forum/page-1.jpg" />'
                    '<p>表情 <img src="static/image/smiley/comcom/2.gif" /></p>'
                    '${List.filled(80, '<p>用于把第二楼推出初始 cacheExtent 的长正文。</p>').join()}',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
              ThreadPost(
                pid: 'p2',
                author: 'bob',
                authorId: '2',
                message: '<img file="data/attachment/forum/page-2.jpg" />',
                number: 2,
                isFirst: false,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: _threadDetailOverrides(
            repository,
            forumImagePrecacheService: imagePrecacheService,
          ),
          child: const LocalizedTestApp(
            home: ThreadDetailPage(tid: '100', subject: '测试主题'),
          ),
        ),
      );

      await tester.pump();
      await tester.pump();

      expect(
        imagePrecacheService.decodedSpecs.any(
          (spec) => spec.sourceUrl.contains('page-2.jpg'),
        ),
        isFalse,
      );
      expect(imagePrecacheService.decodedSpecs, isEmpty);
      expect(imagePrecacheService.diskSpecs.length, lessThanOrEqualTo(1));
    });

    testWidgets('stretches whole post card segments to the same width', (
      tester,
    ) async {
      final state = ThreadDetailPageState.initial(tid: '100', subject: '测试主题')
          .copyWith(
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message: '<p>短正文</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            imageCacheServiceProvider.overrideWithValue(
              _NoopImageCacheService(),
            ),
          ],
          child: LocalizedTestApp(
            home: Scaffold(
              body: ThreadDetailContent(
                state: state,
                imageReferer: 'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=100&page=1',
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
        ),
      );
      await tester.pump();

      final headerWidth = tester
          .getSize(find.byKey(const Key('thread-post-card-p1')))
          .width;
      final bodyWidth = tester
          .getSize(find.byKey(const Key('thread-post-body-p1')))
          .width;
      final footerWidth = tester
          .getSize(find.byKey(const Key('thread-post-footer-p1')))
          .width;

      expect(bodyWidth, headerWidth);
      expect(footerWidth, headerWidth);
    });

    testWidgets('collapsing comments reduces post card height', (tester) async {
      final state = ThreadDetailPageState.initial(tid: '100', subject: '测试主题')
          .copyWith(
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message: '<p>短正文</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
                comments: const <ThreadPostCommentEntry>[
                  ThreadPostCommentEntry(
                    author: 'alice',
                    message: '第一条点评内容',
                    dateline: 'today',
                  ),
                  ThreadPostCommentEntry(
                    author: 'bob',
                    message: '第二条点评内容',
                    dateline: 'today',
                  ),
                  ThreadPostCommentEntry(
                    author: 'carol',
                    message: '第三条点评内容',
                    dateline: 'today',
                  ),
                ],
              ),
            ],
          );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            imageCacheServiceProvider.overrideWithValue(
              _NoopImageCacheService(),
            ),
          ],
          child: LocalizedTestApp(
            home: Scaffold(
              body: ThreadDetailContent(
                state: state,
                imageReferer: 'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=100&page=1',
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
        ),
      );

      await tester.pump();

      final expandedHeight = tester
          .getSize(find.byKey(const Key('thread-post-comment-section')))
          .height;

      await tester.tap(find.byKey(const Key('thread-post-comment-header')));
      await tester.pump();

      final collapsedHeight = tester
          .getSize(find.byKey(const Key('thread-post-comment-section')))
          .height;
      expect(collapsedHeight, lessThan(expandedHeight));
      expect(find.text('第一条点评内容'), findsNothing);
    });

    testWidgets(
      'ThreadDetailContent builds reader image request with thread context',
      (tester) async {
        ThreadImageOpenRequest? opened;
        final state = ThreadDetailPageState.initial(tid: '100', subject: '测试主题')
            .copyWith(
              currentPage: 1,
              posts: [
                ThreadPost(
                  pid: 'p1',
                  author: 'alice',
                  authorId: '1',
                  message:
                      '<img file="data/attachment/forum/page-1.jpg" width="200" height="120">'
                      '<img file="data/attachment/forum/page-2.jpg" width="200" height="120">',
                  number: 1,
                  isFirst: true,
                  dateline: 'today',
                ),
              ],
            );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              imageCacheServiceProvider.overrideWithValue(
                _NoopImageCacheService(),
              ),
            ],
            child: LocalizedTestApp(
              home: Scaffold(
                body: ThreadDetailContent(
                  state: state,
                  imageReferer: 'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=100&page=1',
                  onLoadPreviousPage: () {},
                  onLoadNextPage: () {},
                  onLoadPageNumber: (_) {},
                  onOpenAuthorProfile: (_) {},
                  onOpenCommentAuthorProfile: (_) {},
                  onCopyActionUrl: (_, _) {},
                  onOpenPostLink: (_) {},
                  onOpenPostImages: (_, request) => opened = request,
                  onOpenPostActions: (_) {},
                  onTogglePollOption: (_, _) {},
                  onSubmitPollVote: (_) {},
                ),
              ),
            ),
          ),
        );

        await tester.pump();
        expect(find.byType(ThreadPostHtmlBody), findsOneWidget);
        await tester.tap(
          find.byKey(const Key('thread-post-html-first-readable-image-p1-0')),
        );
        await tester.pump();

        final readerRequest = opened;
        expect(readerRequest, isNotNull);
        expect(readerRequest!.tid, '100');
        expect(readerRequest.pid, 'p1');
        expect(readerRequest.postNumber, 1);
        expect(
          readerRequest.referer,
          'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=100&page=1',
        );
        expect(readerRequest.initialIndex, 0);
        expect(readerRequest.group.entries, hasLength(2));
        expect(
          readerRequest.initialEntry?.cacheKey,
          startsWith('thread/inline/'),
        );
        expect(
          readerRequest.initialEntry?.url,
          'https://bbs.yamibo.com/data/attachment/forum/page-1.jpg',
        );
        expect(readerRequest.continuousImages, hasLength(2));
        expect(
          readerRequest.continuousImages.first.sourceKind,
          ContinuousImageSourceKind.threadImageReader,
        );
        expect(
          readerRequest.continuousImages.first.cacheKey,
          readerRequest.initialEntry?.cacheKey,
        );
      },
    );

    testWidgets('opens thread image reader page when tapping post image', (
      tester,
    ) async {
      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          _threadDetailData(
            tid: tid,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message:
                    '<img file="data/attachment/forum/page-1.jpg" width="200" height="120">'
                    '<img file="data/attachment/forum/page-2.jpg" width="200" height="120">',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(_buildTestApp(repository));
      await _pumpThreadBodyUntil(
        tester,
        () => find
            .byKey(const Key('thread-post-html-first-readable-image-p1-0'))
            .evaluate()
            .isNotEmpty,
      );
      await _waitForThreadEntry(tester);
      await tester.tap(
        find.byKey(const Key('thread-post-html-first-readable-image-p1-0')),
      );
      await _pumpThreadUiTransition(tester);

      expect(find.byType(ThreadImageReaderPage), findsOneWidget);
      expect(
        find.byKey(const Key('thread-image-reader-page-view')),
        findsOneWidget,
      );
      expect(find.text('图片阅读'), findsOneWidget);
    });

    testWidgets('uses initial forum name before parsed thread detail arrives', (
      tester,
    ) async {
      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          _threadDetailData(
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
          overrides: _threadDetailOverrides(repository),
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

      expect(_appBarTitleText('公告区'), findsOneWidget);
      expect(_appBarTitleText('帖子详情'), findsNothing);

      await tester.pumpAndSettle();

      expect(find.byKey(const Key('thread-post-card-p1')), findsOneWidget);
      expect(_appBarTitleText('公告区'), findsOneWidget);
    });

    testWidgets('current page button opens page menu and returns top', (
      tester,
    ) async {
      final requestedPages = <int>[];
      final repository = _FakeThreadRepository((tid, page, query) async {
        requestedPages.add(page);
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '33',
            subject: '测试主题',
            author: 'alice',
            replies: 80,
            views: 120,
            currentPage: page,
            lastPage: 20,
            previousPageUrl: page > 1
                ? 'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=100&page=${page - 1}'
                : null,
            nextPageUrl: page < 20
                ? 'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=100&page=${page + 1}'
                : null,
            perPage: 1,
            posts: [
              ThreadPost(
                pid: 'p$page',
                author: 'alice',
                authorId: '1',
                message: '<p>第$page页正文</p>',
                number: page,
                isFirst: page == 1,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(_buildTestApp(repository));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      await tester.dragUntilVisible(
        find.byKey(const Key('thread-detail-current-page-button')),
        find.byKey(const Key('thread-detail-list')),
        const Offset(0, -260),
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const Key('thread-detail-current-page-button')),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('thread-detail-page-list')), findsOneWidget);
      expect(find.byKey(const Key('thread-detail-page-input')), findsNothing);
      expect(
        find.byKey(const Key('thread-detail-page-option-1')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('thread-detail-page-option-3')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));

      expect(requestedPages, <int>[1, 3]);
      expect(_richTextContaining('第3页正文'), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(const Key('thread-post-card-p3'))).dy,
        lessThan(120),
      );

      await tester.dragUntilVisible(
        find.byKey(const Key('thread-detail-current-page-button')),
        find.byKey(const Key('thread-detail-list')),
        const Offset(0, -260),
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const Key('thread-detail-current-page-button')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('thread-detail-page-option-8')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));

      expect(requestedPages, <int>[1, 3, 8]);
      expect(_richTextContaining('第8页正文'), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(const Key('thread-post-card-p8'))).dy,
        lessThan(120),
      );

      await tester.dragUntilVisible(
        find.byKey(const Key('thread-detail-previous-page-button')),
        find.byKey(const Key('thread-detail-list')),
        const Offset(0, -260),
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const Key('thread-detail-previous-page-button')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));

      expect(requestedPages, <int>[1, 3, 8, 7]);
      expect(_richTextContaining('第7页正文'), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(const Key('thread-post-card-p7'))).dy,
        lessThan(120),
      );
    });

    testWidgets(
      'combines author filter with order switch and pins first post in reverse view',
      (tester) async {
        final historyRecorder = _RecordingHistoryVisitRecorder();
        final repository = _FakeThreadRepository((tid, page, query) async {
          final isAuthorOnly = query['authorid'] == '1';
          final isReverse = query['ordertype'] == '1';
          return ApiSuccess(
            ThreadDetailData(
              tid: tid,
              fid: '33',
              subject: '测试主题',
              author: 'alice',
              replies: 2,
              views: 12,
              currentPage: page,
              lastPage: 1,
              reverseOrderUrl: isReverse ? null : 'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=100&ordertype=1',
              onlyAuthorUrl: isAuthorOnly ? null : 'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=100&authorid=1',
              desktopUrl:
                  'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=100&page=$page',
              perPage: 3,
              posts: isReverse
                  ? <ThreadPost>[
                      _post(
                        pid: 'p3',
                        author: 'alice',
                        authorId: '1',
                        number: 3,
                        message: '<p>倒序回复</p>',
                      ),
                      _post(
                        pid: 'p1',
                        author: 'alice',
                        authorId: '1',
                        number: 1,
                        isFirst: true,
                        message: '<p>主楼正文</p>',
                      ),
                    ]
                  : <ThreadPost>[
                      _post(
                        pid: 'p1',
                        author: 'alice',
                        authorId: '1',
                        number: 1,
                        isFirst: true,
                        message: '<p>主楼正文</p>',
                      ),
                      if (!isAuthorOnly)
                        _post(
                          pid: 'p2',
                          author: 'bob',
                          authorId: '2',
                          number: 2,
                          message: '<p>其他作者回复</p>',
                        ),
                    ],
            ),
          );
        });

        await tester.pumpWidget(
          _buildTestApp(repository, historyVisitRecorder: historyRecorder),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        expect(historyRecorder.drafts, hasLength(1));

        await tester.tap(find.byKey(const Key('thread-detail-more-menu')));
        await tester.pumpAndSettle();
        expect(_popupMenuText('只看该作者'), findsOneWidget);
        expect(_popupMenuText('倒序浏览'), findsOneWidget);

        await tester.tap(_popupMenuText('只看该作者'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        expect(repository.queryHistory.last['authorid'], '1');
        expect(repository.queryHistory.last.containsKey('ordertype'), isFalse);
        await tester.tap(find.byKey(const Key('thread-detail-more-menu')));
        await tester.pumpAndSettle();
        expect(_popupMenuText('显示全部楼层'), findsOneWidget);
        expect(_popupMenuText('倒序浏览'), findsOneWidget);

        await tester.tap(_popupMenuText('倒序浏览'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        expect(repository.queryHistory.last['authorid'], '1');
        expect(repository.queryHistory.last['ordertype'], '1');
        expect(
          tester.getTopLeft(find.byKey(const Key('thread-post-card-p1'))).dy,
          lessThan(
            tester.getTopLeft(find.byKey(const Key('thread-post-card-p3'))).dy,
          ),
        );
        await tester.tap(find.byKey(const Key('thread-detail-more-menu')));
        await tester.pumpAndSettle();
        expect(_popupMenuText('显示全部楼层'), findsOneWidget);
        expect(_popupMenuText('正序浏览'), findsOneWidget);

        await tester.tap(_popupMenuText('正序浏览'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        expect(repository.queryHistory.last['authorid'], '1');
        expect(repository.queryHistory.last['ordertype'], '2');
        await tester.tap(find.byKey(const Key('thread-detail-more-menu')));
        await tester.pumpAndSettle();
        expect(_popupMenuText('显示全部楼层'), findsOneWidget);
        expect(_popupMenuText('倒序浏览'), findsOneWidget);

        await tester.tap(_popupMenuText('显示全部楼层'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        expect(repository.queryHistory.last.containsKey('authorid'), isFalse);
        expect(repository.queryHistory.last['ordertype'], '2');
        expect(historyRecorder.drafts, hasLength(1));
      },
    );

    testWidgets('selects and submits poll vote then reloads current page', (
      tester,
    ) async {
      var callCount = 0;
      final repository = _FakeThreadRepository((tid, page) async {
        callCount++;
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '33',
            typeid: '410',
            subject: '投票主题',
            author: 'alice',
            replies: 0,
            views: 12,
            currentPage: page,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message: '<p>正文</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
                poll: ThreadPoll(
                  isMultipleChoice: false,
                  summary: '单选投票 , 投票后结果可见',
                  options: <ThreadPollOption>[
                    ThreadPollOption(
                      id: '1',
                      label: '选项A',
                      percent: callCount > 1 ? 100 : null,
                      voteCount: callCount > 1 ? 1 : null,
                    ),
                    const ThreadPollOption(id: '2', label: '选项B'),
                  ],
                ),
              ),
            ],
          ),
        );
      });
      final pollVoteCommand = _FakeThreadPollVoteCommand();
      final invalidationService = _FakeNativePageCacheInvalidationService();

      await tester.pumpWidget(
        _buildTestApp(
          repository,
          pollVoteCommand: pollVoteCommand,
          pageCacheInvalidationService: invalidationService,
        ),
      );
      await tester.pump();
      await _waitForThreadEntry(tester);

      await tester.tap(find.byKey(const Key('thread-poll-option-1')));
      await tester.pump();
      final submitButton = tester.widget<FilledButton>(
        find.byKey(const Key('thread-poll-submit-button')),
      );
      expect(submitButton.onPressed, isNotNull);

      await tester.tap(find.byKey(const Key('thread-poll-submit-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(pollVoteCommand.called, isTrue);
      expect(pollVoteCommand.lastSubmission?.fid, '33');
      expect(pollVoteCommand.lastSubmission?.tid, '100');
      expect(pollVoteCommand.lastSubmission?.optionIds, <String>['1']);
      expect(invalidationService.invalidatedThreadIds, <String>['100']);
      expect(callCount, 2);
      expect(find.text('投票成功'), findsOneWidget);
      expect(find.text('100%'), findsOneWidget);
      expect(find.text('1 票'), findsOneWidget);
    });

    testWidgets('shows already-voted poll results without submit action', (
      tester,
    ) async {
      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '33',
            typeid: '410',
            subject: '投票主题',
            author: 'alice',
            replies: 0,
            views: 12,
            currentPage: page,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message: '<p>正文</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
                poll: const ThreadPoll(
                  isMultipleChoice: true,
                  canVote: false,
                  maxChoices: 3,
                  summary: '多选投票: ( 最多可选 3 项 ), 共有 331 人参与投票',
                  statusText: '您已经投过票，谢谢您的参与',
                  options: <ThreadPollOption>[
                    ThreadPollOption(
                      id: '1',
                      label: '两个心灵靠近的过程',
                      percent: 38.82,
                      voteCount: 276,
                      colorHex: '#E92725',
                    ),
                    ThreadPollOption(
                      id: '2',
                      label: '背德扭曲神人爆爆爆',
                      percent: 11.25,
                      voteCount: 80,
                      colorHex: '#F27B21',
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      });
      final pollVoteCommand = _FakeThreadPollVoteCommand();

      await tester.pumpWidget(
        _buildTestApp(repository, pollVoteCommand: pollVoteCommand),
      );
      await tester.pump();
      await _waitForThreadEntry(tester);

      expect(find.text('两个心灵靠近的过程'), findsOneWidget);
      expect(find.text('38.82%'), findsOneWidget);
      expect(find.text('276 票'), findsOneWidget);
      expect(find.text('您已经投过票，谢谢您的参与'), findsOneWidget);
      expect(find.byKey(const Key('thread-poll-submit-button')), findsNothing);

      await tester.tap(find.byKey(const Key('thread-poll-option-1')));
      await tester.pump();

      expect(pollVoteCommand.called, isFalse);
      expect(find.byIcon(Icons.check_box), findsNothing);
      expect(find.byIcon(Icons.check_box_outline_blank), findsNothing);
    });

    testWidgets('opens same-domain tag link from post body natively', (
      tester,
    ) async {
      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '30',
            subject: '漫画主题',
            author: 'alice',
            replies: 0,
            views: 12,
            currentPage: page,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message: '<a href="https://bbs.yamibo.com/misc.php?mod=tag&id=20674">目录</a>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });
      final tagRepository = _FakeForumTagDirectoryRepository();

      await tester.pumpWidget(
        _buildTestApp(repository, tagDirectoryRepository: tagRepository),
      );
      await tester.pump();
      await _waitForThreadEntry(tester);

      await tester.tapAt(
        tester.getTopLeft(_richTextContaining('目录')) + const Offset(4, 8),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(tagRepository.requestedQueries.single.tagId, '20674');
      expect(find.byKey(const Key('yamibo-tag-thread-page')), findsOneWidget);
    });

    testWidgets('opens same-domain thread link from post body natively', (
      tester,
    ) async {
      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '30',
            subject: tid == '572514' ? '跳转后的帖子' : '漫画主题',
            author: 'alice',
            replies: 0,
            views: 12,
            currentPage: page,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: 'p$tid',
                author: 'alice',
                authorId: '1',
                message: tid == '572514' ? '<p>新帖子正文</p>' : '<a href="https://bbs.yamibo.com/thread-572514-1-1.html">00</a>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(_buildTestApp(repository));
      await tester.pump();
      await _waitForThreadEntry(tester);

      await tester.tapAt(
        tester.getTopLeft(_richTextContaining('00')) + const Offset(4, 8),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.text('跳转后的帖子'), findsWidgets);
      expect(_richTextContaining('新帖子正文'), findsOneWidget);
    });

    testWidgets('opens viewthread pid link at target page natively', (
      tester,
    ) async {
      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '55',
            subject: tid == '572057' ? '目标帖子' : '来源帖子',
            author: 'alice',
            replies: 3,
            views: 12,
            currentPage: page,
            lastPage: 3,
            perPage: 20,
            posts: tid == '572057' && page == 3
                ? [
                    for (var index = 0; index < 18; index++)
                      ThreadPost(
                        pid: index == 17 ? '41560047' : 'target-$index',
                        author: 'target',
                        authorId: '2',
                        message: index == 17
                            ? '<p>目标楼层正文</p>'
                            : '<p>占位回复 $index</p>',
                        number: index + 1,
                        isFirst: index == 0,
                        dateline: 'today',
                      ),
                  ]
                : [
                    ThreadPost(
                      pid: 'source',
                      author: 'alice',
                      authorId: '1',
                      message: '<a href="https://bbs.yamibo.com/forum.php?mod=viewthread&tid=572057&page=3&extra=#pid41560047">跳到楼层</a>',
                      number: 1,
                      isFirst: true,
                      dateline: 'today',
                    ),
                  ],
          ),
        );
      });

      await tester.pumpWidget(_buildTestApp(repository));
      await tester.pump();
      await _waitForThreadEntry(tester);

      await tester.tapAt(
        tester.getTopLeft(_richTextContaining('跳到楼层')) + const Offset(4, 8),
      );
      await tester.pumpAndSettle();

      expect(_appBarTitleText('目标帖子'), findsNothing);
      expect(
        find.byKey(const Key('thread-post-card-41560047')),
        findsOneWidget,
      );
      expect(_richTextContaining('目标楼层正文'), findsOneWidget);
      final listTop = tester.getTopLeft(
        find.byKey(const Key('thread-detail-list')),
      );
      final targetTop = tester.getTopLeft(
        find.byKey(const Key('thread-post-card-41560047')),
      );
      expect(
        targetTop.dy,
        closeTo(listTop.dy + ForumContentSpacing.listTop, 28),
        reason: '目标楼层应贴近 AppBar 下方的列表顶部，而不是落在屏幕中部',
      );
      final scrollable = tester.state<ScrollableState>(
        find.descendant(
          of: find.byKey(const Key('thread-detail-list')),
          matching: find.byType(Scrollable),
        ),
      );
      for (var attempt = 0; attempt < 4; attempt++) {
        scrollable.position.jumpTo(scrollable.position.minScrollExtent);
        await tester.pump();
      }
      await tester.pumpAndSettle();
      final firstPost = find.byKey(const Key('thread-post-card-target-0'));
      expect(firstPost, findsOneWidget);
      expect(
        tester.getTopLeft(firstPost).dy,
        closeTo(listTop.dy + ForumContentSpacing.listTop, 1),
      );
    });

    testWidgets(
      'locates the second post after an exceptionally long first post',
      (tester) async {
        final historyRecorder = _RecordingHistoryVisitRecorder();
        tester.view.physicalSize = const Size(390, 260);
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        final longFirstPost = [
          for (var index = 0; index < 120; index++)
            '<p>首楼中的长篇简介和目录内容 $index</p>',
        ].join();
        final repository = _FakeThreadRepository((tid, page) async {
          return ApiSuccess(
            ThreadDetailData(
              tid: tid,
              fid: '55',
              subject: '超长首楼定位测试',
              author: 'author',
              replies: 1,
              views: 12,
              currentPage: 1,
              lastPage: 1,
              perPage: 20,
              posts: <ThreadPost>[
                ThreadPost(
                  pid: 'first-post',
                  author: 'author',
                  authorId: '1',
                  message: longFirstPost,
                  number: 1,
                  isFirst: true,
                  dateline: 'today',
                ),
                ThreadPost(
                  pid: 'target-second-post',
                  author: 'author',
                  authorId: '1',
                  message: '<p>第一话 姐姐的日记</p>',
                  number: 2,
                  isFirst: false,
                  dateline: 'today',
                ),
              ],
            ),
          );
        });

        await tester.pumpWidget(
          _buildTestApp(
            repository,
            historyVisitRecorder: historyRecorder,
            home: const ThreadDetailPage(
              tid: '556943',
              initialPage: 1,
              targetPid: 'target-second-post',
            ),
          ),
        );
        await tester.pump();
        await tester.pumpAndSettle();

        final listTop = tester.getTopLeft(
          find.byKey(const Key('thread-detail-list')),
        );
        final targetTop = tester.getTopLeft(
          find.byKey(const Key('thread-post-card-target-second-post')),
        );
        expect(
          targetTop.dy,
          closeTo(listTop.dy + ForumContentSpacing.listTop, 28),
        );
        expect(_richTextContaining('第一话 姐姐的日记'), findsOneWidget);
        expect(historyRecorder.drafts, hasLength(1));
        expect(historyRecorder.drafts.single.target.id, '556943');
        // 锚定分支走的是另一个滚动视图，下拉刷新的物理必须一起挂上。
        expect(
          tester
              .widget<CustomScrollView>(
                find.byKey(const Key('thread-detail-list')),
              )
              .physics,
          ForumPullToRefresh.scrollPhysics,
        );
      },
    );

    testWidgets('body-end landing reveals the target body above its footer', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 520);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final repository = _FakeThreadRepository(
        (tid, page) async => ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '55',
            subject: '正文末尾定位',
            author: 'author',
            replies: 1,
            views: 12,
            currentPage: 1,
            lastPage: 1,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: 'before',
                author: 'author',
                authorId: '1',
                message: List.generate(70, (i) => '<p>前楼 $i</p>').join(),
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
              ThreadPost(
                pid: 'target',
                author: 'author',
                authorId: '1',
                message: List.generate(45, (i) => '<p>目标正文 $i</p>').join(),
                number: 2,
                isFirst: false,
                dateline: 'today',
              ),
            ],
          ),
        ),
      );

      final textScale = ValueNotifier<double>(1);
      addTearDown(textScale.dispose);

      await tester.pumpWidget(
        _buildTestApp(
          repository,
          home: ValueListenableBuilder<double>(
            valueListenable: textScale,
            builder: (context, scale, _) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: const ThreadDetailPage(
                tid: '100',
                targetPid: 'target',
                landing: ThreadPostLanding.bodyEnd,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final viewport = find.byKey(const Key('thread-detail-list'));
      final body = find.byKey(const Key('thread-post-body-entry-target'));
      final footer = find.byKey(const Key('thread-post-footer-entry-target'));
      expect(body, findsOneWidget);
      expect(footer, findsOneWidget);
      expect(
        find.byKey(const Key('thread-post-card-entry-before')),
        findsNothing,
      );
      final viewportTop = tester.getTopLeft(viewport).dy;
      final footerTop = tester.getTopLeft(footer).dy;
      final viewportHeight = tester.getSize(viewport).height;
      expect(
        footerTop - viewportTop,
        inInclusiveRange(25, viewportHeight * 0.18 + 2),
      );
      expect(tester.getBottomLeft(body).dy, closeTo(footerTop, 1));
      final initialAnchor = tester.widget<CustomScrollView>(viewport).anchor;
      expect(initialAnchor, greaterThan(0));

      await _longPressVisibleTop(tester, footer);
      await _pumpThreadUiTransition(tester);
      expect(find.byKey(const Key('thread-post-action-sheet')), findsOneWidget);
      Navigator.of(
        tester.element(find.byKey(const Key('thread-post-action-sheet'))),
      ).pop();
      await tester.pumpAndSettle();

      await tester.drag(viewport, const Offset(0, -90));
      await tester.pumpAndSettle();
      final scrollable = tester.state<ScrollableState>(
        find.descendant(of: viewport, matching: find.byType(Scrollable)),
      );
      final scrolledPixels = scrollable.position.pixels;
      expect(scrolledPixels, greaterThan(0));
      textScale.value = 1.4;
      await tester.pumpAndSettle();
      expect(
        tester.widget<CustomScrollView>(viewport).anchor,
        greaterThan(initialAnchor),
      );
      expect(scrollable.position.pixels, closeTo(scrolledPixels, 1));
    });

    testWidgets('body-end landing keeps an empty footer on a short last post', (
      tester,
    ) async {
      final repository = _FakeThreadRepository(
        (tid, page) async => ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '55',
            subject: '短正文定位',
            author: 'author',
            replies: 0,
            views: 12,
            currentPage: 1,
            lastPage: 1,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: 'only',
                author: 'author',
                authorId: '1',
                message: '<p>短正文</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        ),
      );
      await tester.pumpWidget(
        _buildTestApp(
          repository,
          home: const ThreadDetailPage(
            tid: '100',
            targetPid: 'only',
            landing: ThreadPostLanding.bodyEnd,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final footer = find.byKey(const Key('thread-post-footer-entry-only'));
      final body = find.byKey(const Key('thread-post-body-entry-only'));
      expect(footer, findsOneWidget);
      expect(
        tester.getBottomLeft(body).dy,
        closeTo(tester.getTopLeft(footer).dy, 1),
      );
      expect(
        find.byKey(const Key('thread-detail-target-scroll-spacer')),
        findsOneWidget,
      );
    });

    testWidgets('late body image dimensions keep the footer landing stable', (
      tester,
    ) async {
      const message =
          '<p>章节末段</p>'
          '<img file="data/attachment/forum/late.jpg">'
          '<p>正文最后一行</p>';
      final post = ThreadPost(
        pid: 'image-target',
        author: 'alice',
        authorId: '1',
        message: message,
        number: 1,
        isFirst: true,
        dateline: 'today',
      );
      final state = ThreadDetailPageState.initial(
        tid: '100',
        subject: '图片定位',
      ).copyWith(posts: [post]);
      final dimensions = _DelayedForumImageDimensions();
      final images = _FailedThreadInlineImageCacheService();
      final controller = ScrollController();
      addTearDown(controller.dispose);
      var visibleCount = 0;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            imageCacheServiceProvider.overrideWithValue(images),
            forumImageDimensionIndexProvider.overrideWithValue(dimensions),
          ],
          child: LocalizedTestApp(
            home: Scaffold(
              body: ThreadDetailContent(
                state: state,
                scrollController: controller,
                targetPid: post.pid,
                landing: ThreadPostLanding.bodyEnd,
                onTargetVisible: (_) => visibleCount++,
                imageReferer: 'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=100&page=1',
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
        ),
      );
      await tester.pumpAndSettle();
      final footer = find.byKey(
        const Key('thread-post-footer-entry-image-target'),
      );
      final body = find.byKey(const Key('thread-post-body-entry-image-target'));
      final imageLayout = find.descendant(
        of: body,
        matching: find.byElementPredicate(
          (element) =>
              element is RenderObjectElement &&
              element.renderObject is RenderAspectRatio,
        ),
      );
      expect(imageLayout, findsOneWidget);
      final initialImageSize = tester.getSize(imageLayout);
      final initialBodyHeight = tester.getSize(body).height;
      final initialTop = tester.getTopLeft(footer).dy;
      expect(
        dimensions.queriedSpecs.map((spec) => spec.sourceUrl),
        contains('https://bbs.yamibo.com/data/attachment/forum/late.jpg'),
      );
      expect(visibleCount, 1);

      dimensions.pending.complete(
        const ForumImageDimensions(
          width: 100,
          height: 280,
          source: ForumImageDimensionSource.cacheMetadata,
        ),
      );
      await tester.pumpAndSettle();
      final resizedImage = tester.getSize(imageLayout);
      expect(resizedImage.height, greaterThan(initialImageSize.height + 100));
      expect(resizedImage.aspectRatio, closeTo(100 / 280, 0.001));
      expect(tester.getSize(body).height, greaterThan(initialBodyHeight + 100));
      expect(tester.getTopLeft(footer).dy, closeTo(initialTop, 1));
      expect(controller.offset, closeTo(0, 1));
      expect(visibleCount, 1);
    });

    testWidgets('rating expansion does not move a body-end landing', (
      tester,
    ) async {
      final ratings = _FakeThreadPostRatingsRepository();
      final repository = _FakeThreadRepository(
        (tid, page) async => ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '55',
            subject: '评分定位',
            author: 'alice',
            replies: 0,
            views: 1,
            currentPage: 1,
            lastPage: 1,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: 'rated',
                author: 'alice',
                authorId: '1',
                message: '<p>正文尾声</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
                ratingSummary: const ThreadPostRatingSummary(
                  participantText: '参与人数 1',
                  scoreText: '积分 +2',
                  viewAllUrl: 'https://bbs.yamibo.com/forum.php?mod=misc&action=viewratings&tid=100&pid=rated',
                  ratings: [
                    ThreadPostRating(
                      userName: '预览用户',
                      score: '+2',
                      reason: '预览理由',
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pumpWidget(
        _buildTestApp(
          repository,
          postRatingsRepository: ratings,
          home: const ThreadDetailPage(
            tid: '100',
            targetPid: 'rated',
            landing: ThreadPostLanding.bodyEnd,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final footer = find.byKey(const Key('thread-post-footer-entry-rated'));
      final initialTop = tester.getTopLeft(footer).dy;
      await tester.tap(find.byKey(const Key('thread-post-rating-body')));
      await tester.pumpAndSettle();
      expect(ratings.loadCount, 1);
      expect(find.text('完整评分用户'), findsOneWidget);
      expect(tester.getTopLeft(footer).dy, closeTo(initialTop, 1));
    });

    testWidgets('locates findpost link before opening native thread page', (
      tester,
    ) async {
      final historyRecorder = _RecordingHistoryVisitRecorder();
      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '55',
            subject: tid == '572057' ? '目标帖子' : '来源帖子',
            author: 'alice',
            replies: 2,
            views: 12,
            currentPage: page,
            lastPage: 2,
            perPage: 20,
            posts: [
              if (tid == '572057' && page == 2)
                ThreadPost(
                  pid: '41554030',
                  author: 'target',
                  authorId: '2',
                  message: '<p>定位后的楼层</p>',
                  number: 2,
                  isFirst: false,
                  dateline: 'today',
                )
              else
                ThreadPost(
                  pid: 'source',
                  author: 'alice',
                  authorId: '1',
                  message: '<a href="https://bbs.yamibo.com/forum.php?mod=redirect&goto=findpost&ptid=572057&pid=41554030&fromuid=420637">findpost</a>',
                  number: 1,
                  isFirst: true,
                  dateline: 'today',
                ),
            ],
          ),
        );
      });
      final locator = _FakeThreadPostLocator(
        const ThreadPostLocation(
          tid: '572057',
          pid: '41554030',
          page: 2,
          url: 'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=572057&page=2#pid41554030',
        ),
      );

      await tester.pumpWidget(
        _buildTestApp(
          repository,
          threadPostLocator: locator,
          historyVisitRecorder: historyRecorder,
        ),
      );
      await tester.pump();
      await _waitForThreadEntry(tester);
      expect(historyRecorder.drafts, hasLength(1));
      expect(historyRecorder.drafts.single.target.id, '100');

      await tester.tapAt(
        tester.getTopLeft(_richTextContaining('findpost')) + const Offset(4, 8),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(locator.lastTid, '572057');
      expect(locator.lastPid, '41554030');
      expect(locator.lastSourceUri?.query, contains('goto=findpost'));
      expect(
        find.byKey(const Key('thread-post-card-41554030')),
        findsOneWidget,
      );
      expect(_richTextContaining('定位后的楼层'), findsOneWidget);
      expect(historyRecorder.drafts, hasLength(2));
      expect(historyRecorder.drafts.last.target.id, '572057');
    });

    for (final lowRam in [false, true]) {
      testWidgets(
        'keeps large pages lazy with the ${lowRam ? 'low-memory' : 'ordinary'} production window',
        (tester) async {
          final previousProfile = DeviceMemoryProfileStore.current;
          DeviceMemoryProfileStore.current = DeviceMemoryProfile(
            isLowRamDevice: lowRam,
            memoryClassMb: 256,
          );
          addTearDown(() => DeviceMemoryProfileStore.current = previousProfile);
          final repository = _FakeThreadRepository((tid, page) async {
            return ApiSuccess(
              ThreadDetailData(
                tid: tid,
                fid: '55',
                subject: '大文本帖子',
                author: 'alice',
                replies: 80,
                views: 12,
                currentPage: 1,
                lastPage: 1,
                perPage: 80,
                posts: [
                  for (var index = 0; index < 80; index++)
                    ThreadPost(
                      pid: 'bulk-$index',
                      author: 'author',
                      authorId: '$index',
                      message: '<p>正文 $index ${'长文本 '.padRight(260, 'x')}</p>',
                      number: index + 1,
                      isFirst: index == 0,
                      dateline: 'today',
                    ),
                ],
              ),
            );
          });

          await tester.pumpWidget(
            _buildTestApp(
              repository,
              forumImagePrecacheService: _RecordingForumImagePrecacheService(),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 120));

          final list = tester.widget<ScrollView>(
            find.byKey(const Key('thread-detail-list')),
          );
          expect(
            list.scrollCacheExtent,
            ScrollCacheExtent.viewport(lowRam ? 1 : 3),
          );
          final body = tester
              .widgetList<ThreadPostHtmlFirstBody>(
                find.byType(ThreadPostHtmlFirstBody),
              )
              .first;
          final viewport = body.imageViewportCoordinator!;
          expect(viewport.maxVisibleFirstFrames, lowRam ? 2 : 4);
          expect(viewport.maxConcurrentOptionalWork, lowRam ? 1 : 2);
          expect(viewport.predecodePolicy!.forwardImageCount, lowRam ? 1 : 3);
          expect(
            viewport.predecodePolicy!.forwardDiskExtentFactor,
            lowRam ? 1 : 3,
          );
          expect(
            find.byKey(const Key('thread-post-card-bulk-0')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('thread-post-card-bulk-79')),
            findsNothing,
          );
        },
      );
    }

    testWidgets('renders long text post as one HTML-first body', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 260);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final longParagraph = List.filled(520, '长正文片段').join();
      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '55',
            subject: '长正文帖子',
            author: 'alice',
            replies: 0,
            views: 12,
            currentPage: 1,
            lastPage: 1,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: 'long-1',
                author: 'author',
                authorId: '1',
                message: '<p>$longParagraph</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(_buildTestApp(repository));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.byKey(const Key('thread-post-card-long-1')), findsOneWidget);
      expect(find.byKey(const Key('thread-post-body-long-1')), findsOneWidget);
      expect(find.byKey(const Key('thread-post-body-long-1-0')), findsNothing);
      expect(find.byType(ThreadPostHtmlBody), findsOneWidget);
      expect(
        find.ancestor(
          of: find.byKey(const Key('thread-detail-list')),
          matching: find.byType(SelectionArea),
        ),
        findsNothing,
      );
      expect(
        find.ancestor(
          of: find.byType(Scrollable).first,
          matching: find.byType(SelectionArea),
        ),
        findsNothing,
      );
      final bodyRichTexts = tester.widgetList<RichText>(
        find.descendant(
          of: find.byKey(const Key('thread-post-body-long-1')),
          matching: find.byType(RichText),
        ),
      );
      expect(bodyRichTexts, isNotEmpty);
      expect(
        bodyRichTexts.every((text) => text.selectionRegistrar == null),
        isTrue,
      );
    });

    testWidgets('uses one HTML-first body entry for image dense posts', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 260);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final imageHtml = List.generate(
        7,
        (index) =>
            '<img src="static/image/common/none.gif" file="data/attachment/forum/page-$index.jpg" />',
      ).join();
      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '55',
            subject: '多图帖子',
            author: 'alice',
            replies: 0,
            views: 12,
            currentPage: 1,
            lastPage: 1,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: 'image-1',
                author: 'author',
                authorId: '1',
                message: '<p>开头</p>$imageHtml<p>结尾</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(_buildTestApp(repository));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.byKey(const Key('thread-post-card-image-1')), findsOneWidget);
      expect(find.byKey(const Key('thread-post-body-image-1')), findsOneWidget);
      expect(find.byKey(const Key('thread-post-body-image-1-0')), findsNothing);
      expect(find.byKey(const Key('thread-post-body-image-1-6')), findsNothing);
      expect(
        find.byKey(
          const Key('thread-post-html-first-readable-image-image-1-0'),
        ),
        findsOneWidget,
      );
    });

    for (final canVote in [true, false]) {
      testWidgets(
        'poll option long press copies converted text, canVote=$canVote',
        (tester) async {
          final writes = <String>[];
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            (call) async {
              if (call.method == 'Clipboard.setData') {
                writes.add((call.arguments as Map)['text'] as String);
              }
              return null;
            },
          );
          addTearDown(
            () => tester.binding.defaultBinaryMessenger
                .setMockMethodCallHandler(SystemChannels.platform, null),
          );
          final repository = _FakeThreadRepository(
            (tid, page) async => ApiSuccess(
              ThreadDetailData(
                tid: tid,
                fid: '33',
                subject: 'Poll copy',
                author: 'alice',
                replies: 0,
                views: 1,
                currentPage: page,
                perPage: 20,
                posts: [
                  ThreadPost(
                    pid: 'poll-copy',
                    author: 'alice',
                    authorId: '1',
                    message: '<p>软件内容</p>',
                    number: 1,
                    isFirst: true,
                    dateline: 'today',
                    poll: ThreadPoll(
                      isMultipleChoice: false,
                      canVote: canVote,
                      summary: '',
                      options: const [
                        ThreadPollOption(
                          id: '1',
                          label: '软件区内容\n完整文字',
                          voteCount: 8,
                          percent: 25,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
          final command = _FakeThreadPollVoteCommand();
          await tester.pumpWidget(
            _buildTestApp(
              repository,
              pollVoteCommand: command,
              additionalOverrides: [
                appServerContentConversionModeProvider.overrideWithValue(
                  TextConversionMode.toTraditional,
                ),
                textConverterProvider.overrideWith(
                  (ref, mode) => _ThreadProjectionTestConverter(mode),
                ),
              ],
            ),
          );
          await tester.pumpAndSettle();
          final option = find.byKey(const Key('thread-poll-option-1'));
          await tester.ensureVisible(option);
          await tester.longPress(option);
          await tester.pumpAndSettle();
          final sheet = find.byKey(const Key('thread-post-action-sheet'));
          expect(sheet, findsOneWidget);
          final strings = AppLocalizations.of(tester.element(sheet));
          expect(find.text(strings.threadPollCopyOptionText), findsOneWidget);
          await tester.tap(
            find.byKey(const Key('thread-post-copy-poll-option-action')),
          );
          await tester.pumpAndSettle();
          expect(writes, ['軟體區內容\n完整文字']);
          expect(command.called, isFalse);
          await _longPressVisibleTop(
            tester,
            find.byKey(const Key('thread-post-header-poll-copy')),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('thread-post-copy-poll-option-action')),
            findsNothing,
          );
          await tester.tap(
            find.byKey(const Key('thread-post-copy-all-action')),
          );
          await tester.pumpAndSettle();
          expect(writes, ['軟體區內容\n完整文字', '軟體內容']);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('long pressing post body opens copy actions and copy page', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 260);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final copiedTexts = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            final data = Map<String, dynamic>.from(call.arguments as Map);
            copiedTexts.add(data['text'] as String);
          }
          return null;
        },
      );
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        );
      });
      final longParagraph = List.filled(360, '长正文片段').join();
      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '55',
            subject: '复制测试',
            author: 'alice',
            replies: 1,
            views: 12,
            currentPage: 1,
            lastPage: 1,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: 'copy-1',
                author: 'author',
                authorId: '1',
                message:
                    '<p>第一段 <a href="thread-1-1-1.html">链接文本</a> $longParagraph</p>'
                    '<div class="quote"><blockquote><b>作者</b>: 引用正文</blockquote></div>'
                    '<img file="data/attachment/forum/page.jpg" />'
                    '<p>尾段 <img src="static/image/smiley/comcom/2.gif" alt="[笑]"></p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
              ThreadPost(
                pid: 'copy-2',
                author: 'other',
                authorId: '2',
                message: '<p>其它楼正文</p>',
                number: 2,
                isFirst: false,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(_buildTestApp(repository));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.byKey(const Key('thread-post-body-copy-1')), findsOneWidget);
      expect(find.byKey(const Key('thread-post-body-copy-1-0')), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const Key('thread-post-body-copy-1')),
          matching: find.byType(SelectionArea),
        ),
        findsNothing,
      );
      expect(
        find.ancestor(
          of: find.byKey(const Key('thread-detail-list')),
          matching: find.byType(SelectionArea),
        ),
        findsNothing,
      );
      final headerRichTexts = tester.widgetList<RichText>(
        find.descendant(
          of: find.byKey(const Key('thread-post-card-copy-1')),
          matching: find.byType(RichText),
        ),
      );
      expect(headerRichTexts, isNotEmpty);
      expect(
        headerRichTexts.every((text) => text.selectionRegistrar == null),
        isTrue,
      );
      expect(find.byKey(const Key('thread-post-card-copy-1')), findsOneWidget);

      await _longPressVisibleTop(
        tester,
        find.byKey(const Key('thread-post-body-copy-1')),
      );
      await _pumpThreadUiTransition(tester);

      expect(find.byKey(const Key('thread-post-action-sheet')), findsOneWidget);
      expect(find.text('回复'), findsOneWidget);
      expect(find.text('选择文本'), findsOneWidget);
      expect(find.text('全部复制'), findsOneWidget);

      await _tapPostActionSheetItem(
        tester,
        const Key('thread-post-copy-all-action'),
      );
      await _pumpThreadUiTransition(tester);

      expect(copiedTexts.single, contains('第一段 链接文本'));
      expect(copiedTexts.single, contains(longParagraph));
      expect(copiedTexts.single, contains('作者: 引用正文'));
      expect(copiedTexts.single, contains('尾段 [笑]'));
      expect(copiedTexts.single, isNot(contains('page.jpg')));
      expect(find.text('1# 正文已复制'), findsOneWidget);

      await _longPressVisibleTop(
        tester,
        find.byKey(const Key('thread-post-body-copy-1')),
      );
      await _pumpThreadUiTransition(tester);
      await _tapPostActionSheetItem(
        tester,
        const Key('thread-post-select-copy-action'),
      );
      await _pumpThreadUiTransition(tester);

      expect(
        find.descendant(
          of: find.byKey(const Key('thread-post-body-copy-1')),
          matching: find.byType(SelectionArea),
        ),
        findsOneWidget,
      );
      final inlineRichTexts = tester.widgetList<RichText>(
        find.descendant(
          of: find.byKey(const Key('thread-post-body-copy-1')),
          matching: find.byType(RichText),
        ),
      );
      expect(
        inlineRichTexts.any((text) => text.selectionRegistrar != null),
        isTrue,
      );
      await tester.binding.handlePopRoute();
      await _pumpThreadUiTransition(tester);
      expect(find.byType(SelectionArea), findsNothing);
    });

    testWidgets('opens a valid floor edit link in the existing WebView', (
      tester,
    ) async {
      final webViewDriver = _FakeForumWebViewDriver();
      const editUri =
          'https://bbs.yamibo.com/forum.php?mod=post&action=edit&fid=33&tid=100&pid=101&page=1&mobile=2';
      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '33',
            subject: '编辑测试',
            author: 'alice',
            replies: 1,
            views: 1,
            currentPage: 1,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: '101',
                author: 'alice',
                authorId: '1',
                message: '<p>正文</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
                editUrl: editUri,
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(
        _buildTestApp(
          repository,
          forumWebViewDriverFactory: () => webViewDriver,
        ),
      );
      await tester.pumpAndSettle();

      await _longPressVisibleTop(
        tester,
        find.byKey(const Key('thread-post-body-101')),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('thread-post-edit-action')), findsOneWidget);
      await _tapPostActionSheetItem(
        tester,
        const Key('thread-post-edit-action'),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ForumWebViewPage), findsOneWidget);
      expect(webViewDriver.bootstrapConfig?.initialUri, Uri.parse(editUri));
      expect(webViewDriver.loadedUris, contains(Uri.parse(editUri)));
      expect(
        webViewDriver.bootstrapConfig?.visualPolicy.earlyHiddenSelectors,
        containsAll(<String>['#header-padding', '.header.cl']),
      );
      expect(
        webViewDriver.bootstrapConfig?.visualPolicy.lateRemovedSelectors,
        containsAll(<String>['.footer.mt10.cl', '.foot.flex-box']),
      );
    });

    testWidgets('hides the floor edit action for missing or invalid links', (
      tester,
    ) async {
      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '33',
            subject: '编辑测试',
            author: 'alice',
            replies: 2,
            views: 1,
            currentPage: 1,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: '101',
                author: 'alice',
                authorId: '1',
                message: '<p>错误目标</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
                editUrl: 'https://bbs.yamibo.com/forum.php?mod=post&action=edit&fid=33&tid=100&pid=999',
              ),
              ThreadPost(
                pid: '102',
                author: 'bob',
                authorId: '2',
                message: '<p>没有编辑链接</p>',
                number: 2,
                isFirst: false,
                dateline: 'today',
              ),
              ThreadPost(
                pid: '103',
                author: 'carol',
                authorId: '3',
                message: '<p>错误帖子</p>',
                number: 3,
                isFirst: false,
                dateline: 'today',
                editUrl: 'https://bbs.yamibo.com/forum.php?mod=post&action=edit&fid=33&tid=999&pid=103',
              ),
              ThreadPost(
                pid: '104',
                author: 'dave',
                authorId: '4',
                message: '<p>外站链接</p>',
                number: 4,
                isFirst: false,
                dateline: 'today',
                editUrl: 'https://example.com/forum.php?mod=post&action=edit&fid=33&tid=100&pid=104',
              ),
              ThreadPost(
                pid: '105',
                author: 'erin',
                authorId: '5',
                message: '<p>错误动作</p>',
                number: 5,
                isFirst: false,
                dateline: 'today',
                editUrl: 'https://bbs.yamibo.com/forum.php?mod=post&action=reply&fid=33&tid=100&pid=105',
              ),
              ThreadPost(
                pid: '106',
                author: 'frank',
                authorId: '6',
                message: '<p>非法 fid</p>',
                number: 6,
                isFirst: false,
                dateline: 'today',
                editUrl: 'https://bbs.yamibo.com/forum.php?mod=post&action=edit&fid=abc&tid=100&pid=106',
              ),
              ThreadPost(
                pid: '107',
                author: 'grace',
                authorId: '7',
                message: '<p>非 HTTPS</p>',
                number: 7,
                isFirst: false,
                dateline: 'today',
                editUrl: 'http://bbs.yamibo.com/forum.php?mod=post&action=edit&fid=33&tid=100&pid=107',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(_buildTestApp(repository));
      await tester.pumpAndSettle();

      for (final pid in <String>[
        '101',
        '102',
        '103',
        '104',
        '105',
        '106',
        '107',
      ]) {
        await _longPressVisibleTop(
          tester,
          find.byKey(Key('thread-post-body-$pid')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('thread-post-edit-action')),
          findsNothing,
          reason: 'Invalid edit target must stay hidden for pid=$pid.',
        );
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
    });

    testWidgets('copies a source floor redirect with the current uid', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 260);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final copiedTexts = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            final data = Map<String, dynamic>.from(call.arguments as Map);
            copiedTexts.add(data['text'] as String);
          }
          return null;
        },
      );
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        );
      });

      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '55',
            subject: '楼层链接测试',
            author: 'alice',
            replies: 1,
            views: 12,
            currentPage: 1,
            lastPage: 1,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: '41585107',
                author: 'author',
                authorId: '11',
                message: '<p>正文</p>',
                number: 2,
                isFirst: false,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(
        _buildTestApp(
          repository,
          additionalOverrides: [
            authSessionControllerProvider.overrideWith(
              () => _FakeAuthSessionController(
                const AuthSessionViewState(
                  isLoggedIn: true,
                  uid: '597454',
                  username: 'alice',
                  isLoggingOut: false,
                ),
              ),
            ),
          ],
          home: Consumer(
            builder: (context, ref, child) {
              ref.watch(authSessionControllerProvider);
              return const ThreadDetailPage(tid: '100', subject: '楼层链接测试');
            },
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      await _longPressVisibleTop(
        tester,
        find.byKey(const Key('thread-post-body-41585107')),
      );
      await tester.pumpAndSettle();

      final l10n = await AppLocalizations.delegate.load(const Locale('zh'));
      expect(find.text(l10n.threadDetailCopyFloorLink), findsOneWidget);
      await _tapPostActionSheetItem(
        tester,
        const Key('thread-post-copy-floor-link-action'),
      );
      await tester.pumpAndSettle();

      expect(copiedTexts, <String>[
        'https://bbs.yamibo.com/forum.php?mod=redirect&goto=findpost&ptid=100&pid=41585107&fromuid=597454',
      ]);
      expect(
        find.text(l10n.threadDetailCopySuccess(l10n.threadDetailFloorLink)),
        findsOneWidget,
      );
    });

    testWidgets('uses current thread page as post image referer', (
      tester,
    ) async {
      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '30',
            subject: '带图主题',
            author: 'alice',
            replies: 0,
            views: 12,
            currentPage: page,
            perPage: 20,
            desktopUrl:
                'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=$tid&page=$page',
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message: '<img src="static/image/common/none.gif" file="data/attachment/forum/page-1.jpg" />',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(_buildTestApp(repository));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump();

      final image = tester.widget<CachedLibraryImage>(
        find.descendant(
          of: find.byKey(
            const Key('thread-post-html-first-readable-image-p1-0'),
          ),
          matching: find.byType(CachedLibraryImage),
        ),
      );
      final request = image.request;
      expect(request, isNotNull);
      expect(
        request!.sourceUrl,
        'https://bbs.yamibo.com/data/attachment/forum/page-1.jpg',
      );
      expect(
        image.referer,
        'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=100&page=1',
      );
    });

    testWidgets('opens native rate sheet and submits post rating', (
      tester,
    ) async {
      var loadCount = 0;
      final repository = _FakeThreadRepository((tid, page) async {
        loadCount++;
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '33',
            subject: '测试主题',
            author: 'alice',
            replies: 0,
            views: 1,
            currentPage: 1,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message: '<p>正文</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
                rateUrl: 'https://bbs.yamibo.com/forum.php?mod=misc&action=rate&tid=100&pid=p1',
              ),
            ],
          ),
        );
      });
      final rateRepository = _FakeThreadPostRatingInteraction();
      final invalidationService = _FakeNativePageCacheInvalidationService();

      await tester.pumpWidget(
        _buildTestApp(
          repository,
          postRateInteraction: rateRepository,
          pageCacheInvalidationService: invalidationService,
        ),
      );
      await tester.pumpAndSettle();

      await _openPostAction(
        tester,
        bodyKey: const Key('thread-post-body-p1'),
        actionKey: const Key('thread-post-rate-action'),
      );
      await tester.pumpAndSettle();

      expect(rateRepository.loadedRequest?.tid, '100');
      expect(rateRepository.loadedRequest?.pid, 'p1');
      expect(find.byKey(const Key('thread-post-rate-sheet')), findsOneWidget);
      expect(find.text('范围 0~5，今日剩余 10'), findsOneWidget);

      await tester.tap(find.byKey(const Key('thread-post-rate-reason-我很赞同')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('thread-post-rate-submit-button')));
      await tester.pumpAndSettle();

      expect(rateRepository.loadedRequest?.referer?.fragment, 'pidp1');
      expect(rateRepository.lastSubmission?.scores, <String, int>{'score1': 5});
      expect(rateRepository.lastSubmission?.reason, '我很赞同');
      expect(rateRepository.lastSubmission?.notifyAuthor, isFalse);
      expect(invalidationService.invalidatedThreadIds, <String>['100']);
      expect(loadCount, 2);
      expect(find.text('评分成功'), findsOneWidget);
    });

    testWidgets('opens native comment sheet and submits post comment', (
      tester,
    ) async {
      var loadCount = 0;
      final repository = _FakeThreadRepository((tid, page) async {
        loadCount++;
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '33',
            subject: '测试主题',
            author: 'alice',
            replies: 0,
            views: 1,
            currentPage: 1,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message: '<p>正文</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
                commentUrl: 'https://bbs.yamibo.com/forum.php?mod=misc&action=comment&tid=100&pid=p1',
              ),
            ],
          ),
        );
      });
      final commentRepository = _FakeThreadPostCommentInteraction();
      final invalidationService = _FakeNativePageCacheInvalidationService();

      await tester.pumpWidget(
        _buildTestApp(
          repository,
          postCommentInteraction: commentRepository,
          pageCacheInvalidationService: invalidationService,
        ),
      );
      await tester.pumpAndSettle();

      await _openPostAction(
        tester,
        bodyKey: const Key('thread-post-body-p1'),
        actionKey: const Key('thread-post-comment-action'),
      );
      await tester.pumpAndSettle();

      expect(commentRepository.loadedRequest?.tid, '100');
      expect(commentRepository.loadedRequest?.pid, 'p1');
      expect(
        find.byKey(const Key('thread-post-comment-sheet')),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const Key('thread-post-comment-message-input')),
        '这是测试点评',
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const Key('thread-post-comment-submit-button')),
      );
      await tester.pumpAndSettle();

      expect(commentRepository.lastSubmission?.preparation.pid, 'p1');
      expect(commentRepository.lastSubmission?.message, '这是测试点评');
      expect(invalidationService.invalidatedThreadIds, <String>['100']);
      expect(loadCount, 2);
      expect(find.text('点评成功'), findsOneWidget);
    });

    testWidgets('hides comment action when post has no comment url', (
      tester,
    ) async {
      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '33',
            subject: '测试主题',
            author: 'alice',
            replies: 1,
            views: 1,
            currentPage: 2,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: 'p2',
                author: 'bob',
                authorId: '2',
                message: '<p>第二楼</p>',
                number: 2,
                isFirst: false,
                dateline: 'today',
              ),
            ],
          ),
        );
      });
      final commentRepository = _FakeThreadPostCommentInteraction();

      await tester.pumpWidget(
        _buildTestApp(repository, postCommentInteraction: commentRepository),
      );
      await tester.pumpAndSettle();

      await _longPressVisibleTop(
        tester,
        find.byKey(const Key('thread-post-body-p2')),
      );
      await tester.pumpAndSettle();

      final actionSheet = find.byKey(const Key('thread-post-action-sheet'));
      expect(actionSheet, findsOneWidget);
      expect(
        find.descendant(of: actionSheet, matching: find.text('点评')),
        findsNothing,
      );
      expect(
        find.descendant(of: actionSheet, matching: find.text('回复')),
        findsOneWidget,
      );
      expect(commentRepository.loadedRequest, isNull);
    });

    testWidgets('renders comic forum posts without eager shelf parsing', (
      tester,
    ) async {
      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '30',
            typeid: '398',
            subject: '【测试汉化组】第1话',
            author: 'alice',
            replies: 0,
            views: 12,
            currentPage: 1,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message: '<p>漫画正文</p><img src="https://img.test/1.jpg"/><img src="https://img.test/%E3.jpg"/><a href="thread-100-1-1.html">1</a><a href="thread-101-1-1.html">2</a>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(_buildTestApp(repository));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.byKey(const Key('thread-post-card-p1')), findsOneWidget);
      expect(
        find.byKey(const Key('thread-post-html-first-body-p1')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('comic-add-to-shelf-button')), findsNothing);
      expect(find.byKey(const Key('comic-in-shelf-button')), findsNothing);
      expect(find.text('漫画 · 韩国漫画'), findsNothing);
      expect(find.textContaining('漫画候选（评分'), findsNothing);
    });

    testWidgets('hides local shelf entry for fid 49 novel first post', (
      tester,
    ) async {
      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '49',
            typeid: '293',
            subject: '测试小说帖',
            author: 'alice',
            replies: 0,
            views: 12,
            currentPage: 1,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message: '<p>第1章 开始</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      final novelRepository = _FakeNovelRepository();

      await tester.pumpWidget(
        _buildTestApp(repository, novelRepository: novelRepository),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.text('小说 · 原创'), findsNothing);
      expect(find.byKey(const Key('comic-add-to-shelf-button')), findsNothing);
      expect(find.byKey(const Key('comic-in-shelf-button')), findsNothing);
    });

    testWidgets(
      'keeps comic second-floor content as normal post detail content',
      (tester) async {
        final repository = _FakeThreadRepository((tid, page) async {
          return ApiSuccess(
            ThreadDetailData(
              tid: tid,
              fid: '30',
              typeid: '398',
              subject: '【测试汉化组】第1话',
              author: 'alice',
              replies: 1,
              views: 12,
              currentPage: 1,
              perPage: 20,
              posts: [
                ThreadPost(
                  pid: 'p1',
                  author: 'alice',
                  authorId: '1',
                  message: '<p>前言</p><img src="https://img.test/cover.jpg"/>',
                  number: 1,
                  isFirst: true,
                  dateline: 'today',
                ),
                ThreadPost(
                  pid: 'p2',
                  author: 'alice',
                  authorId: '1',
                  message: '<img src="https://img.test/page-1.jpg"/><img src="https://img.test/page-2.jpg"/>',
                  number: 2,
                  isFirst: false,
                  dateline: 'today',
                ),
              ],
            ),
          );
        });

        await tester.pumpWidget(_buildTestApp(repository));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        expect(find.byKey(const Key('thread-post-card-p1')), findsOneWidget);
        expect(
          find.byKey(const Key('thread-post-html-first-body-p1')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('comic-add-to-shelf-button')),
          findsNothing,
        );
      },
    );

    testWidgets('opens compact display settings from more menu', (
      tester,
    ) async {
      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '33',
            subject: '测试主题',
            author: 'alice',
            replies: 0,
            views: 1,
            currentPage: 1,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message: '<p>正文</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(_buildTestApp(repository));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('thread-detail-more-menu')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('thread-detail-display-settings-menu-item')),
        findsOneWidget,
      );

      await tester.tap(find.text('显示设置'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('thread-detail-display-settings-sheet')),
        findsOneWidget,
      );
      final bottomSheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
      expect(bottomSheet.showDragHandle, isFalse);
      expect(
        find.byKey(const Key('forum-html-reader-conversion-mode-control')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('forum-html-reader-conversion-none')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('forum-html-reader-conversion-simplified')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('forum-html-reader-conversion-traditional')),
        findsNothing,
      );
      expect(find.text('字号'), findsOneWidget);
      expect(find.text('间隔'), findsOneWidget);
      expect(
        find.byKey(const Key('forum-html-reader-font-scale-slider')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('forum-html-reader-line-height-slider')),
        findsOneWidget,
      );
      final fontScaleSlider = find.descendant(
        of: find.byKey(const Key('forum-html-reader-font-scale-slider')),
        matching: find.byType(Slider),
      );
      final lineHeightSlider = find.descendant(
        of: find.byKey(const Key('forum-html-reader-line-height-slider')),
        matching: find.byType(Slider),
      );
      expect(fontScaleSlider, findsOneWidget);
      expect(lineHeightSlider, findsOneWidget);
      expect(tester.getSize(fontScaleSlider).height, greaterThanOrEqualTo(48));
      expect(
        tester.getCenter(lineHeightSlider).dy -
            tester.getCenter(fontScaleSlider).dy,
        greaterThanOrEqualTo(72),
      );
      expect(
        find.byKey(const Key('forum-html-reader-paragraph-spacing-slider')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('forum-html-reader-preserve-font-size-switch')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('forum-html-reader-preserve-color-switch')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('forum-html-reader-preserve-background-switch')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('forum-html-reader-reset-button')),
        findsNothing,
      );
    });

    testWidgets(
      'legacy conversion preference does not affect production body',
      (tester) async {
        final preferencesRepository = _FakeForumHtmlReaderPreferencesRepository(
          ForumHtmlReaderPreferences.defaults().copyWith(
            conversionMode: TextConversionMode.toSimplified,
          ),
        );
        final repository = _FakeThreadRepository((tid, page) async {
          return ApiSuccess(
            ThreadDetailData(
              tid: tid,
              fid: '33',
              subject: '測試主题',
              author: 'alice樣',
              replies: 0,
              views: 1,
              currentPage: 1,
              perPage: 20,
              posts: [
                ThreadPost(
                  pid: 'p1',
                  author: 'alice樣',
                  authorId: '1',
                  message: '<p>正文樣本</p>',
                  number: 1,
                  isFirst: true,
                  dateline: 'today',
                ),
              ],
            ),
          );
        });

        await tester.pumpWidget(
          _buildTestApp(
            repository,
            forumHtmlReaderPreferencesRepository: preferencesRepository,
          ),
        );
        await tester.pumpAndSettle();

        expect(_richTextContaining('正文樣本'), findsOneWidget);
        expect(find.textContaining('alice樣'), findsOneWidget);
        expect(
          preferencesRepository.current.conversionMode,
          TextConversionMode.toSimplified,
        );

        await tester.tap(find.byKey(const Key('thread-detail-more-menu')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('显示设置'));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('forum-html-reader-conversion-mode-control')),
          findsNothing,
        );
        expect(_richTextContaining('正文樣本'), findsOneWidget);
        expect(_richTextContaining('正文样本'), findsNothing);
        expect(find.textContaining('alice樣'), findsOneWidget);
        expect(find.textContaining('alice样'), findsNothing);
      },
    );

    testWidgets(
      'manual language mode projects server content without another request',
      (tester) async {
        final historyRecorder = _RecordingHistoryVisitRecorder();
        final converter = _ThreadProjectionTestConverter(
          TextConversionMode.toTraditional,
        );
        final repository = _FakeThreadRepository((tid, page) async {
          return ApiSuccess(
            ThreadDetailData(
              tid: tid,
              fid: '33',
              forumName: '软件区',
              subject: '软件主题',
              author: '发型用户名',
              replies: 0,
              views: 1,
              currentPage: 1,
              perPage: 20,
              posts: [
                ThreadPost(
                  pid: 'p1',
                  author: '发型用户名',
                  authorId: '1',
                  message:
                      '<p>软件内容</p>'
                      '<a href="/home.php?mod=space&amp;uid=1">发型用户名</a>',
                  number: 1,
                  isFirst: true,
                  dateline: '软件时间',
                ),
              ],
            ),
          );
        });

        await tester.pumpWidget(
          _buildTestApp(
            repository,
            historyVisitRecorder: historyRecorder,
            additionalOverrides: <riverpod_misc.Override>[
              appServerContentConversionModeProvider.overrideWithValue(
                TextConversionMode.toTraditional,
              ),
              textConverterProvider.overrideWith((ref, mode) => converter),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(_appBarTitleText('軟體區'), findsOneWidget);
        expect(find.text('軟體主題'), findsOneWidget);
        expect(_richTextContaining('軟體內容'), findsOneWidget);
        expect(find.textContaining('发型用户名'), findsWidgets);
        expect(find.textContaining('髮型用戶名'), findsNothing);
        expect(repository.queryHistory, hasLength(1));
        expect(converter.callCount, 2);
        expect(historyRecorder.drafts, hasLength(1));
        expect(historyRecorder.drafts.single.title, '软件主题');
        expect(historyRecorder.drafts.single.forumName, '软件区');

        await tester.pump();
        expect(converter.callCount, 2);
      },
    );

    testWidgets('opens user profile from post author name', (tester) async {
      final webViewDriver = _FakeForumWebViewDriver();
      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '33',
            subject: '测试主题',
            author: 'alice',
            replies: 0,
            views: 1,
            currentPage: 1,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '509957',
                message: '<p>正文</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(
        _buildTestApp(
          repository,
          forumWebViewDriverFactory: () => webViewDriver,
          additionalOverrides: [
            verifiedSessionOwnerProvider.overrideWithValue(null),
            forumUserProfileRepositoryProvider.overrideWithValue(
              ProfileRepositoryFixture(),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('alice').first);
      await tester.pumpAndSettle();

      expect(find.byType(UserProfilePage), findsOneWidget);
      expect(
        tester.widget<UserProfilePage>(find.byType(UserProfilePage)).uid,
        '509957',
      );
      expect(webViewDriver.bootstrapConfig, isNull);
      expect(webViewDriver.loadedUris, isEmpty);
    });

    testWidgets('opens user profile from post author avatar', (tester) async {
      final webViewDriver = _FakeForumWebViewDriver();
      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '33',
            subject: '测试主题',
            author: 'alice',
            replies: 0,
            views: 1,
            currentPage: 1,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '509957',
                message: '<p>正文</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(
        _buildTestApp(
          repository,
          forumWebViewDriverFactory: () => webViewDriver,
          additionalOverrides: [
            verifiedSessionOwnerProvider.overrideWithValue(null),
            forumUserProfileRepositoryProvider.overrideWithValue(
              ProfileRepositoryFixture(),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('thread-author-avatar-p1')));
      await tester.pumpAndSettle();

      expect(find.byType(UserProfilePage), findsOneWidget);
      expect(
        tester.widget<UserProfilePage>(find.byType(UserProfilePage)).uid,
        '509957',
      );
      expect(webViewDriver.bootstrapConfig, isNull);
    });

    testWidgets('opens user profile from comment author name', (tester) async {
      final webViewDriver = _FakeForumWebViewDriver();
      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '33',
            subject: '测试主题',
            author: 'alice',
            replies: 0,
            views: 1,
            currentPage: 1,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message: '<p>正文</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
                comments: const <ThreadPostCommentEntry>[
                  ThreadPostCommentEntry(
                    author: 'commenter',
                    authorId: '777',
                    authorUrl: 'https://bbs.yamibo.com/home.php?mod=space&uid=777&mobile=2',
                    avatarUrl: 'https://bbs.yamibo.com/uc_server/data/avatar/000/00/07/77_avatar_small.jpg',
                    message: '点评内容',
                    dateline: 'today',
                  ),
                ],
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(
        _buildTestApp(
          repository,
          forumWebViewDriverFactory: () => webViewDriver,
          additionalOverrides: [
            verifiedSessionOwnerProvider.overrideWithValue(null),
            forumUserProfileRepositoryProvider.overrideWithValue(
              ProfileRepositoryFixture(),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('thread-comment-author-name-777')));
      await tester.pumpAndSettle();

      expect(find.byType(UserProfilePage), findsOneWidget);
      expect(
        tester.widget<UserProfilePage>(find.byType(UserProfilePage)).uid,
        '777',
      );
      expect(webViewDriver.bootstrapConfig, isNull);
      expect(webViewDriver.loadedUris, isEmpty);
    });

    testWidgets(
      'opens user profile from rating author name before and after expanding all ratings',
      (tester) async {
        final webViewDriver = _FakeForumWebViewDriver();
        final ratingsRepository = _FakeThreadPostRatingsRepository(
          results: const <ApiResult<ThreadPostRatingDetails>>[
            ApiSuccess<ThreadPostRatingDetails>(
              ThreadPostRatingDetails(
                participantCount: 2,
                totalScoreText: '积分 +5',
                ratings: <ThreadPostRating>[
                  ThreadPostRating(
                    userName: '预览评分人',
                    userId: '881',
                    score: '+2',
                    reason: '预览理由',
                    dateline: '2026-7-24 09:00',
                  ),
                  ThreadPostRating(
                    userName: '展开评分人',
                    userId: '882',
                    score: '+3',
                    reason: '完整理由',
                    dateline: '2026-7-24 10:00',
                  ),
                ],
              ),
            ),
          ],
        );
        final repository = _FakeThreadRepository((tid, page) async {
          return ApiSuccess(
            ThreadDetailData(
              tid: tid,
              fid: '33',
              subject: '测试主题',
              author: 'alice',
              replies: 0,
              views: 1,
              currentPage: 1,
              perPage: 20,
              posts: [
                ThreadPost(
                  pid: 'p1',
                  author: 'alice',
                  authorId: '1',
                  message: '<p>正文</p>',
                  number: 1,
                  isFirst: true,
                  dateline: 'today',
                  ratingSummary: const ThreadPostRatingSummary(
                    participantText: '参与人数 1',
                    scoreText: '积分 +2',
                    viewAllUrl: 'https://bbs.yamibo.com/forum.php?mod=misc&action=viewratings&tid=100&pid=p1',
                    ratings: <ThreadPostRating>[
                      ThreadPostRating(
                        userName: '预览评分人',
                        userId: '881',
                        score: '+2',
                        reason: '预览理由',
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        });

        await tester.pumpWidget(
          _buildTestApp(
            repository,
            postRatingsRepository: ratingsRepository,
            forumWebViewDriverFactory: () => webViewDriver,
            additionalOverrides: [
              verifiedSessionOwnerProvider.overrideWithValue(null),
              forumUserProfileRepositoryProvider.overrideWithValue(
                ProfileRepositoryFixture(),
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        // Before expanding: tapping the rater's name opens their profile
        // without triggering full-ratings load.
        await tester.tap(
          find.byKey(const Key('thread-rating-author-name-881')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(UserProfilePage), findsOneWidget);
        expect(
          tester.widget<UserProfilePage>(find.byType(UserProfilePage)).uid,
          '881',
        );
        expect(ratingsRepository.loadCount, 0);

        Navigator.of(tester.element(find.byType(UserProfilePage))).pop();
        await tester.pumpAndSettle();

        // Before expanding: tapping a non-username area (reason text) still
        // loads and expands all ratings.
        await tester.tap(find.text('预览理由'));
        await tester.pumpAndSettle();
        expect(ratingsRepository.loadCount, 1);
        expect(find.text('积分 +5'), findsOneWidget);
        expect(find.text('展开评分人'), findsOneWidget);

        // After expanding: tapping the newly loaded rater's name opens their
        // profile.
        await tester.tap(
          find.byKey(const Key('thread-rating-author-name-882')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(UserProfilePage), findsOneWidget);
        expect(
          tester.widget<UserProfilePage>(find.byType(UserProfilePage)).uid,
          '882',
        );
        expect(webViewDriver.bootstrapConfig, isNull);
        expect(webViewDriver.loadedUris, isEmpty);
      },
    );

    testWidgets(
      'rating row without uid stays non-clickable and falls through to expand',
      (tester) async {
        final ratingsRepository = _FakeThreadPostRatingsRepository(
          results: const <ApiResult<ThreadPostRatingDetails>>[
            ApiSuccess<ThreadPostRatingDetails>(
              ThreadPostRatingDetails(
                participantCount: 1,
                totalScoreText: '积分 +2',
                ratings: <ThreadPostRating>[
                  ThreadPostRating(
                    userName: '无编号用户',
                    score: '+2',
                    reason: '理由',
                  ),
                ],
              ),
            ),
          ],
        );
        final repository = _FakeThreadRepository((tid, page) async {
          return ApiSuccess(
            ThreadDetailData(
              tid: tid,
              fid: '33',
              subject: '测试主题',
              author: 'alice',
              replies: 0,
              views: 1,
              currentPage: 1,
              perPage: 20,
              posts: [
                ThreadPost(
                  pid: 'p1',
                  author: 'alice',
                  authorId: '1',
                  message: '<p>正文</p>',
                  number: 1,
                  isFirst: true,
                  dateline: 'today',
                  ratingSummary: const ThreadPostRatingSummary(
                    participantText: '参与人数 1',
                    scoreText: '积分 +2',
                    viewAllUrl: 'https://bbs.yamibo.com/forum.php?mod=misc&action=viewratings&tid=100&pid=p1',
                    ratings: <ThreadPostRating>[
                      ThreadPostRating(
                        userName: '无编号用户',
                        score: '+2',
                        reason: '理由',
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        });

        await tester.pumpWidget(
          _buildTestApp(
            repository,
            postRatingsRepository: ratingsRepository,
            additionalOverrides: [
              verifiedSessionOwnerProvider.overrideWithValue(null),
              forumUserProfileRepositoryProvider.overrideWithValue(
                ProfileRepositoryFixture(),
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const Key('thread-rating-author-name-无编号用户')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(UserProfilePage), findsNothing);
        expect(ratingsRepository.loadCount, 1);
      },
    );

    testWidgets('opens user profile from comment author avatar', (
      tester,
    ) async {
      final webViewDriver = _FakeForumWebViewDriver();
      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '33',
            subject: '测试主题',
            author: 'alice',
            replies: 0,
            views: 1,
            currentPage: 1,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message: '<p>正文</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
                comments: const <ThreadPostCommentEntry>[
                  ThreadPostCommentEntry(
                    author: 'commenter',
                    authorId: '778',
                    avatarUrl: 'https://bbs.yamibo.com/uc_server/data/avatar/000/00/07/78_avatar_small.jpg',
                    message: '点评内容',
                    dateline: 'today',
                  ),
                ],
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(
        _buildTestApp(
          repository,
          forumWebViewDriverFactory: () => webViewDriver,
          additionalOverrides: [
            verifiedSessionOwnerProvider.overrideWithValue(null),
            forumUserProfileRepositoryProvider.overrideWithValue(
              ProfileRepositoryFixture(),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const Key('thread-comment-author-avatar-778')),
      );
      await tester.pumpAndSettle();

      expect(find.byType(UserProfilePage), findsOneWidget);
      expect(
        tester.widget<UserProfilePage>(find.byType(UserProfilePage)).uid,
        '778',
      );
      expect(webViewDriver.bootstrapConfig, isNull);
    });

    testWidgets('opens comment profile from author url uid when id is empty', (
      tester,
    ) async {
      final webViewDriver = _FakeForumWebViewDriver();
      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '33',
            subject: '测试主题',
            author: 'alice',
            replies: 0,
            views: 1,
            currentPage: 1,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message: '<p>正文</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
                comments: const <ThreadPostCommentEntry>[
                  ThreadPostCommentEntry(
                    author: 'url-user',
                    authorId: '',
                    authorUrl: 'home.php?mod=space&uid=888&mobile=2',
                    message: '点评内容',
                    dateline: 'today',
                  ),
                ],
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(
        _buildTestApp(
          repository,
          forumWebViewDriverFactory: () => webViewDriver,
          additionalOverrides: [
            verifiedSessionOwnerProvider.overrideWithValue(null),
            forumUserProfileRepositoryProvider.overrideWithValue(
              ProfileRepositoryFixture(),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('url-user'));
      await tester.pumpAndSettle();

      expect(find.byType(UserProfilePage), findsOneWidget);
      expect(
        tester.widget<UserProfilePage>(find.byType(UserProfilePage)).uid,
        '888',
      );
      expect(webViewDriver.bootstrapConfig, isNull);
    });

    testWidgets('shows snackbar when comment author uid is missing', (
      tester,
    ) async {
      final webViewDriver = _FakeForumWebViewDriver();
      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '33',
            subject: '测试主题',
            author: 'alice',
            replies: 0,
            views: 1,
            currentPage: 1,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message: '<p>正文</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
                comments: const <ThreadPostCommentEntry>[
                  ThreadPostCommentEntry(
                    author: 'missing-user',
                    message: '点评内容',
                    dateline: 'today',
                  ),
                ],
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(
        _buildTestApp(
          repository,
          forumWebViewDriverFactory: () => webViewDriver,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('missing-user'));
      await tester.pump();

      expect(find.text('用户 UID 缺失'), findsOneWidget);
      expect(find.byType(ForumWebViewPage), findsNothing);
      expect(webViewDriver.loadedUris, isEmpty);
    });

    testWidgets('default comment avatar uses the local default asset', (
      tester,
    ) async {
      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '33',
            subject: '测试主题',
            author: 'alice',
            replies: 0,
            views: 1,
            currentPage: 1,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message: '<p>正文</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
                comments: const <ThreadPostCommentEntry>[
                  ThreadPostCommentEntry(
                    author: 'commenter',
                    authorId: '779',
                    avatarUrl: 'https://bbs.yamibo.com/uc_server/data/avatar/noavatar.svg',
                    message: '点评内容',
                    dateline: 'today',
                  ),
                ],
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(_buildTestApp(repository));
      await tester.pumpAndSettle();

      final avatar = find.byKey(const Key('thread-comment-author-avatar-779'));
      final image = tester.widget<CachedLibraryImage>(
        find.descendant(of: avatar, matching: find.byType(CachedLibraryImage)),
      );
      expect(image.request, isNull);
      expect(
        image.imageProviderOverride,
        isA<AssetImage>().having(
          (provider) => provider.assetName,
          'assetName',
          forumDefaultAvatarAsset,
        ),
      );
    });

    testWidgets('comment avatar uses avatar cache request baseline', (
      tester,
    ) async {
      final cacheService = _RecordingImageCacheService();
      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '33',
            subject: '测试主题',
            author: 'alice',
            replies: 0,
            views: 1,
            currentPage: 1,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message: '<p>正文</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
                comments: const <ThreadPostCommentEntry>[
                  ThreadPostCommentEntry(
                    author: 'commenter',
                    authorId: '780',
                    avatarUrl: 'https://bbs.yamibo.com/uc_server/data/avatar/000/00/07/80_avatar_small.jpg',
                    message: '点评内容',
                    dateline: 'today',
                  ),
                ],
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(
        _buildTestApp(repository, imageCacheService: cacheService),
      );
      await tester.pump();
      await tester.pump();

      final cachedAvatar = tester.widget<CachedLibraryImage>(
        find.descendant(
          of: find.byKey(const Key('thread-comment-author-avatar-780')),
          matching: find.byType(CachedLibraryImage),
        ),
      );

      expect(cachedAvatar.request?.role, ImageCacheRole.avatar);
      expect(cachedAvatar.request?.ownerType, ImageCacheOwnerType.thread);
      expect(cachedAvatar.request?.ownerId, '780');
      expect(
        cachedAvatar.request?.sourceUrl,
        'https://bbs.yamibo.com/uc_server/data/avatar/000/00/07/80_avatar_small.jpg',
      );
      expect(
        cacheService.requests.where(
          (request) => request.role == ImageCacheRole.avatar,
        ),
        isNotEmpty,
      );
    });

    testWidgets('favorites thread from app bar action', (tester) async {
      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '33',
            subject: '测试主题',
            author: 'alice',
            replies: 0,
            views: 1,
            currentPage: 1,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message: '<p>正文</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });
      final favoriteActionService = _FakeThreadFavoriteActionService();

      await tester.pumpWidget(
        _buildTestApp(repository, favoriteActionService: favoriteActionService),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('thread-detail-favorite-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(favoriteActionService.called, isTrue);
      expect(favoriteActionService.lastTid, '100');
      expect(find.byIcon(Icons.star), findsOneWidget);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(ThreadDetailPage)),
      );
      expect(find.text(l10n.threadFavoriteParseQueued), findsOneWidget);
    });

    testWidgets('applied composer reply reloads and displays the new post', (
      tester,
    ) async {
      const message = '这是测试回复';
      final replyCommand = _FakeThreadReplyCommand();
      final repository = _FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '33',
            subject: '测试主题',
            author: 'alice',
            replies: 0,
            views: 1,
            currentPage: 1,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message: '<p>正文</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
              if (replyCommand.submissions.isNotEmpty)
                _post(
                  pid: 'p2',
                  author: 'bob',
                  authorId: '2',
                  number: 2,
                  message: '<p>$message</p>',
                ),
            ],
          ),
        );
      });
      final invalidationService = _FakeNativePageCacheInvalidationService();

      await tester.pumpWidget(
        _buildTestApp(
          repository,
          replyRepository: replyCommand,
          pageCacheInvalidationService: invalidationService,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('thread-reply-submit-button')), findsNothing);
      expect(find.byKey(const Key('thread-reply-input')), findsNothing);
      expect(_richTextContaining(message), findsNothing);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(ThreadDetailPage)),
      );
      await _sendThreadReplyFromComposer(tester, message);

      expect(replyCommand.submissions.single.message, message);
      expect(invalidationService.invalidatedThreadIds, <String>['100']);
      expect(repository.queryHistory, hasLength(2));
      expect(find.byKey(const Key('reply-composer-send-button')), findsNothing);
      expect(_richTextContaining(message), findsOneWidget);
      expect(find.text(l10n.replySubmitSuccess), findsOneWidget);
    });

    testWidgets(
      'unconfirmed composer reply keeps the text without refreshing or resending',
      (tester) async {
        const message = '未确认的回复';
        const diagnostic = 'test_reply_receipt_missing';
        final replyCommand = _FakeThreadReplyCommand(
          result: const DataCommandOutcomeUnknown<ThreadReplyReceipt>(
            DataCommandFailure(
              kind: DataCommandFailureKind.network,
              retryPolicy: DataCommandRetryPolicy.explicitOnly,
              diagnosticMessage: diagnostic,
            ),
          ),
        );
        final repository = _FakeThreadRepository(
          (String tid, int page) async =>
              ApiSuccess(_postLoadingTestData(tid, page)),
        );
        final invalidationService = _FakeNativePageCacheInvalidationService();
        await tester.pumpWidget(
          _buildTestApp(
            repository,
            replyRepository: replyCommand,
            pageCacheInvalidationService: invalidationService,
          ),
        );
        await tester.pumpAndSettle();
        await _sendThreadReplyFromComposer(tester, message);

        final input = find.byKey(const Key('reply-composer-message-input'));
        final l10n = AppLocalizations.of(tester.element(input));
        expect(tester.widget<TextField>(input).controller?.text, message);
        expect(find.text(l10n.composerOutcomeUnknown('reply')), findsOneWidget);
        expect(find.textContaining(diagnostic), findsNothing);
        expect(replyCommand.submissions.single.message, message);
        expect(invalidationService.invalidatedThreadIds, isEmpty);
        expect(repository.queryHistory, hasLength(1));
      },
    );

    testWidgets(
      'tapping locked-block reply link opens native reply composer for current thread only',
      (tester) async {
        final webViewDriver = _FakeForumWebViewDriver();
        final repository = _FakeThreadRepository((tid, page) async {
          return ApiSuccess(
            ThreadDetailData(
              tid: tid,
              fid: '33',
              subject: '隐藏内容测试',
              author: 'alice',
              replies: 0,
              views: 1,
              currentPage: page,
              perPage: 20,
              posts: <ThreadPost>[
                ThreadPost(
                  pid: '101',
                  author: 'alice',
                  authorId: '1',
                  message:
                      '<div class="locked">测试用户，如果您要查看本帖隐藏内容请'
                      '<a href="forum.php?mod=post&amp;action=reply&amp;fid=33&amp;tid=100&amp;mobile=2">回复</a></div>'
                      '<p><a href="forum.php?mod=post&amp;action=reply&amp;fid=33&amp;tid=999&amp;mobile=2">他帖回复</a></p>',
                  number: 1,
                  isFirst: true,
                  dateline: 'today',
                ),
              ],
            ),
          );
        });

        await tester.pumpWidget(
          _buildTestApp(
            repository,
            forumWebViewDriverFactory: () => webViewDriver,
          ),
        );
        await tester.pumpAndSettle();

        final htmlWidget = tester.widget<HtmlWidget>(
          find.descendant(
            of: find.byKey(const Key('thread-post-body-101')),
            matching: find.byType(HtmlWidget),
          ),
        );

        await htmlWidget.onTapUrl!(
          'https://bbs.yamibo.com/forum.php?mod=post&action=reply&fid=33&tid=100&mobile=2',
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('reply-composer-quill-editor')),
          findsOneWidget,
        );
        expect(find.byType(ForumWebViewPage), findsNothing);

        Navigator.of(
          tester.element(find.byKey(const Key('reply-composer-quill-editor'))),
        ).pop();
        await tester.pumpAndSettle();

        await htmlWidget.onTapUrl!(
          'https://bbs.yamibo.com/forum.php?mod=post&action=reply&fid=33&tid=999&mobile=2',
        );
        await tester.pumpAndSettle();

        expect(find.byType(ForumWebViewPage), findsOneWidget);
        expect(
          webViewDriver.bootstrapConfig?.initialUri,
          Uri.parse(
            'https://bbs.yamibo.com/forum.php?mod=post&action=reply&fid=33&tid=999&mobile=2',
          ),
        );
      },
    );

    testWidgets(
      'locked-block reply link falls back when quote-replying or when fid mismatches',
      (tester) async {
        final webViewDriver = _FakeForumWebViewDriver();
        final repository = _FakeThreadRepository((tid, page) async {
          return ApiSuccess(
            ThreadDetailData(
              tid: tid,
              fid: '33',
              subject: '引用与版块不匹配测试',
              author: 'alice',
              replies: 0,
              views: 1,
              currentPage: page,
              perPage: 20,
              posts: <ThreadPost>[
                ThreadPost(
                  pid: '101',
                  author: 'alice',
                  authorId: '1',
                  message:
                      '<div class="locked">如果您要查看本帖隐藏内容请'
                      '<a href="forum.php?mod=post&amp;action=reply&amp;fid=33&amp;tid=100&amp;repquote=101&amp;mobile=2">回复</a></div>',
                  number: 1,
                  isFirst: true,
                  dateline: 'today',
                ),
              ],
            ),
          );
        });

        await tester.pumpWidget(
          _buildTestApp(
            repository,
            forumWebViewDriverFactory: () => webViewDriver,
          ),
        );
        await tester.pumpAndSettle();

        final htmlWidget = tester.widget<HtmlWidget>(
          find.descendant(
            of: find.byKey(const Key('thread-post-body-101')),
            matching: find.byType(HtmlWidget),
          ),
        );

        await htmlWidget.onTapUrl!(
          'https://bbs.yamibo.com/forum.php?mod=post&action=reply&fid=33&tid=100&repquote=101&mobile=2',
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('reply-composer-quill-editor')),
          findsNothing,
        );
        expect(find.byType(ForumWebViewPage), findsOneWidget);
      },
    );

    testWidgets(
      'locked-block reply link falls back instead of swallowing taps when current fid is empty or url is a submit action',
      (tester) async {
        final webViewDriver = _FakeForumWebViewDriver();
        final repository = _FakeThreadRepository((tid, page) async {
          return ApiSuccess(
            ThreadDetailData(
              tid: tid,
              fid: '',
              subject: '无版块ID测试',
              author: 'alice',
              replies: 0,
              views: 1,
              currentPage: page,
              perPage: 20,
              posts: <ThreadPost>[
                ThreadPost(
                  pid: '101',
                  author: 'alice',
                  authorId: '1',
                  message:
                      '<div class="locked">如果您要查看本帖隐藏内容请'
                      '<a href="forum.php?mod=post&amp;action=reply&amp;tid=100&amp;mobile=2">回复</a></div>',
                  number: 1,
                  isFirst: true,
                  dateline: 'today',
                ),
              ],
            ),
          );
        });

        await tester.pumpWidget(
          _buildTestApp(
            repository,
            forumWebViewDriverFactory: () => webViewDriver,
          ),
        );
        await tester.pumpAndSettle();

        final htmlWidget = tester.widget<HtmlWidget>(
          find.descendant(
            of: find.byKey(const Key('thread-post-body-101')),
            matching: find.byType(HtmlWidget),
          ),
        );

        await htmlWidget.onTapUrl!(
          'https://bbs.yamibo.com/forum.php?mod=post&action=reply&tid=100&mobile=2',
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('reply-composer-quill-editor')),
          findsNothing,
        );
        expect(find.byType(ForumWebViewPage), findsOneWidget);
      },
    );
  });
}

Future<void> _sendThreadReplyFromComposer(
  WidgetTester tester,
  String message,
) async {
  await tester.tap(find.byKey(const Key('thread-detail-appbar-reply-button')));
  await tester.pumpAndSettle();
  expect(find.byKey(const Key('reply-composer-quill-editor')), findsOneWidget);
  await tester.tap(find.byKey(const Key('reply-composer-source-button')));
  await tester.pumpAndSettle();
  await tester.enterText(
    find.byKey(const Key('reply-composer-message-input')),
    message,
  );
  await tester.pump();
  final send = find.byKey(const Key('reply-composer-send-button'));
  expect(tester.widget<IconButton>(send).onPressed, isNotNull);
  await tester.tap(send);
  await tester.pumpAndSettle();
}

final commentsCapabilities = ThreadPostCommentsReadCapabilities(
  values: DataCapabilitySet.supported(ThreadPostCommentsCapability.values),
);

forum_client.YamiboForumClient _clientWithPagedComments(
  ThreadPostCommentsRepository repository,
) => forum_client.YamiboForumClient(
  config: forum_client.ForumClientConfig(
    siteOrigin: Uri.parse('https://bbs.example.test'),
    apiOrigin: Uri.parse('https://api.example.test/mobile/index.php'),
    userAgent: 'test',
    desktopUserAgent: 'test',
  ),
  network: _UnusedForumNetwork(),
  sourcePlan: forum_client.ForumClientSourcePlan(postComments: repository),
);

final class _FakePagedCommentsRepository
    implements ThreadPostCommentsRepository {
  _FakePagedCommentsRepository(this._load);

  final Future<
    DataReadResult<ThreadPostCommentsPage, ThreadPostCommentsReadCapabilities>
  >
  Function(ThreadPostCommentsQuery)
  _load;
  final List<ThreadPostCommentsQuery> queries = [];

  @override
  ThreadPostCommentsSourceCapabilities get capabilities =>
      ThreadPostCommentsSourceCapabilities(
        values: DataCapabilitySet.supported(
          ThreadPostCommentsCapability.values,
        ),
      );

  @override
  Future<
    DataReadResult<ThreadPostCommentsPage, ThreadPostCommentsReadCapabilities>
  >
  load(
    ThreadPostCommentsQuery query, {
    CacheLoadPolicy cachePolicy = CacheLoadPolicy.networkFirst,
  }) {
    queries.add(query);
    return _load(query);
  }
}

final class _UnusedForumNetwork implements forum_client.ForumClientNetwork {
  @override
  Future<forum_client.ForumTransportResult<forum_client.ForumResponse<Object?>>>
  send(forum_client.ForumRequest request) {
    throw StateError('The comment repository should handle this read');
  }
}

ThreadDetailData _navigationData(int page, {required String pid}) =>
    ThreadDetailData(
      tid: '100',
      fid: '33',
      subject: 'Navigation fixture',
      author: 'Author',
      replies: 60,
      views: 1,
      currentPage: page,
      perPage: 20,
      lastPage: 4,
      posts: [
        ThreadPost(
          pid: pid,
          author: 'Author',
          authorId: '10',
          message: '<p>Verified body</p>',
          number: 21,
          isFirst: false,
          dateline: '',
        ),
      ],
    );

Widget _buildTestApp(
  ThreadRepository repository, {
  ThreadReplyCommand? replyRepository,
  NovelRepository? novelRepository,
  ThreadFavoriteActionService? favoriteActionService,
  _FakeThreadPostRatingInteraction? postRateInteraction,
  ThreadPostRatingsRepository? postRatingsRepository,
  _FakeThreadPostCommentInteraction? postCommentInteraction,
  ThreadPollVoteCommand? pollVoteCommand,
  ForumTagDirectoryRepository? tagDirectoryRepository,
  ThreadPostLocator? threadPostLocator,
  NativePageCacheInvalidationService? pageCacheInvalidationService,
  ImageCacheService? imageCacheService,
  ForumImagePrecacheService? forumImagePrecacheService,
  ForumWebViewDriverFactory? forumWebViewDriverFactory,
  ForumHtmlReaderPreferencesRepository? forumHtmlReaderPreferencesRepository,
  HistoryVisitRecorder? historyVisitRecorder,
  HistoryDiagnosticRecorder? historyDiagnosticRecorder,
  List<riverpod_misc.Override> additionalOverrides =
      const <riverpod_misc.Override>[],
  Widget? home,
  ThemeData? theme,
}) {
  return ProviderScope(
    overrides: <riverpod_misc.Override>[
      ..._threadDetailOverrides(
        repository,
        replyRepository: replyRepository,
        novelRepository: novelRepository,
        favoriteActionService: favoriteActionService,
        postRateInteraction: postRateInteraction,
        postRatingsRepository: postRatingsRepository,
        postCommentInteraction: postCommentInteraction,
        pollVoteCommand: pollVoteCommand,
        tagDirectoryRepository: tagDirectoryRepository,
        threadPostLocator: threadPostLocator,
        pageCacheInvalidationService: pageCacheInvalidationService,
        imageCacheService: imageCacheService,
        forumImagePrecacheService: forumImagePrecacheService,
        forumWebViewDriverFactory: forumWebViewDriverFactory,
        forumHtmlReaderPreferencesRepository:
            forumHtmlReaderPreferencesRepository,
        historyVisitRecorder: historyVisitRecorder,
        historyDiagnosticRecorder: historyDiagnosticRecorder,
      ),
      ...additionalOverrides,
    ],
    child: LocalizedTestApp(
      theme: theme,
      home: home ?? const ThreadDetailPage(tid: '100', subject: '测试主题'),
    ),
  );
}

List<riverpod_misc.Override> _threadDetailOverrides(
  ThreadRepository repository, {
  ThreadReplyCommand? replyRepository,
  NovelRepository? novelRepository,
  ThreadFavoriteActionService? favoriteActionService,
  _FakeThreadPostRatingInteraction? postRateInteraction,
  ThreadPostRatingsRepository? postRatingsRepository,
  _FakeThreadPostCommentInteraction? postCommentInteraction,
  ThreadPollVoteCommand? pollVoteCommand,
  ForumTagDirectoryRepository? tagDirectoryRepository,
  ThreadPostLocator? threadPostLocator,
  NativePageCacheInvalidationService? pageCacheInvalidationService,
  ImageCacheService? imageCacheService,
  ForumImagePrecacheService? forumImagePrecacheService,
  ForumWebViewDriverFactory? forumWebViewDriverFactory,
  ForumHtmlReaderPreferencesRepository? forumHtmlReaderPreferencesRepository,
  HistoryVisitRecorder? historyVisitRecorder,
  HistoryDiagnosticRecorder? historyDiagnosticRecorder,
}) {
  return [
    historyVisitRecorderProvider.overrideWithValue(
      historyVisitRecorder ?? const _NoopHistoryVisitRecorder(),
    ),
    historyDiagnosticRecorderProvider.overrideWithValue(
      historyDiagnosticRecorder ?? const NoopHistoryDiagnosticRecorder(),
    ),
    threadRepositoryProvider.overrideWithValue(repository),
    if (forumHtmlReaderPreferencesRepository != null)
      forumHtmlReaderPreferencesRepositoryProvider.overrideWithValue(
        forumHtmlReaderPreferencesRepository,
      ),
    imageCacheServiceProvider.overrideWithValue(
      imageCacheService ?? _NoopImageCacheService(),
    ),
    if (forumImagePrecacheService != null)
      forumImagePrecacheServiceProvider.overrideWithValue(
        forumImagePrecacheService,
      ),
    nativePageCacheInvalidationServiceProvider.overrideWithValue(
      pageCacheInvalidationService ?? _FakeNativePageCacheInvalidationService(),
    ),
    novelRepositoryProvider.overrideWithValue(
      novelRepository ?? _FakeNovelRepository(),
    ),
    threadReplyCommandProvider.overrideWithValue(
      replyRepository ?? _FakeThreadReplyCommand(),
    ),
    threadFavoriteActionServiceProvider.overrideWithValue(
      favoriteActionService ?? _FakeThreadFavoriteActionService(),
    ),
    threadPostRatingPreparationProvider.overrideWithValue(
      postRateInteraction ?? _FakeThreadPostRatingInteraction(),
    ),
    threadPostRatingCommandProvider.overrideWithValue(
      postRateInteraction ?? _FakeThreadPostRatingInteraction(),
    ),
    threadPostRatingsRepositoryProvider.overrideWithValue(
      postRatingsRepository ?? _FakeThreadPostRatingsRepository(),
    ),
    threadPostCommentPreparationProvider.overrideWithValue(
      postCommentInteraction ?? _FakeThreadPostCommentInteraction(),
    ),
    threadPostCommentCommandProvider.overrideWithValue(
      postCommentInteraction ?? _FakeThreadPostCommentInteraction(),
    ),
    threadPollVoteCommandProvider.overrideWithValue(
      pollVoteCommand ?? _FakeThreadPollVoteCommand(),
    ),
    threadPostLocatorProvider.overrideWithValue(
      threadPostLocator ?? _FakeThreadPostLocator(null),
    ),
    forumWebViewDriverFactoryProvider.overrideWith(
      (ref) => forumWebViewDriverFactory ?? _FakeForumWebViewDriver.new,
    ),
    cookieStoreProvider.overrideWithValue(_FakeCookieStore()),
    webViewCookieSyncServiceProvider.overrideWithValue(
      _FakeWebViewCookieSyncService(),
    ),
    favoriteForumCommandProvider.overrideWithValue(FakeFavoriteForumCommand()),
    forumTagRepositoryProvider.overrideWithValue(_FakeForumTagRepository()),
    forumTagDirectoryRepositoryProvider.overrideWithValue(
      tagDirectoryRepository ?? _FakeForumTagDirectoryRepository(),
    ),
    composerDraftRepositoryProvider.overrideWithValue(
      _MemoryComposerDraftRepository(),
    ),
    composerImagePickerProvider.overrideWithValue(_NoopComposerImagePicker()),
    composerImageUploadCoordinatorProvider.overrideWithValue(
      _NoopComposerImageUploadCoordinator(),
    ),
  ];
}

class _RecordingHistoryVisitRecorder implements HistoryVisitRecorder {
  final List<HistoryVisitDraft> drafts = <HistoryVisitDraft>[];

  @override
  Future<void> record(HistoryVisitDraft draft) async {
    drafts.add(draft);
  }
}

class _ThrowingHistoryVisitRecorder implements HistoryVisitRecorder {
  const _ThrowingHistoryVisitRecorder();

  @override
  Future<void> record(HistoryVisitDraft draft) {
    throw StateError('history unavailable');
  }
}

class _NoopHistoryVisitRecorder implements HistoryVisitRecorder {
  const _NoopHistoryVisitRecorder();

  @override
  Future<void> record(HistoryVisitDraft draft) async {}
}

class _RecordingHistoryDiagnostics implements HistoryDiagnosticRecorder {
  final List<String> skipReasons = <String>[];

  @override
  void recordQuery({
    required HistoryDiagnosticOutcome outcome,
    required int elapsedMs,
    required bool searching,
    int? itemCount,
    bool? hasMore,
    String? errorType,
  }) {}

  @override
  void recordSkip({
    required HistoryVisitSurface surface,
    required String reason,
  }) {
    skipReasons.add(reason);
  }

  @override
  void recordWrite({
    required HistoryTargetType targetType,
    required HistoryVisitSurface surface,
    required HistoryDiagnosticOutcome outcome,
    required int elapsedMs,
    String? errorType,
  }) {}
}

ThreadDetailData _postLoadingTestData(
  String tid,
  int page,
) => _threadDetailData(
  tid: tid,
  currentPage: page,
  lastPage: 2,
  posts: [
    ThreadPost(
      pid: page == 1 ? '200' : '201',
      author: 'test',
      authorId: '1',
      number: page,
      isFirst: page == 1,
      message: '<p>body</p>',
      dateline: '',
      commentNextPage: 2,
      ratingSummary: ThreadPostRatingSummary(
        participantText: '1',
        scoreText: '+1',
        ratings: const [],
        viewAllUrl:
            'https://bbs.yamibo.com/forum.php?mod=misc&action=viewratings&tid=$tid&pid=${page == 1 ? '200' : '201'}',
      ),
    ),
  ],
);

ThreadDetailData _threadDetailData({
  required String tid,
  required List<ThreadPost> posts,
  String subject = '测试主题',
  int currentPage = 1,
  int lastPage = 1,
}) {
  return ThreadDetailData(
    tid: tid,
    fid: '2',
    subject: subject,
    author: 'alice',
    replies: posts.length,
    views: 12,
    currentPage: currentPage,
    lastPage: lastPage,
    perPage: posts.length,
    posts: posts,
  );
}

class _FakeForumHtmlReaderPreferencesRepository
    implements ForumHtmlReaderPreferencesRepository {
  _FakeForumHtmlReaderPreferencesRepository(this.current);

  ForumHtmlReaderPreferences current;

  @override
  Future<ForumHtmlReaderPreferences> load() async => current;

  @override
  Future<void> save(ForumHtmlReaderPreferences preferences) async {
    current = preferences;
  }
}

class _DelayedForumImageDimensions implements ForumImageDimensionIndex {
  final pending = Completer<ForumImageDimensions?>();
  final queriedSpecs = <ForumImageLoadSpec>[];

  @override
  Future<ForumImageDimensions?> getBySpec(ForumImageLoadSpec spec) {
    queriedSpecs.add(spec);
    return pending.future;
  }

  @override
  Future<ForumImageDimensions?> getLastKnownBySpec(ForumImageLoadSpec spec) =>
      getBySpec(spec);

  @override
  Future<void> recordDecodedDimensions({
    required ForumImageLoadSpec spec,
    required Size size,
  }) async {}
}

class _NoopImageCacheService implements ImageCacheService {
  @override
  Future<CachedImageResult> ensureCached(ImageCacheRequest request) async {
    return CachedImageResult(
      success: true,
      cacheKey: request.cacheKey,
      localPath: io.File('assets/noavatar.png').absolute.path,
    );
  }

  @override
  Future<CachedImageResult?> getCached(String cacheKey) async => null;

  @override
  Future<CachedImageResult> copyProtectedLocalFile(
    ImageCacheLocalCopyRequest request,
  ) async {
    return CachedImageResult(
      success: true,
      cacheKey: request.cacheKey,
      localPath: request.sourcePath,
    );
  }

  @override
  Future<int> deleteByOwner({
    required ImageCacheOwnerType ownerType,
    required String ownerId,
  }) async {
    return 0;
  }

  @override
  Future<int> calculateUsageBytes({bool includeProtected = false}) async => 0;

  @override
  Future<void> pruneToLimit({required int maxBytes}) async {}

  @override
  Future<int> clearUnprotectedByRoles({
    required List<ImageCacheRole> roles,
  }) async {
    return 0;
  }

  @override
  Future<void> clearUnprotected() async {}
}

class _RecordingImageCacheService extends _NoopImageCacheService {
  final requests = <ImageCacheRequest>[];

  @override
  Future<CachedImageResult> ensureCached(ImageCacheRequest request) async {
    requests.add(request);
    return CachedImageResult(
      success: true,
      cacheKey: request.cacheKey,
      localPath: io.File('assets/noavatar.png').absolute.path,
    );
  }
}

class _FailedThreadInlineImageCacheService extends _NoopImageCacheService {
  @override
  Future<CachedImageResult> ensureCached(ImageCacheRequest request) {
    // This test controls layout metadata separately from image-byte loading.
    // A finite miss avoids asynchronous file decoding and its loading spinner.
    return request.role == ImageCacheRole.threadInline
        ? Future.value(CachedImageResult.failed)
        : super.ensureCached(request);
  }
}

class _RecordingForumImagePrecacheService implements ForumImagePrecacheService {
  final decodedSpecs = <ForumImageLoadSpec>[];
  final diskSpecs = <ForumImageLoadSpec>[];

  @override
  Future<ForumImagePrecacheResult> ensureDiskCached(
    ForumImageLoadSpec spec,
  ) async {
    diskSpecs.add(spec);
    return const ForumImagePrecacheResult(success: true);
  }

  @override
  Future<ForumImagePrecacheResult> precacheDecoded({
    required BuildContext context,
    required ForumImageLoadSpec spec,
    Size? expectedDisplaySize,
  }) async {
    decodedSpecs.add(spec);
    return const ForumImagePrecacheResult(success: true, decoded: true);
  }
}

class _FakeNativePageCacheInvalidationService
    implements NativePageCacheInvalidationService {
  final invalidatedThreadIds = <String>[];
  final invalidatedForumDisplayIds = <String>[];
  var homeInvalidationCount = 0;

  @override
  Future<void> invalidateThread(String tid) async {
    invalidatedThreadIds.add(tid);
  }

  @override
  Future<void> invalidateForumDisplay(String fid) async {
    invalidatedForumDisplayIds.add(fid);
  }

  @override
  Future<void> invalidateForumHome() async {
    homeInvalidationCount++;
  }
}

ThreadPost _post({
  required String pid,
  required String author,
  required String authorId,
  required int number,
  required String message,
  bool isFirst = false,
  ThreadPostRatingSummary? ratingSummary,
}) {
  return ThreadPost(
    pid: pid,
    author: author,
    authorId: authorId,
    message: message,
    number: number,
    isFirst: isFirst,
    dateline: 'today',
    ratingSummary: ratingSummary,
  );
}

Finder _popupMenuText(String text) {
  return find.descendant(
    of: find.byType(AppPopupMenuItem<String>),
    matching: find.text(text),
  );
}

Finder _appBarTitleText(String text) {
  return find.descendant(
    of: find.descendant(
      of: find.byType(AppBar),
      matching: find.byType(NavigationToolbar),
    ),
    matching: find.text(text),
  );
}

double _centerDxOf(WidgetTester tester, Finder finder) {
  return tester.getCenter(finder).dx;
}

double _contrastRatio(Color foreground, Color background) {
  final foregroundLuminance = foreground.computeLuminance();
  final backgroundLuminance = background.computeLuminance();
  final lighter = foregroundLuminance > backgroundLuminance
      ? foregroundLuminance
      : backgroundLuminance;
  final darker = foregroundLuminance > backgroundLuminance
      ? backgroundLuminance
      : foregroundLuminance;
  return (lighter + 0.05) / (darker + 0.05);
}

Finder _richTextContaining(String text) {
  return find.byWidgetPredicate((widget) {
    return widget is RichText && widget.text.toPlainText().contains(text);
  });
}

ThreadPost _imageReturnPost(String message) => ThreadPost(
  pid: 'p1',
  author: 'alice',
  authorId: '1',
  message: message,
  number: 1,
  isFirst: true,
  dateline: 'today',
);

String _imageReturnMessage({bool duplicateFirstPair = false}) => [
  for (var index = 0; index < 14; index++)
    '<img src="https://example.com/page-${duplicateFirstPair && index == 1 ? 0 : index}.jpg" width="300" height="180">',
  for (var index = 0; index < 20; index++) '<p>Remaining post text $index</p>',
].join();

ThreadRepository _imageReturnRepository(String message) =>
    _FakeThreadRepository(
      (tid, page, query) async => ApiSuccess(
        _threadDetailData(tid: tid, posts: [_imageReturnPost(message)]),
      ),
    );

Finder _imageReturnBodyImage(int index, {bool skipOffstage = true}) =>
    find.byKey(
      Key('thread-post-html-first-readable-image-p1-$index'),
      skipOffstage: skipOffstage,
    );

ScrollableState _imageReturnScrollable(WidgetTester tester) =>
    tester.state<ScrollableState>(
      find.descendant(
        of: find.byKey(const Key('thread-detail-list'), skipOffstage: false),
        matching: find.byType(Scrollable, skipOffstage: false),
        skipOffstage: false,
      ),
    );

Future<ThreadImageReaderPage> _openImageReturnReader(
  WidgetTester tester,
  ThreadRepository repository, {
  int initialIndex = 0,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{
    'reader_pref_mode': 'ltr',
  });
  tester.view.physicalSize = const Size(450, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    _buildTestApp(
      repository,
      imageCacheService: _FailedThreadInlineImageCacheService(),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 120));
  await _tapVisibleTop(tester, _imageReturnBodyImage(initialIndex));
  await _pumpThreadUiTransition(tester);
  final reader = tester.widget<ThreadImageReaderPage>(
    find.byType(ThreadImageReaderPage),
  );
  expect(reader.onBeforeExit, isNotNull);
  return reader;
}

ThreadImageReaderExitResult _imageReturnResult(
  ThreadImageReaderPage reader,
  int index,
) {
  final entry = reader.request.group.entries[index];
  return ThreadImageReaderExitResult(
    tid: reader.request.tid,
    pid: reader.request.pid,
    indexInPost: entry.indexInPost,
    cacheKey: entry.cacheKey,
    url: entry.url,
  );
}

Future<void> _prepareImageReturn(
  WidgetTester tester,
  ThreadImageReaderPage reader,
  ThreadImageReaderExitResult result,
) async {
  var completed = false;
  final preparation = reader.onBeforeExit!(result).then(
    (_) => completed = true,
  );
  for (var attempt = 0; attempt < 20 && !completed; attempt++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
  expect(
    completed,
    isTrue,
    reason: 'Body positioning must finish within a bounded number of frames',
  );
  await preparation;
}

Future<void> _readImageReturnPages(WidgetTester tester, int count) async {
  for (var index = 0; index < count; index++) {
    await tester.tapAt(
      tester.getCenter(find.byKey(const Key('shared-reader-right-tap-zone'))),
    );
    await tester.pump(const Duration(milliseconds: 330));
    await _pumpThreadUiTransition(tester);
  }
  final pageView = tester.widget<PageView>(
    find.byKey(const Key('thread-image-reader-page-view')),
  );
  expect(pageView.controller!.page, closeTo(count, 0.01));
}

Future<void> _pumpImageReturnTransition(WidgetTester tester) async {
  for (var frame = 0; frame < 10; frame++) {
    await tester.pump(const Duration(milliseconds: 80));
  }
}

/// Taps near a widget's visible top edge instead of its center.
///
/// `tester.tap` aims at the center, which lands outside the viewport whenever
/// the target is taller than the remaining space — `ensureVisible` only
/// guarantees partial visibility. Full-bleed post images hit that case.
Future<void> _tapVisibleTop(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  final topLeft = tester.getTopLeft(finder);
  final size = tester.getSize(finder);
  final viewHeight =
      tester.view.physicalSize.height / tester.view.devicePixelRatio;
  final viewWidth =
      tester.view.physicalSize.width / tester.view.devicePixelRatio;
  final y = (topLeft.dy + 8).clamp(1.0, viewHeight - 1);
  final x = (topLeft.dx + size.width / 2).clamp(1.0, viewWidth - 1);
  await tester.tapAt(Offset(x, y));
}

Future<void> _pumpThreadUiTransition(WidgetTester tester) async {
  // A post can keep remote media loading while navigation or a bottom sheet
  // has already finished animating. Bound the UI transition instead of
  // waiting for unrelated image streams to become idle.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _pumpThreadBodyUntil(
  WidgetTester tester,
  bool Function() ready,
) async {
  // Initial preferences and the selected runtime font resolve before body
  // publication; media visibility then needs the following layout frame.
  for (var frame = 0; frame < 30; frame++) {
    await tester.pump(const Duration(milliseconds: 16));
    if (ready()) return;
  }
  fail('Thread body did not become ready');
}

Future<void> _longPressVisibleTop(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  final topLeft = tester.getTopLeft(finder);
  final size = tester.getSize(finder);
  final viewHeight =
      tester.view.physicalSize.height / tester.view.devicePixelRatio;
  final y = (topLeft.dy + 8).clamp(1.0, viewHeight - 1);
  final x = (topLeft.dx + size.width / 2).clamp(
    1.0,
    tester.view.physicalSize.width / tester.view.devicePixelRatio - 1,
  );
  await tester.longPressAt(Offset(x, y));
}

Future<void> _openPostAction(
  WidgetTester tester, {
  required Key bodyKey,
  required Key actionKey,
}) async {
  await _longPressVisibleTop(tester, find.byKey(bodyKey));
  await tester.pumpAndSettle();
  expect(find.byKey(const Key('thread-post-action-sheet')), findsOneWidget);
  await _tapPostActionSheetItem(tester, actionKey);
}

Future<void> _tapPostActionSheetItem(WidgetTester tester, Key key) async {
  final item = find.byKey(key);
  await tester.ensureVisible(item);
  await tester.pump();
  await tester.tap(item);
}

class _FakeForumTagRepository implements ForumTagRepository {
  @override
  Future<ForumTagLookup> loadLookup() async {
    return ForumTagLookup(const <ForumBoardTagSet>[
      ForumBoardTagSet(
        fid: '30',
        name: '中文百合漫画区',
        tags: <ForumTagDefinition>[
          ForumTagDefinition(fid: '30', typeid: '398', name: '韩国漫画'),
          ForumTagDefinition(fid: '30', typeid: '65', name: '公告'),
        ],
      ),
      ForumBoardTagSet(
        fid: '49',
        name: '文学区',
        tags: <ForumTagDefinition>[
          ForumTagDefinition(fid: '49', typeid: '293', name: '原创'),
          ForumTagDefinition(fid: '49', typeid: '121', name: '公告'),
        ],
      ),
    ]);
  }
}

class _FakeForumTagDirectoryRepository implements ForumTagDirectoryRepository {
  final List<ForumTagDirectoryQuery> requestedQueries =
      <ForumTagDirectoryQuery>[];

  @override
  ForumTagDirectorySourceCapabilities get capabilities =>
      ForumTagDirectorySourceCapabilities(
        values: DataCapabilitySet<ForumTagDirectoryCapability>.from(
          supported: const <ForumTagDirectoryCapability>[
            ForumTagDirectoryCapability.stableTagIdentity,
            ForumTagDirectoryCapability.orderedTopics,
            ForumTagDirectoryCapability.stableTopicIdentity,
            ForumTagDirectoryCapability.topicTitle,
            ForumTagDirectoryCapability.tagName,
            ForumTagDirectoryCapability.topicForum,
            ForumTagDirectoryCapability.topicReplyCount,
            ForumTagDirectoryCapability.topicViewCount,
            ForumTagDirectoryCapability.directionalPagination,
            ForumTagDirectoryCapability.totalPageCount,
          ],
        ),
        paginationPrecision: PaginationPrecision.exact,
      );

  @override
  Future<
    DataReadResult<ForumTagDirectoryData, ForumTagDirectoryReadCapabilities>
  >
  load(
    ForumTagDirectoryQuery query, {
    CacheLoadPolicy cachePolicy = CacheLoadPolicy.cacheFirst,
  }) async {
    requestedQueries.add(query);
    return DataReadSuccess(
      data: const ForumTagDirectoryData(
        tag: ForumTagIdentity(id: '20674', name: '狱门抚子在此'),
        topics: <ForumTagTopicSummary>[
          ForumTagTopicSummary(
            tid: '549277',
            title: '狱门抚子在此 00',
            forumName: '中文百合漫画区',
            replyCount: 24,
            viewCount: 6111,
          ),
        ],
        pagination: ForumTagPagination(
          currentPage: 1,
          totalPages: 1,
          hasPrevious: false,
          hasNext: false,
        ),
      ),
      capabilities: capabilities.toReadCapabilities(),
      metadata: const DataReadMetadata.network(),
    );
  }
}

class _FakeThreadFavoriteActionService implements ThreadFavoriteActionService {
  final DataCommandResult<ThreadFavoriteActionResult> result =
      const DataCommandApplied<ThreadFavoriteActionResult>(
        ThreadFavoriteActionResult(parseQueued: true, alreadyFavorited: false),
      );
  bool called = false;
  String? lastTid;

  @override
  Future<DataCommandResult<ThreadFavoriteActionResult>> favoriteThread({
    required String tid,
    String? title,
  }) async {
    called = true;
    lastTid = tid;
    return result;
  }
}

class _FakeThreadPollVoteCommand implements ThreadPollVoteCommand {
  bool called = false;
  ThreadPollVoteSubmission? lastSubmission;
  DataCommandResult<ThreadPollVoteReceipt> result = const DataCommandApplied(
    ThreadPollVoteReceipt(fid: '33', tid: '100', optionIds: <String>['1']),
  );

  @override
  ThreadPollVoteCapabilities get capabilities => ThreadPollVoteCapabilities(
    values: DataCapabilitySet.supported(ThreadPollVoteCapability.values),
  );

  @override
  Future<DataCommandResult<ThreadPollVoteReceipt>> execute(
    ThreadPollVoteSubmission submission,
  ) async {
    called = true;
    lastSubmission = submission;
    return result;
  }
}

class _FakeThreadPostLocator implements ThreadPostLocator {
  _FakeThreadPostLocator(this.location);

  final ThreadPostLocation? location;
  int calls = 0;
  String? lastTid;
  String? lastPid;
  Uri? lastSourceUri;

  @override
  Future<ApiResult<ThreadPostLocation>> locate({
    required String tid,
    required String pid,
    required Uri sourceUri,
  }) async {
    calls++;
    lastTid = tid;
    lastPid = pid;
    lastSourceUri = sourceUri;
    final value = location;
    if (value == null) {
      return const ApiFailure<ThreadPostLocation>(
        ApiError(type: ApiErrorType.business, message: '测试未配置楼层定位'),
      );
    }
    return ApiSuccess<ThreadPostLocation>(value);
  }
}

class _FakeCookieStore extends CookieStore {
  @override
  Future<Map<String, String>> readCookieMap(Uri uri) async {
    return const <String, String>{};
  }

  @override
  Future<void> saveCookies(Uri uri, Map<String, String> cookies) async {}
}

class _FakeWebViewCookieJar implements WebViewCookieJar {
  @override
  Future<void> clear() async {}

  @override
  Future<Map<String, String>> readCookies(Uri uri) async {
    return const <String, String>{};
  }

  @override
  Future<void> writeCookies(Uri uri, Map<String, String> cookies) async {}
}

class _FakeWebViewCookieSyncService extends WebViewCookieSyncService {
  _FakeWebViewCookieSyncService()
    : super(
        cookieJar: _FakeWebViewCookieJar(),
        cookieStore: _FakeCookieStore(),
      );

  @override
  Future<Map<String, String>> syncToStore(
    Uri uri, {
    bool Function()? isCurrent,
  }) async {
    return const <String, String>{};
  }

  @override
  Future<void> clearWebViewCookies() async {}
}

class _FakeForumWebViewDriver implements ForumWebViewDriver {
  final List<Uri> loadedUris = <Uri>[];
  ForumWebViewBootstrapConfig? bootstrapConfig;
  ForumWebViewCallbacks? _callbacks;

  @override
  Widget buildWidget({Key? key}) {
    return SizedBox.expand(key: key);
  }

  @override
  Future<bool> canGoBack() async {
    return false;
  }

  @override
  Future<bool> clearCookies() async {
    return true;
  }

  @override
  Future<String?> getTitle() async {
    return '个人资料';
  }

  @override
  Future<void> goBack() async {}

  @override
  Future<void> initialize({
    required ForumWebViewCallbacks callbacks,
    required ForumWebViewBootstrapConfig bootstrapConfig,
  }) async {
    _callbacks = callbacks;
    this.bootstrapConfig = bootstrapConfig;
  }

  @override
  Future<void> load(Uri uri, {Map<String, String> headers = const {}}) async {
    loadedUris.add(uri);
    _callbacks?.onPageStarted(uri.toString());
    _callbacks?.onProgress(100);
    await _callbacks?.onPageFinished(uri.toString());
  }

  @override
  Future<ForumWebViewCapabilityProfile> probeCapabilities() async {
    return const ForumWebViewCapabilityProfile(
      documentStartMode: ForumWebViewDocumentStartMode.reliable,
      supportsContentBlockers: false,
      supportsTransparentBackground: true,
      supportsPlatformScrollTuning: true,
      supportsCookieHooks: true,
      supportsPageCommitVisible: true,
    );
  }

  @override
  Future<void> reload() async {}

  @override
  Future<void> runJavaScript(String script) async {}

  @override
  Future<Object?> runJavaScriptReturningResult(String script) async {
    return null;
  }

  @override
  Future<void> seedCookies({
    required String domain,
    required Map<String, String> cookies,
    String path = '/',
  }) async {}
}

class _FakeThreadPostRatingInteraction
    implements ThreadPostRatingPreparationRepository, ThreadPostRatingCommand {
  ThreadPostRatingPreparationRequest? loadedRequest;
  ThreadPostRatingSubmission? lastSubmission;

  @override
  ThreadPostRatingCapabilities get capabilities => ThreadPostRatingCapabilities(
    values: DataCapabilitySet.supported(ThreadPostRatingCapability.values),
  );

  @override
  Future<
    DataReadResult<ThreadPostRatingPreparation, ThreadPostRatingCapabilities>
  >
  load(ThreadPostRatingPreparationRequest request) async {
    loadedRequest = request;
    return DataReadSuccess(
      data: ThreadPostRatingPreparation(
        tid: request.tid,
        pid: request.pid,
        dimensions: const <ThreadPostRatingDimension>[
          ThreadPostRatingDimension(
            id: 'score1',
            label: '积分',
            minimum: 0,
            maximum: 5,
            initialScore: 0,
            todayRemaining: 10,
          ),
        ],
        reasonSuggestions: const <String>['我很赞同', '精品文章'],
        notificationPolicy: ThreadPostRatingNotificationPolicy.optional,
        notifyAuthorByDefault: false,
        token: const _FakeRatingToken(),
      ),
      capabilities: capabilities,
      metadata: const DataReadMetadata.network(),
    );
  }

  @override
  Future<DataCommandResult<ThreadPostRatingReceipt>> execute(
    ThreadPostRatingSubmission submission,
  ) async {
    lastSubmission = submission;
    return DataCommandApplied(
      ThreadPostRatingReceipt(
        tid: submission.preparation.tid,
        pid: submission.preparation.pid,
      ),
    );
  }
}

final class _FakeRatingToken implements ThreadPostRatingPreparationToken {
  const _FakeRatingToken();
}

class _FakeThreadPostRatingsRepository implements ThreadPostRatingsRepository {
  _FakeThreadPostRatingsRepository({
    List<ApiResult<ThreadPostRatingDetails>> results =
        const <ApiResult<ThreadPostRatingDetails>>[],
  }) : _results = List<ApiResult<ThreadPostRatingDetails>>.from(results);

  final List<ApiResult<ThreadPostRatingDetails>> _results;
  int loadCount = 0;
  String? loadedUrl;

  @override
  Future<ApiResult<ThreadPostRatingDetails>> loadAll(String viewAllUrl) async {
    loadCount += 1;
    loadedUrl = viewAllUrl;
    await Future<void>.delayed(const Duration(milliseconds: 1));
    if (_results.isNotEmpty) {
      return _results.removeAt(0);
    }
    return const ApiSuccess<ThreadPostRatingDetails>(
      ThreadPostRatingDetails(
        participantCount: 2,
        totalScoreText: '积分 +5 点',
        ratings: <ThreadPostRating>[
          ThreadPostRating(
            userName: '子子子车',
            userId: '736594',
            score: '+2',
            reason: '我很赞同',
          ),
          ThreadPostRating(
            userName: '完整评分用户',
            score: '+3',
            reason: '补充评分',
            dateline: '2026-7-24 10:00',
          ),
        ],
      ),
    );
  }
}

class _ControlledThreadPostRatingsRepository
    implements ThreadPostRatingsRepository {
  final _result = Completer<ApiResult<ThreadPostRatingDetails>>();
  int loadCount = 0;

  @override
  Future<ApiResult<ThreadPostRatingDetails>> loadAll(String viewAllUrl) {
    loadCount += 1;
    return _result.future;
  }

  void completeSuccess() {
    _result.complete(
      const ApiSuccess<ThreadPostRatingDetails>(
        ThreadPostRatingDetails(
          participantCount: 2,
          totalScoreText: '积分 +5 点',
          ratings: <ThreadPostRating>[
            ThreadPostRating(userName: '预览用户', score: '+2', reason: '预览理由'),
            ThreadPostRating(userName: '完整评分用户', score: '+3', reason: '补充评分'),
          ],
        ),
      ),
    );
  }
}

class _FakeThreadPostCommentInteraction
    implements
        ThreadPostCommentPreparationRepository,
        ThreadPostCommentCommand {
  ThreadPostCommentPreparationRequest? loadedRequest;
  ThreadPostCommentSubmission? lastSubmission;

  @override
  ThreadPostCommentCapabilities get capabilities =>
      ThreadPostCommentCapabilities(
        values: DataCapabilitySet.supported(ThreadPostCommentCapability.values),
      );

  @override
  Future<
    DataReadResult<ThreadPostCommentPreparation, ThreadPostCommentCapabilities>
  >
  load(ThreadPostCommentPreparationRequest request) async {
    loadedRequest = request;
    return DataReadSuccess(
      data: ThreadPostCommentPreparation(
        tid: request.tid,
        pid: request.pid,
        maxLength: 200,
        token: const _FakeCommentToken(),
      ),
      capabilities: capabilities,
      metadata: const DataReadMetadata.network(),
    );
  }

  @override
  Future<DataCommandResult<ThreadPostCommentReceipt>> execute(
    ThreadPostCommentSubmission submission,
  ) async {
    lastSubmission = submission;
    return DataCommandApplied(
      ThreadPostCommentReceipt(
        tid: submission.preparation.tid,
        pid: submission.preparation.pid,
      ),
    );
  }
}

final class _FakeCommentToken implements ThreadPostCommentPreparationToken {
  const _FakeCommentToken();
}

final ThreadReplyCapabilities _threadReplyCapabilities =
    ThreadReplyCapabilities(
      values: DataCapabilitySet<ThreadReplyCapability>.supported(
        ThreadReplyCapability.values,
      ),
    );

class _FakeThreadReplyCommand implements ThreadReplyCommand {
  _FakeThreadReplyCommand({
    this.result = const DataCommandApplied<ThreadReplyReceipt>(
      ThreadReplyReceipt(
        tid: '100',
        pid: 'p2',
        publicationState: ThreadPublicationState.published,
      ),
    ),
  });

  final DataCommandResult<ThreadReplyReceipt> result;
  final submissions = <ThreadReplySubmission>[];

  @override
  ThreadReplyCapabilities get capabilities => _threadReplyCapabilities;

  @override
  Future<DataCommandResult<ThreadReplyReceipt>> execute(
    ThreadReplySubmission submission,
  ) async {
    submissions.add(submission);
    return result;
  }
}

class _FakeAuthSessionController extends AuthSessionController {
  _FakeAuthSessionController(this._session);

  final AuthSessionViewState _session;

  @override
  Future<AuthSessionViewState> build() async => _session;
}

class _ReadingLifecycleObserver implements ThreadBodyReadingObserver {
  Completer<void>? flushGate;
  int flushCalls = 0;
  bool retired = false;
  @override
  bool tracks(String tid, String pid) => pid == '200';
  @override
  ThreadBodyRestoreTarget? restoreTarget({
    required String tid,
    required String pid,
    required Object bodyIdentity,
  }) => null;
  @override
  void onContentChanged(Object contentIdentity) {}
  @override
  void onViewport(ThreadBodyReadingViewport viewport) {}
  @override
  void onVisibility({required bool frontmost, required bool resumed}) {}
  @override
  void cancelPendingCompletion() {}
  @override
  Future<void> flush() {
    flushCalls++;
    return flushGate?.future ?? Future<void>.value();
  }

  @override
  void retire() {
    retired = true;
  }
}

class _FakeThreadRepository implements ThreadRepository {
  _FakeThreadRepository(this._loader, {this.metadata});

  final Function _loader;
  final DataReadMetadata? metadata;
  final List<Map<String, String>> queryHistory = <Map<String, String>>[];

  @override
  ThreadDetailSourceCapabilities get capabilities =>
      ThreadDetailSourceCapabilities.full;

  @override
  Future<DataReadResult<ThreadDetailData, ThreadDetailReadCapabilities>>
  getThreadDetail({
    required String tid,
    int page = 1,
    ThreadDetailQuery query = const ThreadDetailQuery(),
  }) async {
    final queryParameters = query.toRequestParameters();
    queryHistory.add(Map<String, String>.from(queryParameters));
    final loader = _loader;
    final ApiResult<ThreadDetailData> result;
    if (loader
        is Future<ApiResult<ThreadDetailData>> Function(
          String,
          int,
          Map<String, String>,
        )) {
      result = await loader(tid, page, queryParameters);
    } else {
      result =
          await (loader
              as Future<ApiResult<ThreadDetailData>> Function(String, int))(
            tid,
            page,
          );
    }
    final mapped = dataReadResultFromApiResult(
      result,
      capabilities: capabilities.toReadCapabilities(),
    );
    if (metadata != null &&
        mapped
            is DataReadSuccess<
              ThreadDetailData,
              ThreadDetailReadCapabilities
            >) {
      return DataReadSuccess(
        data: mapped.data,
        capabilities: mapped.capabilities,
        metadata: metadata!,
      );
    }
    return mapped;
  }
}

final class _PageHandoff implements ThreadDetailHandoff {}

final class _HandoffThreadRepository
    implements ThreadRepository, ThreadDetailHandoffReader {
  _HandoffThreadRepository(this._handoff);

  final _PageHandoff _handoff;
  int handoffReads = 0;
  int ordinaryReads = 0;

  @override
  ThreadDetailSourceCapabilities get capabilities =>
      ThreadDetailSourceCapabilities.full;

  @override
  Future<DataReadResult<ThreadDetailData, ThreadDetailReadCapabilities>>
  getThreadDetail({
    required String tid,
    int page = 1,
    ThreadDetailQuery query = const ThreadDetailQuery(),
  }) async {
    ordinaryReads++;
    return _result(page);
  }

  @override
  Future<DataReadResult<ThreadDetailData, ThreadDetailReadCapabilities>?>
  consumeHandoff(
    ThreadDetailHandoff handoff, {
    required String tid,
    required String pid,
    required int page,
    ThreadDetailQuery query = const ThreadDetailQuery(),
  }) async {
    handoffReads++;
    if (!identical(handoff, _handoff) ||
        tid != '100' ||
        pid != '200' ||
        page != 3 ||
        !query.isEmpty) {
      return null;
    }
    return _result(page);
  }

  DataReadResult<ThreadDetailData, ThreadDetailReadCapabilities> _result(
    int page,
  ) => DataReadSuccess(
    data: _navigationData(page, pid: '200'),
    capabilities: capabilities.toReadCapabilities(),
    metadata: const DataReadMetadata.network(),
  );
}

class _ThreadProjectionTestConverter implements TextConverter {
  _ThreadProjectionTestConverter(this.mode);

  @override
  final TextConversionMode mode;
  int callCount = 0;

  @override
  String get id => 'thread-page-test:${mode.name}';

  @override
  Future<String> convertHtml(String html) async {
    callCount += 1;
    return html
        .replaceAll('软件', '軟體')
        .replaceAll('区', '區')
        .replaceAll('主题', '主題')
        .replaceAll('内容', '內容')
        .replaceAll('发型', '髮型')
        .replaceAll('用户', '用戶')
        .replaceAll('时间', '時間');
  }
}

class _MemoryComposerDraftRepository implements ComposerDraftRepository {
  final Map<ComposerDraftIdentity, ComposerDraftSnapshot> _drafts =
      <ComposerDraftIdentity, ComposerDraftSnapshot>{};

  @override
  Future<void> deleteDraft(ComposerDraftIdentity identity) async {
    _drafts.remove(identity);
  }

  @override
  Future<ComposerDraftSnapshot?> loadDraft(
    ComposerDraftIdentity identity,
  ) async {
    return _drafts[identity];
  }

  @override
  Future<ComposerDraftPruneResult> pruneDrafts({
    Duration maxAge = const Duration(days: 30),
    int maxCount = 100,
  }) async {
    return ComposerDraftPruneResult(removedCount: 0, keptCount: _drafts.length);
  }

  @override
  Future<void> saveDraft(ComposerDraftSnapshot snapshot) async {
    _drafts[snapshot.identity] = snapshot;
  }

  @override
  Future<List<ComposerDraftSnapshot>> listDraftsForThread({
    required String fid,
    required String tid,
    String? title,
  }) async {
    return _drafts.values
        .where(
          (draft) => draft.identity.fid == fid && draft.identity.tid == tid,
        )
        .toList(growable: false);
  }
}

class _NoopComposerImagePicker implements ComposerImagePicker {
  @override
  Future<List<ComposerPickedImage>> pickImagesInOrder() async {
    return const <ComposerPickedImage>[];
  }
}

class _NoopComposerImageUploadCoordinator
    implements ComposerImageUploadCoordinator {
  @override
  void cancel() {}

  @override
  Stream<ComposerImageUploadEvent> uploadInOrder({
    required String fid,
    required List<ComposerImageAttachment> attachments,
  }) {
    return const Stream<ComposerImageUploadEvent>.empty();
  }
}

class _FakeNovelRepository implements NovelRepository {
  final Set<String> _ids = <String>{};

  @override
  Future<String> createCategory({required String name}) async => 'default';

  @override
  Future<void> deleteCategory({required String categoryId}) async {}

  @override
  Future<List<NovelShelfCategory>> getCategories() async {
    return <NovelShelfCategory>[
      NovelShelfCategory(
        categoryId: 'default',
        name: '默认',
        sortOrder: 0,
        createdAt: DateTime(2026, 1, 1),
      ),
    ];
  }

  @override
  Future<NovelItem?> getDetail({required String novelId}) async {
    if (!_ids.contains(novelId)) {
      return null;
    }
    return NovelItem(
      novelId: novelId,
      sourceTid: '100',
      sourceFid: '49',
      sourceTypeId: null,
      sourceTagName: null,
      title: '测试小说',
      author: '作者A',
      coverImageUrl: null,
      updatedAt: DateTime(2026, 5, 3),
      episodeCount: 1,
    );
  }

  @override
  Future<NovelChapterContent?> getChapterContent({
    required String episodeId,
  }) async => null;

  @override
  Future<List<NovelEpisodeItem>> getEpisodes({
    required String novelId,
    bool descending = false,
  }) async {
    return const <NovelEpisodeItem>[];
  }

  @override
  Future<List<NovelItem>> getShelfItems({
    String categoryId = 'default',
  }) async => const <NovelItem>[];

  @override
  Future<void> moveNovelToCategory({
    required String novelId,
    required String fromCategoryId,
    required String toCategoryId,
  }) async {}

  @override
  Future<NovelReadingProgress?> getReadingProgress({
    required String novelId,
  }) async => null;

  @override
  Future<void> removeFromShelf({required String novelId}) async {
    _ids.remove(novelId);
  }

  @override
  Future<void> purgeWork({required String novelId}) async {
    _ids.remove(novelId);
  }

  @override
  Future<void> renameCategory({
    required String categoryId,
    required String newName,
  }) async {}

  @override
  Future<void> saveReadingProgress({
    required String novelId,
    required String episodeId,
    required double scrollOffset,
    NovelReaderFlowMode flowMode = NovelReaderFlowMode.vertical,
    int pageIndex = 0,
    int? pageCount,
    String? anchorNodeId,
    int anchorTextOffset = 0,
    int anchorFormatVersion = 0,
    String? anchorTextIdentity,
    bool? isProgressPercentValid,
    String? paginationKey,
    double progressPercent = 0,
  }) async {}

  @override
  Future<void> addReaderBookmark({
    required NovelReaderBookmark bookmark,
  }) async {}

  @override
  Future<List<NovelReaderBookmark>> listReaderBookmarks({
    required String novelId,
  }) async {
    return const <NovelReaderBookmark>[];
  }

  @override
  Future<void> removeReaderBookmark({required String bookmarkId}) async {}

  @override
  Future<void> toggleEpisodeBookmark({
    required String novelId,
    required String episodeId,
    required bool isBookmarked,
  }) async {}
}

// A built body can still be hidden while its first real layout is published.
Future<void> _waitForThreadEntry(WidgetTester tester) => _pumpThreadBodyUntil(
  tester,
  () => find.byType(ThreadDetailLoading).evaluate().isEmpty,
);
