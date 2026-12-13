import 'dart:async';

import 'package:flutter/material.dart';
import 'package:y300/app/navigation/forum_link_routes.dart';
import 'package:y300/features/forum/domain/services/yamibo_forum_link_resolver.dart';
import 'package:y300/l10n/app_localizations.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:y300/core/network/cookie_store.dart';
import 'package:y300/core/network/webview_cookie_sync_service.dart';
import 'package:y300/core/network/yamibo_forum_transport_providers.dart';
import 'package:y300/core/network/yamibo/yamibo_session_store.dart';
import 'package:y300/core/network/yamibo/yamibo_session_snapshot.dart';
import 'package:yamibo_forum_client/yamibo_forum_client_contracts.dart';
import 'package:y300/features/forum/presentation/webview/forum_webview_controller.dart';
import 'package:y300/features/forum/presentation/webview/forum_webview_driver.dart';
import 'package:y300/features/forum/presentation/webview/forum_webview_page.dart';
import 'package:y300/features/auth/application/verified_session_owner.dart';
import 'package:y300/features/profile/presentation/friends/my_friends_page.dart';
import 'package:y300/features/profile/presentation/threads/user_thread_page.dart';

import '../../profile/test_support/thread_directory_fixture.dart';
import '../../profile/test_support/friend_read_fixture.dart';

import 'package:y300/features/thread/presentation/thread_detail_page.dart';

