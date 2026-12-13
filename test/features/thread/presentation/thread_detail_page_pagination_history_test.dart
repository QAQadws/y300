import 'dart:async';

import 'package:flutter/material.dart';

import '../../../test_support/localized_test_app.dart';

import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:y300/core/media/device_memory_profile.dart';
import 'package:y300/core/network/api_result.dart';
import 'package:yamibo_forum_client/yamibo_forum_client_contracts.dart'
    hide ThreadPostRatingsRepository;
import 'package:y300/features/history/domain/models/history_models.dart';

import 'package:y300/features/thread/presentation/thread_detail_controller.dart';
import 'package:y300/features/thread/presentation/html_rendering/thread_post_html_first_body.dart';
import 'package:y300/features/thread/presentation/thread_detail_page.dart';
import 'package:y300/features/thread/presentation/widgets/thread_detail_theme.dart';
import 'package:y300/features/thread/presentation/widgets/thread_detail_widgets.dart';
import 'package:y300/l10n/app_localizations.dart';
import 'package:y300/shared/widgets/forum_content_spacing.dart';
import 'package:y300/shared/widgets/forum_native_surface.dart';
import 'package:y300/shared/widgets/forum_pull_to_refresh.dart';

import '../test_support/thread_detail_page_test_support.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('ThreadDetailPage', () {
    testWidgets(
      'quick scroll button drags and scrolls within the loaded page without fetching',
      (tester) async {
        var requestCount = 0;
        final repository = FakeThreadRepository.withQuery((
          tid,
          page,
          query,
        ) async {
          requestCount++;
          return ApiSuccess(
            threadDetailTestData(
              tid: tid,
              posts: [
                threadTestPost(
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

        await tester.pumpWidget(buildThreadDetailTestApp(repository));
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

    testWidgets('pull to refresh reloads a short thread from network', (
      tester,
    ) async {
      // 只有一楼的帖子撑不满一屏。默认滚动物理会直接拒绝这种列表的拖拽，
      // 手势永远到不了 RefreshIndicator，所以这条用真实拖拽而不是直接调
      // onRefresh——它同时守住 ForumPullToRefresh.scrollPhysics 的接线。
      var callCount = 0;
      final repository = FakeThreadRepository.withQuery((
        tid,
        page,
        query,
      ) async {
        callCount++;
        return ApiSuccess(
          threadDetailTestData(
            tid: tid,
            posts: <ThreadPost>[
              threadTestPost(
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
      final invalidationService = FakeNativePageCacheInvalidationService();

      await tester.pumpWidget(
        buildThreadDetailTestApp(
          repository,
          pageCacheInvalidationService: invalidationService,
        ),
      );
      await tester.pumpAndSettle();

      expect(callCount, 1);
      expect(richTextContaining('第 1 次加载'), findsOneWidget);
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
      expect(richTextContaining('第 2 次加载'), findsOneWidget);
    });

    testWidgets('pull to refresh keeps the current page and filters', (
      tester,
    ) async {
      final requests = <({int page, Map<String, String> query})>[];
      final repository = FakeThreadRepository.withQuery((
        tid,
        page,
        query,
      ) async {
        requests.add((page: page, query: Map<String, String>.from(query)));
        return ApiSuccess(
          threadDetailTestData(
            tid: tid,
            posts: <ThreadPost>[
              threadTestPost(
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

      await tester.pumpWidget(buildThreadDetailTestApp(repository));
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
      final ratingsRepository = FakeThreadPostRatingsRepository();
      final repository = FakeThreadRepository.withQuery((
        tid,
        page,
        query,
      ) async {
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
        buildThreadDetailTestApp(
          repository,
          postRatingsRepository: ratingsRepository,
        ),
      );
      await tester.pump();
      await waitForThreadEntry(tester);

      expect(find.byKey(const Key('thread-detail-list')), findsOneWidget);
      expect(find.text('海域區'), findsOneWidget);
      expect(appBarTitleText('海域區'), findsOneWidget);
      expect(appBarTitleText('测试主题'), findsNothing);
      expect(
        find.byKey(const Key('thread-detail-appbar-reply-button')),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.reply), findsOneWidget);
      expect(find.byIcon(Icons.star_border_outlined), findsOneWidget);
      expect(find.byKey(const Key('thread-detail-share-button')), findsNothing);
      expect(
        centerDxOf(
          tester,
          find.byKey(const Key('thread-detail-favorite-button')),
        ),
        lessThan(
          centerDxOf(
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
      expect(richTextContaining('第一条回复'), findsOneWidget);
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

      expect(richTextContaining('第一条回复'), findsNothing);
      expect(richTextContaining('第二条回复'), findsOneWidget);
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
      expect(richTextContaining('第一条回复'), findsOneWidget);
      expect(callCount, 3);
    });

    testWidgets(
      'disables next-page button and avoids phantom page when hasMoreOverride is false despite replies count',
      (tester) async {
        final repository = FakeThreadRepository.withQuery((
          tid,
          page,
          query,
        ) async {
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

        await tester.pumpWidget(buildThreadDetailTestApp(repository));
        await tester.pump();
        await waitForThreadEntry(tester);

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
        final historyRecorder = RecordingHistoryVisitRecorder();
        final historyDiagnostics = RecordingHistoryDiagnostics();
        var callCount = 0;
        final repository = FakeThreadRepository.withQuery((
          tid,
          page,
          query,
        ) async {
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
          buildThreadDetailTestApp(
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
        await waitForThreadEntry(tester);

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
        final repository = FakeThreadRepository((String tid, int page) async {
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

        await tester.pumpWidget(buildThreadDetailTestApp(repository));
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
        final historyRecorder = RecordingHistoryVisitRecorder();
        final sourceId = source.replaceAll(' ', '-');
        final repository = FakeThreadRepository((tid, page) async {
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
          buildThreadDetailTestApp(
            repository,
            historyVisitRecorder: historyRecorder,
          ),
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
      final historyRecorder = RecordingHistoryVisitRecorder();
      var callCount = 0;
      final repository = FakeThreadRepository((tid, page) async {
        callCount++;
        if (callCount == 1) {
          return const ApiFailure<ThreadDetailData>(
            ApiError(type: ApiErrorType.network, message: '加载失败'),
          );
        }
        return ApiSuccess(
          threadDetailTestData(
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
        buildThreadDetailTestApp(
          repository,
          historyVisitRecorder: historyRecorder,
        ),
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
      final repository = FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          threadDetailTestData(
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
        buildThreadDetailTestApp(
          repository,
          historyVisitRecorder: const ThrowingHistoryVisitRecorder(),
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
      final historyRecorder = RecordingHistoryVisitRecorder();
      final repository = FakeThreadRepository((tid, page) => result.future);

      await tester.pumpWidget(
        buildThreadDetailTestApp(
          repository,
          historyVisitRecorder: historyRecorder,
        ),
      );
      await tester.pump();
      expect(historyRecorder.drafts, isEmpty);

      await tester.pumpWidget(const LocalizedTestApp(home: SizedBox.shrink()));
      result.complete(
        ApiSuccess(
          threadDetailTestData(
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
      final historyRecorder = RecordingHistoryVisitRecorder();
      final repository = FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          threadDetailTestData(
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
        buildThreadDetailTestApp(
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

    testWidgets('current page button opens page menu and returns top', (
      tester,
    ) async {
      final requestedPages = <int>[];
      final repository = FakeThreadRepository.withQuery((
        tid,
        page,
        query,
      ) async {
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

      await tester.pumpWidget(buildThreadDetailTestApp(repository));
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
      expect(richTextContaining('第3页正文'), findsOneWidget);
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
      expect(richTextContaining('第8页正文'), findsOneWidget);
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
      expect(richTextContaining('第7页正文'), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(const Key('thread-post-card-p7'))).dy,
        lessThan(120),
      );
    });

    testWidgets(
      'combines author filter with order switch and pins first post in reverse view',
      (tester) async {
        final historyRecorder = RecordingHistoryVisitRecorder();
        final repository = FakeThreadRepository.withQuery((
          tid,
          page,
          query,
        ) async {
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
                      threadTestPost(
                        pid: 'p3',
                        author: 'alice',
                        authorId: '1',
                        number: 3,
                        message: '<p>倒序回复</p>',
                      ),
                      threadTestPost(
                        pid: 'p1',
                        author: 'alice',
                        authorId: '1',
                        number: 1,
                        isFirst: true,
                        message: '<p>主楼正文</p>',
                      ),
                    ]
                  : <ThreadPost>[
                      threadTestPost(
                        pid: 'p1',
                        author: 'alice',
                        authorId: '1',
                        number: 1,
                        isFirst: true,
                        message: '<p>主楼正文</p>',
                      ),
                      if (!isAuthorOnly)
                        threadTestPost(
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
          buildThreadDetailTestApp(
            repository,
            historyVisitRecorder: historyRecorder,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        expect(historyRecorder.drafts, hasLength(1));

        await tester.tap(find.byKey(const Key('thread-detail-more-menu')));
        await tester.pumpAndSettle();
        expect(popupMenuText('只看该作者'), findsOneWidget);
        expect(popupMenuText('倒序浏览'), findsOneWidget);

        await tester.tap(popupMenuText('只看该作者'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        expect(repository.queryHistory.last['authorid'], '1');
        expect(repository.queryHistory.last.containsKey('ordertype'), isFalse);
        await tester.tap(find.byKey(const Key('thread-detail-more-menu')));
        await tester.pumpAndSettle();
        expect(popupMenuText('显示全部楼层'), findsOneWidget);
        expect(popupMenuText('倒序浏览'), findsOneWidget);

        await tester.tap(popupMenuText('倒序浏览'));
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
        expect(popupMenuText('显示全部楼层'), findsOneWidget);
        expect(popupMenuText('正序浏览'), findsOneWidget);

        await tester.tap(popupMenuText('正序浏览'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        expect(repository.queryHistory.last['authorid'], '1');
        expect(repository.queryHistory.last['ordertype'], '2');
        await tester.tap(find.byKey(const Key('thread-detail-more-menu')));
        await tester.pumpAndSettle();
        expect(popupMenuText('显示全部楼层'), findsOneWidget);
        expect(popupMenuText('倒序浏览'), findsOneWidget);

        await tester.tap(popupMenuText('显示全部楼层'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        expect(repository.queryHistory.last.containsKey('authorid'), isFalse);
        expect(repository.queryHistory.last['ordertype'], '2');
        expect(historyRecorder.drafts, hasLength(1));
      },
    );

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
          final repository = FakeThreadRepository((tid, page) async {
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
            buildThreadDetailTestApp(
              repository,
              forumImagePrecacheService: RecordingForumImagePrecacheService(),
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
  });
}
