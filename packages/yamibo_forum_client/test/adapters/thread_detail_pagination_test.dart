import 'package:test/test.dart';
import 'package:yamibo_forum_client/yamibo_forum_client.dart';
import 'package:yamibo_forum_client/yamibo_forum_client_adapters.dart';
import 'package:yamibo_forum_client/src/adapters/thread_detail_snapshot_codec.dart';

void main() {
  final siteOrigin = Uri.parse('https://bbs.example.test');
  final parser = ThreadDetailHtmlParser(siteOrigin: siteOrigin);

  group('ThreadDetailHtmlParser pagination', () {
    test(
      'single-page mobile thread with deleted replies does not report hasMore',
      () {
        final detail = parser.parse(
          _mobileThreadHtml(
            tid: '100',
            views: 300,
            allReplies: 12,
            postIds: const ['101', '102', '103'],
          ),
          fallbackTid: '100',
          fallbackPage: 1,
        );

        expect(detail.currentPage, 1);
        expect(detail.lastPage, 1);
        expect(detail.previousPageUrl, isNull);
        expect(detail.nextPageUrl, isNull);
        expect(detail.hasMoreOverride, isFalse);
        expect(detail.hasMore, isFalse);
      },
    );

    test(
      'only-author single-page mobile thread ignores total thread allreplies',
      () {
        final detail = parser.parse(
          _mobileThreadHtml(
            tid: '100',
            views: 999,
            allReplies: 80,
            postIds: const ['101', '145'],
          ),
          fallbackTid: '100',
          fallbackPage: 1,
        );

        expect(detail.currentPage, 1);
        expect(detail.lastPage, 1);
        expect(detail.nextPageUrl, isNull);
        expect(detail.hasMore, isFalse);
      },
    );

    test(
      'out-of-range fallback page without pager still reports hasMore false',
      () {
        final detail = parser.parse(
          _mobileThreadHtml(
            tid: '100',
            views: 100,
            allReplies: 20,
            postIds: const ['101', '102'],
          ),
          fallbackTid: '100',
          fallbackPage: 2,
        );

        expect(detail.currentPage, 2);
        expect(detail.lastPage, isNull);
        expect(detail.nextPageUrl, isNull);
        expect(detail.hasMoreOverride, isFalse);
        expect(detail.hasMore, isFalse);
      },
    );

    test(
      'two-page mobile thread last page with omitted page=1 and label total reports no next page',
      () {
        final detail = parser.parse(
          _mobileThreadHtml(
            tid: '100',
            views: 500,
            allReplies: 35,
            postIds: const ['201', '202'],
            paginationHtml: '''
<div class="pg">
  <a href="forum.php?mod=viewthread&amp;tid=100" class="prev">上一页</a>
  <a href="forum.php?mod=viewthread&amp;tid=100">1</a>
  <strong>2</strong>
  <label><input type="text" name="custompage" value="2" /><span title="共 2 页"> / 2 页</span></label>
</div>
''',
          ),
          fallbackTid: '100',
          fallbackPage: 2,
        );

        expect(detail.currentPage, 2);
        expect(detail.lastPage, 2);
        expect(
          detail.previousPageUrl,
          'https://bbs.example.test/forum.php?mod=viewthread&tid=100',
        );
        expect(detail.nextPageUrl, isNull);
        expect(detail.hasMoreOverride, isFalse);
        expect(detail.hasMore, isFalse);
      },
    );

    test(
      'two-page mobile thread last page without label span or page=1 still caps at currentPage',
      () {
        final detail = parser.parse(
          _mobileThreadHtml(
            tid: '100',
            views: 500,
            allReplies: 35,
            postIds: const ['201', '202'],
            paginationHtml: '''
<div class="pg">
  <a href="forum.php?mod=viewthread&amp;tid=100" class="prev">上一页</a>
  <a href="forum.php?mod=viewthread&amp;tid=100">1</a>
  <strong>2</strong>
</div>
''',
          ),
          fallbackTid: '100',
          fallbackPage: 2,
        );

        expect(detail.currentPage, 2);
        expect(detail.lastPage, 2);
        expect(detail.nextPageUrl, isNull);
        expect(detail.hasMore, isFalse);
      },
    );

    test('multi-page Discuz 3.5 middle page parses exact totals and links', () {
      final detail = parser.parse(
        _mobileThreadHtml(
          tid: '100',
          views: 1000,
          allReplies: 250,
          postIds: const ['201', '202', '203'],
          paginationHtml: '''
<div class="pg">
  <a href="forum.php?mod=viewthread&amp;tid=100&amp;page=1" class="prev">上一页</a>
  <a href="forum.php?mod=viewthread&amp;tid=100&amp;page=1">1</a>
  <strong>2</strong>
  <a href="forum.php?mod=viewthread&amp;tid=100&amp;page=3">3</a>
  <a href="forum.php?mod=viewthread&amp;tid=100&amp;page=10" class="last">.. 10</a>
  <label><input type="text" name="custompage" value="2" /><span title="共 10 页"> / 10 页</span></label>
  <a href="forum.php?mod=viewthread&amp;tid=100&amp;page=3" class="nxt">下一页</a>
  <input type="hidden" name="multipage_url" id="multipage_url" value="https://bbs.example.test/thread-100-{page}-1.html" />
</div>
''',
        ),
        fallbackTid: '100',
        fallbackPage: 2,
      );

      expect(detail.currentPage, 2);
      expect(detail.lastPage, 10);
      expect(
        detail.previousPageUrl,
        'https://bbs.example.test/forum.php?mod=viewthread&tid=100&page=1',
      );
      expect(
        detail.nextPageUrl,
        'https://bbs.example.test/forum.php?mod=viewthread&tid=100&page=3',
      );
      expect(detail.hasMoreOverride, isTrue);
      expect(detail.hasMore, isTrue);
    });

    test(
      'rejects disabled javascript:, anchor, non-viewthread, wrong-tid, and non-advancing next links',
      () {
        for (final badHref in const <String>[
          'javascript:;',
          '#',
          'https://other.example/forum.php?mod=viewthread&tid=100&page=3',
          'forum.php?mod=misc&amp;action=commentmore&amp;tid=100&amp;pid=201&amp;page=3',
          'forum.php?mod=viewthread&amp;tid=999&amp;page=3',
          'forum.php?mod=viewthread&amp;tid=100&amp;page=2',
          'forum.php?mod=viewthread&amp;tid=100',
        ]) {
          final detail = parser.parse(
            _mobileThreadHtml(
              tid: '100',
              views: 200,
              allReplies: 40,
              postIds: const ['201'],
              paginationHtml:
                  '''
<div class="pg">
  <a href="forum.php?mod=viewthread&amp;tid=100&amp;page=1" class="prev">上一页</a>
  <strong>2</strong>
  <a href="$badHref" class="nxt">下一页</a>
</div>
''',
            ),
            fallbackTid: '100',
            fallbackPage: 2,
          );

          expect(detail.nextPageUrl, isNull, reason: 'href=$badHref');
          expect(detail.lastPage, 2, reason: 'href=$badHref');
          expect(detail.hasMore, isFalse, reason: 'href=$badHref');
        }
      },
    );

    test('ignores pagination markup nested inside post comments or body', () {
      final detail = parser.parse(
        _mobileThreadHtml(
          tid: '100',
          views: 120,
          allReplies: 10,
          postIds: const ['101', '102'],
          firstPostExtraHtml: '''
<div id="comment_101">
  <div class="pg">
    <strong>1</strong>
    <a href="forum.php?mod=misc&amp;action=commentmore&amp;tid=100&amp;pid=101&amp;page=2" class="nxt">下一页</a>
  </div>
</div>
''',
          firstPostMessageHtml: '''
<p>Body</p>
<div class="pg">
  <strong>1</strong>
  <a href="forum.php?mod=viewthread&amp;tid=100&amp;page=2" class="nxt">Fake Next</a>
</div>
''',
        ),
        fallbackTid: '100',
        fallbackPage: 1,
      );

      expect(detail.currentPage, 1);
      expect(detail.lastPage, 1);
      expect(detail.nextPageUrl, isNull);
      expect(detail.hasMore, isFalse);
    });

    test(
      'desktop thread detail last page with label span reports hasMore false',
      () {
        const html = '''
<html><body id="nv_forum" class="pg_viewthread">
  <div id="pgt" class="pgs mbm cl"><div class="pgt"><div class="pg">
    <a href="thread-100-1-1.html" class="prev">上一页</a>
    <a href="thread-100-1-1.html">1</a>
    <strong>2</strong>
    <label><input type="text" name="custompage" value="2" /><span title="共 2 页"> / 2 页</span></label>
  </div></div></div>
  <div id="postlist" class="pl bm">
    <table><tr><td class="pls"><div class="hm ptn"><span>查看:</span><span>100</span><span>回复:</span><span>32</span></div></td>
      <td class="plc vwthd"><h1 class="ts"><span id="thread_subject">Desktop thread</span></h1></td></tr></table>
    <div id="post_201"><table id="pid201" class="plhin"><tr>
      <td class="pls"><div class="authi"><a href="space-uid-10.html">Alice</a></div></td>
      <td class="plc"><div class="pi"><strong><a id="postnum201"><em>31</em><sup>#</sup></a></strong></div>
        <div class="pcb"><table><tr><td class="t_f" id="postmessage_201">Last post</td></tr></table></div>
      </td>
    </tr></table></div>
  </div>
</body></html>
''';
        final detail = parser.parse(html, fallbackTid: '100', fallbackPage: 2);

        expect(detail.currentPage, 2);
        expect(detail.lastPage, 2);
        expect(
          detail.previousPageUrl,
          'https://bbs.example.test/thread-100-1-1.html',
        );
        expect(detail.nextPageUrl, isNull);
        expect(detail.hasMore, isFalse);
      },
    );
  });

  group('ThreadDetailData and ThreadDetailSnapshotCodec pagination', () {
    test('hasMore retains heuristic fallback when hasMoreOverride is null', () {
      final apiData = ThreadDetailData(
        tid: '100',
        fid: '2',
        subject: 'API thread',
        author: 'Alice',
        replies: 20,
        views: 100,
        currentPage: 1,
        perPage: 20,
        posts: const [],
      );
      expect(apiData.hasMore, isTrue);

      final singlePageApiData = ThreadDetailData(
        tid: '100',
        fid: '2',
        subject: 'API thread',
        author: 'Alice',
        replies: 5,
        views: 100,
        currentPage: 1,
        perPage: 20,
        posts: const [],
      );
      expect(singlePageApiData.hasMore, isFalse);
    });

    test(
      'snapshot codec invalidates v2 snapshots and preserves hasMoreOverride',
      () {
        const codec = ThreadDetailSnapshotCodec();
        expect(codec.parserVersion, 3);
        expect(
          codec.canDecodeVersion(codecVersion: 1, parserVersion: 2),
          isFalse,
        );
        expect(
          codec.canDecodeVersion(codecVersion: 1, parserVersion: 3),
          isTrue,
        );

        final detail = parser.parse(
          _mobileThreadHtml(
            tid: '100',
            views: 300,
            allReplies: 50,
            postIds: const ['101'],
          ),
          fallbackTid: '100',
          fallbackPage: 1,
        );
        final restored = codec.decode(codec.encode(detail));
        expect(restored.lastPage, 1);
        expect(restored.hasMoreOverride, isFalse);
        expect(restored.hasMore, isFalse);
      },
    );
  });
}

