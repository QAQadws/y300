import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:y300/app/content_rendering/native_forum_html_render_theme_factory.dart';
import 'package:y300/core/clipboard/clipboard_text_writer.dart';
import 'package:y300/features/content_rendering_shared/content_rendering.dart';
import 'package:y300/l10n/app_localizations.dart';
import 'package:y300/shared/widgets/forum_inline_selection_scope.dart';

import '../../test_support/localized_test_app.dart';

const _bodyKey = ValueKey('inline-selection-body');
const _forumUrl = 'https://bbs.yamibo.com/thread-456-1-1.html';

void main() {
  _testForPlatform(
    'inactive scope mounts no SelectionArea and preserves child State and layout across active toggles',
    (tester) async {
      final lifecycle = _ProbeLifecycle();
      final harnessKey = GlobalKey<_InlineHarnessState>();

      await tester.pumpWidget(
        LocalizedTestApp(
          home: Scaffold(
            body: _InlineHarness(
              key: harnessKey,
              child: _StatefulTextProbe(
                key: _bodyKey,
                text: 'alpha beta gamma',
                lifecycle: lifecycle,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(SelectionArea), findsNothing);
      expect(find.byType(SelectableRegion), findsNothing);
      expect(lifecycle.initCount, 1);
      expect(lifecycle.disposeCount, 0);

      // Mutate internal state (e.g. expanded collapse panel) before activation.
      await tester.tap(find.byKey(const ValueKey('probe-toggle')));
      await tester.pump();
      expect(find.text('expanded:true'), findsOneWidget);
      final inactiveSize = tester.getSize(find.byKey(_bodyKey));

      // Activate inline selection.
      harnessKey.currentState!.setActive(true);
      await tester.pumpAndSettle();

      expect(find.byType(SelectionArea), findsOneWidget);
      expect(lifecycle.initCount, 1);
      expect(lifecycle.disposeCount, 0);
      expect(find.text('expanded:true'), findsOneWidget);
      expect(tester.getSize(find.byKey(_bodyKey)), inactiveSize);

      // Deactivate inline selection.
      harnessKey.currentState!.setActive(false);
      await tester.pumpAndSettle();

      expect(find.byType(SelectionArea), findsNothing);
      expect(find.byType(SelectableRegion), findsNothing);
      expect(lifecycle.initCount, 1);
      expect(lifecycle.disposeCount, 0);
      expect(find.text('expanded:true'), findsOneWidget);
      expect(tester.getSize(find.byKey(_bodyKey)), inactiveSize);
    },
  );

  _testForPlatform(
    'entering active mode with initialSelectionPosition selects the tapped short paragraph, shows toolbar, and keeps later Select All intact',
    (tester) async {
      final harnessKey = GlobalKey<_InlineHarnessState>();
      final writer = _ControlledWriter();

      await tester.pumpWidget(
        LocalizedTestApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(24),
              child: _InlineHarness(
                key: harnessKey,
                writer: writer,
                child: const Text(
                  'alpha beta gamma\nsecond paragraph here',
                  key: _bodyKey,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final betaCenter = _charCenter(tester, 7); // inside first paragraph
      harnessKey.currentState!.setActive(
        true,
        initialPosition: betaCenter,
        session: Object(),
      );
      await tester.pumpAndSettle();

      expect(_selectedText(tester), 'alpha beta gamma');
      expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);

      // Subsequent Select All must select the full content across paragraphs.
      final region = _region(tester);
      region.selectAll(SelectionChangedCause.toolbar);
      await tester.pumpAndSettle();
      expect(_selectedText(tester), 'alpha beta gamma\nsecond paragraph here');
    },
  );

  _testForPlatform(
    'long paragraphs over the short-paragraph threshold auto-select the tapped visual line instead of the whole wall of text',
    (tester) async {
      final harnessKey = GlobalKey<_InlineHarnessState>();
      final longParagraph = List<String>.generate(
        28,
        (i) => 'segment$i',
      ).join(' ');
      expect(longParagraph.length, greaterThan(160));

      await tester.pumpWidget(
        LocalizedTestApp(
          home: Scaffold(
            body: SizedBox(
              width: 420,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: _InlineHarness(
                  key: harnessKey,
                  child: Text(longParagraph, key: _bodyKey),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final targetOffset = longParagraph.indexOf('segment10') + 3;
      harnessKey.currentState!.setActive(
        true,
        initialPosition: _charCenter(tester, targetOffset),
        session: Object(),
      );
      await tester.pumpAndSettle();

      final selected = _selectedText(tester).trim();
      expect(selected, contains('segment10'));
      expect(selected.length, greaterThan('segment10'.length));
      expect(selected.length, lessThan(longParagraph.length));
      expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
    },
  );

  _testForPlatform(
    'long paragraph visual-line selection at its first or last character does not spill into adjacent paragraphs',
    (tester) async {
      final harnessKey = GlobalKey<_InlineHarnessState>();
      const longKey = ValueKey('long-middle-paragraph');
      final longParagraph = List<String>.generate(
        28,
        (i) => 'segment$i',
      ).join(' ');

      await tester.pumpWidget(
        LocalizedTestApp(
          home: Scaffold(
            body: SizedBox(
              width: 420,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: _InlineHarness(
                  key: harnessKey,
                  child: Column(
                    key: _bodyKey,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('previous sibling paragraph'),
                      Text(longParagraph, key: longKey),
                      const Text('next sibling paragraph'),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Offset charLeftEdge(int offset) {
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.byKey(longKey),
            matching: find.byType(RichText),
          ),
        );
        final boxes = paragraph.getBoxesForSelection(
          TextSelection(baseOffset: offset, extentOffset: offset + 1),
        );
        return paragraph.localToGlobal(boxes.first.toRect().centerLeft);
      }

      Offset charRightEdge(int offset) {
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.byKey(longKey),
            matching: find.byType(RichText),
          ),
        );
        final boxes = paragraph.getBoxesForSelection(
          TextSelection(baseOffset: offset, extentOffset: offset + 1),
        );
        return paragraph.localToGlobal(boxes.first.toRect().centerRight);
      }

      // First character left edge (offset 0) must stay inside longParagraph.
      harnessKey.currentState!.setActive(
        true,
        initialPosition: charLeftEdge(0),
        session: Object(),
      );
      await tester.pumpAndSettle();
      final firstLine = _selectedText(tester).trim();
      expect(firstLine, startsWith('segment0'));
      expect(firstLine, isNot(contains('previous')));
      expect(firstLine.length, lessThan(longParagraph.length));

      // Last character right edge must stay inside longParagraph.
      harnessKey.currentState!.setActive(
        true,
        initialPosition: charRightEdge(longParagraph.length - 1),
        session: Object(),
      );
      await tester.pumpAndSettle();
      final lastLine = _selectedText(tester).trim();
      expect(lastLine, endsWith('segment27'));
      expect(lastLine, isNot(contains('next')));
      expect(lastLine.length, lessThan(longParagraph.length));
    },
  );

  _testForPlatform(
    'initialSelectionPosition outside scope clamps to nearest interior paragraph so toolbar always appears',
    (tester) async {
      final harnessKey = GlobalKey<_InlineHarnessState>();

      await tester.pumpWidget(
        LocalizedTestApp(
          home: Scaffold(
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 120),
                _InlineHarness(
                  key: harnessKey,
                  child: const Text('alpha beta', key: _bodyKey),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      harnessKey.currentState!.setActive(
        true,
        initialPosition: const Offset(10, 10),
        session: Object(),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(SelectionArea), findsOneWidget);
      expect(_selectedText(tester), 'alpha beta');
      expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
    },
  );

  _testForPlatform(
    'clearing an established selection exits inline mode automatically and empty non-text scope exits instead of trapping state',
    (tester) async {
      final harnessKey = GlobalKey<_InlineHarnessState>();
      var exitCalls = 0;

      await tester.pumpWidget(
        LocalizedTestApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(24),
              child: _InlineHarness(
                key: harnessKey,
                onExit: () => exitCalls++,
                child: const Text('alpha beta\ngamma delta', key: _bodyKey),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      harnessKey.currentState!.setActive(
        true,
        initialPosition: _charCenter(tester, 2),
        session: Object(),
      );
      await tester.pumpAndSettle();
      expect(_selectedText(tester), 'alpha beta');

      // Tapping unselected text inside the active scope collapses the selection
      // (start == end) via SelectableRegion._collapseSelectionAt and exits cleanly.
      await tester.tapAt(_charCenter(tester, 14));
      await tester.pumpAndSettle();
      expect(exitCalls, 1);
      expect(harnessKey.currentState!.active, isFalse);
      expect(find.byType(SelectionArea), findsNothing);

      // Activating a pure non-text child (e.g. image-only post) exits cleanly.
      final emptyKey = GlobalKey<_InlineHarnessState>();
      var emptyExits = 0;
      await tester.pumpWidget(
        LocalizedTestApp(
          home: Scaffold(
            body: _InlineHarness(
              key: emptyKey,
              onExit: () => emptyExits++,
              child: const SizedBox(width: 120, height: 80),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      emptyKey.currentState!.setActive(true, session: Object());
      await tester.pumpAndSettle();
      expect(emptyExits, 1);
      expect(emptyKey.currentState!.active, isFalse);
      expect(find.byType(SelectionArea), findsNothing);
    },
  );

  _testForPlatform(
    'successful Copy auto-exits selection mode while failed Copy stays open for retry',
    (tester) async {
      final harnessKey = GlobalKey<_InlineHarnessState>();
      final writer = _ControlledWriter();
      var exitCalls = 0;

      await tester.pumpWidget(
        LocalizedTestApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(24),
              child: _InlineHarness(
                key: harnessKey,
                writer: writer,
                onExit: () => exitCalls++,
                child: const Text('alpha beta gamma', key: _bodyKey),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final betaCenter = _charCenter(tester, 7);
      harnessKey.currentState!.setActive(
        true,
        initialPosition: betaCenter,
        session: Object(),
      );
      await tester.pumpAndSettle();
      expect(_selectedText(tester), 'alpha beta gamma');

      // First Copy fails -> keep selection mode & toolbar alive.
      _copyItem(tester).onPressed!();
      await tester.pump();
      expect(writer.writes, ['alpha beta gamma']);
      writer.completions.single.completeError(
        PlatformException(code: 'write_failed'),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(exitCalls, 0);
      expect(harnessKey.currentState!.active, isTrue);
      expect(_selectedText(tester), 'alpha beta gamma');
      expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);

      // Retry Copy succeeds -> clear selection & auto-exit.
      _copyItem(tester).onPressed!();
      await tester.pump();
      expect(writer.writes, ['alpha beta gamma', 'alpha beta gamma']);
      writer.completions.last.complete();
      await tester.pumpAndSettle();

      expect(exitCalls, 1);
      expect(harnessKey.currentState!.active, isFalse);
      expect(find.byType(SelectionArea), findsNothing);
      expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
    },
  );

  _testForPlatform(
    'default Copy without injected writer also auto-exits when exitOnCopy is enabled',
    (tester) async {
      final writes = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') writes.add(call);
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );

      final harnessKey = GlobalKey<_InlineHarnessState>();
      var exitCalls = 0;

      await tester.pumpWidget(
        LocalizedTestApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(24),
              child: _InlineHarness(
                key: harnessKey,
                onExit: () => exitCalls++,
                child: const Text('alpha beta', key: _bodyKey),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final alphaCenter = _charCenter(tester, 2);
      harnessKey.currentState!.setActive(
        true,
        initialPosition: alphaCenter,
        session: Object(),
      );
      await tester.pumpAndSettle();
      expect(_selectedText(tester), 'alpha beta');

      await tester.tap(
        find.text(
          MaterialLocalizations.of(_region(tester).context).copyButtonLabel,
        ),
      );
      await tester.pumpAndSettle();

      expect(writes, hasLength(1));
      expect(writes.single.arguments, {'text': 'alpha beta'});
      expect(exitCalls, 1);
      expect(harnessKey.currentState!.active, isFalse);
      expect(find.byType(SelectionArea), findsNothing);
    },
  );

  _testForPlatform(
    'opening a selected forum link exits inline mode while keeping its navigation lease valid until next activation',
    (tester) async {
      final harnessKey = GlobalKey<_InlineHarnessState>();
      final completion = Completer<void>();
      final opened = <String>[];
      bool Function()? lease;
      var exitCalls = 0;

      await tester.pumpWidget(
        LocalizedTestApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(24),
              child: _InlineHarness(
                key: harnessKey,
                resolver: (text) => text == _forumUrl ? text : null,
                open: (url, isCurrent) {
                  opened.add(url);
                  lease = isCurrent;
                  return completion.future;
                },
                onExit: () => exitCalls++,
                child: const Text(_forumUrl, key: _bodyKey),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      harnessKey.currentState!.setActive(true, session: Object());
      await tester.pumpAndSettle();
      _region(tester).selectAll(SelectionChangedCause.toolbar);
      await tester.pumpAndSettle();

      final openItem = _toolbar(tester).buttonItems!.last;
      expect(
        openItem.label,
        AppLocalizations.of(_region(tester).context).selectionOpenForumLink,
      );

      openItem.onPressed!();
      await tester.pumpAndSettle();

      expect(opened, [_forumUrl]);
      expect(exitCalls, 1);
      expect(harnessKey.currentState!.active, isFalse);
      expect(find.byType(SelectionArea), findsNothing);
      // Exiting inline selection was part of this committed open -> lease stays valid.
      expect(lease!(), isTrue);

      // Re-entering selection later retires the previous open lease.
      harnessKey.currentState!.setActive(true, session: Object());
      await tester.pumpAndSettle();
      expect(lease!(), isFalse);

      completion.complete();
      await tester.pumpAndSettle();
    },
  );

  _testForPlatform(
    'a no-op onExitRequested during Open does not prevent a later manual deactivation from retiring the lease',
    (tester) async {
      final completion = Completer<void>();
      bool Function()? lease;
      var active = true;
      late StateSetter updateHost;

      await tester.pumpWidget(
        LocalizedTestApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                updateHost = setState;
                return ForumInlineSelectionScope(
                  active: active,
                  resolveForumLink: (text) => text == _forumUrl ? text : null,
                  onOpenForumLink: (_, isCurrent) {
                    lease = isCurrent;
                    return completion.future;
                  },
                  // Deliberately leaves `active` true during Open.
                  onExitRequested: () {},
                  child: const Text(_forumUrl, key: _bodyKey),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      _region(tester).selectAll(SelectionChangedCause.toolbar);
      await tester.pumpAndSettle();
      _toolbar(tester).buttonItems!.last.onPressed!();
      await tester.pumpAndSettle();
      expect(lease!(), isTrue);

      // A later manual deactivation must still retire the pending open lease.
      updateHost(() => active = false);
      await tester.pumpAndSettle();
      expect(lease!(), isFalse);

      completion.complete();
      await tester.pumpAndSettle();
    },
  );

  _testForPlatform(
    'short tap outside exits selection mode while vertical drag outside keeps selection alive',
    (tester) async {
      final harnessKey = GlobalKey<_InlineHarnessState>();
      var exitCalls = 0;

      await tester.pumpWidget(
        LocalizedTestApp(
          home: Scaffold(
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: _InlineHarness(
                    key: harnessKey,
                    onExit: () => exitCalls++,
                    child: const Text('alpha beta gamma', key: _bodyKey),
                  ),
                ),
                const Expanded(
                  child: ColoredBox(
                    key: ValueKey('outside-area'),
                    color: Colors.transparent,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final betaCenter = _charCenter(tester, 7);
      harnessKey.currentState!.setActive(
        true,
        initialPosition: betaCenter,
        session: Object(),
      );
      await tester.pumpAndSettle();
      expect(_selectedText(tester), 'alpha beta gamma');

      // Drag outside (like scrolling a list) must NOT exit selection mode.
      await tester.drag(
        find.byKey(const ValueKey('outside-area')),
        const Offset(0, -80),
      );
      await tester.pumpAndSettle();
      expect(exitCalls, 0);
      expect(harnessKey.currentState!.active, isTrue);
      expect(_selectedText(tester), 'alpha beta gamma');

      // Short tap outside exits selection mode.
      await tester.tap(find.byKey(const ValueKey('outside-area')));
      await tester.pumpAndSettle();
      expect(exitCalls, 1);
      expect(harnessKey.currentState!.active, isFalse);
      expect(find.byType(SelectionArea), findsNothing);
    },
  );

  _testForPlatform(
    'HTML renderer keeps expanded collapse panel across inline selection toggle and auto-selects word inside HTML',
    (tester) async {
      final harnessKey = GlobalKey<_InlineHarnessState>();
      final writer = _ControlledWriter();
      const html =
          '<p>alpha beta gamma</p>'
          '<div id="fold" class="showcollapse_box">'
          '<div class="showcollapse_title">Details</div>'
          '<div class="showcollapse_content"><p>hidden secret line</p></div>'
          '</div>';
      const preparer = DefaultForumHtmlRenderPreparer();
      final theme = const ForumHtmlRenderThemeFactory().fromNativeTheme(
        theme: ThemeData.light(),
      );
      final prepared = preparer.prepare(
        html: html,
        preferences: ForumHtmlReaderPreferences.defaults(),
        theme: theme,
        sourceId: 'inline-collapse-test',
        threadId: '100',
        imageCacheOwnerId: '100',
      );

      await tester.pumpWidget(
        LocalizedTestApp(
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: _InlineHarness(
                key: harnessKey,
                writer: writer,
                child: ForumHtmlRenderer(
                  key: _bodyKey,
                  preparedDocument: prepared,
                  sourceId: 'inline-collapse-test',
                  theme: theme,
                  options: const ForumHtmlRenderOptions(
                    fontScale: 1,
                    lineHeightScale: 1.5,
                    paragraphSpacing: 12,
                    preserveAuthorFontSize: true,
                  ),
                  labels: const ForumHtmlCollapseLabels(
                    fallbackTitle: 'Collapse',
                    expandedSemanticsLabel: 'Expanded',
                    collapsedSemanticsLabel: 'Collapsed',
                  ),
                  buildAsync: false,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Expand the collapse panel first.
      final expandedText = find.textContaining(
        'hidden secret line',
        findRichText: true,
      );
      expect(expandedText, findsNothing);
      await tester.tap(
        find.byKey(
          const Key('forum-html-collapse-toggle-inline-collapse-test-fold'),
        ),
      );
      await tester.pumpAndSettle();
      expect(expandedText, findsOneWidget);

      // Locate 'beta' inside the rendered HTML RichText and activate inline selection there.
      final betaCenter = _charCenter(tester, 7);
      harnessKey.currentState!.setActive(
        true,
        initialPosition: betaCenter,
        session: Object(),
      );
      await tester.pumpAndSettle();

      // Collapse stayed expanded and the tapped short paragraph was selected.
      expect(expandedText, findsOneWidget);
      expect(_selectedText(tester), 'alpha beta gamma');
      expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);

      // Copying exits inline selection while keeping the collapse panel expanded.
      _copyItem(tester).onPressed!();
      writer.completions.single.complete();
      await tester.pumpAndSettle();

      expect(writer.writes, ['alpha beta gamma']);
      expect(harnessKey.currentState!.active, isFalse);
      expect(expandedText, findsOneWidget);
    },
  );

  _testForPlatform(
    'keepAliveWhenActive keeps an active sliver item mounted while scrolled far off-screen and releases on exit',
    (tester) async {
      final lifecycle = _ProbeLifecycle();
      final harnessKey = GlobalKey<_InlineHarnessState>();
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        LocalizedTestApp(
          home: Scaffold(
            body: CustomScrollView(
              controller: controller,
              scrollCacheExtent: const ScrollCacheExtent.pixels(100),
              slivers: [
                SliverList(
                  delegate: SliverChildBuilderDelegate((context, index) {
                    if (index == 0) {
                      return SizedBox(
                        height: 120,
                        child: _InlineHarness(
                          key: harnessKey,
                          child: _StatefulTextProbe(
                            key: _bodyKey,
                            text: 'item zero',
                            lifecycle: lifecycle,
                          ),
                        ),
                      );
                    }
                    return SizedBox(
                      height: 200,
                      child: Text('filler item $index'),
                    );
                  }, childCount: 25),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(lifecycle.initCount, 1);
      expect(lifecycle.disposeCount, 0);

      // Activate item 0 and scroll far away -> stays alive.
      harnessKey.currentState!.setActive(true, session: Object());
      await tester.pumpAndSettle();
      controller.jumpTo(2000);
      await tester.pumpAndSettle();
      expect(lifecycle.disposeCount, 0);

      // Exit selection while still off-screen -> sliver can now recycle item 0.
      harnessKey.currentState!.setActive(false);
      await tester.pumpAndSettle();
      expect(lifecycle.disposeCount, 1);
    },
  );

  _testForPlatform(
    'late Copy completion after a newer selection neither clears it nor auto-exits',
    (tester) async {
      final harnessKey = GlobalKey<_InlineHarnessState>();
      final writer = _ControlledWriter();
      var exitCalls = 0;

      await tester.pumpWidget(
        LocalizedTestApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.fromLTRB(24, 120, 24, 24),
              child: _InlineHarness(
                key: harnessKey,
                writer: writer,
                onExit: () => exitCalls++,
                child: const Text('first\nsecond', key: _bodyKey),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      harnessKey.currentState!.setActive(
        true,
        initialPosition: _charCenter(tester, 2),
        session: Object(),
      );
      await tester.pumpAndSettle();
      expect(_selectedText(tester), 'first');

      _copyItem(tester).onPressed!();
      await tester.pump();
      expect(writer.writes, ['first']);

      // User selects a different word before the first write completes.
      await tester.longPressAt(_charCenter(tester, 8));
      await tester.pumpAndSettle();
      expect(_selectedText(tester), 'second');

      writer.completions.single.complete();
      await tester.pumpAndSettle();

      expect(exitCalls, 0);
      expect(harnessKey.currentState!.active, isTrue);
      expect(_selectedText(tester), 'second');
      expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
    },
  );

  _testForPlatform(
    'updating selectionSession while active re-selects the new initialSelectionPosition',
    (tester) async {
      final harnessKey = GlobalKey<_InlineHarnessState>();

      await tester.pumpWidget(
        LocalizedTestApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(24),
              child: _InlineHarness(
                key: harnessKey,
                child: const Text('alpha beta\ngamma delta', key: _bodyKey),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      harnessKey.currentState!.setActive(
        true,
        initialPosition: _charCenter(tester, 2),
        session: Object(),
      );
      await tester.pumpAndSettle();
      expect(_selectedText(tester), 'alpha beta');

      harnessKey.currentState!.setActive(
        true,
        initialPosition: _charCenter(tester, 13),
        session: Object(),
      );
      await tester.pumpAndSettle();
      expect(_selectedText(tester), 'gamma delta');
      expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
    },
  );

  _testForPlatform(
    'tapping overflow More button on a narrow toolbar does not trigger tap-outside exit',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(300, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final harnessKey = GlobalKey<_InlineHarnessState>();
      final opened = <String>[];
      var exitCalls = 0;

      await tester.pumpWidget(
        LocalizedTestApp(
          locale: const Locale('zh', 'TW'),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.8)),
            child: child!,
          ),
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: _InlineHarness(
                key: harnessKey,
                resolver: (text) => text == _forumUrl ? text : null,
                open: (url, _) async => opened.add(url),
                onExit: () => exitCalls++,
                child: const Text(_forumUrl, key: _bodyKey),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      harnessKey.currentState!.setActive(true, session: Object());
      await tester.pumpAndSettle();
      _region(tester).selectAll(SelectionChangedCause.toolbar);
      await tester.pumpAndSettle();

      final label = AppLocalizations.of(_region(tester).context)
          .selectionOpenForumLink;
      if (find.text(label).evaluate().isEmpty) {
        await tester.tap(
          find.byTooltip(
            MaterialLocalizations.of(_region(tester).context).moreButtonTooltip,
          ),
        );
        await tester.pumpAndSettle();
        // Expanding the overflow menu must NOT exit inline selection!
        expect(exitCalls, 0);
        expect(harnessKey.currentState!.active, isTrue);
      }

      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(opened, [_forumUrl]);
      expect(exitCalls, 1);
      expect(harnessKey.currentState!.active, isFalse);
    },
  );

  _testForPlatform(
    'custom menu preserves default item types, labels and order before localized Open',
    (tester) async {
      final harnessKey = GlobalKey<_InlineHarnessState>();
      final writer = _ControlledWriter();
      await tester.pumpWidget(
        LocalizedTestApp(
          locale: const Locale('en'),
          home: Scaffold(
            body: _InlineHarness(
              key: harnessKey,
              writer: writer,
              resolver: (text) => text == _forumUrl ? text : null,
              open: (_, _) async {},
              child: const Text(_forumUrl, key: _bodyKey),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      harnessKey.currentState!.setActive(true, session: Object());
      await tester.pumpAndSettle();
      _region(tester).selectAll(SelectionChangedCause.toolbar);
      await tester.pumpAndSettle();

      final region = _region(tester);
      final toolbar = _toolbar(tester);
      final defaults = region.contextMenuButtonItems;
      final actual = toolbar.buttonItems!.take(defaults.length).toList();
      expect(
        actual.map((item) => item.type),
        defaults.map((item) => item.type),
      );
      expect(
        actual.map((item) => item.label),
        defaults.map((item) => item.label),
      );
      expect(toolbar.buttonItems, hasLength(defaults.length + 1));
      expect(toolbar.buttonItems!.last.type, ContextMenuButtonType.custom);
      expect(
        toolbar.buttonItems!.last.label,
        AppLocalizations.of(region.context).selectionOpenForumLink,
      );
      expect(writer.writes, isEmpty);
    },
  );

  _testForPlatform(
    'Copy writes once while pending and clears Android selection when exitOnCopy is false',
    (tester) async {
      final harnessKey = GlobalKey<_InlineHarnessState>();
      final writer = _ControlledWriter();
      const text = '分享 😀 $_forumUrl\n';
      await tester.pumpWidget(
        LocalizedTestApp(
          home: Scaffold(
            body: _InlineHarness(
              key: harnessKey,
              writer: writer,
              exitOnCopy: false,
              child: const Text(text, key: _bodyKey),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      harnessKey.currentState!.setActive(true, session: Object());
      await tester.pumpAndSettle();
      _region(tester).selectAll(SelectionChangedCause.toolbar);
      await tester.pumpAndSettle();

      final copy = _copyItem(tester);
      copy.onPressed!();
      copy.onPressed!();
      await tester.pump();
      expect(writer.writes, [text]);
      expect(_selectedText(tester), text);
      expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);

      writer.completions.single.complete();
      await tester.pumpAndSettle();
      expect(writer.writes, [text]);
      expect(_selectedText(tester), isEmpty);
      expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
    },
  );

  _testForPlatform('same text at a different position retires the old menu', (
    tester,
  ) async {
    final harnessKey = GlobalKey<_InlineHarnessState>();
    final writer = _ControlledWriter();
    await tester.pumpWidget(
      LocalizedTestApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.fromLTRB(24, 120, 24, 24),
            child: _InlineHarness(
              key: harnessKey,
              writer: writer,
              exitOnCopy: false,
              child: const Text('same\nother\nsame', key: _bodyKey),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    harnessKey.currentState!.setActive(
      true,
      initialPosition: _charCenter(tester, 1),
      session: Object(),
    );
    await tester.pumpAndSettle();
    final oldCopy = _copyItem(tester);
    expect(_selectedText(tester), 'same');

    await tester.longPressAt(_charCenter(tester, 12));
    await tester.pumpAndSettle();
    expect(_selectedText(tester), 'same');

    oldCopy.onPressed!();
    expect(writer.writes, isEmpty);
    _copyItem(tester).onPressed!();
    expect(writer.writes, ['same']);
    writer.completions.single.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  _testForPlatform(
    'removed scope rejects saved menu actions and ignores late Copy completion',
    (tester) async {
      final harnessKey = GlobalKey<_InlineHarnessState>();
      final writer = _ControlledWriter();
      final opened = <String>[];
      await tester.pumpWidget(
        LocalizedTestApp(
          home: Scaffold(
            body: _InlineHarness(
              key: harnessKey,
              writer: writer,
              resolver: (text) => text,
              open: (url, _) async => opened.add(url),
              child: const Text(_forumUrl, key: _bodyKey),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      harnessKey.currentState!.setActive(true, session: Object());
      await tester.pumpAndSettle();
      _region(tester).selectAll(SelectionChangedCause.toolbar);
      await tester.pumpAndSettle();

      final copy = _copyItem(tester);
      final open = _toolbar(tester).buttonItems!.last;
      copy.onPressed!();
      await tester.pumpWidget(const LocalizedTestApp(home: SizedBox.shrink()));
      await tester.pumpAndSettle();

      copy.onPressed!();
      open.onPressed!();
      writer.completions.single.complete();
      await tester.pumpAndSettle();
      expect(writer.writes, [_forumUrl]);
      expect(opened, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  _testForPlatform(
    'saved Open rechecks current selection and local classification without navigation',
    (tester) async {
      final harnessKey = GlobalKey<_InlineHarnessState>();
      final opened = <String>[];
      var eligible = true;
      await tester.pumpWidget(
        LocalizedTestApp(
          home: Scaffold(
            body: _InlineHarness(
              key: harnessKey,
              resolver: (text) => eligible ? text : null,
              open: (url, _) async => opened.add(url),
              exitOnOpenLink: false,
              exitOnSelectionCleared: false,
              child: const Text(_forumUrl, key: _bodyKey),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      harnessKey.currentState!.setActive(true, session: Object());
      await tester.pumpAndSettle();
      _region(tester).selectAll(SelectionChangedCause.toolbar);
      await tester.pumpAndSettle();

      final open = _toolbar(tester).buttonItems!.last;
      eligible = false;
      open.onPressed!();
      await tester.pump();
      expect(opened, isEmpty);
      expect(_selectedText(tester), _forumUrl);

      eligible = true;
      _region(tester).clearSelection();
      await tester.pumpAndSettle();
      _region(tester).selectAll(SelectionChangedCause.toolbar);
      await tester.pumpAndSettle();
      open.onPressed!();
      await tester.pump();
      expect(opened, isEmpty);
      expect(_selectedText(tester), _forumUrl);
    },
  );

  _testForPlatform('source validity gates saved Copy and Open actions', (
    tester,
  ) async {
    final harnessKey = GlobalKey<_InlineHarnessState>();
    var current = true;
    final writer = _ControlledWriter();
    final opened = <String>[];
    await tester.pumpWidget(
      LocalizedTestApp(
        home: Scaffold(
          body: _InlineHarness(
            key: harnessKey,
            writer: writer,
            resolver: (text) => text,
            open: (url, _) async => opened.add(url),
            isCurrent: () => current,
            child: const Text(_forumUrl, key: _bodyKey),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    harnessKey.currentState!.setActive(true, session: Object());
    await tester.pumpAndSettle();
    _region(tester).selectAll(SelectionChangedCause.toolbar);
    await tester.pumpAndSettle();

    final copy = _copyItem(tester);
    final open = _toolbar(tester).buttonItems!.last;
    current = false;
    copy.onPressed!();
    open.onPressed!();
    await tester.pump();
    expect(writer.writes, isEmpty);
    expect(opened, isEmpty);
    expect(_selectedText(tester), _forumUrl);
  });

  for (final platform in [
    TargetPlatform.iOS,
    TargetPlatform.windows,
    TargetPlatform.fuchsia,
  ]) {
    _testForPlatform(
      'successful Copy preserves ${platform.name} selection cleanup semantics when exitOnCopy is false',
      (tester) async {
        final harnessKey = GlobalKey<_InlineHarnessState>();
        final writer = _ControlledWriter();
        await tester.pumpWidget(
          LocalizedTestApp(
            home: Scaffold(
              body: _InlineHarness(
                key: harnessKey,
                writer: writer,
                exitOnCopy: false,
                child: const Text('first second', key: _bodyKey),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        harnessKey.currentState!.setActive(true, session: Object());
        await tester.pumpAndSettle();
        _region(tester).selectAll(SelectionChangedCause.toolbar);
        await tester.pumpAndSettle();

        _copyItem(tester).onPressed!();
        expect(_selectedText(tester), 'first second');
        writer.completions.single.complete();
        await tester.pumpAndSettle();

        expect(writer.writes, ['first second']);
        expect(
          _selectedText(tester),
          platform == TargetPlatform.fuchsia ? isEmpty : 'first second',
        );
        expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
        expect(tester.takeException(), isNull);
      },
      platform: platform,
    );
  }
  _testForPlatform(
    'Discuz multi-line code blocks exclude line numbers from selection and stay continuous when dragging across adjacent code blocks',
    (tester) async {
      final harnessKey = GlobalKey<_InlineHarnessState>();
      final writer = _ControlledWriter();
      const html = '''
<div class="blockcode"><div id="code_KaB"><ol><li>[hide]用这个格式包裹你想隐藏的内容[/hide]</ol></div><em onclick="copycode(getID('code_KaB'));">复制代码</em></div><div class="blockcode"><div id="code_E58"><ol><li>[hide]<br />
<li>电脑版也可以点击右上角第二行第二列的锁<br />
<li>[/hide]</ol></div><em onclick="copycode(getID('code_E58'));">复制代码</em></div>
''';

      tester.view.physicalSize = const Size(600, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      const preparer = DefaultForumHtmlRenderPreparer();
      final theme = const ForumHtmlRenderThemeFactory().fromNativeTheme(
        theme: ThemeData.light(),
      );
      final prepared = preparer.prepare(
        html: html,
        preferences: ForumHtmlReaderPreferences.defaults(),
        theme: theme,
        sourceId: 'inline-code-block-test',
        threadId: '100',
        imageCacheOwnerId: '100',
      );

      await tester.pumpWidget(
        LocalizedTestApp(
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: _InlineHarness(
                key: harnessKey,
                writer: writer,
                child: ForumHtmlRenderer(
                  key: _bodyKey,
                  preparedDocument: prepared,
                  sourceId: 'inline-code-block-test',
                  theme: theme,
                  options: const ForumHtmlRenderOptions(
                    fontScale: 1,
                    lineHeightScale: 1.5,
                    paragraphSpacing: 12,
                    preserveAuthorFontSize: true,
                    preserveAuthorFontFamily: true,
                  ),
                  labels: const ForumHtmlCollapseLabels(
                    fallbackTitle: 'Collapse',
                    expandedSemanticsLabel: 'Expanded',
                    collapsedSemanticsLabel: 'Collapsed',
                  ),
                  buildAsync: false,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final block1Paragraph = tester
          .renderObjectList<RenderParagraph>(
            find.descendant(
              of: find.byKey(_bodyKey),
              matching: find.byType(RichText),
            ),
          )
          .firstWhere((p) => p.text.toPlainText().contains('用这个格式包裹你想隐藏的内容'));

      // Verify Discuz trailing `<br />\n` inside `<li>` does not inflate height
      // into extra blank lines.
      final line1Paragraph = tester
          .renderObjectList<RenderParagraph>(
            find.descendant(
              of: find.byKey(_bodyKey),
              matching: find.byType(RichText),
            ),
          )
          .firstWhere((p) => p.text.toPlainText() == '[hide]');
      expect(line1Paragraph.text.toPlainText(), '[hide]');

      // Enter inline selection on block 1.
      final block1Center = block1Paragraph.localToGlobal(
        block1Paragraph.size.center(Offset.zero),
      );
      harnessKey.currentState!.setActive(
        true,
        initialPosition: block1Center,
        session: Object(),
      );
      await tester.pumpAndSettle();
      expect(_selectedText(tester), '[hide]用这个格式包裹你想隐藏的内容[/hide]');

      // Drag the real end selection handle down into line 3 of block 2.
      final activeLine3Paragraph = tester
          .renderObjectList<RenderParagraph>(
            find.descendant(
              of: find.byKey(_bodyKey),
              matching: find.byType(RichText),
            ),
          )
          .firstWhere((p) => p.text.toPlainText().trim() == '[/hide]');
      final rootContainer = tester.widget<SelectionContainer>(
        find
            .descendant(
              of: find.byType(SelectionArea),
              matching: find.byType(SelectionContainer),
            )
            .first,
      );
      final endPoint = rootContainer.delegate!.value.endSelectionPoint!;
      final regionBox = tester.renderObject<RenderBox>(
        find.byType(SelectableRegion),
      );
      final endHandleStart =
          regionBox.localToGlobal(endPoint.localPosition) + const Offset(4, 10);
      final line3End = activeLine3Paragraph.localToGlobal(
        Offset(
          activeLine3Paragraph.size.width + 4,
          activeLine3Paragraph.size.height + 10,
        ),
      );
      final gesture = await tester.startGesture(endHandleStart);
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveTo(line3End);
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(
        _selectedText(tester),
        '[hide]用这个格式包裹你想隐藏的内容[/hide][hide]电脑版也可以点击右上角第二行第二列的锁[/hide]',
      );

      _copyItem(tester).onPressed!();
      await tester.pump();
      expect(writer.writes, hasLength(1));
      final copied = writer.writes.single;
      expect(copied, contains('[hide]用这个格式包裹你想隐藏的内容[/hide]'));
      expect(copied, contains('[hide]\n电脑版也可以点击右上角第二行第二列的锁\n[/hide]'));
      expect(copied, isNot(contains('1.')));
      expect(copied, isNot(contains('2.')));
      expect(copied, isNot(contains('3.')));
      writer.completions.single.complete();
      await tester.pumpAndSettle();

      // Now test the reverse direction: start on line 3 (`[/hide]`) and drag
      // the start handle UP to block 1!
      final line3ParagraphBeforeReverse = tester
          .renderObjectList<RenderParagraph>(
            find.descendant(
              of: find.byKey(_bodyKey),
              matching: find.byType(RichText),
            ),
          )
          .firstWhere((p) => p.text.toPlainText().trim() == '[/hide]');
      harnessKey.currentState!.setActive(
        true,
        initialPosition: line3ParagraphBeforeReverse.localToGlobal(
          line3ParagraphBeforeReverse.size.center(Offset.zero),
        ),
        session: Object(),
      );
      await tester.pumpAndSettle();
      expect(_selectedText(tester), '[/hide]');

      final activeBlock1ForReverse = tester
          .renderObjectList<RenderParagraph>(
            find.descendant(
              of: find.byKey(_bodyKey),
              matching: find.byType(RichText),
            ),
          )
          .firstWhere((p) => p.text.toPlainText().contains('用这个格式包裹你想隐藏的内容'));
      final rootContainer2 = tester.widget<SelectionContainer>(
        find
            .descendant(
              of: find.byType(SelectionArea),
              matching: find.byType(SelectionContainer),
            )
            .first,
      );
      final startPoint = rootContainer2.delegate!.value.startSelectionPoint!;
      final regionBox2 = tester.renderObject<RenderBox>(
        find.byType(SelectableRegion),
      );
      final startHandlePos =
          regionBox2.localToGlobal(startPoint.localPosition) +
          const Offset(-4, 10);
      final block1StartTarget = activeBlock1ForReverse.localToGlobal(
        Offset(-4, activeBlock1ForReverse.size.height + 10),
      );
      final reverseGesture = await tester.startGesture(startHandlePos);
      await tester.pump(const Duration(milliseconds: 50));
      await reverseGesture.moveTo(block1StartTarget);
      await tester.pump(const Duration(milliseconds: 50));
      await reverseGesture.up();
      await tester.pumpAndSettle();

      expect(
        _selectedText(tester),
        '[hide]用这个格式包裹你想隐藏的内容[/hide][hide]电脑版也可以点击右上角第二行第二列的锁[/hide]',
      );
    },
  );
}

void _testForPlatform(
  String description,
  WidgetTesterCallback body, {
  TargetPlatform platform = TargetPlatform.android,
}) =>
    testWidgets(description, body, variant: TargetPlatformVariant({platform}));

class _ProbeLifecycle {
  int initCount = 0;
  int disposeCount = 0;
}

class _StatefulTextProbe extends StatefulWidget {
  const _StatefulTextProbe({
    super.key,
    required this.text,
    required this.lifecycle,
  });

  final String text;
  final _ProbeLifecycle lifecycle;

  @override
  State<_StatefulTextProbe> createState() => _StatefulTextProbeState();
}

class _StatefulTextProbeState extends State<_StatefulTextProbe> {
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    widget.lifecycle.initCount++;
  }

  @override
  void dispose() {
    widget.lifecycle.disposeCount++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.text),
        GestureDetector(
          key: const ValueKey('probe-toggle'),
          onTap: () => setState(() => _expanded = !_expanded),
          child: Text('expanded:$_expanded'),
        ),
      ],
    );
  }
}

class _InlineHarness extends StatefulWidget {
  const _InlineHarness({
    super.key,
    required this.child,
    this.writer,
    this.resolver,
    this.open,
    this.isCurrent,
    this.exitOnCopy = true,
    this.exitOnOpenLink = true,
    this.exitOnSelectionCleared = true,
    this.onExit,
  });

  final Widget child;
  final ClipboardTextWriter? writer;
  final String? Function(String)? resolver;
  final ForumSelectionLinkOpener? open;
  final bool Function()? isCurrent;
  final bool exitOnCopy;
  final bool exitOnOpenLink;
  final bool exitOnSelectionCleared;
  final VoidCallback? onExit;

  @override
  State<_InlineHarness> createState() => _InlineHarnessState();
}

class _InlineHarnessState extends State<_InlineHarness> {
  bool active = false;
  Object? _session;
  Offset? _initialPosition;

  void setActive(bool value, {Offset? initialPosition, Object? session}) {
    setState(() {
      active = value;
      _initialPosition = value ? initialPosition : null;
      _session = value ? session : null;
    });
  }

  void _handleExit() {
    widget.onExit?.call();
    if (active) {
      setState(() {
        active = false;
        _initialPosition = null;
        _session = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ForumInlineSelectionScope(
      active: active,
      selectionSession: _session,
      initialSelectionPosition: _initialPosition,
      clipboardTextWriter: widget.writer,
      resolveForumLink: widget.resolver,
      onOpenForumLink: widget.open,
      isCurrent: widget.isCurrent,
      exitOnCopy: widget.exitOnCopy,
      exitOnOpenLink: widget.exitOnOpenLink,
      exitOnSelectionCleared: widget.exitOnSelectionCleared,
      onExitRequested: _handleExit,
      child: widget.child,
    );
  }
}

SelectableRegionState _region(WidgetTester tester) =>
    tester.state<SelectableRegionState>(find.byType(SelectableRegion));

AdaptiveTextSelectionToolbar _toolbar(WidgetTester tester) =>
    tester.widget<AdaptiveTextSelectionToolbar>(
      find.byType(AdaptiveTextSelectionToolbar),
    );

ContextMenuButtonItem _copyItem(WidgetTester tester) =>
    _toolbar(tester).buttonItems!
        .singleWhere((item) => item.type == ContextMenuButtonType.copy);

RenderParagraph _firstParagraph(WidgetTester tester) => tester
    .renderObjectList<RenderParagraph>(
      find.descendant(
        of: find.byKey(_bodyKey),
        matching: find.byType(RichText),
      ),
    )
    .first;

Offset _charCenter(WidgetTester tester, int offset) {
  final paragraph = _firstParagraph(tester);
  final boxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: offset, extentOffset: offset + 1),
  );
  return paragraph.localToGlobal(boxes.single.toRect().center);
}

String _selectedText(WidgetTester tester) {
  final paragraphs = tester.renderObjectList<RenderParagraph>(
    find.descendant(of: find.byKey(_bodyKey), matching: find.byType(RichText)),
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

class _ControlledWriter implements ClipboardTextWriter {
  final writes = <String>[];
  final completions = <Completer<void>>[];

  @override
  Future<void> writeText(String text) {
    writes.add(text);
    final completion = Completer<void>();
    completions.add(completion);
    return completion.future;
  }
}
