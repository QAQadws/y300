import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yamibo_forum_client/yamibo_forum_client_contracts.dart';
import 'package:y300/core/clipboard/clipboard_providers.dart';
import 'package:y300/core/clipboard/clipboard_text_writer.dart';
import 'package:y300/features/cache/data/providers/image_cache_providers.dart';
import 'package:y300/features/cache/domain/models/forum_image_load_spec.dart';
import 'package:y300/features/cache/domain/models/image_cache_models.dart';
import 'package:y300/features/cache/domain/services/forum_image_precache_service.dart';
import 'package:y300/features/cache/domain/services/image_cache_service.dart';
import 'package:y300/features/cache/presentation/widgets/cached_library_image.dart';
import 'package:y300/features/content_rendering_shared/content_rendering.dart';
import 'package:y300/features/history/data/providers/history_providers.dart';
import 'package:y300/features/history/domain/models/history_models.dart';
import 'package:y300/features/history/domain/services/history_visit_recorder.dart';
import 'package:y300/features/thread/data/providers/thread_repository_providers.dart';
import 'package:y300/features/thread/presentation/models/thread_inline_selection_target.dart';
import 'package:y300/features/thread/presentation/thread_detail_controller.dart';
import 'package:y300/features/thread/presentation/thread_detail_page.dart';
import 'package:y300/features/thread/presentation/widgets/thread_detail_theme.dart';
import 'package:y300/features/thread/presentation/widgets/thread_detail_widgets.dart';

import '../../../../test_support/localized_test_app.dart';

