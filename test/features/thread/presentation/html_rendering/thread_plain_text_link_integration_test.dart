import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:yamibo_forum_client/yamibo_forum_client_contracts.dart';
import 'package:y300/core/network/api_result.dart';
import 'package:y300/features/thread/data/providers/thread_repository_providers.dart';
import 'package:y300/features/thread/domain/repositories/thread_post_locator.dart';
import 'package:y300/features/thread/domain/services/thread_post_navigation_session.dart';
import 'package:y300/features/content_rendering_shared/content_rendering.dart';
import 'package:y300/features/thread/presentation/models/thread_inline_selection_target.dart';
import 'package:y300/features/thread/presentation/services/thread_post_actions.dart';
import 'package:y300/features/thread/presentation/services/thread_post_navigation.dart';
import 'package:y300/features/thread/presentation/thread_detail_page.dart';
import 'package:y300/features/thread/presentation/thread_detail_state.dart';
import 'package:y300/features/thread/presentation/widgets/thread_detail_theme.dart';
import 'package:y300/features/thread/presentation/widgets/thread_detail_widgets.dart';
import 'package:y300/l10n/app_localizations.dart';

import '../../../../test_support/localized_test_app.dart';

void main() {
  testWidgets(
    'native post links preserve URLs and author layout on narrow screens',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(300, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final container = _container();
      addTearDown(container.dispose);
      const plain =
          'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=123&page=2#pid456';
      const existing = 'https://example.test/existing?q=1#anchor';
      final post = _post(
        '<p><span style="font-size:22px;color:#005522">'
        '${const HtmlEscape().convert(plain)}</span>。</p>'
        '<p><a href="$existing">Existing link</a></p>',
      );
      final events = <String>[];
      await tester.pumpWidget(
        _host(container, _content(post, events.add), textScale: 1.6),
      );
      await tester.pumpAndSettle();

      await _tapText(tester, plain);
      expect(events, [plain]);
      await _tapText(tester, 'Existing link');
      expect(events, [plain, existing]);
      final document = _document(tester);
      final fragment = html_parser.parseFragment(document.preparedHtml);
      expect(fragment.text, contains('$plain。'));
      expect(fragment.querySelectorAll('a'), hasLength(2));
      expect(fragment.querySelectorAll('a a'), isEmpty);
      expect(document.sequence.entries, isEmpty);
      final rendered = _textSpans(tester)
          .where((entry) => entry.$1.contains('https://bbs.yamibo.com'));
      expect(rendered, isNotEmpty);
      expect(rendered.first.$2.fontSize, closeTo(22 * 1.6, 0.001));
      expect(rendered.first.$2.color, const Color(0xFF005522));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('native callback updates retain prepared body and open folds', (
    tester,
  ) async {
    final container = _container();
    addTearDown(container.dispose);
    const rootUrl = 'https://example.test/root';
    const nestedUrl = 'https://example.test/nested';
    final post = _post(
      '<p>$rootUrl</p>'
      '<div id="fold" class="showcollapse_box">'
      '<div class="showcollapse_title">Fold</div>'
      '<div class="showcollapse_content"><p>$nestedUrl</p></div></div>',
    );
    var revision = 1;
    final events = <(int, String)>[];
    Widget build() {
      final current = revision;
      return _host(
        container,
        _content(post, (url) => events.add((current, url))),
      );
    }

    await tester.pumpWidget(build());
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('forum-html-collapse-toggle-p1-fold')),
    );
    await tester.pumpAndSettle();
    final document = _document(tester);
    final body = tester.element(
      find.byKey(const Key('forum-html-renderer-p1')),
    );
    final nested = tester.element(
      find.byKey(const Key('forum-html-renderer-p1-fold-content')),
    );

    revision = 2;
    await tester.pumpWidget(build());
    await tester.pumpAndSettle();
    expect(_document(tester), same(document));
    expect(
      tester.element(find.byKey(const Key('forum-html-renderer-p1'))),
      same(body),
    );
    expect(
      tester.element(
        find.byKey(const Key('forum-html-renderer-p1-fold-content')),
      ),
      same(nested),
    );
    await _tapText(tester, rootUrl);
    await _tapText(tester, nestedUrl);
    expect(events, [(2, rootUrl), (2, nestedUrl)]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shared comic-style post cards keep plain URLs unlinked', (
    tester,
  ) async {
    final container = _container();
    addTearDown(container.dispose);
    const plain = 'https://example.test/plain';
    const existing = 'https://example.test/linked';
    final events = <String>[];
    await tester.pumpWidget(
      _host(
        container,
        Builder(
          builder: (context) => SingleChildScrollView(
            child: ThreadPostCard(
              post: _post('<p>$plain</p><p><a href="$existing">Linked</a></p>'),
              imageReferer: null,
              palette: ThreadDetailNativePalette.resolve(Theme.of(context)),
              onOpenPostLink: events.add,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _tapText(tester, plain);
    expect(events, isEmpty);
    await _tapText(tester, 'Linked');
    expect(events, [existing]);
    final fragment = html_parser.parseFragment(_document(tester).preparedHtml);
    expect(fragment.querySelectorAll('a'), hasLength(1));
    expect(fragment.querySelector('a')!.attributes['href'], existing);
    expect(fragment.text, contains(plain));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'inline selection keeps prepared plain-text links without remounting and suppresses link taps while active',
    (tester) async {
      final container = _container();
      addTearDown(container.dispose);
      const url = 'https://bbs.yamibo.com/thread-123-2-1.html';
      final post = _post('<p>$url</p>');
      final openedLinks = <String>[];
      final hostKey = GlobalKey<_InlineSelectionTestHostState>();
      await tester.pumpWidget(
        _host(
          container,
          _InlineSelectionTestHost(
            key: hostKey,
            post: post,
            onOpenPostLink: openedLinks.add,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final beforeDocument = _document(tester);
      expect(
        html_parser
            .parseFragment(beforeDocument.preparedHtml)
            .querySelector('a')!
            .attributes['href'],
        url,
      );
      final beforeRendererElement = tester.element(
        find.byType(ForumHtmlWidgetPostRenderer),
      );

      await tester.longPress(find.text(post.author));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('thread-post-select-copy-action')));
      await tester.pumpAndSettle();

      expect(find.byType(SelectionArea), findsOneWidget);
      expect(_document(tester), same(beforeDocument));
      expect(
        tester.element(find.byType(ForumHtmlWidgetPostRenderer)),
        same(beforeRendererElement),
      );

      // Tapping the URL while inline selection is active must not navigate away.
      await _tapText(tester, url);
      await tester.pumpAndSettle();
      expect(openedLinks, isEmpty);

      // Exiting inline selection restores normal link tapping without remounting.
      hostKey.currentState!.exitSelection();
      await tester.pumpAndSettle();
      expect(find.byType(SelectionArea), findsNothing);
      await _tapText(tester, url);
      await tester.pumpAndSettle();
      expect(openedLinks, [url]);
      expect(tester.takeException(), isNull);
    },
  );

  for (final scenario in ['complete', 'leave', 'reselect']) {
    testWidgets('inline selection menu uses its own route session; $scenario', (
      tester,
    ) async {
      final locator = _Locator();
      final container = ProviderContainer(
        overrides: [
          forumHtmlReaderPreferencesRepositoryProvider.overrideWithValue(
            _PreferencesRepository(),
          ),
          threadPostLocatorProvider.overrideWithValue(locator),
        ],
      );
      addTearDown(container.dispose);
      final observer = _Observer();
      const url =
          'https://bbs.yamibo.com/forum.php?mod=redirect&goto=findpost&ptid=123&pid=456';
      final post = _post('<p>${const HtmlEscape().convert(url)}</p>');
      final hostKey = GlobalKey<_InlineSelectionTestHostState>();
      await tester.pumpWidget(
        _host(
          container,
          _InlineSelectionTestHost(key: hostKey, post: post),
          observers: [observer],
        ),
      );
      await tester.pumpAndSettle();
      await tester.longPress(find.text(post.author));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('thread-post-select-copy-action')));
      await tester.pumpAndSettle();
      final selection = tester.state<SelectionAreaState>(
        find.byType(SelectionArea),
      );
      final source = hostKey.currentContext!;
      final label = AppLocalizations.of(source).selectionOpenForumLink;
      selection.selectableRegion.selectAll(SelectionChangedCause.toolbar);
      await tester.pumpAndSettle();
      expect(find.text(label), findsOneWidget);
      observer.pushed.clear();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(find.text(label), findsNothing);
      expect(find.byType(SelectionArea), findsNothing);
      expect(locator.requests, hasLength(1));
      expect(observer.pushed, isEmpty);
      if (scenario == 'leave') {
        hostKey.currentState!.invalidateSession();
        await tester.pumpAndSettle();
      }
      if (scenario == 'reselect') {
        await tester.longPress(find.text(post.author));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('thread-post-select-copy-action')),
        );
        await tester.pumpAndSettle();
        tester
            .state<SelectionAreaState>(find.byType(SelectionArea))
            .selectableRegion
            .selectAll(SelectionChangedCause.toolbar);
        await tester.pumpAndSettle();
        observer.pushed.clear();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(locator.requests, hasLength(2));
        locator.requests.first.complete(
          const ApiSuccess(
            ThreadPostLocation(tid: '123', pid: '456', page: 2, url: ''),
          ),
        );
        await tester.idle();
        expect(observer.pushed, isEmpty);
      }
      locator.requests.last.complete(
        const ApiSuccess(
          ThreadPostLocation(tid: '123', pid: '456', page: 3, url: ''),
        ),
      );
      await tester.idle();
      if (scenario == 'leave') {
        expect(observer.pushed, isEmpty);
      } else {
        expect(observer.pushed, hasLength(1));
        final route = observer.pushed.single as MaterialPageRoute;
        final destination = route.builder(source) as ThreadDetailPage;
        expect(destination.tid, '123');
        expect(destination.targetPid, '456');
        expect(destination.initialPage, 3);
        Navigator.of(source).removeRoute(route);
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    });
  }
}

class _InlineSelectionTestHost extends ConsumerStatefulWidget {
  const _InlineSelectionTestHost({
    super.key,
    required this.post,
    this.onOpenPostLink,
  });

  final ThreadPost post;
  final ValueChanged<String>? onOpenPostLink;

  @override
  ConsumerState<_InlineSelectionTestHost> createState() =>
      _InlineSelectionTestHostState();
}

class _InlineSelectionTestHostState
    extends ConsumerState<_InlineSelectionTestHost> {
  final _selectionSession = ThreadPostNavigationSession();
  ThreadInlineSelectionTarget? _target;
  bool _alive = true;

  void exitSelection() {
    if (_target == null) return;
    setState(() => _target = null);
  }

  void invalidateSession() {
    _alive = false;
    _selectionSession.dispose();
  }

  @override
  void dispose() {
    _selectionSession.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selectionNavigation = ThreadPostNavigation(
      context: context,
      ref: ref,
      tid: '100',
      imageReferer: null,
      isCurrent: () => mounted && _alive,
      routeSession: _selectionSession,
    );
    return ThreadDetailContent(
      state: ThreadDetailPageState.initial(
        tid: '100',
        subject: 'fixture',
      ).copyWith(posts: [widget.post]),
      imageReferer: '',
      onLoadPreviousPage: () {},
      onLoadNextPage: () {},
      onLoadPageNumber: (_) {},
      onOpenAuthorProfile: (_) {},
      onOpenCommentAuthorProfile: (_) {},
      onCopyActionUrl: (_, _) {},
      onOpenPostLink: widget.onOpenPostLink ?? (_) {},
      onOpenPostActions: (_) {},
      onOpenPostActionsWithTrigger: (trigger) => unawaited(
        ThreadPostActions(
          context: context,
          ref: ref,
          target: const ThreadPostActionContext(
            tid: '100',
            fid: '33',
            subject: 'fixture',
            page: 1,
            capabilities: null,
          ),
          isCurrent: () => mounted && _alive,
          imageReferer: null,
        ).show(
          sourcePost: widget.post,
          displayPost: widget.post,
          onSelectText: () => setState(() {
            _target = ThreadInlineSelectionTarget(
              pid: widget.post.pid,
              zone: trigger.zone,
              chunkOrdinal: trigger.chunkOrdinal,
              session: Object(),
              initialSelectionPosition: trigger.globalPosition,
            );
          }),
        ),
      ),
      inlineSelectionTarget: _target,
      onExitInlineSelection: exitSelection,
      onOpenSelectedPostLink: selectionNavigation.openSelectedLink,
      isSelectionCurrent: () => mounted && _alive,
      onTogglePollOption: (_, _) {},
      onSubmitPollVote: (_) {},
    );
  }
}

ProviderContainer _container() => ProviderContainer(
  overrides: [
    forumHtmlReaderPreferencesRepositoryProvider.overrideWithValue(
      _PreferencesRepository(),
    ),
  ],
);

Widget _host(
  ProviderContainer container,
  Widget body, {
  double textScale = 1,
  List<NavigatorObserver> observers = const [],
}) => UncontrolledProviderScope(
  container: container,
  child: LocalizedTestApp(
    navigatorObservers: observers,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: Scaffold(body: body),
  ),
);

ThreadPost _post(String html) => ThreadPost(
  pid: 'p1',
  author: 'Author',
  authorId: '',
  message: html,
  number: 1,
  isFirst: false,
  dateline: 'date',
);

ThreadDetailContent _content(
  ThreadPost post,
  ValueChanged<String> onOpenLink,
) => ThreadDetailContent(
  state: ThreadDetailPageState.initial(
    tid: '100',
    subject: 'fixture',
  ).copyWith(posts: [post]),
  imageReferer: '',
  onLoadPreviousPage: () {},
  onLoadNextPage: () {},
  onLoadPageNumber: (_) {},
  onOpenAuthorProfile: (_) {},
  onOpenCommentAuthorProfile: (_) {},
  onCopyActionUrl: (_, _) {},
  onOpenPostLink: onOpenLink,
  onOpenPostActions: (_) {},
  onTogglePollOption: (_, _) {},
  onSubmitPollVote: (_) {},
);

ForumHtmlPreparedRenderDocument _document(WidgetTester tester) => tester
    .widget<ForumHtmlWidgetPostRenderer>(
      find.byType(ForumHtmlWidgetPostRenderer),
    )
    .preparedDocument!;

Future<void> _tapText(WidgetTester tester, String text) async {
  final richText = find
      .byWidgetPredicate(
        (widget) =>
            widget is RichText && widget.text.toPlainText().contains(text),
      )
      .first;
  await tester.ensureVisible(richText);
  final paragraph = tester.renderObject<RenderParagraph>(richText);
  final offset = paragraph.text.toPlainText().indexOf(text);
  final box = paragraph
      .getBoxesForSelection(
        TextSelection(baseOffset: offset, extentOffset: offset + 1),
      )
      .first;
  await tester.tapAt(paragraph.localToGlobal(box.toRect().center));
}

Iterable<(String, TextStyle)> _textSpans(WidgetTester tester) sync* {
  Iterable<(String, TextStyle)> visit(InlineSpan span, TextStyle parent) sync* {
    final style = parent.merge(span.style);
    if (span is TextSpan) {
      if (span.text != null) yield (span.text!, style);
      for (final child in span.children ?? const <InlineSpan>[]) {
        yield* visit(child, style);
      }
    }
  }

  for (final richText in tester.widgetList<RichText>(find.byType(RichText))) {
    yield* visit(richText.text, const TextStyle());
  }
}

class _PreferencesRepository implements ForumHtmlReaderPreferencesRepository {
  @override
  Future<ForumHtmlReaderPreferences> load() async =>
      ForumHtmlReaderPreferences.defaults();

  @override
  Future<void> save(ForumHtmlReaderPreferences preferences) async {}
}

class _Observer extends NavigatorObserver {
  final pushed = <Route<dynamic>>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushed.add(route);
  }
}

class _Locator implements ThreadPostLocator {
  final requests = <Completer<ApiResult<ThreadPostLocation>>>[];

  @override
  Future<ApiResult<ThreadPostLocation>> locate({
    required String tid,
    required String pid,
    required Uri sourceUri,
  }) {
    expect(tid, '123');
    expect(pid, '456');
    final request = Completer<ApiResult<ThreadPostLocation>>();
    requests.add(request);
    return request.future;
  }
}
