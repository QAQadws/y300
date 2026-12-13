import 'dart:convert';

import 'package:flutter/material.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yamibo_forum_client/yamibo_forum_client_contracts.dart';
import 'package:y300/features/forum/presentation/webview/forum_webview_driver.dart';

import '../test_support/forum_webview_page_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('ForumWebViewPage home picker displays favorite forum list', (
    tester,
  ) async {
    final driver = FWVFakeForumWebViewDriver();
    final favoriteRepository = FWVFakeForumFavoriteRepository(
      favoriteForums: <FavoriteForumEntry>[
        fwvFavoriteForum(fid: '55', favid: 'fav-55', title: '综合区'),
        fwvFavoriteForum(fid: '66', favid: 'fav-66', title: '讨论区'),
      ],
    );

    await tester.pumpWidget(
      fwvBuildTestApp(driver: driver, favoriteRepository: favoriteRepository),
    );
    await tester.pump();

    await tester.tap(find.byKey(const Key('forum-webview-more-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消收藏'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('forum-favorite-forum-picker')),
      findsOneWidget,
    );
    expect(find.text('综合区'), findsOneWidget);
    expect(find.text('讨论区'), findsOneWidget);
    expect(favoriteRepository.loadCallCount, 1);
  });

  testWidgets('ForumWebViewPage home picker retries after load failure', (
    tester,
  ) async {
    final driver = FWVFakeForumWebViewDriver();
    final favoriteRepository = FWVFakeForumFavoriteRepository(
      loadResults: <FWVFavoriteForumReadResult>[
        const DataReadFailure(
          kind: DataReadFailureKind.network,
          diagnosticMessage: '加载失败',
        ),
        DataReadSuccess(
          data: FavoriteForumDirectoryData(
            items: <FavoriteForumEntry>[
              fwvFavoriteForum(fid: '55', favid: 'fav-55', title: '综合区'),
            ],
          ),
          capabilities: fwvFavoriteForumReadCapabilities,
          metadata: const DataReadMetadata.network(),
        ),
      ],
    );

    await tester.pumpWidget(
      fwvBuildTestApp(driver: driver, favoriteRepository: favoriteRepository),
    );
    await tester.pump();

    await tester.tap(find.byKey(const Key('forum-webview-more-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消收藏'));
    await tester.pumpAndSettle();

    expect(find.text('加载收藏版块失败：加载失败'), findsOneWidget);

    await tester.tap(
      find.byKey(const Key('forum-favorite-forum-picker-retry')),
    );
    await tester.pumpAndSettle();

    expect(find.text('综合区'), findsOneWidget);
    expect(favoriteRepository.loadCallCount, 2);
  });

  testWidgets(
    'ForumWebViewPage home unfavorite closes picker and reloads home',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver();
      final favoriteRepository = FWVFakeForumFavoriteRepository(
        favoriteForums: <FavoriteForumEntry>[
          fwvFavoriteForum(fid: '55', favid: 'fav-55', title: '综合区'),
        ],
      );

      await tester.pumpWidget(
        fwvBuildTestApp(driver: driver, favoriteRepository: favoriteRepository),
      );
      await tester.pump();

      await tester.tap(find.byKey(const Key('forum-webview-more-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消收藏'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('综合区'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('forum-favorite-forum-picker')),
        findsNothing,
      );
      expect(find.text('已取消收藏本版'), findsOneWidget);
      expect(favoriteRepository.unfavoriteCalls, <String>['fav-55']);
      expect(driver.loadedUris.length, 2);
      expect(
        driver.loadedUris.last.toString(),
        'https://bbs.yamibo.com/index.php?mobile=2',
      );
      expect(
        driver.loadRequests.last.headers['Referer'],
        'https://bbs.yamibo.com/index.php?mobile=2',
      );
    },
  );

  testWidgets(
    'ForumWebViewPage shows forum display app bar and loads curForum search',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver()..title = '页面标题';
      final favoriteRepository = FWVFakeForumFavoriteRepository();

      await tester.pumpWidget(
        fwvBuildTestApp(driver: driver, favoriteRepository: favoriteRepository),
      );
      await tester.pump();

      driver.canGoBackValue = true;
      await driver.dispatchPageStarted(
        'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=55&mobile=2',
      );
      await driver.dispatchPageFinished(
        'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=55&mobile=2',
      );
      await tester.pump();
      await tester.pump();

      expect(
        find.byKey(const Key('forum-webview-back-button')),
        findsOneWidget,
      );
      expect(find.text('综合区'), findsOneWidget);

      await tester.tap(find.byKey(const Key('forum-webview-search-button')));
      await tester.pumpAndSettle();

      expect(driver.loadedUris.length, 2);
      expect(
        driver.loadedUris.last.toString(),
        'https://bbs.yamibo.com/search.php?mod=curforum&srhfid=55&mobile=2',
      );
      expect(
        driver.loadRequests.last.headers['Referer'],
        'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=55&mobile=2',
      );
    },
  );

  testWidgets(
    'ForumWebViewPage forum display shows favorite action when forum is not favorited',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver()..title = '页面标题';
      final favoriteRepository = FWVFakeForumFavoriteRepository();

      await tester.pumpWidget(
        fwvBuildTestApp(driver: driver, favoriteRepository: favoriteRepository),
      );
      await tester.pump();

      await driver.dispatchPageStarted(
        'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=55&mobile=2',
      );
      await driver.dispatchPageFinished(
        'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=55&mobile=2',
      );
      await tester.pump();
      await tester.pump();

      await tester.tap(find.byKey(const Key('forum-webview-more-button')));
      await tester.pumpAndSettle();

      expect(find.text('收藏本版'), findsOneWidget);
    },
  );

  testWidgets(
    'ForumWebViewPage forum display shows unfavorite action when forum is favorited',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver()..title = '页面标题';
      final favoriteRepository = FWVFakeForumFavoriteRepository(
        favoriteForums: <FavoriteForumEntry>[
          fwvFavoriteForum(fid: '55', favid: 'fav-55', title: '综合区'),
        ],
      );

      await tester.pumpWidget(
        fwvBuildTestApp(driver: driver, favoriteRepository: favoriteRepository),
      );
      await tester.pump();

      await driver.dispatchPageStarted(
        'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=55&mobile=2',
      );
      await driver.dispatchPageFinished(
        'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=55&mobile=2',
      );
      await tester.pump();
      await tester.pump();

      await tester.tap(find.byKey(const Key('forum-webview-more-button')));
      await tester.pumpAndSettle();

      expect(find.text('取消收藏'), findsOneWidget);
    },
  );

  testWidgets(
    'ForumWebViewPage hides unfavorite action without identity capability',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver()..title = '页面标题';
      final favoriteRepository = FWVFakeForumFavoriteRepository(
        favoriteForums: <FavoriteForumEntry>[
          fwvFavoriteForum(fid: '55', favid: 'fav-55', title: '综合区'),
        ],
        sourceCapabilities: fwvUnsupportedRemoteIdentityCapabilities,
      );

      await tester.pumpWidget(
        fwvBuildTestApp(driver: driver, favoriteRepository: favoriteRepository),
      );
      await tester.pump();

      await driver.dispatchPageStarted(
        'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=55&mobile=2',
      );
      await driver.dispatchPageFinished(
        'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=55&mobile=2',
      );
      await tester.pump();
      await tester.pump();

      await tester.tap(find.byKey(const Key('forum-webview-more-button')));
      await tester.pumpAndSettle();

      expect(find.text('取消收藏'), findsNothing);
      expect(find.text('收藏本版'), findsNothing);
    },
  );

  testWidgets(
    'ForumWebViewPage forum display favorite action reloads current page',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver()..title = '页面标题';
      final favoriteRepository = FWVFakeForumFavoriteRepository();
      const forumDisplayUrl =
          'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=55&mobile=2';

      await tester.pumpWidget(
        fwvBuildTestApp(driver: driver, favoriteRepository: favoriteRepository),
      );
      await tester.pump();

      await driver.dispatchPageStarted(forumDisplayUrl);
      await driver.dispatchPageFinished(forumDisplayUrl);
      await tester.pump();
      await tester.pump();

      await tester.tap(find.byKey(const Key('forum-webview-more-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('收藏本版'));
      await tester.pumpAndSettle();

      expect(favoriteRepository.favoriteCalls, <String>['55']);
      expect(find.text('已收藏本版'), findsOneWidget);
      expect(driver.loadedUris.last.toString(), forumDisplayUrl);
      expect(driver.loadRequests.last.headers['Referer'], forumDisplayUrl);
    },
  );

  testWidgets(
    'ForumWebViewPage forum display unfavorite action reloads current page',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver()..title = '页面标题';
      final favoriteRepository = FWVFakeForumFavoriteRepository(
        favoriteForums: <FavoriteForumEntry>[
          fwvFavoriteForum(fid: '55', favid: 'fav-55', title: '综合区'),
        ],
      );
      const forumDisplayUrl =
          'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=55&mobile=2';

      await tester.pumpWidget(
        fwvBuildTestApp(driver: driver, favoriteRepository: favoriteRepository),
      );
      await tester.pump();

      await driver.dispatchPageStarted(forumDisplayUrl);
      await driver.dispatchPageFinished(forumDisplayUrl);
      await tester.pump();
      await tester.pump();

      await tester.tap(find.byKey(const Key('forum-webview-more-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消收藏'));
      await tester.pumpAndSettle();

      expect(favoriteRepository.unfavoriteCalls, <String>['fav-55']);
      expect(find.text('已取消收藏本版'), findsOneWidget);
      expect(driver.loadedUris.last.toString(), forumDisplayUrl);
      expect(driver.loadRequests.last.headers['Referer'], forumDisplayUrl);
    },
  );

  testWidgets(
    'ForumWebViewPage thread detail hides search button when fid is unknown',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver()..title = '主题标题';

      await tester.pumpWidget(fwvBuildTestApp(driver: driver));
      await tester.pump();

      driver.canGoBackValue = true;
      await driver.dispatchPageStarted(
        'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=123&mobile=2',
      );
      await driver.dispatchPageFinished(
        'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=123&mobile=2',
      );
      await tester.pump();

      expect(
        find.byKey(const Key('forum-webview-back-button')),
        findsOneWidget,
      );
      expect(find.text('主题标题'), findsOneWidget);
      expect(
        find.byKey(const Key('forum-webview-thread-reply-button')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('forum-webview-search-button')),
        findsNothing,
      );
      expect(driver.loadedUris.length, 1);
    },
  );

  testWidgets(
    'ForumWebViewPage hides thread reply button outside thread detail',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver();

      await tester.pumpWidget(fwvBuildTestApp(driver: driver));
      await tester.pump();

      expect(
        find.byKey(const Key('forum-webview-thread-reply-button')),
        findsNothing,
      );

      await driver.dispatchPageStarted(
        'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=55&mobile=2',
      );
      await driver.dispatchPageFinished(
        'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=55&mobile=2',
      );
      await tester.pump();

      expect(
        find.byKey(const Key('forum-webview-thread-reply-button')),
        findsNothing,
      );

      await driver.dispatchPageStarted(
        'https://bbs.yamibo.com/search.php?mod=forum&mobile=2',
      );
      await driver.dispatchPageFinished(
        'https://bbs.yamibo.com/search.php?mod=forum&searchid=777&mobile=2',
      );
      await tester.pump();

      expect(
        find.byKey(const Key('forum-webview-thread-reply-button')),
        findsNothing,
      );
    },
  );

  testWidgets('ForumWebViewPage opens thread reply composer with fid and tid', (
    tester,
  ) async {
    final driver = FWVFakeForumWebViewDriver()..title = '主题标题';
    final replyRepository = FWVFakeThreadReplyAdapter();

    await tester.pumpWidget(
      fwvBuildTestApp(driver: driver, replyRepository: replyRepository),
    );
    await tester.pump();

    await driver.dispatchPageStarted(
      'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=123&fid=55&mobile=2',
    );
    await driver.dispatchPageFinished(
      'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=123&fid=55&mobile=2',
    );
    await tester.pump();

    expect(
      find.byKey(const Key('forum-webview-thread-reply-button')),
      findsOneWidget,
    );
    final appBar = tester.widget<AppBar>(find.byType(AppBar));
    final actionKeys = appBar.actions!
        .map((action) => action.key)
        .whereType<Key>()
        .toList(growable: false);
    expect(
      actionKeys,
      containsAllInOrder(const <Key>[
        Key('forum-webview-thread-reply-button'),
        Key('forum-webview-more-button'),
      ]),
    );
    expect(
      actionKeys,
      isNot(contains(const Key('forum-webview-search-button'))),
    );

    await tester.tap(
      find.byKey(const Key('forum-webview-thread-reply-button')),
    );
    await fwvPumpRouteWithoutSettlingEditor(
      tester,
      readyWhen: find.byKey(const Key('reply-composer-source-button')),
      requireEnabled: true,
    );

    expect(find.text('回复帖子'), findsOneWidget);
    await tester.tap(find.byKey(const Key('reply-composer-source-button')));
    await fwvPumpRouteWithoutSettlingEditor(
      tester,
      readyWhen: find.byKey(const Key('reply-composer-message-input')),
    );
    await tester.enterText(
      find.byKey(const Key('reply-composer-message-input')),
      '来自 WebView 的回复',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('reply-composer-send-button')));
    await tester.pumpAndSettle();

    expect(replyRepository.sentDrafts, hasLength(1));
    expect(replyRepository.sentDrafts.single.target.fid, '55');
    expect(replyRepository.sentDrafts.single.target.tid, '123');
    expect(replyRepository.sentDrafts.single.message, '来自 WebView 的回复');
    expect(driver.reloadCallCount, 1);
    expect(find.text('回复成功'), findsOneWidget);
  });

  testWidgets(
    'ForumWebViewPage intercepts post reply navigation and reloads after sent',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver()..title = '主题标题';
      final replyRepository = FWVFakeThreadReplyAdapter();

      await tester.pumpWidget(
        fwvBuildTestApp(driver: driver, replyRepository: replyRepository),
      );
      await tester.pump();

      final decision = await driver.dispatchNavigationRequest(
        'https://bbs.yamibo.com/forum.php?mod=post&action=reply'
        '&fid=55&tid=123&repquote=41554317'
        '&extra=page%3D1&page=1&mobile=2',
      );
      await fwvPumpRouteWithoutSettlingEditor(
        tester,
        readyWhen: find.byKey(const Key('reply-composer-source-button')),
        requireEnabled: true,
      );

      expect(decision, ForumWebViewNavigationDecision.prevent);
      expect(find.text('回复楼层'), findsOneWidget);
      expect(replyRepository.prepareCallCount, 1);
      expect(
        find.byKey(const Key('reply-composer-reference-banner')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('reply-composer-source-button')));
      await fwvPumpRouteWithoutSettlingEditor(
        tester,
        readyWhen: find.byKey(const Key('reply-composer-message-input')),
      );
      await tester.enterText(
        find.byKey(const Key('reply-composer-message-input')),
        '来自 WebView 的楼层回复',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('reply-composer-send-button')));
      await tester.pumpAndSettle();

      expect(replyRepository.sentDrafts, hasLength(1));
      expect(replyRepository.sentDrafts.single.target.fid, '55');
      expect(replyRepository.sentDrafts.single.target.tid, '123');
      expect(replyRepository.sentDrafts.single.target.pid, '41554317');
      expect(
        replyRepository.sentDrafts.single.preparation?.token,
        isA<FWVTestThreadReplyToken>(),
      );
      expect(driver.reloadCallCount, 1);
    },
  );

  testWidgets(
    'ForumWebViewPage intercepts newthread navigation and reloads after sent',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver()..title = '主题标题';
      final newThreadRepository = FWVFakeThreadCreationCommand();
      final metadataRepository = FWVFakeThreadCreationPreparationRepository(
        metadata: const ThreadCreationPreparation(
          fid: '33',
          forumName: '日常版',
          threadTypes: <ThreadCreationType>[],
          threadSorts: <ThreadCreationSort>[],
          typeRequired: false,
          sortRequired: false,
          maxSubjectLength: 0,
          maxMessageLength: 0,
          token: FWVTestThreadCreationToken(),
        ),
      );

      await tester.pumpWidget(
        fwvBuildTestApp(
          driver: driver,
          newThreadRepository: newThreadRepository,
          postingFormMetadataRepository: metadataRepository,
        ),
      );
      await tester.pump();

      // WebView 拦截到形如 forum.php?mod=post&action=newthread&fid=33&mobile=2 的 URL，
      // 应该 prevent 并打开自制发帖页。`&amp;` HTML 转义场景同时覆盖。
      final decision = await driver.dispatchNavigationRequest(
        'https://bbs.yamibo.com/forum.php?mod=post&amp;action=newthread'
        '&amp;fid=33&amp;mobile=2',
      );
      await fwvPumpRouteWithoutSettlingEditor(
        tester,
        readyWhen: find.byKey(const Key('posting-composer-source-button')),
        requireEnabled: true,
      );

      expect(decision, ForumWebViewNavigationDecision.prevent);
      expect(find.text('发帖 — 日常版'), findsOneWidget);
      expect(metadataRepository.callCount, 1);

      await tester.enterText(
        find.byKey(const Key('posting-composer-subject-input')),
        '来自 WebView 的标题',
      );
      await tester.tap(find.byKey(const Key('posting-composer-source-button')));
      await fwvPumpRouteWithoutSettlingEditor(
        tester,
        readyWhen: find.byKey(const Key('posting-composer-message-input')),
      );
      await tester.enterText(
        find.byKey(const Key('posting-composer-message-input')),
        '来自 WebView 的正文',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('posting-composer-send-button')));
      await tester.pumpAndSettle();

      expect(newThreadRepository.submittedPayloads, hasLength(1));
      expect(
        newThreadRepository.submittedPayloads.single.preparation.fid,
        '33',
      );
      expect(
        newThreadRepository.submittedPayloads.single.subject,
        '来自 WebView 的标题',
      );
      expect(
        newThreadRepository.submittedPayloads.single.message,
        '来自 WebView 的正文',
      );
      expect(newThreadRepository.submittedPayloads.single.minimumReadAccess, 0);
      // 提交成功 → SnackBar + WebView reload。
      expect(driver.reloadCallCount, 1);
      expect(find.text('发布成功'), findsOneWidget);
    },
  );

  testWidgets(
    'ForumWebViewPage does not intercept reply newthread without fid',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver()..title = '论坛首页';
      await tester.pumpWidget(fwvBuildTestApp(driver: driver));
      await tester.pump();

      // mod=post & action=newthread 但 fid 为空 → navigator 返回 null，
      // 当前是站内 URL 应该回退到 navigate（让 WebView 自己渲染兜底）。
      final decision = await driver.dispatchNavigationRequest(
        'https://bbs.yamibo.com/forum.php?mod=post&action=newthread',
      );

      expect(decision, ForumWebViewNavigationDecision.navigate);
      expect(find.text('发帖 — 日常版'), findsNothing);
    },
  );

  testWidgets(
    'ForumWebViewPage thread detail author filter action loads author-only url',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver()
        ..title = '主题标题'
        ..javaScriptResult = jsonEncode(
          jsonEncode(<String, String?>{
            'authorOnlyHref':
                'forum.php?mod=viewthread&tid=123&authorid=9&mobile=2',
          }),
        );

      await tester.pumpWidget(fwvBuildTestApp(driver: driver));
      await tester.pump();

      await driver.dispatchPageStarted(
        'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=123&mobile=2',
      );
      await driver.dispatchPageFinished(
        'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=123&mobile=2',
      );
      await tester.pump();

      await tester.tap(find.byKey(const Key('forum-webview-more-button')));
      await tester.pumpAndSettle();
      expect(
        driver.returningScripts.single,
        contains('#nav-more-menu .nav-more-item'),
      );
      await tester.tap(find.text('只看楼主'));
      await tester.pumpAndSettle();

      expect(
        driver.loadedUris.last.toString(),
        'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=123&authorid=9&mobile=2',
      );
    },
  );

  testWidgets(
    'ForumWebViewPage thread detail already author-only shows normal thread action',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver()..title = '主题标题';

      await tester.pumpWidget(fwvBuildTestApp(driver: driver));
      await tester.pump();

      await driver.dispatchPageStarted(
        'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=123&authorid=9&mobile=2',
      );
      await driver.dispatchPageFinished(
        'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=123&authorid=9&mobile=2',
      );
      await tester.pump();

      await tester.tap(find.byKey(const Key('forum-webview-more-button')));
      await tester.pumpAndSettle();

      expect(find.text('看全部'), findsOneWidget);

      await tester.tap(find.text('看全部'));
      await tester.pumpAndSettle();

      expect(
        driver.loadedUris.last.toString(),
        'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=123&mobile=2',
      );
    },
  );

  testWidgets(
    'ForumWebViewPage thread detail order action toggles between reverse and normal order',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver()..title = '主题标题';

      await tester.pumpWidget(fwvBuildTestApp(driver: driver));
      await tester.pump();

      await driver.dispatchPageStarted(
        'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=123&mobile=2',
      );
      await driver.dispatchPageFinished(
        'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=123&mobile=2',
      );
      await tester.pump();

      await tester.tap(find.byKey(const Key('forum-webview-more-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('倒序浏览'));
      await tester.pumpAndSettle();

      expect(
        driver.loadedUris.last.toString(),
        'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=123&mobile=2&ordertype=1',
      );

      await driver.dispatchPageStarted(
        'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=123&ordertype=1&mobile=2',
      );
      await driver.dispatchPageFinished(
        'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=123&ordertype=1&mobile=2',
      );
      await tester.pump();

      await tester.tap(find.byKey(const Key('forum-webview-more-button')));
      await tester.pumpAndSettle();

      expect(find.text('正序浏览'), findsOneWidget);

      await tester.tap(find.text('正序浏览'));
      await tester.pumpAndSettle();

      expect(
        driver.loadedUris.last.toString(),
        'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=123&mobile=2',
      );
    },
  );

  testWidgets('ForumWebViewPage thread detail more menu can load home', (
    tester,
  ) async {
    final driver = FWVFakeForumWebViewDriver()..title = '主题标题';

    await tester.pumpWidget(fwvBuildTestApp(driver: driver));
    await tester.pump();

    await driver.dispatchPageStarted(
      'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=123&mobile=2',
    );
    await driver.dispatchPageFinished(
      'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=123&mobile=2',
    );
    await tester.pump();

    await tester.tap(find.byKey(const Key('forum-webview-more-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('返回首页'));
    await tester.pumpAndSettle();

    expect(
      driver.loadedUris.last.toString(),
      'https://bbs.yamibo.com/index.php?mobile=2',
    );
    expect(
      driver.loadRequests.last.headers['Referer'],
      'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=123&mobile=2',
    );
  });

  testWidgets(
    'ForumWebViewPage thread detail hides search button when fid is known',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver()..title = '主题标题';

      await tester.pumpWidget(fwvBuildTestApp(driver: driver));
      await tester.pump();

      driver.canGoBackValue = true;
      await driver.dispatchPageStarted(
        'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=123&fid=55&mobile=2',
      );
      await driver.dispatchPageFinished(
        'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=123&fid=55&mobile=2',
      );
      await tester.pump();

      expect(
        find.byKey(const Key('forum-webview-back-button')),
        findsOneWidget,
      );
      expect(find.text('综合区'), findsOneWidget);
      expect(
        find.byKey(const Key('forum-webview-search-button')),
        findsNothing,
      );
      expect(driver.loadedUris.length, 1);
    },
  );

  testWidgets(
    'ForumWebViewPage search app bar uses forum search title and hides search button',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver()..title = '帖子搜索';

      await tester.pumpWidget(fwvBuildTestApp(driver: driver));
      await tester.pump();

      driver.canGoBackValue = true;
      await driver.dispatchPageStarted(
        'https://bbs.yamibo.com/search.php?mod=forum&mobile=2',
      );
      await driver.dispatchPageFinished(
        'https://bbs.yamibo.com/search.php?mod=forum&searchid=777&mobile=2',
      );
      await tester.pump();
      await tester.pump();

      expect(
        find.byKey(const Key('forum-webview-back-button')),
        findsOneWidget,
      );
      expect(find.text('论坛搜索'), findsOneWidget);
      expect(
        find.byKey(const Key('forum-webview-search-button')),
        findsNothing,
      );

      await tester.tap(find.byKey(const Key('forum-webview-more-button')));
      await tester.pumpAndSettle();

      expect(find.text('刷新页面'), findsOneWidget);
      expect(find.text('返回首页'), findsOneWidget);
    },
  );

  testWidgets(
    'ForumWebViewPage search app bar uses board name search title for curforum scope',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver()..title = '帖子搜索';

      await tester.pumpWidget(fwvBuildTestApp(driver: driver));
      await tester.pump();

      driver.canGoBackValue = true;
      await driver.dispatchPageStarted(
        'https://bbs.yamibo.com/search.php?mod=curforum&srhfid=55&mobile=2',
      );
      await driver.dispatchPageFinished(
        'https://bbs.yamibo.com/search.php?mod=curforum&srhfid=55&mobile=2',
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('综合区搜索'), findsOneWidget);
      expect(
        find.byKey(const Key('forum-webview-search-button')),
        findsNothing,
      );
    },
  );

  testWidgets('ForumWebViewPage search more action loads home', (tester) async {
    final driver = FWVFakeForumWebViewDriver()..title = '帖子搜索';

    await tester.pumpWidget(fwvBuildTestApp(driver: driver));
    await tester.pump();

    await driver.dispatchPageStarted(
      'https://bbs.yamibo.com/search.php?mod=forum&mobile=2',
    );
    await driver.dispatchPageFinished(
      'https://bbs.yamibo.com/search.php?mod=forum&searchid=777&mobile=2',
    );
    await tester.pump();
    await tester.pump();

    await tester.tap(find.byKey(const Key('forum-webview-more-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('返回首页'));
    await tester.pumpAndSettle();

    expect(
      driver.loadedUris.last.toString(),
      'https://bbs.yamibo.com/index.php?mobile=2',
    );
    expect(
      driver.loadRequests.last.headers['Referer'],
      'https://bbs.yamibo.com/search.php?mod=forum&searchid=777&mobile=2',
    );
  });

  testWidgets(
    'ForumWebViewPage search page still cleans chrome when loading finishes',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver()..title = '帖子搜索';

      await tester.pumpWidget(fwvBuildTestApp(driver: driver));
      await tester.pump();

      await driver.dispatchPageFinished(
        'https://bbs.yamibo.com/search.php?mod=forum&searchid=777&mobile=2',
      );
      await tester.pump();

      expect(driver.scripts.length, 1);
    },
  );

  testWidgets(
    'ForumWebViewPage back button uses driver.goBack when history exists',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver()..title = '页面标题';

      await tester.pumpWidget(fwvBuildTestApp(driver: driver));
      await tester.pump();

      driver.canGoBackValue = true;
      await driver.dispatchPageStarted(
        'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=55&mobile=2',
      );
      await driver.dispatchPageFinished(
        'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=55&mobile=2',
      );
      await tester.pump();

      await tester.tap(find.byType(BackButton));
      await tester.pump();

      expect(driver.goBackCallCount, 1);
      expect(
        driver.loadedUris.single.toString(),
        'https://bbs.yamibo.com/index.php?mobile=2',
      );
    },
  );

  testWidgets(
    'ForumWebViewPage back button loads home when history is unavailable',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver()..title = '页面标题';

      await tester.pumpWidget(fwvBuildTestApp(driver: driver));
      await tester.pump();

      driver.canGoBackValue = false;
      await driver.dispatchPageStarted(
        'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=123&mobile=2',
      );
      await driver.dispatchPageFinished(
        'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=123&mobile=2',
      );
      await tester.pump();

      await tester.tap(find.byType(BackButton));
      await tester.pump();

      expect(driver.goBackCallCount, 0);
      expect(driver.loadedUris.length, 2);
      expect(
        driver.loadedUris.last.toString(),
        'https://bbs.yamibo.com/index.php?mobile=2',
      );
    },
  );

  testWidgets(
    'ForumWebViewPage system back uses driver.goBack when history exists',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver()..title = '页面标题';

      await tester.pumpWidget(fwvBuildRoutedTestApp(driver: driver));
      await tester.tap(find.byKey(const Key('open-forum-webview-page')));
      await tester.pumpAndSettle();

      driver.canGoBackValue = true;
      await driver.dispatchPageStarted(
        'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=55&mobile=2',
      );
      await driver.dispatchPageFinished(
        'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=55&mobile=2',
      );
      await tester.pump();

      await tester.binding.handlePopRoute();
      await tester.pump();

      expect(driver.goBackCallCount, 1);
      expect(find.byKey(const Key('forum-webview-page')), findsOneWidget);
    },
  );

  testWidgets(
    'ForumWebViewPage system back loads home when history is unavailable away from home',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver()..title = '页面标题';

      await tester.pumpWidget(fwvBuildRoutedTestApp(driver: driver));
      await tester.tap(find.byKey(const Key('open-forum-webview-page')));
      await tester.pumpAndSettle();

      await driver.dispatchPageStarted(
        'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=123&mobile=2',
      );
      await driver.dispatchPageFinished(
        'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=123&mobile=2',
      );
      await tester.pump();

      await tester.binding.handlePopRoute();
      await tester.pump();

      expect(driver.goBackCallCount, 0);
      expect(
        driver.loadedUris.last.toString(),
        'https://bbs.yamibo.com/index.php?mobile=2',
      );
      expect(find.byKey(const Key('forum-webview-page')), findsOneWidget);
    },
  );

  testWidgets(
    'ForumWebViewPage system back allows route pop on home without history',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver();

      await tester.pumpWidget(fwvBuildRoutedTestApp(driver: driver));
      await tester.tap(find.byKey(const Key('open-forum-webview-page')));
      await tester.pumpAndSettle();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('forum-webview-page')), findsNothing);
      expect(find.byKey(const Key('open-forum-webview-page')), findsOneWidget);
    },
  );
}