void main() {
  _testForPlatform(
    'body inline selection scopes to one floor, keeps zero y-shift, auto-selects pressed word, and auto-exits on Copy',
    (tester) async {
      final writer = _RecordingWriter();
      final container = _container(
        detail: _detail(
          posts: [
            ThreadPost(
              pid: 'p1',
              author: 'alice',
              authorId: '1',
              message: '<p>alpha beta gamma</p>',
              number: 1,
              isFirst: true,
              dateline: '2026-12-12 09:00',
            ),
            ThreadPost(
              pid: 'p2',
              author: 'bob',
              authorId: '2',
              message: '<p>second floor text</p>',
              number: 2,
              isFirst: false,
              dateline: '2026-12-12 09:01',
            ),
          ],
        ),
        writer: writer,
      );
      addTearDown(container.dispose);

      await _pumpThreadPage(tester, container);

      expect(find.byType(SelectionArea), findsNothing);
      final body1 = find.byKey(const Key('thread-post-body-p1'));
      final body2 = find.byKey(const Key('thread-post-body-p2'));
      final body1TopBefore = tester.getTopLeft(body1).dy;

      // Long-press right on 'beta' in floor 1 body.
      final betaPoint = _charCenterIn(tester, body1, 'alpha beta gamma', 7);
      await tester.longPressAt(betaPoint);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('thread-post-action-sheet')), findsOneWidget);
      await tester.tap(find.byKey(const Key('thread-post-select-copy-action')));
      await tester.pumpAndSettle();

      // Zero vertical layout shift and no extra AppBar/overlay chrome.
      expect(tester.getTopLeft(body1).dy, body1TopBefore);

      // Only floor 1 body mounts SelectionArea; floor 2 remains untouched.
      expect(
        find.descendant(of: body1, matching: find.byType(SelectionArea)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: body2, matching: find.byType(SelectionArea)),
        findsNothing,
      );
      expect(_selectedTextIn(tester, body1), 'alpha beta gamma');
      expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);

      // Tapping Copy writes via shared writer and auto-exits selection mode.
      final copyLabel = MaterialLocalizations.of(
        tester.element(find.byType(SelectionArea)),
      ).copyButtonLabel;
      await tester.tap(find.text(copyLabel));
      await tester.pumpAndSettle();

      expect(writer.writes, ['alpha beta gamma']);
      expect(find.byType(SelectionArea), findsNothing);
    },
  );

  _testForPlatform(
    'long-pressing comments or ratings scopes inline selection exclusively to that footer section',
    (tester) async {
      final writer = _RecordingWriter();
      final container = _container(
        detail: _detail(
          posts: [
            ThreadPost(
              pid: 'p1',
              author: 'alice',
              authorId: '1',
              message: '<p>post body words</p>',
              number: 1,
              isFirst: true,
              dateline: '2026-12-12 09:00',
              comments: const [
                ThreadPostCommentEntry(
                  author: 'carol',
                  authorId: '3',
                  message: 'hello commentworld here',
                  dateline: '2026-12-12 09:05',
                ),
              ],
              ratingSummary: const ThreadPostRatingSummary(
                participantText: '1 人',
                scoreText: '+2',
                ratings: [
                  ThreadPostRating(
                    userName: 'dave',
                    userId: '4',
                    score: '+2',
                    reason: 'great ratingword indeed',
                  ),
                ],
                viewAllUrl: 'https://bbs.yamibo.com/forum.php?mod=misc&action=viewratings&tid=100&pid=p1',
              ),
            ),
          ],
        ),
        writer: writer,
      );
      addTearDown(container.dispose);

      await _pumpThreadPage(tester, container);

      final bodyFinder = find.byKey(const Key('thread-post-body-p1'));
      final commentsFinder = find.byKey(
        const Key('thread-post-comment-section'),
      );
      final ratingsFinder = find.byKey(const Key('thread-post-rating-section'));

      // 1. Select inside comments section.
      final commentPoint = _charCenterIn(
        tester,
        commentsFinder,
        'hello commentworld here',
        10,
      );
      await tester.longPressAt(commentPoint);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('thread-post-select-copy-action')));
      await tester.pumpAndSettle();

      expect(find.byType(SelectionArea), findsOneWidget);
      expect(
        find.ancestor(of: commentsFinder, matching: find.byType(SelectionArea)),
        findsOneWidget,
      );
      expect(
        find.ancestor(of: bodyFinder, matching: find.byType(SelectionArea)),
        findsNothing,
      );
      expect(
        find.ancestor(of: ratingsFinder, matching: find.byType(SelectionArea)),
        findsNothing,
      );
      expect(
        _selectedTextIn(tester, commentsFinder),
        'hello commentworld here',
      );

      final copyLabel1 = MaterialLocalizations.of(
        tester.element(find.byType(SelectionArea)),
      ).copyButtonLabel;
      await tester.tap(find.text(copyLabel1));
      await tester.pumpAndSettle();
      expect(writer.writes, ['hello commentworld here']);
      expect(find.byType(SelectionArea), findsNothing);

      // 2. Select inside ratings section.
      final ratingPoint = _charCenterIn(
        tester,
        ratingsFinder,
        'great ratingword indeed',
        9,
      );
      await tester.longPressAt(ratingPoint);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('thread-post-select-copy-action')));
      await tester.pumpAndSettle();

      expect(find.byType(SelectionArea), findsOneWidget);
      expect(
        find.ancestor(of: ratingsFinder, matching: find.byType(SelectionArea)),
        findsOneWidget,
      );
      expect(
        find.ancestor(of: bodyFinder, matching: find.byType(SelectionArea)),
        findsNothing,
      );
      expect(
        find.ancestor(of: commentsFinder, matching: find.byType(SelectionArea)),
        findsNothing,
      );
      expect(_selectedTextIn(tester, ratingsFinder), 'great ratingword indeed');

      final copyLabel2 = MaterialLocalizations.of(
        tester.element(find.byType(SelectionArea)),
      ).copyButtonLabel;
      await tester.tap(find.text(copyLabel2));
      await tester.pumpAndSettle();
      expect(writer.writes, [
        'hello commentworld here',
        'great ratingword indeed',
      ]);
      expect(find.byType(SelectionArea), findsNothing);
    },
  );

  _testForPlatform(
    'system back exits inline selection first without popping ThreadDetailPage and preserves collapse state',
    (tester) async {
      final container = _container(
        detail: _detail(
          posts: [
            ThreadPost(
              pid: 'p1',
              author: 'alice',
              authorId: '1',
              message:
                  '<p>alpha beta gamma</p>'
                  '<div id="fold" class="showcollapse_box">'
                  '<div class="showcollapse_title">Details</div>'
                  '<div class="showcollapse_content"><p>kept expanded</p></div>'
                  '</div>',
              number: 1,
              isFirst: true,
              dateline: '2026-12-12 09:00',
            ),
          ],
        ),
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: LocalizedTestApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          const ThreadDetailPage(tid: '100', subject: 'Test'),
                    ),
                  ),
                  child: const Text('Open thread'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open thread'));
      await tester.pumpAndSettle();

      final expandedText = find.textContaining(
        'kept expanded',
        findRichText: true,
      );
      expect(expandedText, findsNothing);
      await tester.tap(
        find.byKey(const Key('forum-html-collapse-toggle-p1-fold')),
      );
      await tester.pumpAndSettle();
      expect(expandedText, findsOneWidget);

      final body1 = find.byKey(const Key('thread-post-body-p1'));
      await tester.longPressAt(
        _charCenterIn(tester, body1, 'alpha beta gamma', 7),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('thread-post-select-copy-action')));
      await tester.pumpAndSettle();

      expect(find.byType(SelectionArea), findsOneWidget);
      expect(expandedText, findsOneWidget);

      // First system back exits selection only; thread page stays mounted and collapse stays open.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(SelectionArea), findsNothing);
      expect(find.byType(ThreadDetailPage), findsOneWidget);
      expect(expandedText, findsOneWidget);

      // Second system back pops ThreadDetailPage.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(ThreadDetailPage), findsNothing);
      expect(find.text('Open thread'), findsOneWidget);
    },
  );

  _testForPlatform(
    'chunked long post scopes inline selection only to the pressed chunk',
    (tester) async {
      final writer = _RecordingWriter();
      final longParagraphs = List<String>.generate(
        700,
        (i) =>
            '<p>chunkline$i wordalpha$i wordbeta$i filler text for length</p>',
      ).join();
      final container = _container(
        detail: _detail(
          posts: [
            ThreadPost(
              pid: 'long1',
              author: 'alice',
              authorId: '1',
              message: longParagraphs,
              number: 1,
              isFirst: true,
              dateline: '2026-12-12 09:00',
            ),
          ],
        ),
        writer: writer,
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const LocalizedTestApp(
            home: ThreadDetailPage(
              tid: '100',
              subject: 'Inline selection test',
            ),
          ),
        ),
      );
      final chunk0 = find.byKey(
        const ValueKey('thread-post-body-chunk-long1-0'),
      );
      await tester.runAsync(() async {
        for (var i = 0; i < 60; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
          await tester.pump();
          if (chunk0.evaluate().isNotEmpty &&
              find
                  .descendant(of: chunk0, matching: find.byType(RichText))
                  .evaluate()
                  .isNotEmpty) {
            break;
          }
        }
      });
      await tester.pump();
      expect(chunk0, findsOneWidget);
      final chunk1 = find.byKey(
        const ValueKey('thread-post-body-chunk-long1-1'),
      );

      final wordPoint = _charCenterIn(tester, chunk0, 'wordalpha0', 4);
      await tester.longPressAt(wordPoint);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('thread-post-select-copy-action')));
      await tester.pumpAndSettle();

      expect(find.byType(SelectionArea), findsOneWidget);
      expect(
        find.descendant(of: chunk0, matching: find.byType(SelectionArea)),
        findsOneWidget,
      );
      if (chunk1.evaluate().isNotEmpty) {
        expect(
          find.descendant(of: chunk1, matching: find.byType(SelectionArea)),
          findsNothing,
        );
      }
      expect(
        _selectedTextIn(tester, chunk0),
        'chunkline0 wordalpha0 wordbeta0 filler text for length',
      );

      final copyLabel = MaterialLocalizations.of(
        tester.element(find.byType(SelectionArea)),
      ).copyButtonLabel;
      await tester.tap(find.text(copyLabel));
      await tester.pumpAndSettle();
      expect(writer.writes, [
        'chunkline0 wordalpha0 wordbeta0 filler text for length',
      ]);
      expect(find.byType(SelectionArea), findsNothing);
    },
  );

  test('ThreadInlineSelectionTarget falls back to chunk 0 when body trigger has no chunk ordinal', () {
    const target = ThreadInlineSelectionTarget(
      pid: 'long1',
      zone: ThreadPostSelectionZone.body,
      session: 's1',
    );
    expect(target.matchesBody('long1'), isTrue);
    expect(target.matchesBody('long1', chunkOrdinal: 0), isTrue);
    expect(target.matchesBody('long1', chunkOrdinal: 1), isFalse);
    expect(target.matchesBody('other', chunkOrdinal: 0), isFalse);

    const chunkedTarget = ThreadInlineSelectionTarget(
      pid: 'long1',
      zone: ThreadPostSelectionZone.body,
      chunkOrdinal: 2,
      session: 's2',
    );
    expect(chunkedTarget.matchesBody('long1'), isTrue);
    expect(chunkedTarget.matchesBody('long1', chunkOrdinal: 0), isFalse);
    expect(chunkedTarget.matchesBody('long1', chunkOrdinal: 2), isTrue);
  });

  _testForPlatform(
    'inline selection exits automatically when its target post disappears on reload',
    (tester) async {
      final post1 = ThreadPost(
        pid: 'p1',
        author: 'alice',
        authorId: '1',
        message: '<p>first floor body</p>',
        number: 1,
        isFirst: true,
        dateline: '2026-01-01',
      );
      final post2 = ThreadPost(
        pid: 'p2',
        author: 'bob',
        authorId: '2',
        message: '<p>second floor target</p>',
        number: 2,
        isFirst: false,
        dateline: '2026-01-01',
      );
      final repo = _StaticThreadRepository(_detail(posts: [post1, post2]));
      final container = ProviderContainer(
        overrides: [
          threadRepositoryProvider.overrideWithValue(repo),
          forumHtmlReaderPreferencesRepositoryProvider.overrideWithValue(
            _StaticPreferencesRepository(),
          ),
          forumImagePrecacheServiceProvider.overrideWithValue(
            const _NoopPrecacheService(),
          ),
          historyVisitRecorderProvider.overrideWithValue(
            const _NoopHistoryRecorder(),
          ),
        ],
      );
      addTearDown(container.dispose);

      await _pumpThreadPage(tester, container);
      final body2 = find.byKey(const Key('thread-post-body-p2'));
      await tester.longPressAt(_charCenterIn(tester, body2, 'target', 2));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('thread-post-select-copy-action')));
      await tester.pumpAndSettle();
      expect(find.byType(SelectionArea), findsOneWidget);

      // Simulate an external reload where post p2 is no longer in the thread.
      repo.detail = _detail(posts: [post1]);
      await container
          .read(
            threadDetailControllerProvider(
              const ThreadDetailArgs(
                tid: '100',
                subject: 'Inline selection test',
              ),
            ).notifier,
          )
          .refresh(forceNetwork: true);
      await tester.pumpAndSettle();

      expect(find.byType(SelectionArea), findsNothing);
    },
  );

  _testForPlatform(
    'long-pressing first-floor title selects title inline and auto-exits on Copy',
    (tester) async {
      final writer = _RecordingWriter();
      final container = _container(
        detail: ThreadDetailData(
          tid: '100',
          fid: '33',
          subject: 'Wonderful ThreadTitle Here',
          author: 'alice',
          replies: 1,
          views: 42,
          currentPage: 1,
          perPage: 20,
          posts: [
            ThreadPost(
              pid: 'p1',
              author: 'alice',
              authorId: '1',
              message: '<p>post body words</p>',
              number: 1,
              isFirst: true,
              dateline: '2026-12-12 09:00',
            ),
          ],
        ),
        writer: writer,
      );
      addTearDown(container.dispose);

      await _pumpThreadPage(tester, container);
      final summary = find.byKey(const Key('thread-detail-first-post-summary'));
      final point = _charCenterIn(
        tester,
        summary,
        'Wonderful ThreadTitle Here',
        12,
      );
      await tester.longPressAt(point);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('thread-post-select-copy-action')));
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: summary, matching: find.byType(SelectionArea)),
        findsNothing,
      );
      expect(
        find.ancestor(of: summary, matching: find.byType(SelectionArea)),
        findsOneWidget,
      );
      expect(_selectedTextIn(tester, summary), 'Wonderful ThreadTitle Here');

      final copyLabel = MaterialLocalizations.of(
        tester.element(find.byType(SelectionArea)),
      ).copyButtonLabel;
      await tester.tap(find.text(copyLabel));
      await tester.pumpAndSettle();
      expect(writer.writes, ['Wonderful ThreadTitle Here']);
      expect(find.byType(SelectionArea), findsNothing);
    },
  );

  _testForPlatform(
    'tapping inside active post text collapses selection and exits inline selection cleanly',
    (tester) async {
      final container = _container(
        detail: _detail(
          posts: [
            ThreadPost(
              pid: 'p1',
              author: 'alice',
              authorId: '1',
              message: '<p>alpha beta gamma</p>',
              number: 1,
              isFirst: true,
              dateline: '2026-12-12 09:00',
            ),
          ],
        ),
      );
      addTearDown(container.dispose);

      await _pumpThreadPage(tester, container);
      final body1 = find.byKey(const Key('thread-post-body-p1'));
      final betaPoint = _charCenterIn(tester, body1, 'alpha beta gamma', 7);
      await tester.longPressAt(betaPoint);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('thread-post-select-copy-action')));
      await tester.pumpAndSettle();

      expect(find.byType(SelectionArea), findsOneWidget);
      expect(_selectedTextIn(tester, body1), 'alpha beta gamma');

      // Tapping inside the active body collapses selection and exits cleanly.
      final gammaPoint = _charCenterIn(tester, body1, 'alpha beta gamma', 13);
      await tester.tapAt(gammaPoint);
      await tester.pumpAndSettle();

      expect(find.byType(SelectionArea), findsNothing);
      expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);

      // Re-long-pressing works normally after exiting.
      await tester.longPressAt(betaPoint);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('thread-post-action-sheet')), findsOneWidget);
    },
  );

  _testForPlatform(
    'tapping a post image during active body selection exits selection without copying its URL',
    (tester) async {
      final writer = _RecordingWriter();
      final container = _container(
        detail: _detail(
          posts: [
            ThreadPost(
              pid: 'p1',
              author: 'alice',
              authorId: '1',
              message: '<p>alpha beta gamma</p><p><img src="https://bbs.yamibo.com/data/attachment/forum/sample.jpg" /></p>',
              number: 1,
              isFirst: true,
              dateline: '2026-12-12 09:00',
            ),
          ],
        ),
        writer: writer,
      );
      addTearDown(container.dispose);

      await _pumpThreadPage(tester, container);
      final body1 = find.byKey(const Key('thread-post-body-p1'));
      final betaPoint = _charCenterIn(tester, body1, 'alpha beta gamma', 7);
      await tester.longPressAt(betaPoint);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('thread-post-select-copy-action')));
      await tester.pumpAndSettle();

      expect(find.byType(SelectionArea), findsOneWidget);

      // Tap the image area inside the active body selection (avoiding the
      // centered retry button shown by the offline noop cache service).
      final imageArea = find.byKey(
        const Key('thread-post-html-first-readable-image-p1-0'),
      );
      expect(imageArea, findsOneWidget);
      await tester.tapAt(tester.getTopLeft(imageArea) + const Offset(6, 6));
      await tester.pumpAndSettle();

      expect(writer.writes, isEmpty);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.byType(SelectionArea), findsNothing);
    },
  );

  _testForPlatform(
    'tapping the comment section header while selecting comments exits selection without collapsing the panel',
    (tester) async {
      final container = _container(
        detail: _detail(
          posts: [
            ThreadPost(
              pid: 'p1',
              author: 'alice',
              authorId: '1',
              message: '<p>post body words</p>',
              number: 1,
              isFirst: true,
              dateline: '2026-12-12 09:00',
              comments: const [
                ThreadPostCommentEntry(
                  author: 'carol',
                  authorId: '3',
                  message: 'visible comment row',
                  dateline: '2026-12-12 09:05',
                ),
              ],
            ),
          ],
        ),
      );
      addTearDown(container.dispose);

      await _pumpThreadPage(tester, container);
      final commentsFinder = find.byKey(
        const Key('thread-post-comment-section'),
      );
      final commentPoint = _charCenterIn(
        tester,
        commentsFinder,
        'visible comment row',
        5,
      );
      await tester.longPressAt(commentPoint);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('thread-post-select-copy-action')));
      await tester.pumpAndSettle();

      expect(find.byType(SelectionArea), findsOneWidget);
      expect(find.textContaining('visible comment row'), findsOneWidget);

      await tester.tap(find.byKey(const Key('thread-post-comment-header')));
      await tester.pumpAndSettle();

      expect(find.byType(SelectionArea), findsNothing);
      // Panel remains expanded instead of collapsing unexpectedly.
      expect(find.textContaining('visible comment row'), findsOneWidget);
    },
  );

  _testForPlatform(
    'entering and exiting comment inline selection keeps comment avatar mounted without restarting cache flow',
    (tester) async {
      final cacheService = _NoopImageCacheService();
      final container = _container(
        imageCacheService: cacheService,
        detail: _detail(
          posts: [
            ThreadPost(
              pid: 'p1',
              author: 'alice',
              authorId: '1',
              avatarUrl: 'https://bbs.yamibo.com/uc_server/data/avatar/000/00/00/01_avatar_small.jpg',
              message: '<p>post body words</p>',
              number: 1,
              isFirst: true,
              dateline: '2026-12-12 09:00',
              comments: const [
                ThreadPostCommentEntry(
                  author: 'carol',
                  authorId: '3',
                  avatarUrl: 'https://bbs.yamibo.com/uc_server/data/avatar/000/00/00/03_avatar_small.jpg',
                  message: 'visible comment row',
                  dateline: '2026-12-12 09:05',
                ),
              ],
            ),
          ],
        ),
      );
      addTearDown(container.dispose);

      await _pumpThreadPage(tester, container);
      final commentAvatarImageFinder = find.descendant(
        of: find.byKey(const Key('thread-comment-author-avatar-3')),
        matching: find.byType(CachedLibraryImage),
      );
      final authorAvatarImageFinder = find.descendant(
        of: find.byKey(const Key('thread-author-avatar-p1')),
        matching: find.byType(CachedLibraryImage),
      );
      final commentAvatarStateBefore = tester.state(commentAvatarImageFinder);
      final authorAvatarStateBefore = tester.state(authorAvatarImageFinder);
      final getCachedCountBefore = cacheService.getCachedCount;
      expect(getCachedCountBefore, greaterThanOrEqualTo(2));

      final commentsFinder = find.byKey(
        const Key('thread-post-comment-section'),
      );
      final commentPoint = _charCenterIn(
        tester,
        commentsFinder,
        'visible comment row',
        5,
      );
      await tester.longPressAt(commentPoint);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('thread-post-select-copy-action')));
      await tester.pumpAndSettle();

      expect(find.byType(SelectionArea), findsOneWidget);
      expect(
        identical(
          tester.state(commentAvatarImageFinder),
          commentAvatarStateBefore,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.state(authorAvatarImageFinder),
          authorAvatarStateBefore,
        ),
        isTrue,
      );
      expect(cacheService.getCachedCount, getCachedCountBefore);

      await tester.tap(find.byKey(const Key('thread-post-comment-header')));
      await tester.pumpAndSettle();

      expect(find.byType(SelectionArea), findsNothing);
      expect(
        identical(
          tester.state(commentAvatarImageFinder),
          commentAvatarStateBefore,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.state(authorAvatarImageFinder),
          authorAvatarStateBefore,
        ),
        isTrue,
      );
      expect(cacheService.getCachedCount, getCachedCountBefore);
    },
  );

  _testForPlatform(
    'uncontrolled ThreadPostCard comment and rating headers exit selection without collapsing',
    (tester) async {
      final container = _container(detail: _detail(posts: const []));
      addTearDown(container.dispose);

      ThreadInlineSelectionTarget? selectionTarget =
          const ThreadInlineSelectionTarget(
            pid: 'p1',
            zone: ThreadPostSelectionZone.comments,
            session: 'comments-session',
          );
      late StateSetter rebuildCard;

      final post = ThreadPost(
        pid: 'p1',
        author: 'alice',
        authorId: '1',
        message: '<p>post body</p>',
        number: 1,
        isFirst: true,
        dateline: '2026-12-12 09:00',
        comments: const [
          ThreadPostCommentEntry(
            author: 'carol',
            authorId: '3',
            message: 'uncontrolled comment row',
            dateline: '2026-12-12 09:05',
          ),
        ],
        ratingSummary: const ThreadPostRatingSummary(
          participantText: '1 人评分',
          scoreText: '+2',
          ratings: [
            ThreadPostRating(
              userId: '881',
              userName: 'rater',
              score: '+2',
              reason: 'uncontrolled rating row',
            ),
          ],
        ),
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: LocalizedTestApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuildCard = setState;
                  return SingleChildScrollView(
                    child: ThreadPostCard(
                      post: post,
                      imageReferer: null,
                      palette: ThreadDetailNativePalette.resolve(
                        Theme.of(context),
                      ),
                      inlineSelectionTarget: selectionTarget,
                      onExitInlineSelection: () =>
                          setState(() => selectionTarget = null),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(SelectionArea), findsOneWidget);
      await tester.tap(find.byKey(const Key('thread-post-comment-header')));
      await tester.pumpAndSettle();
      expect(find.byType(SelectionArea), findsNothing);
      expect(find.text('uncontrolled comment row'), findsOneWidget);

      rebuildCard(() {
        selectionTarget = const ThreadInlineSelectionTarget(
          pid: 'p1',
          zone: ThreadPostSelectionZone.ratings,
          session: 'ratings-session',
        );
      });
      await tester.pumpAndSettle();
      expect(find.byType(SelectionArea), findsOneWidget);

      await tester.tap(find.byKey(const Key('thread-post-rating-header')));
      await tester.pumpAndSettle();
      expect(find.byType(SelectionArea), findsNothing);
      expect(find.text('uncontrolled rating row'), findsOneWidget);
    },
  );

  _testForPlatform(
    'tapping comment header while selecting post body exits selection without collapsing, and long-pressing another floor exits prior selection before opening actions',
    (tester) async {
      final container = _container(
        detail: _detail(
          posts: [
            ThreadPost(
              pid: 'p1',
              author: 'alice',
              authorId: '1',
              message: '<p>first floor body text</p>',
              number: 1,
              isFirst: true,
              dateline: '2026-12-12 09:00',
              comments: const [
                ThreadPostCommentEntry(
                  author: 'carol',
                  authorId: '3',
                  message: 'comment stays expanded',
                  dateline: '2026-12-12 09:05',
                ),
              ],
            ),
            ThreadPost(
              pid: 'p2',
              author: 'bob',
              authorId: '2',
              message: '<p>second floor body text</p>',
              number: 2,
              isFirst: false,
              dateline: '2026-12-12 09:10',
            ),
          ],
        ),
      );
      addTearDown(container.dispose);

      await _pumpThreadPage(tester, container);
      final p1Body = find.byKey(const Key('thread-post-html-first-body-p1'));
      final p2Body = find.byKey(const Key('thread-post-html-first-body-p2'));

      // Enter inline selection on floor 1 body.
      await tester.longPressAt(
        _charCenterIn(tester, p1Body, 'first floor body text', 3),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('thread-post-select-copy-action')));
      await tester.pumpAndSettle();
      expect(find.byType(SelectionArea), findsOneWidget);

      // Tapping comment section header outside the body scope exits selection
      // without collapsing the comments panel.
      await tester.tap(find.byKey(const Key('thread-post-comment-header')));
      await tester.pumpAndSettle();
      expect(find.byType(SelectionArea), findsNothing);
      expect(find.text('comment stays expanded'), findsOneWidget);

      // Re-enter inline selection on floor 1 body, then long-press floor 2.
      await tester.longPressAt(
        _charCenterIn(tester, p1Body, 'first floor body text', 3),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('thread-post-select-copy-action')));
      await tester.pumpAndSettle();
      expect(find.byType(SelectionArea), findsOneWidget);

      await tester.longPressAt(
        _charCenterIn(tester, p2Body, 'second floor body text', 3),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('thread-post-select-copy-action')),
        findsOneWidget,
      );
      // Dismiss the sheet without selecting text: floor 1 selection was cleared.
      Navigator.of(tester.element(find.byType(ThreadDetailPage))).pop();
      await tester.pumpAndSettle();
      expect(find.byType(SelectionArea), findsNothing);
    },
  );
}

