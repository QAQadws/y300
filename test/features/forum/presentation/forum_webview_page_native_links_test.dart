import 'dart:async';

import 'package:flutter/material.dart';
import 'package:y300/l10n/app_localizations.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:y300/core/network/api_result.dart';
import 'package:y300/features/forum/data/services/forum_webview_redirect_resolver.dart';
import 'package:y300/features/forum/presentation/webview/forum_webview_driver.dart';
import 'package:y300/features/forum/presentation/webview/forum_webview_page.dart';

import 'package:y300/features/thread/data/services/thread_post_locator.dart';
import 'package:y300/features/thread/presentation/thread_detail_page.dart';

import '../test_support/forum_webview_page_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets(
    'ForumWebViewPage preferNative policy opens direct thread natively',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver();

      await tester.pumpWidget(
        fwvBuildTestApp(
          driver: driver,
          navigationPolicy: ForumWebViewNavigationPolicy.preferNative,
        ),
      );
      await tester.pumpAndSettle();

      final decision = await driver.dispatchNavigationRequest(
        'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=573279&extra=',
      );
      await tester.pumpAndSettle();

      expect(decision, ForumWebViewNavigationDecision.prevent);
      expect(find.byType(ThreadDetailPage), findsOneWidget);
      expect(driver.loadedUris.length, 1);
    },
  );

  testWidgets(
    'ForumWebViewPage preferNative policy opens fragment post natively',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver();

      await tester.pumpWidget(
        fwvBuildTestApp(
          driver: driver,
          navigationPolicy: ForumWebViewNavigationPolicy.preferNative,
        ),
      );
      await tester.pumpAndSettle();

      final decision = await driver.dispatchNavigationRequest(
        'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=570388&page=2#pid41575705',
      );
      await tester.pumpAndSettle();

      expect(decision, ForumWebViewNavigationDecision.prevent);
      expect(find.byType(ThreadDetailPage), findsOneWidget);
      expect(
        find.byKey(const Key('thread-detail-target-scroll-spacer')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'ForumWebViewPage preferNative policy locates findpost before opening',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver();
      final locator = FWVFakeThreadPostLocator(
        const ThreadPostLocation(
          tid: '570388',
          pid: '41575705',
          page: 2,
          url: 'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=570388&page=2#pid41575705',
        ),
      );

      await tester.pumpWidget(
        fwvBuildTestApp(
          driver: driver,
          navigationPolicy: ForumWebViewNavigationPolicy.preferNative,
          threadPostLocator: locator,
        ),
      );
      await tester.pumpAndSettle();

      final decision = await driver.dispatchNavigationRequest(
        'forum.php?mod=redirect&goto=findpost&ptid=570388&pid=41575705',
      );
      await tester.pumpAndSettle();

      expect(decision, ForumWebViewNavigationDecision.prevent);
      expect(locator.lastTid, '570388');
      expect(locator.lastPid, '41575705');
      expect(locator.lastSourceUri?.queryParameters['ptid'], '570388');
      expect(
        locator.lastSourceUri?.queryParameters.containsKey('authorid'),
        isFalse,
      );
      expect(find.byType(ThreadDetailPage), findsOneWidget);
      expect(
        find.byKey(const Key('thread-detail-target-scroll-spacer')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'pending findpost result cannot navigate after its account expires before disposal',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver();
      final pending = Completer<ApiResult<ThreadPostLocation>>();
      final locator = FWVFakeThreadPostLocator(null, pending: pending);
      var accountCurrent = true;
      await tester.pumpWidget(
        fwvBuildTestApp(
          driver: driver,
          isAccountCurrent: () => accountCurrent,
          navigationPolicy: ForumWebViewNavigationPolicy.preferNative,
          threadPostLocator: locator,
        ),
      );
      await tester.pumpAndSettle();
      final browserState = tester.state(find.byType(ForumWebViewPage));
      final decision = await driver.dispatchNavigationRequest(
        'forum.php?mod=redirect&goto=findpost&ptid=570388&pid=41575705',
      );
      await tester.pump();
      expect(decision, ForumWebViewNavigationDecision.prevent);
      expect(locator.lastPid, '41575705');
      expect(find.byType(ThreadDetailPage), findsNothing);

      // The guard expires synchronously; the platform view detaches next frame.
      accountCurrent = false;
      expect(browserState.mounted, isTrue);
      pending.complete(
        const ApiSuccess(
          ThreadPostLocation(tid: '570388', pid: '41575705', page: 2, url: ''),
        ),
      );
      await tester.pumpAndSettle();
      expect(browserState.mounted, isTrue);
      expect(find.byType(ThreadDetailPage), findsNothing);
      expect(
        find.byKey(const Key('thread-post-route-failure-dialog')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'native filtered floor link relocates instead of trusting its page',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver();
      final locator = FWVFakeThreadPostLocator(
        const ThreadPostLocation(
          tid: '570388',
          pid: '41575705',
          page: 2,
          url: '',
        ),
      );
      await tester.pumpWidget(
        fwvBuildTestApp(
          driver: driver,
          navigationPolicy: ForumWebViewNavigationPolicy.preferNative,
          threadPostLocator: locator,
        ),
      );
      await tester.pumpAndSettle();
      await driver.dispatchNavigationRequest(
        'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=570388&page=99&authorid=10&ordertype=1#pid41575705',
      );
      await tester.pumpAndSettle();
      expect(locator.lastPid, '41575705');
      final page = tester.widget<ThreadDetailPage>(
        find.byType(ThreadDetailPage),
      );
      expect(page.initialPage, 2);
      expect(page.targetPid, '41575705');
    },
  );

  testWidgets(
    'native location failure stays in WebView until explicitly retried',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver();
      final locator = FWVFakeThreadPostLocator(null);
      await tester.pumpWidget(
        fwvBuildTestApp(
          driver: driver,
          navigationPolicy: ForumWebViewNavigationPolicy.preferNative,
          threadPostLocator: locator,
        ),
      );
      await tester.pumpAndSettle();
      await driver.dispatchNavigationRequest(
        'forum.php?mod=redirect&goto=findpost&ptid=570388&pid=41575705',
      );
      await tester.pumpAndSettle();
      expect(find.byType(ThreadDetailPage), findsNothing);
      expect(
        find.byKey(const Key('thread-post-route-failure-dialog')),
        findsOneWidget,
      );
      final l10n = AppLocalizations.of(
        tester.element(find.byType(ForumWebViewPage)),
      );
      expect(find.text(l10n.threadPostTargetUnconfirmed), findsOneWidget);
      locator.location = const ThreadPostLocation(
        tid: '570388',
        pid: '41575705',
        page: 2,
        url: '',
      );
      await tester.tap(find.text(l10n.commonRetry));
      await tester.pumpAndSettle();
      expect(find.byType(ThreadDetailPage), findsOneWidget);
    },
  );

  testWidgets(
    'ForumWebViewPage preferNative policy resolves empty findpost redirect',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver();
      final redirectResolver = FWVFakeForumWebViewRedirectResolver(
        finalUri: Uri.parse(
          'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=572051',
        ),
      );

      await tester.pumpWidget(
        fwvBuildTestApp(
          driver: driver,
          navigationPolicy: ForumWebViewNavigationPolicy.preferNative,
          redirectResolver: redirectResolver,
        ),
      );
      await tester.pumpAndSettle();

      final decision = await driver.dispatchNavigationRequest(
        'forum.php?mod=redirect&goto=findpost&ptid=570388&pid=',
      );
      await tester.pumpAndSettle();

      expect(decision, ForumWebViewNavigationDecision.prevent);
      expect(redirectResolver.lastSourceUri?.queryParameters['mobile'], '2');
      expect(find.byType(ThreadDetailPage), findsOneWidget);
    },
  );

  testWidgets(
    'ForumWebViewPage falls back to webview when empty redirect fails',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver();
      final redirectResolver = FWVFakeForumWebViewRedirectResolver(
        result: const ApiFailure<ForumWebViewRedirectResolution>(
          ApiError(type: ApiErrorType.business, message: 'redirect failed'),
        ),
      );

      await tester.pumpWidget(
        fwvBuildTestApp(
          driver: driver,
          navigationPolicy: ForumWebViewNavigationPolicy.preferNative,
          redirectResolver: redirectResolver,
        ),
      );
      await tester.pumpAndSettle();

      final decision = await driver.dispatchNavigationRequest(
        'forum.php?mod=redirect&goto=findpost&ptid=570388&pid=',
      );
      await tester.pumpAndSettle();

      expect(decision, ForumWebViewNavigationDecision.prevent);
      expect(find.text('帖子链接解析失败，已在网页中打开'), findsOneWidget);
      expect(
        driver.loadedUris.last.toString(),
        'https://bbs.yamibo.com/forum.php?mod=redirect&goto=findpost&ptid=570388&mobile=2',
      );
      final repeated = await driver.dispatchNavigationRequest(
        driver.loadedUris.last.toString(),
      );
      final thread = await driver.dispatchNavigationRequest(
        'forum.php?mod=viewthread&tid=570388&mobile=2',
      );
      await tester.pumpAndSettle();
      expect(repeated, ForumWebViewNavigationDecision.navigate);
      expect(thread, ForumWebViewNavigationDecision.navigate);
      expect(redirectResolver.resolveCount, 1);
      expect(find.byType(ThreadDetailPage, skipOffstage: false), findsNothing);
    },
  );

  for (final boundary in ['navigation', 'account', 'dispose']) {
    testWidgets('pending empty redirect respects $boundary expiry', (
      tester,
    ) async {
      final driver = FWVFakeForumWebViewDriver();
      final pending = Completer<ApiResult<ForumWebViewRedirectResolution>>();
      final resolver = FWVFakeForumWebViewRedirectResolver(pending: pending);
      var currentAccount = true;
      await tester.pumpWidget(
        fwvBuildTestApp(
          driver: driver,
          navigationPolicy: ForumWebViewNavigationPolicy.preferNative,
          redirectResolver: resolver,
          isAccountCurrent: () => currentAccount,
        ),
      );
      await tester.pumpAndSettle();
      final first = await driver.dispatchNavigationRequest(
        'forum.php?mod=redirect&goto=findpost&ptid=570388&pid=',
      );
      await tester.pump();
      expect(first, ForumWebViewNavigationDecision.prevent);
      expect(resolver.resolveCount, 1);
      switch (boundary) {
        case 'navigation':
          await driver.dispatchPageStarted('home.php?mod=space&uid=102');
        case 'account':
          currentAccount = false;
        case 'dispose':
          await tester.pumpWidget(const SizedBox());
      }
      pending.complete(
        ApiSuccess(
          ForumWebViewRedirectResolution(
            finalUri: Uri.parse(
              'https://bbs.yamibo.com/thread-570388-2-1.html',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ThreadDetailPage, skipOffstage: false), findsNothing);
      expect(driver.loadedUris, hasLength(1));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('ForumWebViewPage copies external links and reports success', (
    tester,
  ) async {
    final driver = FWVFakeForumWebViewDriver();
    final launcher = FWVFakeForumWebViewExternalLauncher();
    final clipboard = FWVFakeClipboardTextWriter();

    await tester.pumpWidget(
      fwvBuildTestApp(
        driver: driver,
        launcher: launcher,
        clipboardWriter: clipboard,
      ),
    );
    await tester.pump();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ForumWebViewPage)),
    );

    final decision = await driver.dispatchNavigationRequest(
      'https://example.com/thread/123?ref=a%2Fb&value=two#part',
    );
    await tester.pumpAndSettle();

    expect(decision, ForumWebViewNavigationDecision.prevent);
    expect(
      clipboard.written.single,
      'https://example.com/thread/123?ref=a%2Fb&value=two#part',
    );
    expect(launcher.launchedUris, isEmpty);
    expect(find.text(l10n.linkCopied), findsOneWidget);
  });

  testWidgets('ForumWebViewPage reports an external link copy failure', (
    tester,
  ) async {
    final driver = FWVFakeForumWebViewDriver();
    final launcher = FWVFakeForumWebViewExternalLauncher();
    final clipboard = FWVFakeClipboardTextWriter(
      error: StateError('clipboard'),
    );

    await tester.pumpWidget(
      fwvBuildTestApp(
        driver: driver,
        launcher: launcher,
        clipboardWriter: clipboard,
      ),
    );
    await tester.pump();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ForumWebViewPage)),
    );

    final decision = await driver.dispatchNavigationRequest(
      'https://example.com/thread/123',
    );
    await tester.pumpAndSettle();

    expect(decision, ForumWebViewNavigationDecision.prevent);
    expect(clipboard.written.single, 'https://example.com/thread/123');
    expect(launcher.launchedUris, isEmpty);
    expect(find.text(l10n.linkCopyFailed), findsOneWidget);
    expect(find.text(l10n.linkCopied), findsNothing);
  });

  for (final invalidation in ['owner', 'navigation', 'dispose']) {
    testWidgets(
      'ForumWebViewPage suppresses stale copy feedback after $invalidation',
      (tester) async {
        final driver = FWVFakeForumWebViewDriver();
        final clipboard = FWVFakeClipboardTextWriter(
          pending: Completer<void>(),
        );
        final launcher = FWVFakeForumWebViewExternalLauncher();
        var accountCurrent = true;
        await tester.pumpWidget(
          fwvBuildTestApp(
            driver: driver,
            launcher: launcher,
            clipboardWriter: clipboard,
            isAccountCurrent: () => accountCurrent,
          ),
        );
        await tester.pump();
        final l10n = AppLocalizations.of(
          tester.element(find.byType(ForumWebViewPage)),
        );
        await driver.dispatchNavigationRequest('https://example.com/late');
        expect(clipboard.written, ['https://example.com/late']);
        switch (invalidation) {
          case 'owner':
            accountCurrent = false;
          case 'navigation':
            await driver.dispatchPageStarted(
              'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=6',
            );
          case 'dispose':
            await tester.pumpWidget(const SizedBox());
        }
        clipboard.pending!.complete();
        await tester.pump();
        expect(launcher.launchedUris, isEmpty);
        expect(find.text(l10n.linkCopied), findsNothing);
        expect(find.text(l10n.linkCopyFailed), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('ForumWebViewPage still rejects javascript without copying', (
    tester,
  ) async {
    final driver = FWVFakeForumWebViewDriver();
    final clipboard = FWVFakeClipboardTextWriter();
    final launcher = FWVFakeForumWebViewExternalLauncher();
    await tester.pumpWidget(
      fwvBuildTestApp(
        driver: driver,
        launcher: launcher,
        clipboardWriter: clipboard,
      ),
    );
    await tester.pump();
    expect(
      await driver.dispatchNavigationRequest('javascript:void(0)'),
      ForumWebViewNavigationDecision.prevent,
    );
    expect(clipboard.written, isEmpty);
    expect(launcher.launchedUris, isEmpty);
  });
}
