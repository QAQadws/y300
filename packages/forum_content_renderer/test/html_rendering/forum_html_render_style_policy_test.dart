import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:forum_content_renderer/forum_content_renderer.dart';
import 'render_test_support.dart';

void main() {
  test(
    'reader font policy removes author families but retains other styling',
    () {
      final policy = _policy(
        renderTestOptions.copyWith(preserveAuthorFontFamily: false),
      );
      final result = _prepareHtml(
        policy,
        '<p style="font-family: MissingAuthorFont !important; font-size: 24px; '
        'font-weight: 700; font-style: italic; color: red; text-align: center">'
        '<font face="Tahoma" size="5" color="#f00">正文</font></p>',
      );
      expect(result, isNot(contains('font-family')));
      expect(result, isNot(contains('face=')));
      expect(result, contains('font-size: 24px'));
      expect(result, contains('font-weight: 700'));
      expect(result, contains('font-style: italic'));
      expect(result, contains('color: red'));
      expect(result, contains('text-align: center'));
      expect(result, contains('color="#f00"'));
      expect(result, contains('正文'));
      expect(
        renderTestOptions,
        isNot(renderTestOptions.copyWith(preserveAuthorFontFamily: false)),
      );
    },
  );

  testWidgets('builds base text style from options', (tester) async {
    late TextStyle style;
    final options = renderTestOptions.copyWith(
      fontScale: 1.5,
      lineHeightScale: 2.0,
      paragraphSpacing: 20,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          textTheme: const TextTheme(bodyMedium: TextStyle(fontSize: 16)),
        ),
        home: Builder(
          builder: (context) {
            style = _policy(options).baseTextStyle(context);
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    expect(style.fontSize, 24);
    expect(style.height, 2.0);
    expect(style.color, _theme.foreground);
  });

  test('adds paragraph spacing styles to paragraph-like blocks', () {
    final policy = _policy(
      renderTestOptions.copyWith(
        fontScale: 1,
        lineHeightScale: 1.5,
        paragraphSpacing: 18,
      ),
    );
    final fragment = html_parser.parseFragment('<p>段落</p><span>文本</span>');

    expect(policy.customStylesFor(fragment.querySelector('p')!), {
      'margin': '0 0 18.0px',
    });
    expect(policy.customStylesFor(fragment.querySelector('span')!), isNull);
  });

  test('paged Discuz line mode keeps p spacing but removes div margins', () {
    final options = renderTestOptions.copyWith(
      fontScale: 1,
      lineHeightScale: 1.6,
      paragraphSpacing: 12,
    );
    final policy = ForumHtmlRenderStylePolicy(
      options,
      theme: _theme,
      blockSpacingMode: ForumHtmlBlockSpacingMode.discuzLineDivs,
    );
    final fragment = html_parser.parseFragment(
      '<div>Discuz 行</div><p>语义段落</p>',
    );

    expect(policy.customStylesFor(fragment.querySelector('div')!), isNull);
    expect(policy.customStylesFor(fragment.querySelector('p')!), {
      'margin': '0 0 12.0px',
    });
  });

  test('styles the outer quote surface without nesting duplicate chrome', () {
    final policy = _policy(
      renderTestOptions.copyWith(
        fontScale: 1,
        lineHeightScale: 1.5,
        paragraphSpacing: 18,
      ),
    );
    final fragment = html_parser.parseFragment(
      '<div class="quote"><blockquote>嵌套引用</blockquote></div>'
      '<blockquote id="standalone">独立引用</blockquote>',
    );
    final quoteStyles = {
      'background-color': '#F1E8DC',
      'color': '#332211',
      'border-left': '3px solid #9A7654',
      'border-radius': '6px',
      'padding': '8px 10px',
      'margin': '0 0 18.0px',
    };

    expect(
      policy.customStylesFor(fragment.querySelector('.quote')!),
      quoteStyles,
    );
    expect(
      policy.customStylesFor(fragment.querySelector('.quote blockquote')!),
      {'margin': '0'},
    );
    expect(
      policy.customStylesFor(fragment.querySelector('#standalone')!),
      quoteStyles,
    );
  });

  test('adds code block whitespace and monospace styles', () {
    final policy = _policy(renderTestOptions);
    final fragment = html_parser.parseFragment(
      '<pre>pre</pre><code>code</code><div class="blockcode">block</div>',
    );

    for (final selector in ['pre', 'code', '.blockcode']) {
      final styles = policy.customStylesFor(fragment.querySelector(selector)!);
      expect(styles, containsPair('font-family', 'monospace'));
      expect(styles, containsPair('white-space', 'pre'));
      expect(styles, containsPair('overflow-wrap', 'anywhere'));
    }
  });

  test('adds table and table cell safety styles', () {
    final policy = _policy(
      renderTestOptions.copyWith(
        fontScale: 1,
        lineHeightScale: 1.5,
        paragraphSpacing: 12,
      ),
    );
    final fragment = html_parser.parseFragment(
      '<table><tr><th>头</th><td>格</td></tr></table>',
    );

    expect(policy.customStylesFor(fragment.querySelector('table')!), {
      'border-collapse': 'collapse',
      'border-spacing': '0',
      'margin': '0 0 12.0px',
      'max-width': '100%',
    });
    expect(policy.customStylesFor(fragment.querySelector('th')!), {
      'border': '1px solid #d0d0d0',
      'padding': '4px 6px',
      'vertical-align': 'top',
    });
    expect(policy.customStylesFor(fragment.querySelector('td')!), {
      'border': '1px solid #d0d0d0',
      'padding': '4px 6px',
      'vertical-align': 'top',
    });
  });

  test('renders content images and image-only links as block content', () {
    final policy = _policy(renderTestOptions);
    final fragment = html_parser.parseFragment(
      '<a href="page.jpg" class="orange" />'
      '<img src="data/attachment/forum/page.jpg">'
      '</a>',
    );
    final anchor = fragment.querySelector('a')!;
    final image = fragment.querySelector('img')!;

    expect(policy.customStylesFor(anchor), {'display': 'block'});
    expect(policy.customStylesFor(image), {
      'display': 'block',
      'max-width': '100%',
    });
  });

  test('keeps smileys and mixed text links in inline flow', () {
    final policy = _policy(renderTestOptions);
    final fragment = html_parser.parseFragment(
      '<span>正文<img src="static/image/smiley/gexing/008.gif"></span>'
      '<a href="page.jpg">图片说明'
      '<img src="data/attachment/forum/page.jpg">'
      '</a>',
    );

    expect(policy.customStylesFor(fragment.querySelector('span img')!), isNull);
    expect(policy.customStylesFor(fragment.querySelector('a')!), isNull);
  });

  test(
    'hides collapse wrappers as a fallback when custom widget is unavailable',
    () {
      final policy = _policy(renderTestOptions);
      final fragment = html_parser.parseFragment(
        '<div class="showcollapse_box showcollapse_active">'
        '<div class="showcollapse_gather">收起</div>'
        '</div>',
      );
      final box = fragment.querySelector('.showcollapse_box')!;
      final gather = fragment.querySelector('.showcollapse_gather')!;

      expect(policy.isForumCollapseElement(box), isTrue);
      expect(policy.isForumCollapseGatherElement(gather), isTrue);
      expect(policy.isForumCollapseInitiallyExpanded(box), isTrue);
      expect(policy.customStylesFor(box), {'display': 'none'});
      expect(policy.customStylesFor(gather), {'display': 'none'});
    },
  );

  test('removes only disabled author font sizes', () {
    final options = renderTestOptions.copyWith(preserveAuthorFontSize: false);

    final result = _prepareHtml(
      _policy(options),
      '<p class="keep" style="font-size: 24px; color: red; '
      'background-color: yellow; text-align: center">'
      '<a href="/颜色" style="color: blue; text-decoration: underline">链接</a>'
      '<font size="5" color="#f00" face="serif">字体</font>'
      '</p>',
    );

    expect(result, contains('class="keep"'));
    expect(result, contains('href="/颜色"'));
    expect(result, contains('text-align: center'));
    expect(result, contains('text-decoration: underline'));
    expect(result, isNot(contains('font-size')));
    expect(result, contains('color: red'));
    expect(result, contains('background-color: yellow'));
    expect(result, contains('<font color="#f00" face="serif">字体</font>'));
  });

  test('keeps enabled author styles', () {
    final result = _prepareHtml(
      _policy(renderTestOptions),
      '<font size="5" color="#f00">字体</font>'
      '<span style="font-size: 20px; color: red; background: yellow">文本</span>',
    );

    expect(result, isNot(contains('size="5"')));
    expect(result, contains('font-size: 125%'));
    expect(result, contains('color="#f00"'));
    expect(result, contains('font-size: 20px'));
    expect(result, contains('color: red'));
    expect(result, contains('background: yellow'));
  });

  test('normalizes Discuz font sizes to explicit percentages', () {
    final result = _prepareHtml(
      _policy(renderTestOptions),
      '<font size="1">一</font>'
      '<font size="2">二</font>'
      '<font size="3">三</font>'
      '<font size="4">四</font>'
      '<font size="5">五</font>'
      '<font size="6">六</font>'
      '<font size="7">七</font>'
      '<font size="9">九</font>',
    );

    expect(result, contains('font-size: 75%'));
    expect(result, contains('font-size: 87.5%'));
    expect(result, contains('font-size: 100%'));
    expect(result, contains('font-size: 112.5%'));
    expect(result, contains('font-size: 125%'));
    expect(result, contains('font-size: 150%'));
    expect(result, contains('font-size: 175%'));
    expect(result, isNot(contains('size=')));
  });

  test('font size normalization preserves unrelated inline styles', () {
    final result = _prepareHtml(
      _policy(renderTestOptions),
      '<font size="3" style="color: blue; font-size: 40px">正文</font>',
    );

    expect(result, contains('style="color: blue; font-size: 100%"'));
    expect(result, isNot(contains('size="3"')));
    expect(result, isNot(contains('font-size: 40px')));
  });

  test('normalizes structural breaks immediately after edit status', () {
    final result = _prepareHtml(
      _policy(renderTestOptions),
      '<i class="pstatus">本帖最后由作者编辑</i> \n<br> <br />'
      '正文第一行<br>正文第二行',
    );
    final fragment = html_parser.parseFragment(result);

    expect(fragment.querySelectorAll('br'), hasLength(1));
    expect(fragment.text, contains('本帖最后由作者编辑正文第一行正文第二行'));
  });

  test(
    'keeps whitespace after edit status when no structural break exists',
    () {
      final result = _prepareHtml(
        _policy(renderTestOptions),
        '<i class="pstatus">编辑提示</i> 正文',
      );

      expect(result, contains('</i> 正文'));
    },
  );

  test(
    'styles locked notices and unlocked showhide blocks as borderless tonal cards across light and dark themes',
    () {
      final options = renderTestOptions.copyWith(paragraphSpacing: 16);
      final lightPolicy = _policy(options);
      const darkTheme = ForumHtmlThemeContext(
        brightness: ForumHtmlBrightness.dark,
        surface: Color(0xFF19222D),
        foreground: Color(0xFFEAF0F7),
        link: Color(0xFFAFC8E6),
        quoteSurface: Color(0xFF1D2733),
        quoteForeground: Color(0xFFEAF0F7),
        codeSurface: Color(0xFF222E3D),
        codeForeground: Color(0xFFEAF0F7),
      );
      final darkPolicy = ForumHtmlRenderStylePolicy(options, theme: darkTheme);
      final fragment = html_parser.parseFragment(
        '<div class="locked">隐藏提示<a href="forum.php?mod=post&amp;action=reply">回复</a></div>'
        '<span class="locked">内联不匹配</span>'
        '<div class="showhide"><h4>本帖隐藏的内容</h4><p>解锁正文</p></div>'
        '<h4 id="standalone">普通标题</h4>',
      );

      final locked = fragment.querySelector('div.locked')!;
      final inlineLocked = fragment.querySelector('span.locked')!;
      final showHide = fragment.querySelector('div.showhide')!;
      final showHideTitle = fragment.querySelector('div.showhide > h4')!;
      final standaloneH4 = fragment.querySelector('#standalone')!;

      final lightLocked = lightPolicy.customStylesFor(locked)!;
      final darkLocked = darkPolicy.customStylesFor(locked)!;
      expect(lightLocked['background-color'], isNot('#FFFFFF'));
      expect(lightLocked['color'], '#332211');
      expect(lightLocked.containsKey('border'), isFalse);
      expect(lightLocked['border-radius'], '10px');
      expect(lightLocked['padding'], '10px 12px');
      expect(lightLocked['margin'], '0 0 16.0px');

      expect(darkLocked['background-color'], isNot('#19222D'));
      expect(
        darkLocked['background-color'],
        isNot(lightLocked['background-color']),
      );
      expect(darkLocked['color'], '#EAF0F7');
      expect(darkLocked.containsKey('border'), isFalse);

      expect(lightPolicy.customStylesFor(inlineLocked), isNull);

      final lightShowHide = lightPolicy.customStylesFor(showHide)!;
      final darkShowHide = darkPolicy.customStylesFor(showHide)!;
      expect(lightShowHide.containsKey('border'), isFalse);
      expect(darkShowHide.containsKey('border'), isFalse);
      expect(
        lightShowHide['background-color'],
        isNot(lightLocked['background-color']),
      );
      expect(
        darkShowHide['background-color'],
        isNot(darkLocked['background-color']),
      );

      final titleStyles = lightPolicy.customStylesFor(showHideTitle)!;
      expect(titleStyles['font-size'], '0.85em');
      expect(titleStyles.containsKey('border-bottom'), isFalse);
      expect(titleStyles['color'], startsWith('#'));
      expect(lightPolicy.customStylesFor(standaloneH4), isNull);
    },
  );

  testWidgets(
    'renders locked and showhide blocks including nested collapse without errors',
    (tester) async {
      final tappedUrls = <String>[];
      const html =
          '<div class="locked">用户，如果您要查看本帖隐藏内容请'
          '<a href="forum.php?mod=post&amp;action=reply&amp;fid=33&amp;tid=580007&amp;mobile=2">回复</a></div>'
          '<div class="showhide"><h4>本帖隐藏的内容</h4><p>解锁后的隐藏正文</p></div>'
          '<div class="showcollapse_box showcollapse_active">'
          '<div class="showcollapse_title">推理步骤</div>'
          '<div class="showcollapse_content">'
          '<div class="locked">折叠内隐藏提示<a href="forum.php?mod=post&amp;action=reply&amp;fid=33&amp;tid=580007">回复</a></div>'
          '</div></div>';
      final document = prepareRenderTestDocument(html);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ForumHtmlRenderer(
                preparedDocument: document,
                theme: forumHtmlTestTheme,
                options: renderTestOptions,
                labels: renderTestLabels,
                linkBaseUri: Uri.parse('https://bbs.yamibo.com/'),
                buildAsync: false,
                callbacks: ForumHtmlRenderCallbacks(
                  onTapUrl: (url) {
                    tappedUrls.add(url);
                    return true;
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('如果您要查看本帖隐藏内容请', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('本帖隐藏的内容', findRichText: true), findsOneWidget);
      expect(find.text('解锁后的隐藏正文', findRichText: true), findsOneWidget);
      expect(
        find.textContaining('折叠内隐藏提示', findRichText: true),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      expect(tappedUrls, isEmpty);
    },
  );

  test(
    'styles Discuz blockcode, pre, and inline code as borderless tonal surfaces and normalizes Discuz children',
    () {
      final options = renderTestOptions.copyWith(paragraphSpacing: 16);
      final lightPolicy = _policy(options);
      const darkTheme = ForumHtmlThemeContext(
        brightness: ForumHtmlBrightness.dark,
        surface: Color(0xFF19222D),
        foreground: Color(0xFFEAF0F7),
        link: Color(0xFFAFC8E6),
        quoteSurface: Color(0xFF1D2733),
        quoteForeground: Color(0xFFEAF0F7),
        codeSurface: Color(0xFF19222D),
        codeForeground: Color(0xFFEAF0F7),
      );
      final darkPolicy = ForumHtmlRenderStylePolicy(options, theme: darkTheme);
      final multiItems = List<String>.generate(
        12,
        (i) => '<li>line ${i + 1}</li>',
      ).join();
      final hundredItems = List<String>.generate(
        100,
        (i) => '<li>row ${i + 1}</li>',
      ).join();
      final fragment = html_parser.parseFragment(
        '<div id="single" class="blockcode">\n'
        '  <div id="code_1">\n'
        '    <ol id="ol-single"><li>https://bbs.yamibo.com/api/mobile/index.php?module=viewthread</li></ol>\n'
        '  </div>\n'
        '  <em id="copy-js" onclick="copycode(\$(\'code_1\'));">复制代码</em>\n'
        '</div>'
        '<div id="multi" class="blockcode">'
        '<div id="code_2"><ol id="ol-two"><li>a</li><li>b</li></ol></div>'
        '<em id="copy-plain">复制代码</em>'
        '</div>'
        '<div id="twelve" class="blockcode"><ol id="ol-twelve">$multiItems</ol></div>'
        '<div id="hundred" class="blockcode"><ol id="ol-hundred">$hundredItems</ol></div>'
        '<div id="started" class="blockcode"><ol id="ol-started" start="10"><li>ten</li></ol></div>'
        '<div id="reversed" class="blockcode"><ol id="ol-reversed" reversed start="10"><li>ten</li><li>nine</li></ol></div>'
        '<div id="plain-div-wrap" class="blockcode"><div id="plain-inner-div">line 1\n  line 2</div></div>'
        '<div id="bq-wrap" class="blockcode"><blockquote id="inner-bq">mobile code</blockquote></div>'
        '<pre id="standalone-pre"><code id="nested-code">const x = 1;</code></pre>'
        '<p>行内 <code id="inline-code">foo()</code> 正文</p>'
        '<span id="inline-blockcode" class="blockcode">非块级忽略</span>',
      );

      final singleBlock = fragment.querySelector('#single')!;
      final lightSingle = lightPolicy.customStylesFor(singleBlock)!;
      final darkSingle = darkPolicy.customStylesFor(singleBlock)!;

      expect(lightSingle['background-color'], isNot('#FFFFFF'));
      expect(darkSingle['background-color'], isNot('#19222D'));
      expect(lightSingle.containsKey('border'), isFalse);
      expect(lightSingle.containsKey('border-left'), isFalse);
      expect(darkSingle.containsKey('border'), isFalse);
      expect(lightSingle['border-radius'], '10px');
      expect(lightSingle['padding'], '10px 12px');
      // First element in document trims top margin while keeping balanced bottom.
      expect(lightSingle['margin'], '0.0px 0 11.0px');
      expect(lightSingle['font-family'], 'monospace');
      expect(lightSingle['font-size'], '0.85em');
      expect(lightSingle['line-height'], '1.5');
      expect(lightSingle['text-align'], 'start');
      // Structured Discuz blockcode omits outer pre so source newlines between
      // wrapper tags do not expand into blank lines.
      expect(lightSingle.containsKey('white-space'), isFalse);

      // Mid-post code blocks receive symmetric top and bottom margins so prose
      // above the card never crowds its top edge.
      final midBlock = lightPolicy.customStylesFor(
        fragment.querySelector('#multi')!,
      )!;
      expect(midBlock['margin'], '11.0px 0 11.0px');

      // Discuz inner wrapper div does not receive paragraph bottom spacing.
      expect(lightPolicy.customStylesFor(fragment.querySelector('#code_1')!), {
        'margin': '0',
      });

      // Single-line list drops the redundant "1." gutter; multi-line adapts width.
      expect(
        lightPolicy.customStylesFor(fragment.querySelector('#ol-single')!),
        {'margin': '0', 'list-style-type': 'none', 'padding-inline-start': '0'},
      );
      expect(lightPolicy.customStylesFor(fragment.querySelector('#ol-two')!), {
        'margin': '0',
        'padding-inline-start': '2.0em',
      });
      expect(
        lightPolicy.customStylesFor(fragment.querySelector('#ol-twelve')!),
        {'margin': '0', 'padding-inline-start': '2.7em'},
      );
      expect(
        lightPolicy.customStylesFor(fragment.querySelector('#ol-hundred')!),
        {'margin': '0', 'padding-inline-start': '3.4em'},
      );
      expect(
        lightPolicy.customStylesFor(fragment.querySelector('#ol-started')!),
        {'margin': '0', 'padding-inline-start': '2.7em'},
      );
      expect(
        lightPolicy.customStylesFor(fragment.querySelector('#ol-reversed')!),
        {'margin': '0', 'padding-inline-start': '2.7em'},
      );
      // A nested div holding plain code text directly keeps pre whitespace.
      expect(
        lightPolicy.customStylesFor(
          fragment.querySelector('#plain-inner-div')!,
        ),
        {'margin': '0', 'white-space': 'pre', 'overflow-wrap': 'anywhere'},
      );
      expect(
        lightPolicy.customStylesFor(fragment.querySelector('#ol-single li')!),
        {'margin': '0', 'white-space': 'pre', 'overflow-wrap': 'anywhere'},
      );

      // Dead Discuz copy controls are hidden in both onclick and fallback forms.
      expect(lightPolicy.customStylesFor(fragment.querySelector('#copy-js')!), {
        'display': 'none',
      });
      expect(
        lightPolicy.customStylesFor(fragment.querySelector('#copy-plain')!),
        {'display': 'none'},
      );

      // Blockquote inside .blockcode is never styled as a bordered quote card.
      final innerBqStyles = lightPolicy.customStylesFor(
        fragment.querySelector('#inner-bq')!,
      )!;
      expect(innerBqStyles, {
        'margin': '0',
        'white-space': 'pre',
        'overflow-wrap': 'anywhere',
      });
      expect(innerBqStyles.containsKey('border-left'), isFalse);

      // Standalone <pre> gets card chrome; nested <code> does not duplicate it.
      final preStyles = lightPolicy.customStylesFor(
        fragment.querySelector('#standalone-pre')!,
      )!;
      expect(preStyles['border-radius'], '10px');
      expect(preStyles['padding'], '10px 12px');
      expect(preStyles['margin'], '11.0px 0 11.0px');
      expect(preStyles['white-space'], 'pre');
      expect(preStyles.containsKey('border'), isFalse);

      final nestedCodeStyles = lightPolicy.customStylesFor(
        fragment.querySelector('#nested-code')!,
      )!;
      expect(nestedCodeStyles.containsKey('background-color'), isFalse);
      expect(nestedCodeStyles.containsKey('padding'), isFalse);
      expect(nestedCodeStyles.containsKey('font-size'), isFalse);

      // Inline <code> uses a subtle pill surface without injecting inline padding.
      final inlineCodeStyles = lightPolicy.customStylesFor(
        fragment.querySelector('#inline-code')!,
      )!;
      expect(inlineCodeStyles['background-color'], isNot('#FFFFFF'));
      expect(inlineCodeStyles['font-family'], 'monospace');
      expect(inlineCodeStyles['font-size'], '0.88em');
      expect(inlineCodeStyles.containsKey('padding'), isFalse);
      expect(inlineCodeStyles.containsKey('border'), isFalse);

      expect(
        lightPolicy.customStylesFor(
          fragment.querySelector('#inline-blockcode')!,
        ),
        isNull,
      );

      // Compact layout trims trailing bottom margin while preserving top gap.
      final compactPolicy = ForumHtmlRenderStylePolicy(
        renderTestOptions.copyWith(paragraphSpacing: 12),
        theme: _theme,
        contentLayout: ForumHtmlContentLayout.compact,
      );
      final compactFragment = html_parser.parseFragment(
        '<p>前置说明</p><div id="tail-code" class="blockcode"><ol><li>x</li></ol></div>',
      );
      final compactStyles = compactPolicy.customStylesFor(
        compactFragment.querySelector('#tail-code')!,
      )!;
      expect(compactStyles['margin'], '8.0px 0 0.0px 0');
      expect(compactStyles['width'], 'auto');
    },
  );

  testWidgets(
    'renders Discuz blockcode variants cleanly and hides dead copycode label',
    (tester) async {
      const html =
          '<div class="blockcode"><div id="code_abc"><ol>'
          '<li>https://bbs.yamibo.com/api/mobile/index.php?module=viewthread&amp;tid=521519&amp;page=1&amp;version=1</li>'
          '</ol></div><em onclick="copycode(\$(\'code_abc\'));">复制代码</em></div>'
          '<div class="blockcode"><div id="code_def"><ol>'
          '<li>first line</li><li>second line</li>'
          '</ol></div><em onclick="copycode(\$(\'code_def\'));">复制代码</em></div>'
          '<div class="blockcode"><blockquote>mobile variant line</blockquote></div>'
          '<p>行内 <code>inline_token</code> 测试</p>';
      final document = prepareRenderTestDocument(html);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ForumHtmlRenderer(
                preparedDocument: document,
                theme: forumHtmlTestTheme,
                options: renderTestOptions,
                labels: renderTestLabels,
                buildAsync: false,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('module=viewthread', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('first line', findRichText: true), findsOneWidget);
      expect(find.text('second line', findRichText: true), findsOneWidget);
      expect(
        find.text('mobile variant line', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.textContaining('inline_token', findRichText: true),
        findsOneWidget,
      );
      expect(find.textContaining('复制代码', findRichText: true), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'scrolls Discuz blockcode horizontally by default and wraps cleanly when horizontalCodeScroll is false',
    (tester) async {
      const longUrl =
          'https://bbs.yamibo.com/api/mobile/index.php?module=viewthread&tid=504393&page=1&extra=long_unbroken_token_1234567890';
      const html =
          '<p>因为对于类似</p>'
          '<div class="blockcode"><div id="code_scroll"><ol>'
          '<li>$longUrl</li>'
          '</ol></div><em onclick="copycode(\$(\'code_scroll\'));">复制代码</em></div>'
          '<div class="blockcode"><pre>nested_pre_line_that_must_not_double_scroll</pre></div>'
          '<pre>standalone_pre_line_that_respects_horizontal_code_scroll_flag</pre>';
      final document = prepareRenderTestDocument(html);

      Future<void> pumpWith({required bool horizontalCodeScroll}) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SelectionArea(
                child: SizedBox(
                  width: 220,
                  child: SingleChildScrollView(
                    child: ForumHtmlRenderer(
                      preparedDocument: document,
                      theme: forumHtmlTestTheme,
                      options: renderTestOptions,
                      labels: renderTestLabels,
                      buildAsync: false,
                      horizontalCodeScroll: horizontalCodeScroll,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await pumpWith(horizontalCodeScroll: true);
      final horizontalScrollers = find.byWidgetPredicate(
        (widget) =>
            widget is SingleChildScrollView &&
            widget.scrollDirection == Axis.horizontal,
      );
      // One scroller for the first .blockcode, one for .blockcode > pre (no
      // nested double scroller), and one for standalone <pre>.
      expect(horizontalScrollers, findsNWidgets(3));
      final firstScrollable = tester.state<ScrollableState>(
        find
            .descendant(
              of: horizontalScrollers.first,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(firstScrollable.position.maxScrollExtent, greaterThan(0));
      final scrolledBlockHeight = tester
          .getSize(horizontalScrollers.first)
          .height;
      expect(tester.takeException(), isNull);

      await pumpWith(horizontalCodeScroll: false);
      expect(horizontalScrollers, findsNothing);
      final wrappedTextHeight = tester
          .getSize(find.textContaining('module=viewthread', findRichText: true))
          .height;
      expect(wrappedTextHeight, greaterThan(scrolledBlockHeight));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'keeps multi-line horizontal code blocks start-aligned inside centered prose',
    (tester) async {
      const html =
          '<div align="center">'
          '<div class="blockcode"><div id="code_c"><ol>'
          '<li>short</li>'
          '<li>very_long_second_line_that_extends_far_beyond_narrow_viewport_width_1234567890</li>'
          '</ol></div></div>'
          '</div>';
      final document = prepareRenderTestDocument(html);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 220,
              child: ForumHtmlRenderer(
                preparedDocument: document,
                theme: forumHtmlTestTheme,
                options: renderTestOptions,
                labels: renderTestLabels,
                textAlign: TextAlign.center,
                buildAsync: false,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final shortLeft = tester
          .getTopLeft(find.text('short', findRichText: true))
          .dx;
      final longLeft = tester
          .getTopLeft(
            find.textContaining('very_long_second_line', findRichText: true),
          )
          .dx;
      expect(shortLeft, closeTo(longLeft, 0.5));
      expect(shortLeft, lessThan(80));
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'hides only trailing br elements inside Discuz code block list items',
    () {
      const codec = HtmlPackageForumHtmlFragmentCodec();
      final policy = _policy(
        const ForumHtmlRenderOptions(
          fontScale: 1,
          lineHeightScale: 1.5,
          paragraphSpacing: 12,
          preserveAuthorFontSize: false,
          preserveAuthorFontFamily: false,
        ),
      );
      final fragment = codec.parse(
        '<div class="blockcode"><div id="code_x"><ol>'
        '<li>first<br />\r\n'
        '<li>a<br />b<br />\r\n'
        '<li>last</ol></div></div>',
      );

      final breaks = fragment.querySelectorAll('br');
      expect(breaks, hasLength(3));
      expect(policy.customStylesFor(breaks[0]), {'display': 'none'});
      expect(policy.customStylesFor(breaks[1]), isNull);
      expect(policy.customStylesFor(breaks[2]), {'display': 'none'});
    },
  );

  testWidgets(
    'renders Discuz multi-line code list items without trailing blank lines and excludes markers from SelectionArea',
    (tester) async {
      const html =
          '<div class="blockcode"><div id="code_E58"><ol>'
          '<li>[hide]<br />\r\n'
          '<li>    indented line<br />\r\n'
          '<li>[/hide]</ol></div>'
          '<em onclick="copycode(getID(\'code_E58\'));">复制代码</em></div>';
      final document = prepareRenderTestDocument(html);
      String? selectedPlainText;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SelectionArea(
              onSelectionChanged: (content) =>
                  selectedPlainText = content?.plainText,
              child: ForumHtmlRenderer(
                preparedDocument: document,
                theme: forumHtmlTestTheme,
                options: renderTestOptions,
                labels: renderTestLabels,
                buildAsync: false,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final richTexts = tester
          .widgetList<RichText>(find.byType(RichText))
          .map((widget) => widget.text.toPlainText())
          .toList();
      expect(richTexts, contains('[hide]'));
      expect(richTexts, contains('    indented line'));
      expect(richTexts, contains('[/hide]'));
      expect(richTexts, isNot(contains('[hide]\n')));
      expect(richTexts, isNot(contains('[hide]\n\n')));

      tester
          .state<SelectableRegionState>(find.byType(SelectableRegion))
          .selectAll(SelectionChangedCause.toolbar);
      await tester.pumpAndSettle();

      expect(selectedPlainText, '[hide]\n    indented line\n[/hide]');
      expect(selectedPlainText, isNot(contains('1.')));
      expect(selectedPlainText, isNot(contains('2.')));
      expect(selectedPlainText, isNot(contains('3.')));
    },
  );
}

const _theme = ForumHtmlThemeContext(
  brightness: ForumHtmlBrightness.light,
  surface: Color(0xFFFFFFFF),
  foreground: Color(0xFF332211),
  link: Color(0xFF9A7654),
  quoteSurface: Color(0xFFF1E8DC),
  quoteForeground: Color(0xFF332211),
  codeSurface: Color(0xFFF2F2F2),
  codeForeground: Color(0xFF332211),
);

ForumHtmlRenderStylePolicy _policy(ForumHtmlRenderOptions options) {
  return ForumHtmlRenderStylePolicy(options, theme: _theme);
}

String _prepareHtml(ForumHtmlRenderStylePolicy policy, String html) {
  const codec = HtmlPackageForumHtmlFragmentCodec();
  final fragment = codec.parse(html);
  policy.prepareFragment(fragment);
  return codec.serialize(fragment);
}