void _testForPlatform(
  String description,
  WidgetTesterCallback body, {
  TargetPlatform platform = TargetPlatform.android,
}) =>
    testWidgets(description, body, variant: TargetPlatformVariant({platform}));

ThreadDetailData _detail({required List<ThreadPost> posts}) => ThreadDetailData(
  tid: '100',
  fid: '33',
  subject: 'Inline selection test',
  author: 'alice',
  replies: posts.length,
  views: 42,
  currentPage: 1,
  perPage: 20,
  posts: posts,
);

ProviderContainer _container({
  required ThreadDetailData detail,
  ClipboardTextWriter? writer,
  ImageCacheService? imageCacheService,
}) => ProviderContainer(
  overrides: [
    threadRepositoryProvider.overrideWithValue(_StaticThreadRepository(detail)),
    forumHtmlReaderPreferencesRepositoryProvider.overrideWithValue(
      _StaticPreferencesRepository(),
    ),
    forumImagePrecacheServiceProvider.overrideWithValue(
      const _NoopPrecacheService(),
    ),
    imageCacheServiceProvider.overrideWithValue(
      imageCacheService ?? _NoopImageCacheService(),
    ),
    historyVisitRecorderProvider.overrideWithValue(
      const _NoopHistoryRecorder(),
    ),
    if (writer != null) clipboardTextWriterProvider.overrideWithValue(writer),
  ],
);

