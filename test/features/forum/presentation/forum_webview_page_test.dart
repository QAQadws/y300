import 'package:flutter/material.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:y300/app/localization/app_server_content_conversion_provider.dart';
import 'package:y300/core/network/webview_cookie_sync_service.dart';
import 'package:y300/features/forum/presentation/webview/forum_webview_controller.dart';
import 'package:y300/features/forum/presentation/webview/forum_webview_driver.dart';
import 'package:y300/features/history/domain/models/history_models.dart';

import 'package:y300/features/reader_shared/domain/rich_text/text_conversion/text_conversion_mode.dart';
import 'package:y300/features/reader_shared/domain/rich_text/text_conversion/text_converter_factory.dart';

import '../test_support/forum_webview_page_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('standalone forum home has a working route back button', (
    tester,
  ) async {
    final driver = FWVFakeForumWebViewDriver();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [forumWebViewPopOnRootBackProvider.overrideWithValue(true)],
        child: fwvBuildRoutedTestApp(driver: driver),
      ),
    );
    await tester.tap(find.byKey(const Key('open-forum-webview-page')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('forum-webview-back-button')), findsOneWidget);
    await tester.tap(find.byKey(const Key('forum-webview-back-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('forum-webview-page')), findsNothing);
    expect(find.byKey(const Key('open-forum-webview-page')), findsOneWidget);
    expect(driver.goBackCallCount, 0);
    expect(driver.loadedUris, hasLength(1));
  });

  testWidgets(
    'ForumWebViewPage waits for bootstrap config without skeleton page',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver()
        ..capabilityProfile = const ForumWebViewCapabilityProfile(
          documentStartMode: ForumWebViewDocumentStartMode.unavailable,
          supportsContentBlockers: false,
          supportsTransparentBackground: false,
          supportsPlatformScrollTuning: false,
          supportsCookieHooks: false,
        );

      await tester.pumpWidget(fwvBuildTestApp(driver: driver));

      expect(
        find.byKey(const Key('forum-webview-bootstrap-blank')),
        findsOneWidget,
      );
      expect(find.byType(ListView), findsNothing);
      expect(find.byKey(const Key('forum-webview-surface')), findsNothing);
      expect(driver.buildWidgetCallCount, 0);

      await tester.pump();

      expect(find.byKey(const Key('forum-webview-surface')), findsOneWidget);
      expect(driver.buildWidgetCallCount, greaterThanOrEqualTo(1));
    },
  );

  testWidgets(
    'manual content mode does not resolve a converter for WebView DOM',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver()..title = '软件原文标题';
      var converterProviderReadCount = 0;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appServerContentConversionModeProvider.overrideWithValue(
              TextConversionMode.toTraditional,
            ),
            textConverterProvider.overrideWith((ref, mode) {
              converterProviderReadCount += 1;
              throw StateError('WebView must not resolve OpenCC');
            }),
          ],
          child: fwvBuildTestApp(driver: driver),
        ),
      );
      await tester.pumpAndSettle();

      expect(converterProviderReadCount, 0);
      expect(driver.bootstrapConfig?.initialUri.host, 'bbs.yamibo.com');
      expect(find.byKey(const Key('forum-webview-surface')), findsOneWidget);
    },
  );

  testWidgets(
    'ForumWebViewPage shows home app bar and seeds raw cookies before load',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver();
      final cookieStore = FWVFakeCookieStore(
        cookies: <String, String>{
          'auth': 'token%2B123',
          'saltkey': 'abc%7Cxyz',
          'removed': 'deleted',
          'empty': '',
        },
      );

      final jar = FWVMemoryWebViewCookieJar()..cookies['waf'] = 'live-flow';
      await tester.pumpWidget(
        fwvBuildTestApp(
          driver: driver,
          cookieStore: cookieStore,
          cookieSyncService: WebViewCookieSyncService(
            cookieJar: jar,
            cookieStore: cookieStore,
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('forum-webview-page')), findsOneWidget);
      expect(find.text('论坛首页'), findsOneWidget);
      expect(find.byKey(const Key('forum-webview-back-button')), findsNothing);
      expect(
        find.byKey(const Key('forum-webview-search-button')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('forum-webview-more-button')),
        findsOneWidget,
      );
      final appBar = tester.widget<AppBar>(find.byType(AppBar));
      expect(appBar.systemOverlayStyle?.statusBarColor, Colors.transparent);
      expect(driver.events, <String>[
        'probeCapabilities',
        'initialize',
        'load',
      ]);
      expect(driver.probeCapabilitiesCallCount, 1);
      expect(
        driver.bootstrapConfig?.initialUri.toString(),
        'https://bbs.yamibo.com/index.php?mobile=2',
      );
      final bootstrapConfig = driver.bootstrapConfig!;
      expect(bootstrapConfig.visualPolicy.earlyHiddenSelectors, const <String>{
        '#header-padding',
        '.header.cl',
        '.footer.mt10.cl',
        '.foot.flex-box',
      });
      expect(bootstrapConfig.visualPolicy.lateRemovedSelectors, const <String>{
        '#header-padding',
        '.header.cl',
        '.footer.mt10.cl',
        '.foot.flex-box',
      });
      expect(bootstrapConfig.initialUserScripts, hasLength(1));
      expect(
        bootstrapConfig.initialUserScripts.single.source,
        isNot(containsCssSelector('.foot_height')),
      );
      expect(
        bootstrapConfig.initialUserScripts.single.source,
        isNot(containsCssSelector('.foot-pwa')),
      );
      expect(bootstrapConfig.networkPolicy.customUserAgent, isNull);
      expect(bootstrapConfig.networkPolicy.preferAppLocale, isTrue);
      expect(driver.seededCookies, isEmpty);
      expect(jar.clearCount, 0);
      expect(jar.cookies, <String, String>{
        'waf': 'live-flow',
        'auth': 'token%2B123',
        'saltkey': 'abc%7Cxyz',
      });
      final initialLoadRequest = driver.loadRequests.single;
      final initialHeaderKeys = initialLoadRequest.headers.keys
          .map((key) => key.toLowerCase())
          .toSet();
      expect(initialLoadRequest.headers['Referer'], 'https://bbs.yamibo.com/');
      expect(initialHeaderKeys, contains('accept-language'));
      expect(initialHeaderKeys, isNot(contains('cookie')));
      expect(initialHeaderKeys, isNot(contains('user-agent')));
      expect(
        initialLoadRequest.uri.toString(),
        'https://bbs.yamibo.com/index.php?mobile=2',
      );
    },
  );

  testWidgets(
    'ForumWebViewPage passes early user scripts into bootstrap config when document-start is available',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver()
        ..capabilityProfile = const ForumWebViewCapabilityProfile(
          documentStartMode: ForumWebViewDocumentStartMode.bestEffort,
          supportsContentBlockers: false,
          supportsTransparentBackground: true,
          supportsPlatformScrollTuning: true,
          supportsCookieHooks: true,
        );

      await tester.pumpWidget(fwvBuildTestApp(driver: driver));
      await tester.pump();

      final bootstrapConfig = driver.bootstrapConfig!;
      expect(bootstrapConfig.initialUserScripts, hasLength(1));
      expect(
        bootstrapConfig.initialUserScripts.single.injectionTime,
        ForumWebViewInitialUserScriptInjectionTime.documentStart,
      );
      expect(
        bootstrapConfig.initialUserScripts.single.source,
        contains("window.location.host !== 'bbs.yamibo.com'"),
      );
      expect(
        bootstrapConfig.initialUserScripts.single.source,
        isNot(containsCssSelector('.foot_height')),
      );
      expect(
        bootstrapConfig.initialUserScripts.single.source,
        isNot(containsCssSelector('.foot-pwa')),
      );
      expect(
        bootstrapConfig.initialUserScripts.single.source,
        containsCssSelector('.foot.foot_reply.flex-box.cl'),
      );
      expect(
        bootstrapConfig.initialUserScripts.single.source,
        containsCssSelector('.foot_height_view'),
      );
    },
  );

  testWidgets(
    'ForumWebViewPage cleans baseline chrome when home finishes loading',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver();

      await tester.pumpWidget(fwvBuildTestApp(driver: driver));
      await tester.pump();

      await driver.dispatchPageFinished(
        'https://bbs.yamibo.com/index.php?mobile=2',
      );
      await tester.pump();

      expect(driver.scripts.length, 1);
      expect(driver.scripts.single, containsCssSelector('#header-padding'));
      expect(driver.scripts.single, containsCssSelector('.header.cl'));
      expect(driver.scripts.single, isNot(containsCssSelector('.foot_height')));
      expect(driver.scripts.single, isNot(containsCssSelector('.foot-pwa')));

      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();

      expect(driver.scripts.length, 2);
    },
  );

  testWidgets(
    'ForumWebViewPage uses thread-detail cleanup selectors after thread detail navigation',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver()..title = '主题标题';

      await tester.pumpWidget(fwvBuildTestApp(driver: driver));
      await tester.pump();

      await driver.dispatchPageFinished(
        'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=123&mobile=2',
      );
      await tester.pump();

      expect(driver.scripts.length, 1);
      expect(
        driver.scripts.single,
        containsCssSelector('.foot.foot_reply.flex-box.cl'),
      );
      expect(driver.scripts.single, containsCssSelector('.foot_height_view'));
    },
  );

  testWidgets(
    'ForumWebViewPage uses pwa cleanup selectors after search navigation',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver()..title = '帖子搜索';

      await tester.pumpWidget(fwvBuildTestApp(driver: driver));
      await tester.pump();

      await driver.dispatchPageFinished(
        'https://bbs.yamibo.com/search.php?mod=forum&searchid=777&mobile=2',
      );
      await tester.pump();

      expect(driver.scripts.length, 1);
      expect(driver.scripts.single, containsCssSelector('.foot_height'));
      expect(driver.scripts.single, containsCssSelector('.foot-pwa'));
    },
  );

  testWidgets(
    'ForumWebViewPage renders the WebView surface without loading masks',
    (tester) async {
      for (final profile in <ForumWebViewCapabilityProfile>[
        const ForumWebViewCapabilityProfile(
          documentStartMode: ForumWebViewDocumentStartMode.bestEffort,
          supportsContentBlockers: false,
          supportsTransparentBackground: true,
          supportsPlatformScrollTuning: true,
          supportsCookieHooks: true,
          supportsPageCommitVisible: true,
        ),
        const ForumWebViewCapabilityProfile(
          documentStartMode: ForumWebViewDocumentStartMode.unavailable,
          supportsContentBlockers: false,
          supportsTransparentBackground: false,
          supportsPlatformScrollTuning: false,
          supportsCookieHooks: false,
          supportsPageCommitVisible: false,
        ),
      ]) {
        final driver = FWVFakeForumWebViewDriver()..capabilityProfile = profile;

        await tester.pumpWidget(fwvBuildTestApp(driver: driver));
        await tester.pump();

        expect(find.byKey(const Key('forum-webview-surface')), findsOneWidget);
        expect(
          find.byKey(const Key('forum-webview-loading-mask')),
          findsNothing,
        );
        expect(find.byType(LinearProgressIndicator), findsNothing);

        await driver.dispatchPageStarted(
          'https://bbs.yamibo.com/index.php?mobile=2',
        );
        await driver.dispatchPageFinished(
          'https://bbs.yamibo.com/index.php?mobile=2',
        );
        await tester.pump();

        expect(
          find.byKey(const Key('forum-webview-loading-mask')),
          findsNothing,
        );
        expect(find.byType(LinearProgressIndicator), findsNothing);
        expect(driver.scripts.length, 1);

        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
  );

  testWidgets(
    'ForumWebViewPage home search button loads managed forum search url',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver();

      await tester.pumpWidget(fwvBuildTestApp(driver: driver));
      await tester.pump();

      await tester.tap(find.byKey(const Key('forum-webview-search-button')));
      await tester.pumpAndSettle();

      expect(driver.loadedUris.length, 2);
      expect(
        driver.loadedUris.last.toString(),
        'https://bbs.yamibo.com/search.php?mod=forum&mobile=2',
      );
      expect(
        driver.loadRequests.last.headers['Referer'],
        'https://bbs.yamibo.com/index.php?mobile=2',
      );
      expect(
        driver.loadRequests.last.headers.keys
            .map((key) => key.toLowerCase())
            .toSet(),
        isNot(contains('cookie')),
      );
    },
  );

  testWidgets(
    'Phase 0 baseline ignores a stale page-finished navigation generation',
    (tester) async {
      const firstUrl =
          'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=101&mobile=2';
      const secondUrl =
          'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=202&mobile=2';
      final driver = FWVFakeForumWebViewDriver()..holdTitleReads = true;

      await tester.pumpWidget(fwvBuildTestApp(driver: driver));
      await tester.pump();

      await driver.dispatchPageStarted(firstUrl);
      final firstFinish = driver.dispatchPageFinished(firstUrl);
      await tester.pump();
      expect(driver.pendingTitleReads, hasLength(1));

      await driver.dispatchPageStarted(secondUrl);
      final secondFinish = driver.dispatchPageFinished(secondUrl);
      await tester.pump();
      expect(driver.pendingTitleReads, hasLength(2));

      driver.pendingTitleReads[1].complete('第二个主题');
      await secondFinish;
      await tester.pump();

      expect(find.text('第二个主题'), findsOneWidget);
      expect(driver.scripts, hasLength(1));

      driver.pendingTitleReads[0].complete('迟到的第一个主题');
      await firstFinish;
      await tester.pump();

      expect(find.text('第二个主题'), findsOneWidget);
      expect(find.text('迟到的第一个主题'), findsNothing);
      expect(driver.scripts, hasLength(1));
    },
  );

  testWidgets(
    'ForumWebViewPage with page-commit records only after visible commit and DOM proof',
    (tester) async {
      const url =
          'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=524596&page=3&highlight=%D2%B2%CE%DE&mobile=2';
      final recorder = FWVRecordingHistoryVisitRecorder();
      final driver = FWVFakeForumWebViewDriver()
        ..title = '浏览器标题'
        ..javaScriptResult = fwvThreadDocumentResult(
          title: '结构化主题',
          forumName: '中文百合漫画区',
          canonicalHref: 'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=524596&highlight=%BC%AB%CF%DE',
          postCount: 20,
        );

      await tester.pumpWidget(
        fwvBuildTestApp(driver: driver, historyRecorder: recorder),
      );
      await tester.pump();

      await driver.dispatchPageStarted(url);
      await driver.dispatchPageFinished(url);
      await tester.pump();
      expect(recorder.drafts, isEmpty);

      await driver.dispatchPageCommitVisible(url);
      await tester.pump();

      expect(recorder.drafts, hasLength(1));
      final draft = recorder.drafts.single;
      expect(draft.target.id, '524596');
      expect(draft.surface, HistoryVisitSurface.threadWebView);
      expect(draft.title, '结构化主题');
      expect(draft.forumName, '中文百合漫画区');
      expect(draft.page, 3);
      expect(
        draft.thumbnail?.remoteUrl,
        'https://bbs.yamibo.com/data/attachment/forum/cover.jpg',
      );
      expect(draft.canonicalUri.toString(), isNot(contains('highlight')));
    },
  );

  testWidgets(
    'ForumWebViewPage with page-commit handles visible commit before finish once',
    (tester) async {
      const url =
          'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=101&mobile=2';
      final recorder = FWVRecordingHistoryVisitRecorder();
      final driver = FWVFakeForumWebViewDriver()
        ..title = '主题'
        ..javaScriptResult = fwvThreadDocumentResult(title: '主题');

      await tester.pumpWidget(
        fwvBuildTestApp(driver: driver, historyRecorder: recorder),
      );
      await tester.pump();

      await driver.dispatchPageStarted(url);
      await driver.dispatchPageCommitVisible(url);
      expect(recorder.drafts, isEmpty);
      await driver.dispatchPageFinished(url);
      await tester.pump();

      expect(recorder.drafts, hasLength(1));
      await driver.dispatchPageCommitVisible(url);
      await tester.pump();
      expect(recorder.drafts, hasLength(1));
    },
  );

  testWidgets(
    'ForumWebViewPage without page-commit uses finished plus DOM proof fallback',
    (tester) async {
      const url =
          'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=202&mobile=2';
      final recorder = FWVRecordingHistoryVisitRecorder();
      final driver = FWVFakeForumWebViewDriver()
        ..capabilityProfile = const ForumWebViewCapabilityProfile(
          documentStartMode: ForumWebViewDocumentStartMode.unavailable,
          supportsContentBlockers: false,
          supportsTransparentBackground: false,
          supportsPlatformScrollTuning: false,
          supportsCookieHooks: false,
          supportsPageCommitVisible: false,
        )
        ..title = '主题'
        ..javaScriptResult = fwvThreadDocumentResult(title: 'Fallback 主题');

      await tester.pumpWidget(
        fwvBuildTestApp(driver: driver, historyRecorder: recorder),
      );
      await tester.pump();
      await driver.dispatchPageStarted(url);
      await driver.dispatchPageFinished(url);
      await tester.pump();

      expect(recorder.drafts, hasLength(1));
      expect(recorder.drafts.single.target.id, '202');
      expect(recorder.drafts.single.title, 'Fallback 主题');
    },
  );

  testWidgets(
    'ForumWebViewPage does not record thread error document without post proof',
    (tester) async {
      const url =
          'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=303&mobile=2';
      final recorder = FWVRecordingHistoryVisitRecorder();
      final driver = FWVFakeForumWebViewDriver()
        ..title = '主题不存在'
        ..javaScriptResult = fwvThreadDocumentResult(
          title: '主题不存在',
          postCount: 0,
        );

      await tester.pumpWidget(
        fwvBuildTestApp(driver: driver, historyRecorder: recorder),
      );
      await tester.pump();
      await driver.dispatchPageStarted(url);
      await driver.dispatchPageCommitVisible(url);
      await driver.dispatchPageFinished(url);
      await tester.pump();

      expect(recorder.drafts, isEmpty);
      expect(find.byKey(const Key('forum-webview-page')), findsOneWidget);
    },
  );

  testWidgets(
    'ForumWebViewPage records the final visible thread after redirect generation',
    (tester) async {
      const redirectUrl =
          'https://bbs.yamibo.com/forum.php?mod=redirect&goto=findpost&ptid=404&pid=1&mobile=2';
      const finalUrl =
          'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=404&page=2&mobile=2';
      final recorder = FWVRecordingHistoryVisitRecorder();
      final driver = FWVFakeForumWebViewDriver()
        ..title = '落地主题'
        ..javaScriptResult = fwvThreadDocumentResult(title: '落地主题');

      await tester.pumpWidget(
        fwvBuildTestApp(driver: driver, historyRecorder: recorder),
      );
      await tester.pump();
      await driver.dispatchPageStarted(redirectUrl);
      await driver.dispatchPageCommitVisible(finalUrl);
      await driver.dispatchPageFinished(finalUrl);
      await tester.pump();

      expect(recorder.drafts, hasLength(1));
      expect(recorder.drafts.single.target.id, '404');
      expect(recorder.drafts.single.page, 2);
    },
  );

  testWidgets('ForumWebViewPage no longer wraps webview in refresh indicator', (
    tester,
  ) async {
    final driver = FWVFakeForumWebViewDriver();

    await tester.pumpWidget(fwvBuildTestApp(driver: driver));
    await tester.pump();

    expect(
      find.byKey(const Key('forum-webview-refresh-indicator')),
      findsNothing,
    );
    expect(find.byKey(const Key('forum-webview-refresh-scroll')), findsNothing);
    expect(find.byType(RefreshIndicator), findsNothing);
    expect(find.byType(SingleChildScrollView), findsNothing);
    expect(find.byType(ListView), findsNothing);
  });

  testWidgets(
    'ForumWebViewPage refresh action reloads current page from more menu',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver();

      await tester.pumpWidget(fwvBuildTestApp(driver: driver));
      await tester.pump();

      await tester.tap(find.byKey(const Key('forum-webview-more-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('forum-webview-refresh-action')));
      await tester.pumpAndSettle();

      expect(driver.reloadCallCount, 1);
    },
  );
}