import '../test_support/forum_webview_page_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  for (final entry in [
    (url: 'index.php?mobile=2', kind: YamiboForumLinkKind.home),
    (
      url: 'forum.php?mod=forumdisplay&fid=42&page=3',
      kind: YamiboForumLinkKind.forumDisplay,
    ),
    (
      url: 'search.php?mod=curforum&srhfid=42',
      kind: YamiboForumLinkKind.search,
    ),
    (url: 'thread-572514-4-1.html', kind: YamiboForumLinkKind.thread),
  ]) {
    testWidgets('ordinary browser link opens ${entry.kind} natively', (
      tester,
    ) async {
      final driver = FWVFakeForumWebViewDriver();
      YamiboForumLinkDestination? opened;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            nativeForumLinkPageFactoryProvider.overrideWithValue((
              destination, {
              isActive = true,
            }) {
              opened = destination;
              return const Scaffold(key: Key('test-native-forum-link'));
            }),
          ],
          child: fwvBuildTestApp(
            driver: driver,
            navigationPolicy: ForumWebViewNavigationPolicy.preferNative,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final decision = await driver.dispatchNavigationRequest(entry.url);
      await tester.pumpAndSettle();
      expect(decision, ForumWebViewNavigationDecision.prevent);
      expect(opened?.kind, entry.kind);
      expect(find.byKey(const Key('test-native-forum-link')), findsOneWidget);
      expect(driver.loadedUris, hasLength(1));
      expect(tester.takeException(), isNull);
    });
  }

  for (final (purpose, policy) in const [
    (ForumWebViewHostPurpose.browse, ForumWebViewNavigationPolicy.keepWebView),
    (ForumWebViewHostPurpose.form, ForumWebViewNavigationPolicy.preferNative),
    (
      ForumWebViewHostPurpose.postEditFallback,
      ForumWebViewNavigationPolicy.preferNative,
    ),
    (
      ForumWebViewHostPurpose.selfProfile,
      ForumWebViewNavigationPolicy.preferNative,
    ),
  ]) {
    testWidgets('$purpose with $policy keeps supported links in browser', (
      tester,
    ) async {
      final driver = FWVFakeForumWebViewDriver();
      await tester.pumpWidget(
        fwvBuildTestApp(
          driver: driver,
          hostPurpose: purpose,
          navigationPolicy: policy,
        ),
      );
      await tester.pumpAndSettle();
      final decision = await driver.dispatchNavigationRequest(
        'forum.php?mod=viewthread&tid=572514&mobile=2',
      );
      await tester.pumpAndSettle();
      expect(decision, ForumWebViewNavigationDecision.navigate);
      expect(find.byType(ThreadDetailPage, skipOffstage: false), findsNothing);
      expect(driver.loadedUris, hasLength(1));
    });
  }

  for (final action in ['login', 'logout', 'confirmAnonymous']) {
    testWidgets('unbound browser cookie return respects session $action', (
      tester,
    ) async {
      final driver = FWVFakeForumWebViewDriver();
      final sessions = YamiboSessionStore();
      YamiboSessionSnapshot snapshot(bool loggedIn) => YamiboSessionSnapshot(
        isLoggedIn: loggedIn,
        uid: loggedIn ? '101' : '0',
        username: loggedIn ? 'actor' : '',
        formhash: 'proof',
        updatedAt: DateTime(2026),
        source: 'test',
      );
      if (action == 'logout') sessions.saveExtracted(snapshot(true));
      final jar = FWVPendingWebViewCookieJar();
      final store = CookieStore();
      final uri = Uri.parse(
        'https://bbs.yamibo.com/home.php?mod=space&do=blog',
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            yamiboSessionStoreProvider.overrideWithValue(sessions),
            webViewCookieSyncServiceProvider.overrideWithValue(
              WebViewCookieSyncService(cookieJar: jar, cookieStore: store),
            ),
          ],
          child: fwvBuildTestApp(driver: driver),
        ),
      );
      await tester.pumpAndSettle();
      await driver.dispatchPageFinished(uri.toString());
      expect(jar.readCount, 1);
      if (action == 'logout') {
        sessions.clear();
      } else {
        sessions.saveExtracted(snapshot(action == 'login'));
      }
      jar.pending.complete({'auth': 'previous-browser'});
      await tester.pumpAndSettle();
      expect(
        await store.readCookieMap(uri),
        action == 'confirmAnonymous' ? {'auth': 'previous-browser'} : isEmpty,
      );
      expect(
        find.byKey(const Key('forum-webview-surface')),
        action == 'confirmAnonymous' ? findsOneWidget : findsNothing,
      );
      if (action != 'confirmAnonymous') {
        final l10n = AppLocalizations.of(
          tester.element(find.byType(ForumWebViewPage)),
        );
        expect(find.text(l10n.forumWebViewAccountChanged), findsOneWidget);
        expect(
          await driver.dispatchNavigationRequest('index.php?mobile=2'),
          ForumWebViewNavigationDecision.prevent,
        );
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('unknown thread filters preserve browser URL semantics', (
    tester,
  ) async {
    final driver = FWVFakeForumWebViewDriver();
    await tester.pumpWidget(
      fwvBuildTestApp(
        driver: driver,
        navigationPolicy: ForumWebViewNavigationPolicy.preferNative,
      ),
    );
    await tester.pumpAndSettle();
    final decision = await driver.dispatchNavigationRequest(
      'forum.php?mod=viewthread&tid=572514&authorid=101',
    );
    await tester.pumpAndSettle();
    expect(decision, ForumWebViewNavigationDecision.navigate);
    expect(find.byType(ThreadDetailPage, skipOffstage: false), findsNothing);
    expect(driver.loadedUris, hasLength(1));
  });

  for (final action in ['stay', 'navigate', 'dispose', 'accountChange']) {
    testWidgets(
      'page-finished cookie sync respects $action while the read is pending',
      (tester) async {
        final driver = FWVFakeForumWebViewDriver();
        final jar = FWVPendingWebViewCookieJar();
        final store = CookieStore();
        var active = true;
        final uri = Uri.parse(
          'https://bbs.yamibo.com/home.php?mod=space&do=blog&uid=101&id=42',
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              webViewCookieSyncServiceProvider.overrideWithValue(
                WebViewCookieSyncService(cookieJar: jar, cookieStore: store),
              ),
            ],
            child: fwvBuildTestApp(
              driver: driver,
              isAccountCurrent: () => active,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await driver.dispatchPageFinished(uri.toString());
        expect(jar.readCount, 1);
        switch (action) {
          case 'navigate':
            await driver.dispatchPageStarted(
              'https://bbs.yamibo.com/forum.php',
            );
          case 'dispose':
            await tester.pumpWidget(const SizedBox());
          case 'accountChange':
            active = false;
        }
        jar.pending.complete({'auth': 'browser-actor'});
        await tester.pumpAndSettle();
        expect(
          await store.readCookieMap(uri),
          action == 'stay' ? {'auth': 'browser-actor'} : isEmpty,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final purpose in [
    ForumWebViewHostPurpose.browse,
    ForumWebViewHostPurpose.selfProfile,
  ]) {
    testWidgets(
      'profile WebView AppBar opts into native action with $purpose',
      (tester) async {
        final driver = FWVFakeForumWebViewDriver();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              verifiedSessionOwnerProvider.overrideWithValue((
                uid: '654321',
                revision: 0,
              )),
              forumWebViewInitialUriProvider.overrideWithValue(
                Uri.parse(
                  'https://bbs.yamibo.com/home.php?mod=space&uid=654321&do=profile&mobile=2',
                ),
              ),
              forumWebViewHostPurposeProvider.overrideWithValue(purpose),
            ],
            child: fwvBuildTestApp(driver: driver),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.byKey(
              const Key('forum-webview-native-profile-button'),
            ),
          ),
          purpose == ForumWebViewHostPurpose.selfProfile
              ? findsOneWidget
              : findsNothing,
        );
      },
    );
  }

  testWidgets('ForumWebViewPage keeps managed site links inside webview', (
    tester,
  ) async {
    final driver = FWVFakeForumWebViewDriver();
    final launcher = FWVFakeForumWebViewExternalLauncher();

    await tester.pumpWidget(
      fwvBuildTestApp(driver: driver, launcher: launcher),
    );
    await tester.pump();

    final decision = await driver.dispatchNavigationRequest(
      'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=55&mobile=2',
    );

    expect(decision, ForumWebViewNavigationDecision.navigate);
    expect(launcher.launchedUris, isEmpty);
  });

  testWidgets(
    'ForumWebViewPage keepWebView policy normalizes thread links in webview',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver();

      await tester.pumpWidget(fwvBuildTestApp(driver: driver));
      await tester.pump();
      await driver.dispatchPageStarted(
        'https://bbs.yamibo.com/home.php?mod=space&uid=100&mobile=2',
      );
      await driver.dispatchPageFinished(
        'https://bbs.yamibo.com/home.php?mod=space&uid=100&mobile=2',
      );
      await tester.pump();

      final decision = await driver.dispatchNavigationRequest(
        'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=573279&extra=',
      );
      await tester.pump();

      expect(decision, ForumWebViewNavigationDecision.prevent);
      expect(
        driver.loadedUris.last.toString(),
        'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=573279&mobile=2',
      );
    },
  );

  testWidgets(
    'post edit fallback exposes native switch and completes on target redirect',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver();
      final editUri = Uri.parse(
        'https://bbs.yamibo.com/forum.php?mod=post&action=edit&fid=5&tid=557857&pid=41587383',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            forumWebViewInitialUriProvider.overrideWithValue(editUri),
            forumWebViewHostPurposeProvider.overrideWithValue(
              ForumWebViewHostPurpose.postEditFallback,
            ),
            forumWebViewCompletionTargetProvider.overrideWithValue(
              const ForumWebViewCompletionTarget(
                tid: '557857',
                pid: '41587383',
              ),
            ),
          ],
          child: fwvBuildRoutedTestApp(driver: driver),
        ),
      );
      await tester.tap(find.byKey(const Key('open-forum-webview-page')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('forum-webview-post-edit-native-button')),
        findsOneWidget,
      );
      final visualPolicy = driver.bootstrapConfig!.visualPolicy;
      for (final selector in <String>[
        '#postform',
        '#needmessage',
        '#imglist',
        '.post_btn',
        '#postsubmit',
      ]) {
        expect(visualPolicy.earlyHiddenSelectors, isNot(contains(selector)));
        expect(visualPolicy.lateRemovedSelectors, isNot(contains(selector)));
      }

      final decision = await driver.dispatchNavigationRequest(
        'https://bbs.yamibo.com/forum.php?mod=redirect&goto=findpost&ptid=557857&pid=41587383',
      );
      await tester.pumpAndSettle();

      expect(decision, ForumWebViewNavigationDecision.prevent);
      expect(find.byKey(const Key('forum-webview-page')), findsNothing);
    },
  );

  testWidgets(
    'ForumWebViewPage keepWebView policy loads normalized findpost redirect',
    (tester) async {
      final driver = FWVFakeForumWebViewDriver();

      await tester.pumpWidget(fwvBuildTestApp(driver: driver));
      await tester.pump();

      final decision = await driver.dispatchNavigationRequest(
        'forum.php?mod=redirect&amp;goto=findpost&amp;ptid=570388&amp;pid=41575705',
      );
      await tester.pump();

      expect(decision, ForumWebViewNavigationDecision.prevent);
      expect(
        driver.loadedUris.last.toString(),
        'https://bbs.yamibo.com/forum.php?mod=redirect&goto=findpost&ptid=570388&pid=41575705&mobile=2',
      );
    },
  );

  const friendCases = [
    (
      url: 'home.php?mod=space&do=friend&mobile=2',
      scope: ForumFriendFeedScope.friends,
      page: 1,
    ),
    (
      url: 'home.php?mod=space&do=friend&uid=101&view=me&page=2&mobile=2',
      scope: ForumFriendFeedScope.friends,
      page: 2,
    ),
    (
      url: 'https://bbs.yamibo.com/home.php?mod=space&do=friend&uid=101&view=online&type=member&page=2&mobile=2',
      scope: ForumFriendFeedScope.online,
      page: 2,
    ),
    (
      url: 'home.php?mod=space&do=friend&view=visitor&page=3&mobile=2',
      scope: ForumFriendFeedScope.visitors,
      page: 3,
    ),
    (
      url: 'home.php?mod=space&do=friend&uid=101&view=trace&page=2&mobile=2',
      scope: ForumFriendFeedScope.footprints,
      page: 2,
    ),
  ];

  for (final policy in [ForumWebViewNavigationPolicy.preferNative]) {
    for (final entry in friendCases) {
      testWidgets(
        'friend callback opens ${entry.scope} page ${entry.page} natively with $policy',
        (tester) async {
          final driver = FWVFakeForumWebViewDriver();
          final feed = FriendFeedFixture(autoComplete: true);
          await tester.pumpWidget(
            fwvBuildTestApp(
              driver: driver,
              navigationPolicy: policy,
              friendFeed: feed,
            ),
          );
          await tester.pumpAndSettle();

          final decision = await driver.dispatchNavigationRequest(entry.url);
          await tester.pumpAndSettle();

          expect(decision, ForumWebViewNavigationDecision.prevent);
          final page = tester.widget<MyFriendsPage>(find.byType(MyFriendsPage));
          expect(page.initialScope, entry.scope);
          expect(page.initialPage, entry.page);
          final query = feed.requests.single.query;
          expect(query.accountUserId, '101');
          expect(query.scope, entry.scope);
          expect(query.page, entry.page);
          expect(driver.loadedUris, hasLength(1));
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  for (final purpose in [
    ForumWebViewHostPurpose.selfProfile,
    ForumWebViewHostPurpose.postEditFallback,
  ]) {
    testWidgets('friend callback respects $purpose browser purpose', (
      tester,
    ) async {
      final driver = FWVFakeForumWebViewDriver();
      final feed = FriendFeedFixture(autoComplete: true);
      await tester.pumpWidget(
        fwvBuildTestApp(driver: driver, friendFeed: feed, hostPurpose: purpose),
      );
      await tester.pumpAndSettle();

      final decision = await driver.dispatchNavigationRequest(
        'home.php?mod=space&do=friend&mobile=2',
      );
      await tester.pumpAndSettle();

      expect(decision, ForumWebViewNavigationDecision.navigate);
      expect(find.byType(MyFriendsPage, skipOffstage: false), findsNothing);
      expect(find.byType(ForumWebViewPage), findsOneWidget);
      expect(feed.requests, isEmpty);
      expect(driver.loadedUris, hasLength(1));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('duplicate friend callbacks push only one native route', (
    tester,
  ) async {
    final driver = FWVFakeForumWebViewDriver();
    final feed = FriendFeedFixture(autoComplete: true);
    await tester.pumpWidget(
      fwvBuildTestApp(
        driver: driver,
        friendFeed: feed,
        navigationPolicy: ForumWebViewNavigationPolicy.preferNative,
      ),
    );
    await tester.pumpAndSettle();
    const url = 'home.php?mod=space&do=friend&mobile=2';

    final decisions = await Future.wait([
      driver.dispatchNavigationRequest(url),
      driver.dispatchNavigationRequest(url),
    ]);
    await tester.pumpAndSettle();

    expect(decisions, everyElement(ForumWebViewNavigationDecision.prevent));
    expect(find.byType(MyFriendsPage), findsOneWidget);
    expect(feed.requests, hasLength(1));
    Navigator.of(tester.element(find.byType(MyFriendsPage))).pop();
    await tester.pumpAndSettle();
    expect(find.byType(MyFriendsPage, skipOffstage: false), findsNothing);
    expect(find.byType(ForumWebViewPage), findsOneWidget);
    expect(driver.loadedUris, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  for (final boundary in ['background', 'accountExpired']) {
    testWidgets('$boundary browser cannot open a friend feed route', (
      tester,
    ) async {
      final driver = FWVFakeForumWebViewDriver();
      final feed = FriendFeedFixture(autoComplete: true);
      var accountCurrent = true;
      await tester.pumpWidget(
        fwvBuildTestApp(
          driver: driver,
          friendFeed: feed,
          navigationPolicy: ForumWebViewNavigationPolicy.preferNative,
          isAccountCurrent: () => accountCurrent,
        ),
      );
      await tester.pumpAndSettle();
      if (boundary == 'background') {
        unawaited(
          Navigator.of(tester.element(find.byType(ForumWebViewPage)))
              .push<void>(
                MaterialPageRoute(
                  builder: (_) =>
                      const Scaffold(key: Key('friend-browser-cover')),
                ),
              ),
        );
        await tester.pumpAndSettle();
      } else {
        accountCurrent = false;
      }

      final decision = await driver.dispatchNavigationRequest(
        'home.php?mod=space&do=friend&mobile=2',
      );
      await tester.pumpAndSettle();

      expect(decision, ForumWebViewNavigationDecision.prevent);
      expect(find.byType(MyFriendsPage, skipOffstage: false), findsNothing);
      expect(feed.requests, isEmpty);
      if (boundary == 'background') {
        expect(find.byKey(const Key('friend-browser-cover')), findsOneWidget);
      }
      expect(driver.loadedUris, hasLength(1));
      expect(tester.takeException(), isNull);
    });
  }

  for (final query in [
    'uid=260328',
    'view=all',
    'view=online&type=group',
    'view=visitor&type=member',
    'page=0',
    'uid=101&uid=101',
  ]) {
    testWidgets('unsupported friend callback $query stays in WebView', (
      tester,
    ) async {
      final driver = FWVFakeForumWebViewDriver();
      final feed = FriendFeedFixture(autoComplete: true);
      await tester.pumpWidget(
        fwvBuildTestApp(
          driver: driver,
          friendFeed: feed,
          navigationPolicy: ForumWebViewNavigationPolicy.preferNative,
        ),
      );
      await tester.pumpAndSettle();

      final decision = await driver.dispatchNavigationRequest(
        'home.php?mod=space&do=friend&$query&mobile=2',
      );
      await tester.pumpAndSettle();

      expect(decision, ForumWebViewNavigationDecision.navigate);
      expect(find.byType(MyFriendsPage, skipOffstage: false), findsNothing);
      expect(find.byType(ForumWebViewPage), findsOneWidget);
      expect(feed.requests, isEmpty);
      expect(driver.loadedUris, hasLength(1));
      expect(tester.takeException(), isNull);
    });
  }

  for (final explicitUser in [false, true]) {
    testWidgets(
      'unverified friend callback explicitUser=$explicitUser is owner-safe',
      (tester) async {
        final driver = FWVFakeForumWebViewDriver();
        final feed = FriendFeedFixture(autoComplete: true);
        await tester.pumpWidget(
          fwvBuildTestApp(
            driver: driver,
            friendFeed: feed,
            profileOwner: null,
            navigationPolicy: ForumWebViewNavigationPolicy.preferNative,
          ),
        );
        await tester.pumpAndSettle();

        final decision = await driver.dispatchNavigationRequest(
          'home.php?mod=space&do=friend${explicitUser ? '&uid=101' : ''}&mobile=2',
        );
        await tester.pumpAndSettle();

        if (explicitUser) {
          expect(decision, ForumWebViewNavigationDecision.navigate);
          expect(find.byType(MyFriendsPage, skipOffstage: false), findsNothing);
        } else {
          expect(decision, ForumWebViewNavigationDecision.prevent);
          expect(find.byType(MyFriendsPage), findsOneWidget);
          final l10n = AppLocalizations.of(
            tester.element(find.byType(MyFriendsPage)),
          );
          expect(find.text(l10n.profileFriendsLoginRequired), findsOneWidget);
        }
        expect(feed.requests, isEmpty);
        expect(driver.loadedUris, hasLength(1));
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final policy in [ForumWebViewNavigationPolicy.preferNative]) {
    for (final type in UserThreadDirectoryType.values) {
      testWidgets(
        'ForumWebViewPage opens user $type directory natively with $policy',
        (tester) async {
          final driver = FWVFakeForumWebViewDriver();
          final directory = ThreadDirectoryFixture(autoComplete: true);
          final pageNumber = type == UserThreadDirectoryType.replies ? 3 : 1;
          final url = type == UserThreadDirectoryType.replies
              ? 'https://bbs.yamibo.com/home.php?mod=space&uid=260328&do=thread&type=reply&page=3&mobile=2'
              : 'https://bbs.yamibo.com/home.php?mod=space&uid=260328&do=thread&mobile=2';
          await tester.pumpWidget(
            fwvBuildTestApp(
              driver: driver,
              navigationPolicy: policy,
              threadDirectory: directory,
            ),
          );
          await tester.pumpAndSettle();

          final decision = await driver.dispatchNavigationRequest(url);
          await tester.pumpAndSettle();

          expect(decision, ForumWebViewNavigationDecision.prevent);
          final page = tester.widget<UserThreadPage>(
            find.byType(UserThreadPage),
          );
          expect(page.userId, '260328');
          expect(page.initialType, type);
          expect(page.initialPage, pageNumber);
          final request = directory.requests.single.query;
          expect(request.userId, '260328');
          expect(request.viewerUserId, '101');
          expect(request.type, type);
          expect(request.page, pageNumber);
          expect(driver.loadedUris, hasLength(1));
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  for (final purpose in [
    ForumWebViewHostPurpose.selfProfile,
    ForumWebViewHostPurpose.postEditFallback,
  ]) {
    testWidgets('directory callback respects $purpose browser purpose', (
      tester,
    ) async {
      final driver = FWVFakeForumWebViewDriver();
      final directory = ThreadDirectoryFixture(autoComplete: true);
      await tester.pumpWidget(
        fwvBuildTestApp(
          driver: driver,
          threadDirectory: directory,
          navigationPolicy: ForumWebViewNavigationPolicy.preferNative,
          hostPurpose: purpose,
        ),
      );
      await tester.pumpAndSettle();

      final decision = await driver.dispatchNavigationRequest(
        'https://bbs.yamibo.com/home.php?mod=space&uid=260328&do=thread&mobile=2',
      );
      await tester.pumpAndSettle();

      expect(decision, ForumWebViewNavigationDecision.navigate);
      expect(find.byType(UserThreadPage, skipOffstage: false), findsNothing);
      expect(find.byType(ForumWebViewPage), findsOneWidget);
      expect(directory.requests, isEmpty);
      expect(driver.loadedUris, hasLength(1));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('ForumWebViewPage self directory uses the same native page', (
    tester,
  ) async {
    final driver = FWVFakeForumWebViewDriver();
    final directory = ThreadDirectoryFixture(autoComplete: true);
    await tester.pumpWidget(
      fwvBuildTestApp(
        driver: driver,
        threadDirectory: directory,
        navigationPolicy: ForumWebViewNavigationPolicy.preferNative,
      ),
    );
    await tester.pumpAndSettle();

    final decision = await driver.dispatchNavigationRequest(
      'home.php?mod=space&uid=101&do=thread&view=me&type=reply&mobile=2',
    );
    await tester.pumpAndSettle();

    expect(decision, ForumWebViewNavigationDecision.prevent);
    final page = tester.widget<UserThreadPage>(find.byType(UserThreadPage));
    expect(page.userId, '101');
    expect(page.initialType, UserThreadDirectoryType.replies);
    expect(directory.requests.single.query.userId, '101');
    expect(driver.loadedUris, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('duplicate directory callbacks push only one native route', (
    tester,
  ) async {
    final driver = FWVFakeForumWebViewDriver();
    final directory = ThreadDirectoryFixture(autoComplete: true);
    await tester.pumpWidget(
      fwvBuildTestApp(
        driver: driver,
        threadDirectory: directory,
        navigationPolicy: ForumWebViewNavigationPolicy.preferNative,
      ),
    );
    await tester.pumpAndSettle();
    const url =
        'https://bbs.yamibo.com/home.php?mod=space&uid=260328&do=thread&mobile=2';

    final decisions = await Future.wait([
      driver.dispatchNavigationRequest(url),
      driver.dispatchNavigationRequest(url),
    ]);
    await tester.pumpAndSettle();

    expect(decisions, everyElement(ForumWebViewNavigationDecision.prevent));
    expect(find.byType(UserThreadPage), findsOneWidget);
    expect(directory.requests, hasLength(1));
    Navigator.of(tester.element(find.byType(UserThreadPage))).pop();
    await tester.pumpAndSettle();
    expect(find.byType(UserThreadPage, skipOffstage: false), findsNothing);
    expect(find.byType(ForumWebViewPage), findsOneWidget);
    expect(driver.loadedUris, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('background browser cannot open a user directory route', (
    tester,
  ) async {
    final driver = FWVFakeForumWebViewDriver();
    final directory = ThreadDirectoryFixture(autoComplete: true);
    await tester.pumpWidget(
      fwvBuildTestApp(
        driver: driver,
        threadDirectory: directory,
        navigationPolicy: ForumWebViewNavigationPolicy.preferNative,
      ),
    );
    await tester.pumpAndSettle();
    unawaited(
      Navigator.of(tester.element(find.byType(ForumWebViewPage))).push<void>(
        MaterialPageRoute(
          builder: (_) => const Scaffold(key: Key('browser-cover-route')),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final decision = await driver.dispatchNavigationRequest(
      'https://bbs.yamibo.com/home.php?mod=space&uid=260328&do=thread&mobile=2',
    );
    await tester.pumpAndSettle();

    expect(decision, ForumWebViewNavigationDecision.prevent);
    expect(find.byKey(const Key('browser-cover-route')), findsOneWidget);
    expect(find.byType(UserThreadPage, skipOffstage: false), findsNothing);
    expect(directory.requests, isEmpty);
    expect(driver.loadedUris, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('expired account browser cannot open a user directory route', (
    tester,
  ) async {
    final driver = FWVFakeForumWebViewDriver();
    final directory = ThreadDirectoryFixture(autoComplete: true);
    var accountCurrent = true;
    await tester.pumpWidget(
      fwvBuildTestApp(
        driver: driver,
        isAccountCurrent: () => accountCurrent,
        threadDirectory: directory,
        navigationPolicy: ForumWebViewNavigationPolicy.preferNative,
      ),
    );
    await tester.pumpAndSettle();
    accountCurrent = false;

    final decision = await driver.dispatchNavigationRequest(
      'https://bbs.yamibo.com/home.php?mod=space&uid=260328&do=thread&mobile=2',
    );
    await tester.pumpAndSettle();

    expect(decision, ForumWebViewNavigationDecision.prevent);
    expect(find.byType(UserThreadPage, skipOffstage: false), findsNothing);
    expect(directory.requests, isEmpty);
    expect(driver.loadedUris, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('self directory without view=me keeps its browser semantics', (
    tester,
  ) async {
    final driver = FWVFakeForumWebViewDriver();
    final directory = ThreadDirectoryFixture(autoComplete: true);
    await tester.pumpWidget(
      fwvBuildTestApp(
        driver: driver,
        threadDirectory: directory,
        navigationPolicy: ForumWebViewNavigationPolicy.preferNative,
      ),
    );
    await tester.pumpAndSettle();

    final decision = await driver.dispatchNavigationRequest(
      'https://bbs.yamibo.com/home.php?mod=space&uid=101&do=thread&mobile=2',
    );
    await tester.pumpAndSettle();

    expect(decision, ForumWebViewNavigationDecision.navigate);
    expect(find.byType(UserThreadPage, skipOffstage: false), findsNothing);
    expect(find.byType(ForumWebViewPage), findsOneWidget);
    expect(directory.requests, isEmpty);
    expect(tester.takeException(), isNull);
  });

  for (final query in [
    'type=postcomment',
    'type=unknown',
    'view=we',
    'view=all',
    'view=admin',
    'view=eccredit',
  ]) {
    testWidgets('unsupported user directory $query stays in WebView', (
      tester,
    ) async {
      final driver = FWVFakeForumWebViewDriver();
      final directory = ThreadDirectoryFixture(autoComplete: true);
      await tester.pumpWidget(
        fwvBuildTestApp(
          driver: driver,
          threadDirectory: directory,
          navigationPolicy: ForumWebViewNavigationPolicy.preferNative,
        ),
      );
      await tester.pumpAndSettle();

      final decision = await driver.dispatchNavigationRequest(
        'https://bbs.yamibo.com/home.php?mod=space&uid=260328&do=thread&$query&mobile=2',
      );
      await tester.pumpAndSettle();

      expect(decision, ForumWebViewNavigationDecision.navigate);
      expect(find.byType(UserThreadPage, skipOffstage: false), findsNothing);
      expect(find.byType(ForumWebViewPage), findsOneWidget);
      expect(directory.requests, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }
}