Future<void> _pumpThreadPage(
  WidgetTester tester,
  ProviderContainer container,
) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const LocalizedTestApp(
        home: ThreadDetailPage(tid: '100', subject: 'Inline selection test'),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Offset _charCenterIn(
  WidgetTester tester,
  Finder scope,
  String needle,
  int offsetInNeedle,
) {
  final paragraphs = tester.renderObjectList<RenderParagraph>(
    find.descendant(of: scope, matching: find.byType(RichText)),
  );
  for (final paragraph in paragraphs) {
    final text = paragraph.text.toPlainText();
    final idx = text.indexOf(needle);
    if (idx < 0) continue;
    final targetOffset = idx + offsetInNeedle;
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: targetOffset, extentOffset: targetOffset + 1),
    );
    if (boxes.isEmpty) continue;
    return paragraph.localToGlobal(boxes.first.toRect().center);
  }
  fail('Could not find "$needle" in $scope');
}

String _selectedTextIn(WidgetTester tester, Finder scope) {
  final paragraphs = tester.renderObjectList<RenderParagraph>(
    find.descendant(of: scope, matching: find.byType(RichText)),
  );
  final buffer = StringBuffer();
  for (final paragraph in paragraphs) {
    final text = paragraph.text.toPlainText();
    for (final selection in paragraph.selections) {
      buffer.write(text.substring(selection.start, selection.end));
    }
  }
  return buffer.toString();
}

