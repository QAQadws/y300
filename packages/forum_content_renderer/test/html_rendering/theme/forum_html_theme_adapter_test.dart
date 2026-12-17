import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:html/dom.dart' as html_dom;
import 'package:forum_content_renderer/forum_content_renderer.dart';

void main() {
  const adapter = DefaultForumHtmlThemeAdapter();
  const colorParser = CsslibAuthorColorParser();

  test('adapts the Phase 0 fixture without leaking concealed text', () {
    const source =
        '<font id="highlight" '
        'style="background-color: rgb(252, 244, 207)">浅色强调</font>'
        '<font id="black" color="black">深色主题不可读正文</font>'
        '<font id="blue" color="#99BBF1">可能可保留的标题</font>'
        '<span id="concealed" '
        'style="color: white; background-color: white">隐藏文字</span>';
    final fragment = html_parser.parseFragment(source);

    final result = adapter.adapt(
      fragment: fragment,
      theme: _darkTheme,
      policy: ForumHtmlColorAdaptationPolicy.standard,
    );
    final black = colorParser.parseOwn(fragment.querySelector('#black')!);
    final blue = colorParser.parseOwn(fragment.querySelector('#blue')!);
    final highlight = colorParser.parseOwn(
      fragment.querySelector('#highlight')!,
    );
    final concealed = colorParser.parseOwn(
      fragment.querySelector('#concealed')!,
    );

    expect(
      _visibleContrast(black.foreground!, _darkTheme.surface),
      atLeast(4.5),
    );
    expect(black.foreground?.toARGB32(), isNot(0xFF000000));
    expect(blue.foreground?.toARGB32(), 0xFF99BBF1);
    expect(highlight.background, isNotNull);
    expect(highlight.background?.toARGB32(), isNot(0xFFFcf4cf));
    expect(concealed.foreground, concealed.background);
    expect(result.stats.concealedTextRangeCount, 1);
    expect(result.stats.explicitForegroundCount, 3);
    expect(result.stats.explicitBackgroundCount, 2);
    expect(result.stats.minimumResultContrast, greaterThanOrEqualTo(4.5));
    expect(source, contains('color="black"'));
  });

  test('scoped reuse preserves custom parser failure and sibling recovery', () {
    final parser = _FailingColorParser();
    final fragment = html_parser.parseFragment(
      '<div id="failed" style="color:red;background:white;text-align:center">'
      '<span id="child">子节点</span></div>'
      '<span id="sibling" style="color:#99BBF1">兄弟</span>',
    );
    final result = DefaultForumHtmlThemeAdapter(colorParser: parser).adapt(
      fragment: fragment,
      theme: _darkTheme,
      policy: ForumHtmlColorAdaptationPolicy.standard,
    );
    expect(parser.visited, ['failed', 'child', 'sibling']);
    expect(result.stats.semanticFallbackCount, 1);
    expect(
      fragment.querySelector('#failed')!.attributes['style'],
      'text-align: center',
    );
    expect(
      colorParser.parseOwn(fragment.querySelector('#child')!).foreground,
      isNull,
    );
    expect(
      colorParser.parseOwn(fragment.querySelector('#sibling')!).foreground,
      const Color(0xFF99BBF1),
    );
  });

  test(
    'injects a local foreground only when a child background requires it',
    () {
      final fragment = html_parser.parseFragment(
        '<div id="parent" style="color: #777777">'
        '<span id="highlight" style="background-color: #777777">高亮</span>'
        '<span id="sibling">兄弟</span>'
        '</div>',
      );

      adapter.adapt(
        fragment: fragment,
        theme: _blackTheme,
        policy: ForumHtmlColorAdaptationPolicy.standard,
      );
      final parent = colorParser.parseOwn(fragment.querySelector('#parent')!);
      final highlight = colorParser.parseOwn(
        fragment.querySelector('#highlight')!,
      );
      final sibling = colorParser.parseOwn(fragment.querySelector('#sibling')!);

      expect(parent.foreground?.toARGB32(), 0xFF777777);
      expect(highlight.foreground, isNotNull);
      expect(
        _visibleContrast(highlight.foreground!, highlight.background!),
        atLeast(4.5),
      );
      expect(sibling.foreground, isNull);
    },
  );

  test(
    'removes unsupported colors without damaging unrelated declarations',
    () {
      final fragment = html_parser.parseFragment(
        '<span id="unsupported" '
        'style="font-size: 20px; color: var(--author); '
        'background: linear-gradient(red, blue); '
        'text-align: center; text-decoration: underline">正文</span>',
      );

      final result = adapter.adapt(
        fragment: fragment,
        theme: _darkTheme,
        policy: ForumHtmlColorAdaptationPolicy.standard,
      );
      final style = fragment
          .querySelector('#unsupported')!
          .attributes['style']!;

      expect(style, contains('font-size: 20px'));
      expect(style, contains('text-align: center'));
      expect(style, contains('text-decoration: underline'));
      expect(style, isNot(contains('var(')));
      expect(style, isNot(contains('linear-gradient')));
      expect(result.stats.unsupportedColorCount, 2);
    },
  );

  test(
    'keeps only the concealed range hidden when a child overrides colors',
    () {
      final fragment = html_parser.parseFragment(
        '<span id="hidden" style="color: white; background-color: white">'
        '隐藏'
        '<span id="visible" style="color: black; background-color: yellow">'
        '可见'
        '</span>'
        '</span>',
      );

      adapter.adapt(
        fragment: fragment,
        theme: _darkTheme,
        policy: ForumHtmlColorAdaptationPolicy.standard,
      );
      final hidden = colorParser.parseOwn(fragment.querySelector('#hidden')!);
      final visible = colorParser.parseOwn(fragment.querySelector('#visible')!);

      expect(hidden.foreground, hidden.background);
      expect(visible.foreground, isNot(visible.background));
      expect(
        _visibleContrast(visible.foreground!, visible.background!),
        atLeast(4.5),
      );
    },
  );

  test('application-owned quote and code surfaces override author chrome', () {
    final fragment = html_parser.parseFragment(
      '<div id="quote" class="quote" '
      'style="color: red; background-color: yellow">引用</div>'
      '<pre id="code" style="color: red; background-color: yellow">代码</pre>',
    );

    adapter.adapt(
      fragment: fragment,
      theme: _darkTheme,
      policy: ForumHtmlColorAdaptationPolicy.standard,
    );

    expect(fragment.querySelector('#quote')!.attributes['style'], isNull);
    expect(fragment.querySelector('#code')!.attributes['style'], isNull);
  });

  test('distinguishes quote class ancestry from standalone blockquotes', () {
    final fragment = html_parser.parseFragment(
      '<div class="quote"><span><blockquote id="inside-quote" '
      'style="color: red; background-color: yellow">引用内作者颜色'
      '</blockquote></span></div>'
      '<blockquote id="standalone" '
      'style="color: red; background-color: yellow"><span>'
      '<blockquote id="nested-standalone" '
      'style="color: red; background-color: yellow">独立引用'
      '</blockquote></span></blockquote>',
    );

    adapter.adapt(
      fragment: fragment,
      theme: _darkTheme,
      policy: ForumHtmlColorAdaptationPolicy.standard,
    );

    final insideQuote = colorParser.parseOwn(
      fragment.querySelector('#inside-quote')!,
    );
    expect(insideQuote.background, isNotNull);
    expect(insideQuote.foreground, isNotNull);
    expect(fragment.querySelector('#standalone')!.attributes['style'], isNull);
    expect(
      fragment.querySelector('#nested-standalone')!.attributes['style'],
      isNull,
    );
  });

  test('concealment requires nested non-whitespace text, not empty markup', () {
    final fragment = html_parser.parseFragment(
      '<span id="empty" style="color: white; background-color: white">'
      ' \n<span>\t</span><!--注释--><br><img alt="图片文字"></span>'
      '<span id="text" style="color: white; background-color: white">'
      '<span> \n<span>隐藏正文</span></span></span>',
    );

    final result = adapter.adapt(
      fragment: fragment,
      theme: _darkTheme,
      policy: ForumHtmlColorAdaptationPolicy.standard,
    );

    final text = colorParser.parseOwn(fragment.querySelector('#text')!);
    expect(result.stats.concealedTextRangeCount, 1);
    expect(text.foreground, text.background);
    expect(fragment.querySelector('#text')!.text, contains('隐藏正文'));
  });

  test(
    'adapts locked and showhide containers as owned surfaces with readable links and children',
    () {
      const mutedQuoteTheme = ForumHtmlThemeContext(
        brightness: ForumHtmlBrightness.light,
        surface: Color(0xFFF4EAD7),
        foreground: Color(0xFF4C3A21),
        link: Color(0xFF6A55A3),
        quoteSurface: Color(0xFFE8D8B8),
        quoteForeground: Color(0xFF8B7355),
        codeSurface: Color(0xFFEFE0C4),
        codeForeground: Color(0xFF4C3A21),
      );
      for (final theme in <ForumHtmlThemeContext>[
        _darkTheme,
        mutedQuoteTheme,
      ]) {
        final fragment = html_parser.parseFragment(
          '<div id="locked" class="locked" style="color: #888; background: #fff">'
          '隐藏提示<a id="reply" href="forum.php?mod=post&amp;action=reply">回复</a>'
          '</div>'
          '<div id="showhide" class="showhide" style="background: yellow">'
          '<h4>本帖隐藏的内容</h4>'
          '<font id="low" color="#EAEAEA">低对比字</font>'
          '</div>',
        );

        final result = adapter.adapt(
          fragment: fragment,
          theme: theme,
          policy: ForumHtmlColorAdaptationPolicy.standard,
        );

        final locked = colorParser.parseOwn(fragment.querySelector('#locked')!);
        final showHide = colorParser.parseOwn(
          fragment.querySelector('#showhide')!,
        );
        final reply = colorParser.parseOwn(fragment.querySelector('#reply')!);
        final low = colorParser.parseOwn(fragment.querySelector('#low')!);
        final policy = ForumHtmlRenderStylePolicy(
          const ForumHtmlRenderOptions(
            fontScale: 1,
            lineHeightScale: 1.5,
            paragraphSpacing: 12,
            preserveAuthorFontSize: true,
          ),
          theme: theme,
        );
        final lockedBg = _parseHexColor(
          policy.customStylesFor(
            fragment.querySelector('#locked')!,
          )!['background-color']!,
        );
        final showHideBg = _parseHexColor(
          policy.customStylesFor(
            fragment.querySelector('#showhide')!,
          )!['background-color']!,
        );

        expect(locked.foreground, isNull);
        expect(locked.background, isNull);
        expect(showHide.background, isNull);
        expect(reply.foreground, isNotNull);
        expect(_visibleContrast(reply.foreground!, lockedBg), atLeast(4.5));
        expect(low.foreground, isNotNull);
        expect(_visibleContrast(low.foreground!, showHideBg), atLeast(4.5));
        expect(result.stats.minimumResultContrast, atLeast(4.5));
      }
    },
  );

  test(
    'adapts Discuz blockcode and inner blockquote as owned code surfaces with readable children',
    () {
      const sepiaTheme = ForumHtmlThemeContext(
        brightness: ForumHtmlBrightness.light,
        surface: Color(0xFFF4EAD7),
        foreground: Color(0xFF4C3A21),
        link: Color(0xFF6A55A3),
        quoteSurface: Color(0xFFE8D8B8),
        quoteForeground: Color(0xFF8B7355),
        codeSurface: Color(0xFFF4EAD7),
        codeForeground: Color(0xFF4C3A21),
      );
      for (final theme in <ForumHtmlThemeContext>[_darkTheme, sepiaTheme]) {
        final fragment = html_parser.parseFragment(
          '<div id="code-box" class="blockcode" style="color: #888; background: #fff">'
          '<blockquote>'
          '<font id="low" color="#EAEAEA">低对比代码</font>'
          '<a id="code-link" href="https://bbs.yamibo.com/">链接</a>'
          '</blockquote>'
          '</div>',
        );

        final result = adapter.adapt(
          fragment: fragment,
          theme: theme,
          policy: ForumHtmlColorAdaptationPolicy.standard,
        );
        final policy = ForumHtmlRenderStylePolicy(
          const ForumHtmlRenderOptions(
            fontScale: 1,
            lineHeightScale: 1.5,
            paragraphSpacing: 12,
            preserveAuthorFontSize: true,
          ),
          theme: theme,
        );
        final codeBg = _parseHexColor(
          policy.customStylesFor(
            fragment.querySelector('#code-box')!,
          )!['background-color']!,
        );
        final box = colorParser.parseOwn(fragment.querySelector('#code-box')!);
        final low = colorParser.parseOwn(fragment.querySelector('#low')!);
        final link = colorParser.parseOwn(
          fragment.querySelector('#code-link')!,
        );

        expect(box.foreground, isNull);
        expect(box.background, isNull);
        expect(codeBg, isNot(theme.surface));
        expect(low.foreground, isNotNull);
        expect(_visibleContrast(low.foreground!, codeBg), atLeast(4.5));
        expect(link.foreground, isNotNull);
        expect(_visibleContrast(link.foreground!, codeBg), atLeast(4.5));
        expect(result.stats.minimumResultContrast, atLeast(4.5));
      }
    },
  );
}

