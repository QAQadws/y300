import 'package:flutter/material.dart';

import '../../../test_support/localized_test_app.dart';

import 'package:flutter/rendering.dart' show RenderAspectRatio;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:y300/features/profile/data/providers/profile_read_providers.dart';
import 'package:y300/features/profile/presentation/user_profile_page.dart';
import 'package:y300/features/auth/application/verified_session_owner.dart';

import '../../profile/test_support/profile_repository_fixture.dart';

import 'package:y300/core/network/api_result.dart';
import 'package:y300/features/cache/data/providers/image_cache_providers.dart';
import 'package:y300/features/cache/domain/models/forum_image_dimensions.dart';
import 'package:y300/features/cache/domain/models/image_cache_models.dart';
import 'package:yamibo_forum_client/yamibo_forum_client_contracts.dart'
    hide ThreadPostRatingsRepository;
import 'package:y300/features/cache/presentation/widgets/cached_library_image.dart';
import 'package:y300/features/forum/presentation/webview/forum_webview_page.dart';

import 'package:y300/features/thread/data/services/thread_post_locator.dart';
import 'package:y300/features/thread/data/repositories/thread_post_ratings_repository.dart';
import 'package:y300/features/thread/domain/models/thread_post_target.dart';
import 'package:y300/features/thread/presentation/thread_detail_page.dart';
import 'package:y300/features/thread/presentation/thread_detail_state.dart';
import 'package:y300/features/thread/presentation/widgets/thread_detail_widgets.dart';
import 'package:y300/shared/widgets/forum_default_avatar.dart';
import 'package:y300/shared/widgets/forum_content_spacing.dart';
import 'package:y300/shared/widgets/forum_pull_to_refresh.dart';

import '../test_support/thread_detail_page_test_support.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('ThreadDetailPage', () {
    testWidgets('opens same-domain tag link from post body natively', (
      tester,
    ) async {
      final repository = FakeThreadRepository((tid, page) async {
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
      final tagRepository = FakeForumTagDirectoryRepository();

      await tester.pumpWidget(
        buildThreadDetailTestApp(
          repository,
          tagDirectoryRepository: tagRepository,
        ),
      );
      await tester.pump();
      await waitForThreadEntry(tester);

      await tester.tapAt(
        tester.getTopLeft(richTextContaining('目录')) + const Offset(4, 8),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(tagRepository.requestedQueries.single.tagId, '20674');
      expect(find.byKey(const Key('yamibo-tag-thread-page')), findsOneWidget);
    });

    testWidgets('opens same-domain thread link from post body natively', (
      tester,
    ) async {
      final repository = FakeThreadRepository((tid, page) async {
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

      await tester.pumpWidget(buildThreadDetailTestApp(repository));
      await tester.pump();
      await waitForThreadEntry(tester);

      await tester.tapAt(
        tester.getTopLeft(richTextContaining('00')) + const Offset(4, 8),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.text('跳转后的帖子'), findsWidgets);
      expect(richTextContaining('新帖子正文'), findsOneWidget);
    });

    testWidgets('opens viewthread pid link at target page natively', (
      tester,
    ) async {
      final repository = FakeThreadRepository((tid, page) async {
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

      await tester.pumpWidget(buildThreadDetailTestApp(repository));
      await tester.pump();
      await waitForThreadEntry(tester);

      await tester.tapAt(
        tester.getTopLeft(richTextContaining('跳到楼层')) + const Offset(4, 8),
      );
      await tester.pumpAndSettle();

      expect(appBarTitleText('目标帖子'), findsNothing);
      expect(
        find.byKey(const Key('thread-post-card-41560047')),
        findsOneWidget,
      );
      expect(richTextContaining('目标楼层正文'), findsOneWidget);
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
        final historyRecorder = RecordingHistoryVisitRecorder();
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
        final repository = FakeThreadRepository((tid, page) async {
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
          buildThreadDetailTestApp(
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
        expect(richTextContaining('第一话 姐姐的日记'), findsOneWidget);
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
      final repository = FakeThreadRepository(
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
        buildThreadDetailTestApp(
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

      await longPressVisibleTop(tester, footer);
      await pumpThreadUiTransition(tester);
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
      final repository = FakeThreadRepository(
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
        buildThreadDetailTestApp(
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
      final dimensions = DelayedForumImageDimensions();
      final images = FailedThreadInlineImageCacheService();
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
      final ratings = FakeThreadPostRatingsRepository();
      final repository = FakeThreadRepository(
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
        buildThreadDetailTestApp(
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
      final historyRecorder = RecordingHistoryVisitRecorder();
      final repository = FakeThreadRepository((tid, page) async {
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
      final locator = FakeThreadPostLocator(
        const ThreadPostLocation(
          tid: '572057',
          pid: '41554030',
          page: 2,
          url: 'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=572057&page=2#pid41554030',
        ),
      );

      await tester.pumpWidget(
        buildThreadDetailTestApp(
          repository,
          threadPostLocator: locator,
          historyVisitRecorder: historyRecorder,
        ),
      );
      await tester.pump();
      await waitForThreadEntry(tester);
      expect(historyRecorder.drafts, hasLength(1));
      expect(historyRecorder.drafts.single.target.id, '100');

      await tester.tapAt(
        tester.getTopLeft(richTextContaining('findpost')) + const Offset(4, 8),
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
      expect(richTextContaining('定位后的楼层'), findsOneWidget);
      expect(historyRecorder.drafts, hasLength(2));
      expect(historyRecorder.drafts.last.target.id, '572057');
    });

    testWidgets('opens user profile from post author name', (tester) async {
      final webViewDriver = FakeForumWebViewDriver();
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
        buildThreadDetailTestApp(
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
      final webViewDriver = FakeForumWebViewDriver();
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
        buildThreadDetailTestApp(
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
      final webViewDriver = FakeForumWebViewDriver();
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
        buildThreadDetailTestApp(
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
        final webViewDriver = FakeForumWebViewDriver();
        final ratingsRepository = FakeThreadPostRatingsRepository(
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
          buildThreadDetailTestApp(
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
        final ratingsRepository = FakeThreadPostRatingsRepository(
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
          buildThreadDetailTestApp(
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
      final webViewDriver = FakeForumWebViewDriver();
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
        buildThreadDetailTestApp(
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
      final webViewDriver = FakeForumWebViewDriver();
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
        buildThreadDetailTestApp(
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
      final webViewDriver = FakeForumWebViewDriver();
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
        buildThreadDetailTestApp(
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

      await tester.pumpWidget(buildThreadDetailTestApp(repository));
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
      final cacheService = RecordingImageCacheService();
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
        buildThreadDetailTestApp(repository, imageCacheService: cacheService),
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
  });
}