class _StaticThreadRepository implements ThreadRepository {
  _StaticThreadRepository(this.detail);
  ThreadDetailData detail;

  @override
  ThreadDetailSourceCapabilities get capabilities =>
      ThreadDetailSourceCapabilities.full;

  @override
  Future<DataReadResult<ThreadDetailData, ThreadDetailReadCapabilities>>
  getThreadDetail({
    required String tid,
    int page = 1,
    ThreadDetailQuery query = const ThreadDetailQuery(),
  }) async => DataReadSuccess(
    data: detail,
    capabilities: ThreadDetailReadCapabilities(
      values: DataCapabilitySet<ThreadDetailCapability>.supported({
        ThreadDetailCapability.replyAction,
        ThreadDetailCapability.ratingSummary,
        ThreadDetailCapability.commentAction,
        ThreadDetailCapability.ratingAction,
      }),
      paginationPrecision: PaginationPrecision.exact,
    ),
    metadata: const DataReadMetadata.network(),
  );
}

class _StaticPreferencesRepository
    implements ForumHtmlReaderPreferencesRepository {
  @override
  Future<ForumHtmlReaderPreferences> load() async =>
      ForumHtmlReaderPreferences.defaults();

  @override
  Future<void> save(ForumHtmlReaderPreferences preferences) async {}
}

