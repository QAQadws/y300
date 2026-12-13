import 'dart:async';

import 'package:flutter/material.dart';

import '../../../test_support/localized_test_app.dart';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:y300/app/localization/app_server_content_conversion_provider.dart';
import 'package:y300/app/theme/app_theme.dart';
import 'package:y300/features/auth/application/auth_session_controller.dart';

import 'package:y300/core/network/api_result.dart';
import 'package:yamibo_forum_client/yamibo_forum_client_contracts.dart'
    hide ThreadPostRatingsRepository;
import 'package:y300/core/network/yamibo_forum_client_provider.dart';
import 'package:y300/core/network/yamibo/yamibo_session_snapshot.dart';
import 'package:y300/core/network/yamibo/yamibo_session_store.dart';
import 'package:y300/features/forum/presentation/webview/forum_webview_page.dart';

import 'package:y300/features/reader_shared/domain/rich_text/text_conversion/text_converter_factory.dart';
import 'package:y300/features/reader_shared/domain/rich_text/text_conversion/text_conversion_mode.dart';
import 'package:y300/features/thread/data/repositories/thread_post_ratings_repository.dart';
import 'package:y300/features/thread/presentation/thread_detail_controller.dart';
import 'package:y300/features/thread/presentation/thread_detail_page.dart';
import 'package:y300/features/thread/presentation/widgets/thread_detail_theme.dart';
import 'package:y300/features/thread/presentation/widgets/thread_detail_widgets.dart';
import 'package:y300/l10n/app_localizations.dart';

