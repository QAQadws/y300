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
      expect(styles, containsPair('white-space', 'pre-wrap'));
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