class _NoopPrecacheService implements ForumImagePrecacheService {
  const _NoopPrecacheService();

  @override
  Future<ForumImagePrecacheResult> ensureDiskCached(
    ForumImageLoadSpec spec,
  ) async => const ForumImagePrecacheResult(success: true);

  @override
  Future<ForumImagePrecacheResult> precacheDecoded({
    required BuildContext context,
    required ForumImageLoadSpec spec,
    Size? expectedDisplaySize,
  }) async => const ForumImagePrecacheResult(success: true);
}

class _NoopHistoryRecorder implements HistoryVisitRecorder {
  const _NoopHistoryRecorder();

  @override
  Future<void> record(HistoryVisitDraft draft) async {}
}

final class _NoopImageCacheService implements ImageCacheService {
  int getCachedCount = 0;

  @override
  Future<CachedImageResult> ensureCached(ImageCacheRequest request) async =>
      CachedImageResult.failed;

  @override
  Future<CachedImageResult?> getCached(String cacheKey) async {
    getCachedCount++;
    return null;
  }

  @override
  Future<CachedImageResult> copyProtectedLocalFile(
    ImageCacheLocalCopyRequest request,
  ) async => CachedImageResult.failed;

  @override
  Future<int> calculateUsageBytes({bool includeProtected = false}) async => 0;

  @override
  Future<void> clearUnprotected() async {}

  @override
  Future<int> clearUnprotectedByRoles({
    required List<ImageCacheRole> roles,
  }) async => 0;

  @override
  Future<int> deleteByOwner({
    required ImageCacheOwnerType ownerType,
    required String ownerId,
  }) async => 0;

  @override
  Future<void> pruneToLimit({required int maxBytes}) async {}
}

class _RecordingWriter implements ClipboardTextWriter {
  final writes = <String>[];

  @override
  Future<void> writeText(String text) async {
    writes.add(text);
  }
}