String _mobileThreadHtml({
  required String tid,
  required int views,
  required int allReplies,
  required List<String> postIds,
  String paginationHtml = '',
  String firstPostExtraHtml = '',
  String firstPostMessageHtml = '<p>First post body</p>',
}) {
  final buffer = StringBuffer()
    ..writeln('<html><body id="forum" class="pg_viewthread">')
    ..writeln('<div class="viewthread">')
    ..writeln('  <div class="view_tit">Test thread</div>');
  for (var i = 0; i < postIds.length; i++) {
    final pid = postIds[i];
    final isFirst = i == 0;
    buffer.writeln(
      '  <div class="plc cl" id="pid$pid"><div class="display pi${isFirst ? ' pione' : ''}">',
    );
    buffer.writeln('    <ul class="authi">');
    buffer.writeln(
      '      <li class="mtit"><span class="z"><a href="home.php?mod=space&amp;uid=10">Alice</a></span><span class="y">${i + 1}#</span></li>',
    );
    buffer.writeln(
      '      <li class="mtime">${isFirst ? '<span class="y"><i class="dm-eye"></i><em>$views</em><i class="dm-chat-s"></i><em>$allReplies</em></span>' : ''}2026-11-28 12:00</li>',
    );
    buffer.writeln('    </ul>');
    buffer.writeln(
      '    <div class="message">${isFirst ? firstPostMessageHtml : '<p>Reply $i</p>'}</div>',
    );
    if (isFirst && firstPostExtraHtml.isNotEmpty) {
      buffer.writeln(firstPostExtraHtml);
    }
    buffer.writeln('  </div></div>');
  }
  buffer
    ..writeln('</div>')
    ..writeln(paginationHtml)
    ..writeln('</body></html>');
  return buffer.toString();
}