Color _parseHexColor(String hex) =>
    Color(0xFF000000 | int.parse(hex.substring(1), radix: 16));

final class _FailingColorParser implements CssAuthorColorParser {
  final visited = <String>[];

  @override
  ForumHtmlAuthorColorStyle parseOwn(html_dom.Element element) {
    visited.add(element.id);
    if (element.id == 'failed') throw StateError('synthetic parser failure');
    return const CsslibAuthorColorParser().parseOwn(element);
  }

  @override
  ForumHtmlAuthorColorStyle parse(html_dom.Element element) =>
      parseOwn(element);
}

Matcher atLeast(double value) => greaterThanOrEqualTo(value - 0.000001);

double _visibleContrast(Color foreground, Color background) {
  const contrast = FlutterRichTextColorContrast();
  return contrast.contrastRatio(
    contrast.composite(foreground, background),
    background,
  );
}

const _darkTheme = ForumHtmlThemeContext(
  brightness: ForumHtmlBrightness.dark,
  surface: Color(0xFF241916),
  foreground: Color(0xFFF6E8DD),
  link: Color(0xFF8DB7FF),
  quoteSurface: Color(0xFF30231F),
  quoteForeground: Color(0xFFF6E8DD),
  codeSurface: Color(0xFF332622),
  codeForeground: Color(0xFFF6E8DD),
);

const _blackTheme = ForumHtmlThemeContext(
  brightness: ForumHtmlBrightness.dark,
  surface: Color(0xFF000000),
  foreground: Color(0xFFFFFFFF),
  link: Color(0xFF90CAF9),
  quoteSurface: Color(0xFF202020),
  quoteForeground: Color(0xFFFFFFFF),
  codeSurface: Color(0xFF181818),
  codeForeground: Color(0xFFFFFFFF),
);