import '../test_support/thread_detail_page_test_support.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('ThreadDetailPage', () {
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
        final comments = FakePagedCommentsRepository((query) async {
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
        final client = clientWithPagedComments(comments);
        final converter = ThreadProjectionTestConverter(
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
        final repository = FakeThreadRepository(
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
          buildThreadDetailTestApp(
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
        final comments = FakePagedCommentsRepository((_) => pending.future);
        final repository = FakeThreadRepository(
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
          buildThreadDetailTestApp(
            repository,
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

    testWidgets('keeps rating preview on failure and retries inline', (
      tester,
    ) async {
      final ratingsRepository = FakeThreadPostRatingsRepository(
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
      final repository = FakeThreadRepository.withQuery((
        tid,
        page,
        query,
      ) async {
        return ApiSuccess(
          threadDetailTestData(
            tid: tid,
            posts: <ThreadPost>[
              threadTestPost(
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
        buildThreadDetailTestApp(
          repository,
          postRatingsRepository: ratingsRepository,
        ),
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
      final ratingsRepository = ControlledThreadPostRatingsRepository();
      final repository = FakeThreadRepository.withQuery((
        tid,
        page,
        query,
      ) async {
        return ApiSuccess(
          threadDetailTestData(
            tid: tid,
            posts: <ThreadPost>[
              threadTestPost(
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
        buildThreadDetailTestApp(
          repository,
          postRatingsRepository: ratingsRepository,
        ),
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

      final repository = FakeThreadRepository((tid, page) async {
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

      await tester.pumpWidget(buildThreadDetailTestApp(repository));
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

    testWidgets('selects and submits poll vote then reloads current page', (
      tester,
    ) async {
      var callCount = 0;
      final repository = FakeThreadRepository((tid, page) async {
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
      final pollVoteCommand = FakeThreadPollVoteCommand();
      final invalidationService = FakeNativePageCacheInvalidationService();

      await tester.pumpWidget(
        buildThreadDetailTestApp(
          repository,
          pollVoteCommand: pollVoteCommand,
          pageCacheInvalidationService: invalidationService,
        ),
      );
      await tester.pump();
      await waitForThreadEntry(tester);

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
      final repository = FakeThreadRepository((tid, page) async {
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
      final pollVoteCommand = FakeThreadPollVoteCommand();

      await tester.pumpWidget(
        buildThreadDetailTestApp(repository, pollVoteCommand: pollVoteCommand),
      );
      await tester.pump();
      await waitForThreadEntry(tester);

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
          final repository = FakeThreadRepository(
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
          final command = FakeThreadPollVoteCommand();
          await tester.pumpWidget(
            buildThreadDetailTestApp(
              repository,
              pollVoteCommand: command,
              additionalOverrides: [
                appServerContentConversionModeProvider.overrideWithValue(
                  TextConversionMode.toTraditional,
                ),
                textConverterProvider.overrideWith(
                  (ref, mode) => ThreadProjectionTestConverter(mode),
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
          await longPressVisibleTop(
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
      final repository = FakeThreadRepository((tid, page) async {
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

      await tester.pumpWidget(buildThreadDetailTestApp(repository));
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

      await longPressVisibleTop(
        tester,
        find.byKey(const Key('thread-post-body-copy-1')),
      );
      await pumpThreadUiTransition(tester);

      expect(find.byKey(const Key('thread-post-action-sheet')), findsOneWidget);
      expect(find.text('回复'), findsOneWidget);
      expect(find.text('选择文本'), findsOneWidget);
      expect(find.text('全部复制'), findsOneWidget);

      await tapPostActionSheetItem(
        tester,
        const Key('thread-post-copy-all-action'),
      );
      await pumpThreadUiTransition(tester);

      expect(copiedTexts.single, contains('第一段 链接文本'));
      expect(copiedTexts.single, contains(longParagraph));
      expect(copiedTexts.single, contains('作者: 引用正文'));
      expect(copiedTexts.single, contains('尾段 [笑]'));
      expect(copiedTexts.single, isNot(contains('page.jpg')));
      expect(find.text('1# 正文已复制'), findsOneWidget);

      await longPressVisibleTop(
        tester,
        find.byKey(const Key('thread-post-body-copy-1')),
      );
      await pumpThreadUiTransition(tester);
      await tapPostActionSheetItem(
        tester,
        const Key('thread-post-select-copy-action'),
      );
      await pumpThreadUiTransition(tester);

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
      await pumpThreadUiTransition(tester);
      expect(find.byType(SelectionArea), findsNothing);
    });

    testWidgets('opens a valid floor edit link in the existing WebView', (
      tester,
    ) async {
      final webViewDriver = FakeForumWebViewDriver();
      const editUri =
          'https://bbs.yamibo.com/forum.php?mod=post&action=edit&fid=33&tid=100&pid=101&page=1&mobile=2';
      final repository = FakeThreadRepository((tid, page) async {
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
        buildThreadDetailTestApp(
          repository,
          forumWebViewDriverFactory: () => webViewDriver,
        ),
      );
      await tester.pumpAndSettle();

      await longPressVisibleTop(
        tester,
        find.byKey(const Key('thread-post-body-101')),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('thread-post-edit-action')), findsOneWidget);
      await tapPostActionSheetItem(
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
      final repository = FakeThreadRepository((tid, page) async {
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

      await tester.pumpWidget(buildThreadDetailTestApp(repository));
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
        await longPressVisibleTop(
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

      final repository = FakeThreadRepository((tid, page) async {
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
        buildThreadDetailTestApp(
          repository,
          additionalOverrides: [
            authSessionControllerProvider.overrideWith(
              () => FakeAuthSessionController(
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

      await longPressVisibleTop(
        tester,
        find.byKey(const Key('thread-post-body-41585107')),
      );
      await tester.pumpAndSettle();

      final l10n = await AppLocalizations.delegate.load(const Locale('zh'));
      expect(find.text(l10n.threadDetailCopyFloorLink), findsOneWidget);
      await tapPostActionSheetItem(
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

    testWidgets('opens native rate sheet and submits post rating', (
      tester,
    ) async {
      var loadCount = 0;
      final repository = FakeThreadRepository((tid, page) async {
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
      final rateRepository = FakeThreadPostRatingInteraction();
      final invalidationService = FakeNativePageCacheInvalidationService();

      await tester.pumpWidget(
        buildThreadDetailTestApp(
          repository,
          postRateInteraction: rateRepository,
          pageCacheInvalidationService: invalidationService,
        ),
      );
      await tester.pumpAndSettle();

      await openPostAction(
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
      final repository = FakeThreadRepository((tid, page) async {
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
      final commentRepository = FakeThreadPostCommentInteraction();
      final invalidationService = FakeNativePageCacheInvalidationService();

      await tester.pumpWidget(
        buildThreadDetailTestApp(
          repository,
          postCommentInteraction: commentRepository,
          pageCacheInvalidationService: invalidationService,
        ),
      );
      await tester.pumpAndSettle();

      await openPostAction(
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
      final repository = FakeThreadRepository((tid, page) async {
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
      final commentRepository = FakeThreadPostCommentInteraction();

      await tester.pumpWidget(
        buildThreadDetailTestApp(
          repository,
          postCommentInteraction: commentRepository,
        ),
      );
      await tester.pumpAndSettle();

      await longPressVisibleTop(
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

    testWidgets('favorites thread from app bar action', (tester) async {
      final repository = FakeThreadRepository((tid, page) async {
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
      final favoriteActionService = FakeThreadFavoriteActionService();

      await tester.pumpWidget(
        buildThreadDetailTestApp(
          repository,
          favoriteActionService: favoriteActionService,
        ),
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
      final replyCommand = FakeThreadReplyCommand();
      final repository = FakeThreadRepository((tid, page) async {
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
                threadTestPost(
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
      final invalidationService = FakeNativePageCacheInvalidationService();

      await tester.pumpWidget(
        buildThreadDetailTestApp(
          repository,
          replyRepository: replyCommand,
          pageCacheInvalidationService: invalidationService,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('thread-reply-submit-button')), findsNothing);
      expect(find.byKey(const Key('thread-reply-input')), findsNothing);
      expect(richTextContaining(message), findsNothing);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(ThreadDetailPage)),
      );
      await sendThreadReplyFromComposer(tester, message);

      expect(replyCommand.submissions.single.message, message);
      expect(invalidationService.invalidatedThreadIds, <String>['100']);
      expect(repository.queryHistory, hasLength(2));
      expect(find.byKey(const Key('reply-composer-send-button')), findsNothing);
      expect(richTextContaining(message), findsOneWidget);
      expect(find.text(l10n.replySubmitSuccess), findsOneWidget);
    });

    testWidgets(
      'unconfirmed composer reply keeps the text without refreshing or resending',
      (tester) async {
        const message = '未确认的回复';
        const diagnostic = 'test_reply_receipt_missing';
        final replyCommand = FakeThreadReplyCommand(
          result: const DataCommandOutcomeUnknown<ThreadReplyReceipt>(
            DataCommandFailure(
              kind: DataCommandFailureKind.network,
              retryPolicy: DataCommandRetryPolicy.explicitOnly,
              diagnosticMessage: diagnostic,
            ),
          ),
        );
        final repository = FakeThreadRepository(
          (String tid, int page) async =>
              ApiSuccess(threadPostLoadingTestData(tid, page)),
        );
        final invalidationService = FakeNativePageCacheInvalidationService();
        await tester.pumpWidget(
          buildThreadDetailTestApp(
            repository,
            replyRepository: replyCommand,
            pageCacheInvalidationService: invalidationService,
          ),
        );
        await tester.pumpAndSettle();
        await sendThreadReplyFromComposer(tester, message);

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
        final webViewDriver = FakeForumWebViewDriver();
        final repository = FakeThreadRepository((tid, page) async {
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
          buildThreadDetailTestApp(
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
        final webViewDriver = FakeForumWebViewDriver();
        final repository = FakeThreadRepository((tid, page) async {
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
          buildThreadDetailTestApp(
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
        final webViewDriver = FakeForumWebViewDriver();
        final repository = FakeThreadRepository((tid, page) async {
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
          buildThreadDetailTestApp(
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
