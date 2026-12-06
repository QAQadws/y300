import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:y300/core/network/yamibo_forum_transport_providers.dart';
import 'package:yamibo_forum_client/yamibo_forum_client_contracts.dart';
import 'package:y300/features/profile/data/providers/profile_read_providers.dart';
import 'package:y300/features/profile/data/providers/blog_draft_providers.dart';
import 'package:y300/features/profile/presentation/profile_blog_page.dart';
import 'package:y300/features/auth/application/verified_session_owner.dart';
import 'package:y300/features/profile/presentation/blog/blog_comment_page.dart';
import 'package:y300/features/profile/presentation/blog/blog_action_page.dart';
import 'package:y300/features/profile/presentation/blog/blog_editor_page.dart';
import 'package:y300/features/profile/presentation/profile_user_link.dart';
import 'package:y300/features/profile/presentation/user_profile_page.dart';
import 'package:y300/shared/widgets/forum_cached_avatar.dart';
import 'package:y300/l10n/app_localizations.dart';

import '../../../test_support/localized_test_app.dart';
import '../test_support/blog_comment_fixture.dart';
import '../test_support/blog_draft_fixture.dart';
import '../test_support/blog_operation_fixture.dart';
import '../test_support/profile_repository_fixture.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final (source, avatar) in const [
    ('list', false),
    ('detail', true),
    ('comment', false),
  ]) {
    testWidgets(
      '$source ${avatar ? 'avatar' : 'name'} opens the source author and preserves the article on return',
      (tester) async {
        final profiles = ProfileRepositoryFixture();
        final directory = _FakeBlogDirectoryRepository();
        final details = _FakeBlogDetailRepository(commentAuthorId: '909');
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              blogAccountIdProvider.overrideWithValue('101'),
              verifiedSessionOwnerProvider.overrideWithValue((
                uid: '101',
                revision: 0,
              )),
              forumUserProfileRepositoryProvider.overrideWithValue(profiles),
              userBlogDirectoryRepositoryProvider.overrideWithValue(directory),
              userBlogDetailRepositoryProvider.overrideWithValue(details),
              forumImageRefererProvider.overrideWithValue(
                'https://example.test/',
              ),
            ],
            child: const LocalizedTestApp(home: ProfileBlogPage()),
          ),
        );
        await tester.pumpAndSettle();
        if (source != 'list') {
          await tester.tap(find.byKey(const Key('profile-blog-item-117558')));
          await tester.pumpAndSettle();
        }
        final author = source == 'comment' ? '909' : '257582';
        final target = avatar
            ? find
                  .descendant(
                    of: find.byWidgetPredicate(
                      (widget) =>
                          widget is ProfileUserLink && widget.userId == author,
                    ),
                    matching: find.byType(ForumCachedAvatar),
                  )
                  .first
            : find.byKey(
                Key(switch (source) {
                  'list' => 'blog-list-author-117558',
                  'detail' => 'blog-detail-author',
                  _ => 'blog-comment-author-646846',
                }),
              );
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        expect(profiles.queries, isEmpty);
        await tester.tap(target);
        await tester.pumpAndSettle();
        expect(find.byType(UserProfilePage), findsOneWidget);
        expect(profiles.queries.single.userId, author);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(directory.queries, hasLength(1));
        expect(details.queries, hasLength(source == 'list' ? 0 : 1));
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'publishing opens the verified article and defers the feed refresh',
    (tester) async {
      final directory = _FakeBlogDirectoryRepository();
      final details = _FakeBlogDetailRepository(title: 'Newly published');
      final operations = BlogOperationFixture(autoPrepare: true);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            blogAccountIdProvider.overrideWithValue('101'),
            blogDraftRepositoryProvider.overrideWithValue(
              MemoryBlogDraftRepository(),
            ),
            userBlogDirectoryRepositoryProvider.overrideWithValue(directory),
            userBlogDetailRepositoryProvider.overrideWithValue(details),
            userBlogOperationsProvider.overrideWithValue(operations),
            forumImageRefererProvider.overrideWithValue(
              'https://example.test/',
            ),
          ],
          child: const LocalizedTestApp(home: ProfileBlogPage()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('blog-write')));
      await tester.pumpAndSettle();
      expect(find.byType(BlogEditorPage), findsOneWidget);
      expect(
        operations.editorPreparations.single.target.action,
        UserBlogAction.create,
      );
      await tester.enterText(
        find.byKey(const Key('blog-editor-subject')),
        'Newly published',
      );
      tester
          .widget<QuillEditor>(find.byType(QuillEditor))
          .controller
          .replaceText(
            0,
            0,
            'New body',
            const TextSelection.collapsed(offset: 8),
          );
      await tester.pump();
      await tester.tap(find.byKey(const Key('blog-editor-submit')));
      await tester.pump();
      operations.saved();
      await tester.pumpAndSettle();
      final page = tester.widget<ProfileBlogDetailPage>(
        find.byType(ProfileBlogDetailPage),
      );
      expect(page.blogId, '12');
      expect(page.ownerUserId, '101');
      expect(page.initialTitle, 'Newly published');
      expect(details.queries.single.blogId, '12');
      expect(directory.queries, hasLength(1));
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(directory.queries, hasLength(2));
      expect(directory.policies.last, CacheLoadPolicy.networkFirst);
      expect(tester.takeException(), isNull);
    },
  );

  for (final fromDetail in [false, true]) {
    testWidgets(
      'editing from ${fromDetail ? 'detail' : 'list'} refreshes existing views after saving',
      (tester) async {
        final directory = _FakeBlogDirectoryRepository(
          blogActions: {UserBlogAction.edit},
        );
        final details = _FakeBlogDetailRepository(
          blogActions: {UserBlogAction.edit},
        );
        final operations = BlogOperationFixture(autoPrepare: true);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              blogAccountIdProvider.overrideWithValue('257582'),
              userBlogDirectoryRepositoryProvider.overrideWithValue(directory),
              userBlogDetailRepositoryProvider.overrideWithValue(details),
              userBlogOperationsProvider.overrideWithValue(operations),
              forumImageRefererProvider.overrideWithValue(
                'https://example.test/',
              ),
            ],
            child: const LocalizedTestApp(home: ProfileBlogPage()),
          ),
        );
        await tester.pumpAndSettle();
        final l10n = AppLocalizations.of(
          tester.element(find.byType(ProfileBlogPage)),
        );
        if (fromDetail) {
          await tester.tap(find.byKey(const Key('profile-blog-item-117558')));
          await tester.pumpAndSettle();
        }
        if (fromDetail) {
          await tester.longPress(find.byKey(const Key('blog-detail-card')));
        } else {
          await tester.tap(find.byKey(const Key('blog-list-actions-117558')));
        }
        await tester.pumpAndSettle();
        await tester.tap(find.text(l10n.profileBlogEdit));
        await tester.pumpAndSettle();
        expect(find.byType(BlogEditorPage), findsOneWidget);
        await tester.enterText(
          find.byKey(const Key('blog-editor-subject')),
          'Changed title',
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('blog-editor-submit')));
        await tester.pump();
        details.title = 'Changed title';
        operations.saved();
        await tester.pumpAndSettle();
        if (fromDetail) {
          expect(find.byType(ProfileBlogDetailPage), findsOneWidget);
          expect(details.queries, hasLength(2));
          expect(find.text('Changed title'), findsWidgets);
          await tester.tap(find.byType(BackButton));
          await tester.pumpAndSettle();
        }
        expect(find.byType(ProfileBlogPage), findsOneWidget);
        expect(directory.queries, hasLength(2));
        expect(
          operations.editorSubmissions.single.input.subject,
          'Changed title',
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  // A confirmed deletion changes route state differently from pinning.
  // Both entry routes also exercise an unconfirmed write.
  for (final (fromDetail, action, applied) in const [
    (false, UserBlogAction.delete, true),
    (true, UserBlogAction.delete, true),
    (false, UserBlogAction.pin, true),
    (true, UserBlogAction.unpin, true),
    (false, UserBlogAction.unpin, false),
    (true, UserBlogAction.pin, false),
  ]) {
    testWidgets(
      '$action from ${fromDetail ? 'detail' : 'list'} updates only when applied=$applied',
      (tester) async {
        final directory = _FakeBlogDirectoryRepository(blogActions: {action});
        final details = _FakeBlogDetailRepository(blogActions: {action});
        final operations = BlogOperationFixture(autoPrepare: true);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              blogAccountIdProvider.overrideWithValue('257582'),
              userBlogDirectoryRepositoryProvider.overrideWithValue(directory),
              userBlogDetailRepositoryProvider.overrideWithValue(details),
              userBlogOperationsProvider.overrideWithValue(operations),
              forumImageRefererProvider.overrideWithValue(
                'https://example.test/',
              ),
            ],
            child: const LocalizedTestApp(home: ProfileBlogPage()),
          ),
        );
        await tester.pumpAndSettle();
        final l10n = AppLocalizations.of(
          tester.element(find.byType(ProfileBlogPage)),
        );
        if (fromDetail) {
          await tester.tap(find.byKey(const Key('profile-blog-item-117558')));
          await tester.pumpAndSettle();
        }
        if (fromDetail) {
          await tester.longPress(find.byKey(const Key('blog-detail-card')));
        } else {
          await tester.tap(find.byKey(const Key('blog-list-actions-117558')));
        }
        await tester.pumpAndSettle();
        for (final other in blogManagementActions.where(
          (other) => other != action,
        )) {
          expect(find.text(blogActionLabel(l10n, other)), findsNothing);
        }
        await tester.tap(find.text(blogActionLabel(l10n, action)));
        await tester.pumpAndSettle();
        expect(find.byType(BlogActionPage), findsOneWidget);
        expect(operations.preparations.single.target.blogId, '117558');
        expect(operations.preparations.single.target.ownerUserId, '257582');
        expect(operations.submissions, isEmpty);
        await tester.tap(find.byKey(const Key('blog-action-submit')));
        await tester.pump();
        expect(directory.queries, hasLength(1));
        expect(details.queries, hasLength(fromDetail ? 1 : 0));
        if (applied) {
          directory.removed = action == UserBlogAction.delete;
          operations.applied();
        } else {
          operations.submissions.last.result.complete(
            const DataCommandOutcomeUnknown(blogActionWriteFailure),
          );
        }
        await tester.pumpAndSettle();
        if (!applied) {
          expect(find.byType(BlogActionPage), findsOneWidget);
          expect(find.byKey(const Key('blog-action-retry')), findsNothing);
          await tester.tap(find.byType(BackButton));
          await tester.pumpAndSettle();
        }
        if (fromDetail && !(applied && action == UserBlogAction.delete)) {
          expect(find.byType(ProfileBlogDetailPage), findsOneWidget);
          expect(details.queries, hasLength(applied ? 2 : 1));
          await tester.tap(find.byType(BackButton));
          await tester.pumpAndSettle();
        }
        expect(find.byType(ProfileBlogPage), findsOneWidget);
        expect(directory.queries, hasLength(applied ? 2 : 1));
        if (applied) {
          expect(directory.policies.last, CacheLoadPolicy.networkFirst);
        }
        if (applied && action == UserBlogAction.delete) {
          expect(
            find.byKey(const Key('profile-blog-item-117558')),
            findsNothing,
          );
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final action in UserBlogCommentAction.values) {
    for (final applied in [true, false]) {
      testWidgets('$action refreshes comment data only when applied=$applied', (
        tester,
      ) async {
        final details = _FakeBlogDetailRepository(commentActions: {action});
        final comments = BlogCommentFixture(autoPrepare: true);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              blogAccountIdProvider.overrideWithValue('101'),
              userBlogDetailRepositoryProvider.overrideWithValue(details),
              userBlogCommentServiceProvider.overrideWithValue(comments),
              forumImageRefererProvider.overrideWithValue(
                'https://bbs.yamibo.com/',
              ),
            ],
            child: const LocalizedTestApp(
              home: ProfileBlogDetailPage(ownerUserId: '202', blogId: '11'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final l10n = AppLocalizations.of(
          tester.element(find.byType(ProfileBlogDetailPage)),
        );
        if (action == UserBlogCommentAction.add) {
          await tester.tap(find.byKey(const Key('blog-detail-reply')));
        } else {
          final menu = find.byKey(const Key('profile-blog-comment-646846'));
          await tester.scrollUntilVisible(
            menu,
            150,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.longPress(menu);
          await tester.pumpAndSettle();
          for (final other in UserBlogCommentAction.values) {
            if (other != action && other != UserBlogCommentAction.add) {
              expect(
                find.text(blogCommentActionLabel(l10n, other)),
                findsNothing,
              );
            }
          }
          await tester.tap(find.text(blogCommentActionLabel(l10n, action)));
        }
        await tester.pumpAndSettle();
        expect(find.byType(BlogCommentPage), findsOneWidget);
        expect(
          comments.preparations.single.target,
          UserBlogCommentTarget(
            actorUserId: '101',
            ownerUserId: '202',
            blogId: '11',
            action: action,
            commentId: action == UserBlogCommentAction.add ? null : '646846',
          ),
        );
        if (action != UserBlogCommentAction.delete) {
          final editor = tester.widget<QuillEditor>(
            find.byKey(const Key('blog-comment-input')),
          );
          editor.controller.replaceText(
            0,
            editor.controller.document.length - 1,
            '实际输入内容',
            const TextSelection.collapsed(offset: 6),
          );
        }
        await tester.pump();
        await tester.tap(find.byKey(const Key('blog-comment-submit')));
        await tester.pump();
        expect(details.queries, hasLength(1));
        if (applied) {
          comments.applied();
          await tester.pumpAndSettle();
          expect(details.queries, hasLength(2));
          expect(details.policies.last, CacheLoadPolicy.networkFirst);
          expect(
            details.queries.last.lastCommentPage,
            action == UserBlogCommentAction.add ||
                action == UserBlogCommentAction.reply,
          );
        } else {
          comments.submissions.single.result.complete(
            const DataCommandOutcomeUnknown(blogCommentWriteFailure),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byType(BackButton));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('blog-comment-leave')));
          await tester.pumpAndSettle();
          expect(details.queries, hasLength(1));
          // An inconclusive write leaves the article untouched, but the
          // user must still be able to check it by pulling a short page.
          await tester.drag(
            find.byKey(const Key('profile-blog-detail')),
            const Offset(0, 400),
          );
          await tester.pumpAndSettle();
          expect(details.queries, hasLength(2));
          expect(details.policies.last, CacheLoadPolicy.networkFirst);
        }
        expect(find.byType(BlogCommentPage), findsNothing);
        expect(find.byType(ProfileBlogDetailPage), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('tabs remain usable while the first request is pending', (
    tester,
  ) async {
    final gate = Completer<void>();
    final repository = _FakeBlogDirectoryRepository(gate: gate);
    await _pumpBlogPage(
      tester,
      directoryRepository: repository,
      detailRepository: _FakeBlogDetailRepository(),
      settle: false,
    );
    await tester.pump();
    expect(find.byKey(const Key('profile-blog-view-tabs')), findsOneWidget);
    await tester.tap(find.text('我的日志'));
    await tester.pump();
    expect(repository.queries.map((q) => q.scope), [
      UserBlogFeedScope.public,
      UserBlogFeedScope.self,
    ]);
    expect(repository.cancellations.first!.isCancelled, isTrue);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('一种体验'), findsNothing);
    expect(find.text('还没有相关的日志'), findsOneWidget);
  });

  testWidgets('swiping selects lazy feeds and retains the public sort', (
    tester,
  ) async {
    final repository = _FakeBlogDirectoryRepository();
    await _pumpBlogPage(
      tester,
      directoryRepository: repository,
      detailRepository: _FakeBlogDetailRepository(),
    );
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ProfileBlogPage)),
    );
    expect(repository.queries.map((query) => query.scope), [
      UserBlogFeedScope.public,
    ]);

    await tester.tap(find.text(l10n.profileBlogRecommendedShort));
    await tester.pumpAndSettle();
    final publicRefresh = tester
        .widget<RefreshIndicator>(find.byType(RefreshIndicator).hitTestable())
        .onRefresh;
    await _swipeToScope(tester, UserBlogFeedScope.self);
    expect(_blogTabs(tester).controller!.index, UserBlogFeedScope.self.index);
    expect(repository.queries.last.scope, UserBlogFeedScope.self);
    expect(repository.queries.last.order, isNull);
    expect(
      find.text(l10n.profileBlogRecommendedShort).hitTestable(),
      findsNothing,
    );
    expect(find.text(l10n.profileBlogEmpty).hitTestable(), findsOneWidget);
    await publicRefresh();
    await tester.pumpAndSettle();
    expect(repository.queries, hasLength(3));

    await _swipeToScope(tester, UserBlogFeedScope.friends);
    expect(
      _blogTabs(tester).controller!.index,
      UserBlogFeedScope.friends.index,
    );
    expect(repository.queries.map((query) => query.scope), [
      UserBlogFeedScope.public,
      UserBlogFeedScope.public,
      UserBlogFeedScope.self,
      UserBlogFeedScope.friends,
    ]);

    await _swipeToScope(tester, UserBlogFeedScope.public);
    expect(_blogTabs(tester).controller!.index, UserBlogFeedScope.public.index);
    expect(repository.queries, hasLength(4));
    expect(find.text('我们小区的公共交通极其不便利').hitTestable(), findsOneWidget);
    await tester.tap(find.text(l10n.profileBlogLatestShort));
    await tester.pumpAndSettle();
    expect(repository.queries.last.order, UserBlogOrder.latest);
    expect(tester.takeException(), isNull);
  });

  testWidgets('swiping cancels a pending feed and ignores its late result', (
    tester,
  ) async {
    final publicGate = Completer<void>();
    final repository = _FakeBlogDirectoryRepository(
      scopeGates: {UserBlogFeedScope.public: publicGate},
    );
    await _pumpBlogPage(
      tester,
      directoryRepository: repository,
      detailRepository: _FakeBlogDetailRepository(),
      settle: false,
    );
    await tester.pump();
    expect(repository.queries.map((query) => query.scope), [
      UserBlogFeedScope.public,
    ]);

    await _swipeToScope(tester, UserBlogFeedScope.self);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ProfileBlogPage)),
    );
    expect(repository.queries.map((query) => query.scope), [
      UserBlogFeedScope.public,
      UserBlogFeedScope.self,
    ]);
    expect(repository.cancellations.first!.isCancelled, isTrue);
    expect(find.text(l10n.profileBlogEmpty).hitTestable(), findsOneWidget);

    publicGate.complete();
    await tester.pumpAndSettle();
    expect(_blogTabs(tester).controller!.index, UserBlogFeedScope.self.index);
    expect(find.text('一种体验').hitTestable(), findsNothing);
    expect(find.text(l10n.profileBlogEmpty).hitTestable(), findsOneWidget);
    expect(repository.queries, hasLength(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('an author feed keeps its fixed scope when dragged sideways', (
    tester,
  ) async {
    final repository = _FakeBlogDirectoryRepository();
    await _pumpBlogPage(
      tester,
      directoryRepository: repository,
      detailRepository: _FakeBlogDetailRepository(),
      page: const ProfileBlogPage(ownerUserId: '909'),
    );
    expect(find.byKey(const Key('profile-blog-view-tabs')), findsNothing);
    expect(find.byType(TabBarView), findsNothing);
    expect(repository.queries.single.scope, UserBlogFeedScope.self);
    expect(repository.queries.single.ownerUserId, '909');

    await tester.drag(find.byType(ProfileBlogPage), const Offset(600, 0));
    await tester.pumpAndSettle();
    expect(repository.queries, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('returning from a pending article cancels its read', (
    tester,
  ) async {
    final gate = Completer<void>();
    final details = _FakeBlogDetailRepository(gate: gate);
    await _pumpBlogPage(
      tester,
      directoryRepository: _FakeBlogDirectoryRepository(),
      detailRepository: details,
    );
    await tester.tap(find.text('一种体验'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.byType(ProfileBlogDetailPage), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(ProfileBlogDetailPage),
        matching: find.text('一种体验'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(details.cancellations.single!.isCancelled, isTrue);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.byType(ProfileBlogDetailPage), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('swiping restores an independent scroll offset for each feed', (
    tester,
  ) async {
    final repository = _FakeBlogDirectoryRepository(
      longList: true,
      longListScopes: {UserBlogFeedScope.public, UserBlogFeedScope.self},
    );
    await _pumpBlogPage(
      tester,
      directoryRepository: repository,
      detailRepository: _FakeBlogDetailRepository(),
    );
    final list = find.byKey(const Key('profile-blog-list')).hitTestable();
    await tester.drag(list, const Offset(0, -650));
    await tester.pumpAndSettle();
    double offset() => tester
        .state<ScrollableState>(
          find
              .descendant(of: list, matching: find.byType(Scrollable))
              .hitTestable(),
        )
        .position
        .pixels;
    final before = offset();
    expect(before, greaterThan(400));
    await _swipeToScope(tester, UserBlogFeedScope.self);
    expect(offset(), 0);
    await tester.drag(list, const Offset(0, -950));
    await tester.pumpAndSettle();
    final selfOffset = offset();
    expect(selfOffset, greaterThan(before + 100));

    await _swipeToScope(tester, UserBlogFeedScope.public);
    expect(offset(), closeTo(before, 1));
    await _swipeToScope(tester, UserBlogFeedScope.self);
    expect(offset(), closeTo(selfOffset, 1));
    expect(repository.queries, hasLength(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'two routes with the same feed use separate controller instances',
    (tester) async {
      final repository = _FakeBlogDirectoryRepository();
      await _pumpBlogPage(
        tester,
        directoryRepository: repository,
        detailRepository: _FakeBlogDetailRepository(),
      );
      final context = tester.element(find.text('随便看看'));
      unawaited(
        Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const ProfileBlogPage()),
        ),
      );
      await tester.pumpAndSettle();
      expect(repository.queries, hasLength(2));
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester
          .widget<RefreshIndicator>(find.byType(RefreshIndicator))
          .onRefresh();
      await tester.pumpAndSettle();
      expect(repository.queries, hasLength(3));
      expect(find.text('一种体验'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('ProfileBlogPage switches structured queries and opens detail', (
    tester,
  ) async {
    final directoryRepository = _FakeBlogDirectoryRepository();
    final detailRepository = _FakeBlogDetailRepository();
    await _pumpBlogPage(
      tester,
      directoryRepository: directoryRepository,
      detailRepository: detailRepository,
    );
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ProfileBlogPage)),
    );

    expect(find.byKey(const Key('profile-blog-list')), findsOneWidget);
    expect(find.byKey(const Key('profile-blog-view-tabs')), findsOneWidget);
    expect(find.text('随便看看'), findsOneWidget);
    expect(find.text(l10n.profileBlogLatestShort), findsOneWidget);
    expect(find.text('一种体验'), findsOneWidget);

    await tester.tap(find.text(l10n.profileBlogRecommendedShort));
    await tester.pumpAndSettle();

    expect(directoryRepository.queries.last.order, UserBlogOrder.recommended);
    expect(find.text('我们小区的公共交通极其不便利'), findsOneWidget);

    await tester.tap(find.text('我的日志'));
    await tester.pumpAndSettle();

    expect(directoryRepository.queries.last.scope, UserBlogFeedScope.self);
    expect(directoryRepository.queries.last.order, isNull);
    expect(find.text('还没有相关的日志'), findsOneWidget);

    await tester.tap(find.text('随便看看'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.profileBlogRecommendedShort));
    await tester.pumpAndSettle();
    await tester.tap(find.text('我们小区的公共交通极其不便利'));
    await tester.pumpAndSettle();

    expect(detailRepository.queries.single.ownerUserId, '257582');
    expect(detailRepository.queries.single.blogId, '117548');
    expect(find.byKey(const Key('profile-blog-detail')), findsOneWidget);
    expect(find.text('2026-6-18 00:25'), findsOneWidget);
    final views = find.byKey(const Key('blog-detail-views'));
    final comments = find.byKey(const Key('blog-detail-comment-count'));
    expect(
      find.descendant(
        of: views,
        matching: find.byIcon(Icons.visibility_outlined),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: views, matching: find.text('39')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: comments,
        matching: find.byIcon(Icons.forum_outlined),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: comments, matching: find.text('1')),
      findsOneWidget,
    );
    expect(find.text(l10n.profileBlogViews(39)), findsNothing);
    expect(find.text(l10n.profileBlogCommentCount(1)), findsNothing);
    expect(find.text('hsyhlj'), findsOneWidget);
    expect(_richTextContaining('一直对着电脑屏幕'), findsOneWidget);
    expect(find.text(l10n.profileBlogComments), findsOneWidget);
    expect(_richTextContaining('探险的感觉'), findsOneWidget);
  });

  testWidgets(
    'an empty article keeps zero-count badges and AppBar reply without comment placeholders or web action',
    (tester) async {
      final details = _FakeBlogDetailRepository(
        emptyComments: true,
        viewCount: 0,
        commentCount: 0,
      );
      final comments = BlogCommentFixture(autoPrepare: true);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            blogAccountIdProvider.overrideWithValue('101'),
            userBlogDetailRepositoryProvider.overrideWithValue(details),
            userBlogCommentServiceProvider.overrideWithValue(comments),
            forumImageRefererProvider.overrideWithValue(
              'https://bbs.yamibo.com/',
            ),
          ],
          child: const LocalizedTestApp(
            home: ProfileBlogDetailPage(ownerUserId: '202', blogId: '11'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(
        tester.element(find.byType(ProfileBlogDetailPage)),
      );
      expect(find.text(l10n.profileBlogComments), findsNothing);
      expect(find.text(l10n.profileBlogCommentsEmpty), findsNothing);
      expect(
        find.byKey(const Key('profile-blog-comments-heading')),
        findsNothing,
      );
      for (final key in ['blog-detail-views', 'blog-detail-comment-count']) {
        expect(
          find.descendant(of: find.byKey(Key(key)), matching: find.text('0')),
          findsOneWidget,
        );
      }
      expect(find.byKey(const Key('blog-detail-open-web')), findsNothing);
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byIcon(Icons.open_in_browser),
        ),
        findsNothing,
      );
      expect(_richTextContaining('一直对着电脑屏幕'), findsOneWidget);
      await tester.tap(find.byKey(const Key('blog-detail-reply')));
      await tester.pumpAndSettle();
      expect(find.byType(BlogCommentPage), findsOneWidget);
      expect(
        comments.preparations.single.target,
        const UserBlogCommentTarget(
          actorUserId: '101',
          ownerUserId: '202',
          blogId: '11',
          action: UserBlogCommentAction.add,
        ),
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final missing in [
    'values',
    'unknown capabilities',
    'unsupported capabilities',
  ]) {
    testWidgets('detail hides statistics with $missing', (tester) async {
      final supported = UserBlogDetailCapability.values.where(
        (capability) =>
            capability != UserBlogDetailCapability.viewCount &&
            capability != UserBlogDetailCapability.commentCount,
      );
      final capabilities = switch (missing) {
        'unknown capabilities' => UserBlogDetailReadCapabilities(
          values: DataCapabilitySet<UserBlogDetailCapability>.from(
            supported: supported,
          ),
        ),
        'unsupported capabilities' => _detailCapabilities(supported: supported),
        _ => _detailCapabilities(),
      };
      await _pumpBlogPage(
        tester,
        directoryRepository: _FakeBlogDirectoryRepository(),
        detailRepository: _FakeBlogDetailRepository(
          capabilities: capabilities,
          viewCount: missing == 'values' ? null : 39,
          commentCount: missing == 'values' ? null : 1,
        ),
      );
      await tester.tap(find.byKey(const Key('profile-blog-item-117558')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('blog-detail-views')), findsNothing);
      expect(find.byKey(const Key('blog-detail-comment-count')), findsNothing);
      expect(find.text('2026-6-18 00:25'), findsOneWidget);
      expect(find.byKey(const Key('blog-detail-reply')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'pagination replaces each page and can return from the last page',
    (tester) async {
      final repository = _FakeBlogDirectoryRepository();
      await _pumpBlogPage(
        tester,
        directoryRepository: repository,
        detailRepository: _FakeBlogDetailRepository(),
      );
      final l10n = AppLocalizations.of(
        tester.element(find.byType(ProfileBlogPage)),
      );
      expect(find.byKey(const Key('profile-blog-pagination')), findsOneWidget);
      expect(find.text(l10n.commonPage(1)), findsOneWidget);
      expect(find.text(l10n.commonPreviousPage), findsOneWidget);
      expect(_paginationButton(tester, 'previous-page').onPressed, isNull);

      await tester.tap(find.byKey(const Key('profile-blog-next-page-button')));
      await tester.pumpAndSettle();

      expect(repository.queries.last.page, 2);
      expect(repository.queries.last.scope, UserBlogFeedScope.public);
      expect(repository.queries.last.order, UserBlogOrder.latest);
      expect(find.text('第二页日志'), findsOneWidget);
      expect(find.text('一种体验'), findsNothing);
      expect(find.text(l10n.commonPage(2)), findsOneWidget);
      expect(find.text(l10n.forumDisplayNoMore), findsOneWidget);
      expect(_paginationButton(tester, 'next-page').onPressed, isNull);
      expect(_paginationButton(tester, 'previous-page').onPressed, isNotNull);

      await tester.tap(
        find.byKey(const Key('profile-blog-previous-page-button')),
      );
      await tester.pumpAndSettle();
      expect(repository.queries.map((query) => query.page), [1, 2, 1]);
      expect(find.text('一种体验'), findsOneWidget);
      expect(find.text('第二页日志'), findsNothing);
      expect(find.text(l10n.commonPage(1)), findsOneWidget);
      expect(_paginationButton(tester, 'previous-page').onPressed, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  for (final unknownTotalPages in [false, true]) {
    testWidgets(
      'page picker navigates with ${unknownTotalPages ? 'unknown' : 'exact'} page counts',
      (tester) async {
        final repository = _FakeBlogDirectoryRepository(
          unknownTotalPages: unknownTotalPages,
        );
        await _pumpBlogPage(
          tester,
          directoryRepository: repository,
          detailRepository: _FakeBlogDetailRepository(),
        );

        await tester.tap(
          find.byKey(const Key('profile-blog-current-page-button')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('profile-blog-page-list')), findsOneWidget);
        expect(
          find.byKey(const Key('profile-blog-page-option-1')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('profile-blog-page-option-2')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('profile-blog-page-option-3')),
          findsNothing,
        );
        await tester.tap(find.byKey(const Key('profile-blog-page-option-2')));
        await tester.pumpAndSettle();
        expect(repository.queries.map((query) => query.page), [1, 2]);
        expect(find.text('第二页日志'), findsOneWidget);
        expect(find.text('一种体验'), findsNothing);

        await tester.tap(
          find.byKey(const Key('profile-blog-current-page-button')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('profile-blog-page-option-3')),
          findsNothing,
        );
        await tester.tap(find.byKey(const Key('profile-blog-page-option-1')));
        await tester.pumpAndSettle();
        expect(repository.queries.map((query) => query.page), [1, 2, 1]);
        expect(find.text('一种体验'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'pending page navigation keeps the displayed page and disables controls',
    (tester) async {
      final nextPageGate = Completer<void>();
      final repository = _FakeBlogDirectoryRepository(
        nextPageGate: nextPageGate,
      );
      await _pumpBlogPage(
        tester,
        directoryRepository: repository,
        detailRepository: _FakeBlogDetailRepository(),
      );
      final l10n = AppLocalizations.of(
        tester.element(find.byType(ProfileBlogPage)),
      );

      await tester.tap(find.byKey(const Key('profile-blog-next-page-button')));
      await tester.pump();
      expect(repository.queries.last.page, 2);
      expect(find.text('一种体验'), findsOneWidget);
      expect(find.text(l10n.commonPage(1)), findsOneWidget);
      expect(_paginationButton(tester, 'previous-page').onPressed, isNull);
      expect(_paginationButton(tester, 'current-page').onPressed, isNull);
      expect(_paginationButton(tester, 'next-page').onPressed, isNull);
      await tester.pump(const Duration(milliseconds: 180));
      expect(find.text(l10n.profileBlogLoadingPage), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('profile-blog-pagination')),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsNothing,
      );

      nextPageGate.complete();
      await tester.pumpAndSettle();
      expect(find.text('第二页日志'), findsOneWidget);
      expect(find.text(l10n.commonPage(2)), findsOneWidget);
      expect(_paginationButton(tester, 'previous-page').onPressed, isNotNull);
      expect(_paginationButton(tester, 'current-page').onPressed, isNotNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('page navigation failure retains its page and can be retried', (
    tester,
  ) async {
    final repository = _FakeBlogDirectoryRepository()..failedPages.add(2);
    await _pumpBlogPage(
      tester,
      directoryRepository: repository,
      detailRepository: _FakeBlogDetailRepository(),
    );
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ProfileBlogPage)),
    );

    await tester.tap(find.byKey(const Key('profile-blog-next-page-button')));
    await tester.pumpAndSettle();
    expect(find.text('一种体验'), findsOneWidget);
    expect(find.text('第二页日志'), findsNothing);
    expect(find.text(l10n.commonPage(1)), findsOneWidget);
    expect(_paginationButton(tester, 'previous-page').onPressed, isNull);
    expect(_paginationButton(tester, 'next-page').onPressed, isNotNull);
    expect(find.text(l10n.commonNextPage), findsOneWidget);
    expect(
      find.byKey(const Key('profile-blog-retry-page-button')),
      findsOneWidget,
    );
    expect(find.text(l10n.profileBlogRetryPage(2)), findsOneWidget);

    repository.failedPages.clear();
    await tester.tap(find.byKey(const Key('profile-blog-retry-page-button')));
    await tester.pumpAndSettle();
    expect(repository.queries.map((query) => query.page), [1, 2, 2]);
    expect(find.text('第二页日志'), findsOneWidget);
    expect(find.text(l10n.commonPage(2)), findsOneWidget);
    expect(find.text('一种体验'), findsNothing);
    expect(
      find.byKey(const Key('profile-blog-retry-page-button')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'failed previous page keeps next-page semantics and retries via dedicated button',
    (tester) async {
      final repository = _FakeBlogDirectoryRepository();
      await _pumpBlogPage(
        tester,
        directoryRepository: repository,
        detailRepository: _FakeBlogDetailRepository(),
      );
      final l10n = AppLocalizations.of(
        tester.element(find.byType(ProfileBlogPage)),
      );

      await tester.tap(find.byKey(const Key('profile-blog-next-page-button')));
      await tester.pumpAndSettle();
      expect(find.text(l10n.commonPage(2)), findsOneWidget);

      repository.failedPages.add(1);
      await tester.tap(
        find.byKey(const Key('profile-blog-previous-page-button')),
      );
      await tester.pumpAndSettle();

      expect(find.text(l10n.commonPage(2)), findsOneWidget);
      expect(_paginationButton(tester, 'next-page').onPressed, isNull);
      expect(find.text(l10n.forumDisplayNoMore), findsOneWidget);
      expect(
        find.byKey(const Key('profile-blog-retry-page-button')),
        findsOneWidget,
      );
      expect(find.text(l10n.profileBlogRetryPage(1)), findsOneWidget);

      repository.failedPages.clear();
      await tester.tap(find.byKey(const Key('profile-blog-retry-page-button')));
      await tester.pumpAndSettle();
      expect(repository.queries.map((query) => query.page), [1, 2, 1, 1]);
      expect(find.text(l10n.commonPage(1)), findsOneWidget);
      expect(find.text('一种体验'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('previous and next pages smoothly return long lists to the top', (
    tester,
  ) async {
    final nextPageGate = Completer<void>();
    final repository = _FakeBlogDirectoryRepository(
      longList: true,
      longListPages: const {1, 2},
      nextPageGate: nextPageGate,
    );
    await _pumpBlogPage(
      tester,
      directoryRepository: repository,
      detailRepository: _FakeBlogDetailRepository(),
    );
    final list = find.byKey(const Key('profile-blog-list'));
    final scrollable = find.descendant(
      of: list,
      matching: find.byType(Scrollable),
    );
    for (final direction in ['next', 'previous']) {
      final button = find.byKey(Key('profile-blog-$direction-page-button'));
      await tester.scrollUntilVisible(button, 500, scrollable: scrollable);
      await tester.pumpAndSettle();
      final oldOffset = tester
          .state<ScrollableState>(scrollable)
          .position
          .pixels;
      expect(oldOffset, greaterThan(400));
      await tester.tap(button);
      if (direction == 'next') {
        await tester.pump();
        expect(
          tester.state<ScrollableState>(scrollable).position.pixels,
          oldOffset,
        );
        nextPageGate.complete();
      }
      await tester.pump();
      await tester.pump();
      final animationStart = tester
          .state<ScrollableState>(scrollable)
          .position
          .pixels;
      expect(animationStart, greaterThan(0));
      await tester.pump(const Duration(milliseconds: 55));
      expect(
        tester.state<ScrollableState>(scrollable).position.pixels,
        allOf(greaterThan(0), lessThan(animationStart)),
      );
      await tester.pumpAndSettle();
      expect(tester.state<ScrollableState>(scrollable).position.pixels, 0);
    }
    expect(find.text('Entry 0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'switching blog scopes retires an in-progress pagination return',
    (tester) async {
      final repository = _FakeBlogDirectoryRepository(
        longList: true,
        longListPages: const {1, 2},
      );
      await _pumpBlogPage(
        tester,
        directoryRepository: repository,
        detailRepository: _FakeBlogDetailRepository(),
      );
      final l10n = AppLocalizations.of(
        tester.element(find.byType(ProfileBlogPage)),
      );
      final scrollable = find
          .descendant(
            of: find.byKey(const Key('profile-blog-list')).hitTestable(),
            matching: find.byType(Scrollable),
          )
          .hitTestable();
      double offset() =>
          tester.state<ScrollableState>(scrollable).position.pixels;
      final next = find.byKey(const Key('profile-blog-next-page-button'));
      await tester.scrollUntilVisible(next, 500, scrollable: scrollable);
      await tester.pumpAndSettle();
      await tester.tap(next);
      await tester.pump();
      await tester.pump();
      final animationStart = offset();
      await tester.pump(const Duration(milliseconds: 55));
      final interruptedOffset = offset();
      expect(
        interruptedOffset,
        allOf(greaterThan(0), lessThan(animationStart)),
      );

      await tester.tap(find.text(l10n.profileBlogFriends));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(repository.queries.last.scope, UserBlogFeedScope.friends);
      await tester.tap(find.text(l10n.profileBlogExplore));
      await tester.pumpAndSettle();
      expect(offset(), closeTo(interruptedOffset, 0.5));
      await tester.pump(const Duration(milliseconds: 300));
      expect(offset(), closeTo(interruptedOffset, 0.5));
      expect(repository.queries, hasLength(3));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('failed page navigation preserves a scrolled blog list', (
    tester,
  ) async {
    final repository = _FakeBlogDirectoryRepository(longList: true)
      ..failedPages.add(2);
    await _pumpBlogPage(
      tester,
      directoryRepository: repository,
      detailRepository: _FakeBlogDetailRepository(),
    );
    final scrollable = find.descendant(
      of: find.byKey(const Key('profile-blog-list')),
      matching: find.byType(Scrollable),
    );
    final next = find.byKey(const Key('profile-blog-next-page-button'));
    await tester.scrollUntilVisible(next, 500, scrollable: scrollable);
    await tester.pumpAndSettle();
    final oldOffset = tester.state<ScrollableState>(scrollable).position.pixels;
    final tail = find.byKey(const Key('profile-blog-item-30'));
    final tailPosition = tester.getTopLeft(tail);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(
      tester.state<ScrollableState>(scrollable).position.pixels,
      closeTo(oldOffset, 0.5),
    );
    expect(tester.getTopLeft(tail), tailPosition);
    expect(repository.queries.last.page, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('capabilities hide optional list and detail fields', (
    tester,
  ) async {
    final directoryCapabilities = _directoryCapabilities(
      supported: const <UserBlogDirectoryCapability>[
        UserBlogDirectoryCapability.stableFeedIdentity,
        UserBlogDirectoryCapability.orderedEntries,
        UserBlogDirectoryCapability.stableBlogIdentity,
        UserBlogDirectoryCapability.stableOwnerIdentity,
        UserBlogDirectoryCapability.title,
      ],
    );
    final detailCapabilities = _detailCapabilities(
      supported: const <UserBlogDetailCapability>[
        UserBlogDetailCapability.stableBlogIdentity,
        UserBlogDetailCapability.stableOwnerIdentity,
        UserBlogDetailCapability.title,
        UserBlogDetailCapability.bodyMarkup,
      ],
    );
    await _pumpBlogPage(
      tester,
      directoryRepository: _FakeBlogDirectoryRepository(
        capabilities: directoryCapabilities,
      ),
      detailRepository: _FakeBlogDetailRepository(
        capabilities: detailCapabilities,
      ),
    );

    expect(find.text('一种体验'), findsOneWidget);
    expect(find.text('抉择'), findsNothing);
    expect(find.text('2026-6-21 13:06'), findsNothing);
    expect(find.textContaining('作为女生'), findsNothing);

    await tester.tap(find.text('一种体验'));
    await tester.pumpAndSettle();

    final l10n = AppLocalizations.of(
      tester.element(find.byType(ProfileBlogDetailPage)),
    );
    expect(find.byKey(const Key('blog-detail-views')), findsNothing);
    expect(find.byKey(const Key('blog-detail-comment-count')), findsNothing);
    expect(find.text(l10n.profileBlogComments), findsNothing);
    expect(find.byKey(const Key('blog-detail-reply')), findsNothing);
    expect(find.byKey(const Key('profile-blog-comment-button')), findsNothing);
  });

  testWidgets('refresh failure retains existing directory content', (
    tester,
  ) async {
    final repository = _FakeBlogDirectoryRepository(failAfterSuccess: true);
    await _pumpBlogPage(
      tester,
      directoryRepository: repository,
      detailRepository: _FakeBlogDetailRepository(),
    );
    final row = find.byKey(const Key('profile-blog-item-117558'));
    final position = tester.getTopLeft(row);
    await tester
        .widget<RefreshIndicator>(find.byType(RefreshIndicator))
        .onRefresh();
    await tester.pumpAndSettle();

    expect(find.text('一种体验'), findsOneWidget);
    expect(find.textContaining('网络连接失败'), findsOneWidget);
    expect(tester.getTopLeft(row), position);
    expect(repository.policies, <CacheLoadPolicy>[
      CacheLoadPolicy.cacheFirst,
      CacheLoadPolicy.networkFirst,
    ]);
  });

  testWidgets('article opens with its title and retries comments in place', (
    tester,
  ) async {
    final gate = Completer<void>();
    final details = _FakeBlogDetailRepository(gate: gate, pagedComments: true)
      ..failedCommentPages.add(2);
    await _pumpBlogPage(
      tester,
      directoryRepository: _FakeBlogDirectoryRepository(),
      detailRepository: details,
    );
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ProfileBlogPage)),
    );
    await tester.tap(find.byKey(const Key('profile-blog-item-117558')));
    await tester.pumpAndSettle();
    expect(find.byType(ProfileBlogDetailPage), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('一种体验'), findsWidgets);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text(l10n.profileBlogLoadingBody), findsOneWidget);

    gate.complete();
    await tester.pumpAndSettle();
    final more = find.text(l10n.profileBlogMoreComments);
    await tester.ensureVisible(more);
    await tester.pumpAndSettle();
    final comment = find.byKey(const Key('profile-blog-comment-646846'));
    final position = tester.getTopLeft(comment);
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(comment), position);

    details.failedCommentPages.clear();
    await tester.tap(find.byKey(const Key('profile-blog-comments-retry')));
    await tester.pumpAndSettle();
    expect(details.queries.map((query) => query.page), [1, 2, 2]);
    expect(
      find.byKey(const Key('profile-blog-comment-646847')),
      findsOneWidget,
    );
    expect(tester.getTopLeft(comment), position);
  });

  testWidgets('initial failure shows retry and then loads content', (
    tester,
  ) async {
    final repository = _FakeBlogDirectoryRepository(failFirst: true);
    await _pumpBlogPage(
      tester,
      directoryRepository: repository,
      detailRepository: _FakeBlogDetailRepository(),
      settle: false,
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('网络连接失败'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);

    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();

    expect(find.text('一种体验'), findsOneWidget);
  });

  testWidgets('ProfileBlogPage localizes chrome and preserves server titles', (
    tester,
  ) async {
    await _pumpBlogPage(
      tester,
      directoryRepository: _FakeBlogDirectoryRepository(),
      detailRepository: _FakeBlogDetailRepository(),
      locale: const Locale('zh', 'TW'),
    );
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ProfileBlogPage)),
    );

    expect(find.text('隨便看看'), findsOneWidget);
    expect(find.text(l10n.profileBlogLatestShort), findsOneWidget);
    expect(find.text('一种体验'), findsOneWidget);
  });

  testWidgets('blog layout remains usable at 300dp with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(300, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          blogAccountIdProvider.overrideWithValue('101'),
          userBlogDirectoryRepositoryProvider.overrideWithValue(
            _FakeBlogDirectoryRepository(),
          ),
          userBlogDetailRepositoryProvider.overrideWithValue(
            _FakeBlogDetailRepository(),
          ),
          forumImageRefererProvider.overrideWithValue(
            'https://bbs.yamibo.com/',
          ),
        ],
        child: const MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(1.5)),
          child: LocalizedTestApp(home: ProfileBlogPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('profile-blog-list')), findsOneWidget);
  });
}

Future<void> _pumpBlogPage(
  WidgetTester tester, {
  required UserBlogDirectoryRepository directoryRepository,
  required UserBlogDetailRepository detailRepository,
  Locale locale = const Locale('zh'),
  bool settle = true,
  ProfileBlogPage page = const ProfileBlogPage(),
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        blogAccountIdProvider.overrideWithValue('101'),
        userBlogDirectoryRepositoryProvider.overrideWithValue(
          directoryRepository,
        ),
        userBlogDetailRepositoryProvider.overrideWithValue(detailRepository),
        forumImageRefererProvider.overrideWithValue('https://bbs.yamibo.com/'),
      ],
      child: LocalizedTestApp(locale: locale, home: page),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  }
}

TabBar _blogTabs(WidgetTester tester) => tester.widget<TabBar>(
  find.descendant(
    of: find.byKey(const Key('profile-blog-view-tabs')),
    matching: find.byType(TabBar),
  ),
);

Future<void> _swipeToScope(WidgetTester tester, UserBlogFeedScope scope) async {
  while (_blogTabs(tester).controller!.index != scope.index) {
    final previousIndex = _blogTabs(tester).controller!.index;
    final direction = scope.index > previousIndex ? -1 : 1;
    final pager = find.byType(TabBarView);
    await tester.drag(
      pager,
      Offset(tester.getSize(pager).width * 0.8 * direction, 0),
    );
    await tester.pumpAndSettle();
    expect(_blogTabs(tester).controller!.index, isNot(previousIndex));
  }
}

TextButton _paginationButton(WidgetTester tester, String action) =>
    tester.widget<TextButton>(
      find.descendant(
        of: find.byKey(Key('profile-blog-$action-button')),
        matching: find.byType(TextButton),
      ),
    );

UserBlogDirectoryReadCapabilities _directoryCapabilities({
  Iterable<UserBlogDirectoryCapability> supported =
      UserBlogDirectoryCapability.values,
}) {
  return UserBlogDirectoryReadCapabilities(
    values: DataCapabilitySet<UserBlogDirectoryCapability>.from(
      supported: supported,
      unsupported: UserBlogDirectoryCapability.values.where(
        (value) => !supported.contains(value),
      ),
    ),
    paginationPrecision:
        supported.contains(UserBlogDirectoryCapability.totalPageCount)
        ? PaginationPrecision.exact
        : PaginationPrecision.unknown,
  );
}

UserBlogDetailReadCapabilities _detailCapabilities({
  Iterable<UserBlogDetailCapability> supported =
      UserBlogDetailCapability.values,
}) {
  return UserBlogDetailReadCapabilities(
    values: DataCapabilitySet<UserBlogDetailCapability>.from(
      supported: supported,
      unsupported: UserBlogDetailCapability.values.where(
        (value) => !supported.contains(value),
      ),
    ),
  );
}

class _FakeBlogDirectoryRepository implements UserBlogDirectoryRepository {
  _FakeBlogDirectoryRepository({
    UserBlogDirectoryReadCapabilities? capabilities,
    this.failAfterSuccess = false,
    this.failFirst = false,
    this.gate,
    this.nextPageGate,
    this.unknownTotalPages = false,
    this.longList = false,
    this.longListPages = const {1},
    this.longListScopes = const {UserBlogFeedScope.public},
    this.scopeGates = const {},
    this.blogActions = const {},
  }) : readCapabilities =
           capabilities ??
           _directoryCapabilities(
             supported: UserBlogDirectoryCapability.values.where(
               (capability) =>
                   !unknownTotalPages ||
                   capability != UserBlogDirectoryCapability.totalPageCount,
             ),
           );

  final UserBlogDirectoryReadCapabilities readCapabilities;
  final bool failAfterSuccess;
  final bool failFirst;
  final Completer<void>? gate;
  final Completer<void>? nextPageGate;
  final bool unknownTotalPages;
  final failedPages = <int>{};
  final bool longList;
  final Set<int> longListPages;
  final Set<UserBlogFeedScope> longListScopes;
  final Map<UserBlogFeedScope, Completer<void>> scopeGates;
  final Set<UserBlogAction> blogActions;
  bool removed = false;
  final cancellations = <ForumRequestCancellation?>[];
  final List<UserBlogDirectoryQuery> queries = <UserBlogDirectoryQuery>[];
  final List<CacheLoadPolicy> policies = <CacheLoadPolicy>[];

  @override
  UserBlogDirectorySourceCapabilities get capabilities =>
      UserBlogDirectorySourceCapabilities(
        values: readCapabilities.values,
        paginationPrecision: readCapabilities.paginationPrecision,
      );

  @override
  Future<
    DataReadResult<UserBlogDirectoryData, UserBlogDirectoryReadCapabilities>
  >
  load(
    UserBlogDirectoryQuery query, {
    CacheLoadPolicy cachePolicy = CacheLoadPolicy.cacheFirst,
    ForumRequestCancellation? cancellation,
  }) async {
    queries.add(query);
    policies.add(cachePolicy);
    cancellations.add(cancellation);
    await gate?.future;
    await scopeGates[query.scope]?.future;
    if (query.page > 1) await nextPageGate?.future;
    if ((failFirst && queries.length == 1) ||
        (failAfterSuccess && queries.length > 1) ||
        failedPages.contains(query.page)) {
      return const DataReadFailure(
        kind: DataReadFailureKind.network,
        diagnosticMessage: 'network failure',
      );
    }
    return DataReadSuccess(
      data: _directoryData(query),
      capabilities: readCapabilities,
      metadata: const DataReadMetadata.network(),
    );
  }

  UserBlogDirectoryData _directoryData(UserBlogDirectoryQuery query) {
    if (longList &&
        longListScopes.contains(query.scope) &&
        longListPages.contains(query.page)) {
      return UserBlogDirectoryData(
        scope: query.scope,
        order: query.order,
        items: [
          for (var i = 0; i < 30; i++)
            UserBlogSummary(
              blogId:
                  '${i + (query.scope == UserBlogFeedScope.self ? 1001 : 1) + (query.page - 1) * 10000}',
              ownerUserId: '101',
              title: query.page > 1
                  ? 'Page ${query.page} entry $i'
                  : query.scope == UserBlogFeedScope.self
                  ? 'Self entry $i'
                  : 'Entry $i',
              excerpt: 'A longer journal excerpt for checking retained scroll position.',
            ),
        ],
        pagination: UserBlogPagination(
          currentPage: query.page,
          totalPages: 2,
          hasPrevious: query.page > 1,
          hasNext: query.page < 2,
        ),
      );
    }
    if (query.scope != UserBlogFeedScope.public) {
      return UserBlogDirectoryData(
        scope: query.scope,
        order: null,
        items: const <UserBlogSummary>[],
        pagination: UserBlogPagination(currentPage: query.page),
      );
    }
    if (query.page == 2) {
      return UserBlogDirectoryData(
        scope: UserBlogFeedScope.public,
        order: UserBlogOrder.latest,
        items: const <UserBlogSummary>[
          UserBlogSummary(
            blogId: '117600',
            ownerUserId: '257582',
            title: '第二页日志',
          ),
        ],
        pagination: UserBlogPagination(
          currentPage: 2,
          totalPages: unknownTotalPages ? null : 2,
          hasPrevious: true,
          hasNext: false,
        ),
      );
    }
    final recommended = query.order == UserBlogOrder.recommended;
    return UserBlogDirectoryData(
      scope: UserBlogFeedScope.public,
      order: query.order ?? UserBlogOrder.latest,
      items: <UserBlogSummary>[
        if (!removed)
          UserBlogSummary(
            blogId: recommended ? '117548' : '117558',
            ownerUserId: '257582',
            title: recommended ? '我们小区的公共交通极其不便利' : '一种体验',
            authorName: recommended ? 'hsyhlj' : '抉择',
            excerpt: '作为女生，见血是常有的事',
            publishedAtText: '2026-6-21 13:06',
            actions: blogActions,
          ),
      ],
      pagination: UserBlogPagination(
        currentPage: 1,
        totalPages: unknownTotalPages ? null : 2,
        hasPrevious: false,
        hasNext: true,
      ),
    );
  }
}

class _FakeBlogDetailRepository implements UserBlogDetailRepository {
  _FakeBlogDetailRepository({
    UserBlogDetailReadCapabilities? capabilities,
    this.gate,
    this.commentActions = const {},
    this.blogActions = const {},
    this.title = '我们小区的公共交通极其不便利',
    this.commentAuthorId,
    this.emptyComments = false,
    this.viewCount = 39,
    this.commentCount = 1,
    this.pagedComments = false,
  }) : readCapabilities = capabilities ?? _detailCapabilities();

  final UserBlogDetailReadCapabilities readCapabilities;
  final Set<UserBlogCommentAction> commentActions;
  final Set<UserBlogAction> blogActions;
  String title;
  final String? commentAuthorId;
  final bool emptyComments;
  final int? viewCount;
  final int? commentCount;
  final bool pagedComments;
  final failedCommentPages = <int>{};
  final policies = <CacheLoadPolicy>[];
  final Completer<void>? gate;
  final cancellations = <ForumRequestCancellation?>[];
  final List<UserBlogDetailQuery> queries = <UserBlogDetailQuery>[];

  @override
  UserBlogDetailSourceCapabilities get capabilities =>
      UserBlogDetailSourceCapabilities(values: readCapabilities.values);

  @override
  Future<DataReadResult<UserBlogDetailData, UserBlogDetailReadCapabilities>>
  load(
    UserBlogDetailQuery query, {
    CacheLoadPolicy cachePolicy = CacheLoadPolicy.cacheFirst,
    ForumRequestCancellation? cancellation,
  }) async {
    queries.add(query);
    policies.add(cachePolicy);
    cancellations.add(cancellation);
    await gate?.future;
    if (failedCommentPages.contains(query.page)) {
      return const DataReadFailure(
        kind: DataReadFailureKind.network,
        diagnosticMessage: 'network failure',
      );
    }
    return DataReadSuccess(
      data: UserBlogDetailData(
        blogId: query.blogId,
        ownerUserId: query.ownerUserId,
        title: title,
        bodyHtml: '<p>一直对着电脑屏幕</p>',
        authorName: 'hsyhlj',
        publishedAtText: '2026-6-18 00:25',
        viewCount: viewCount,
        commentCount: commentCount,
        commentsOpen: true,
        commentPagination: UserBlogPagination(
          currentPage: query.page,
          hasNext: pagedComments && query.page == 1,
        ),
        actions: blogActions,
        comments: <UserBlogComment>[
          if (!emptyComments)
            UserBlogComment(
              commentId: pagedComments && query.page == 2 ? '646847' : '646846',
              authorName: 'thessky',
              authorUserId: commentAuthorId,
              bodyHtml: '<p>探险的感觉</p>',
              publishedAtText: '2026-6-18 01:00',
              actions: commentActions,
            ),
        ],
      ),
      capabilities: readCapabilities,
      metadata: const DataReadMetadata.network(),
    );
  }
}

Finder _richTextContaining(String text) {
  return find.byWidgetPredicate((widget) {
    return widget is RichText && widget.text.toPlainText().contains(text);
  });
}
