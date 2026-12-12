import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:y300/app/content_rendering/native_forum_html_render_theme_factory.dart';
import 'package:y300/app/theme/app_theme.dart';
import 'package:y300/app/theme/app_theme_family.dart';
import 'package:y300/features/content_rendering_shared/content_rendering.dart';
import 'package:y300/features/novel/data/models/novel_models.dart';
import 'package:y300/features/novel/domain/models/novel_reader_marks.dart';
import 'package:y300/features/novel/presentation/models/novel_reader_classified_pagination_atom.dart';
import 'package:y300/features/novel/presentation/models/novel_reader_pagination_atom.dart';
import 'package:y300/features/novel/presentation/models/novel_reader_prepared_chapter.dart';
import 'package:y300/features/novel/presentation/services/novel_forum_html_render_theme_factory.dart';
import 'package:y300/features/novel/presentation/services/novel_reader_display_resolvers.dart';
import 'package:y300/features/novel/presentation/services/novel_reader_pagination_atom_classifier.dart';

void main() {
  const adapter = DefaultForumHtmlThemeAdapter();
  const colorParser = CsslibAuthorColorParser();
  const contrast = FlutterRichTextColorContrast();

  Color parseHexColor(String hex) =>
      Color(0xFF000000 | int.parse(hex.substring(1), radix: 16));

  double visibleContrast(Color foreground, Color background) {
    return contrast.contrastRatio(
      contrast.composite(foreground, background),
      background,
    );
  }

  test('borderless hidden blocks keep clear tonal separation and readable contrast across all app themes and novel palettes', () {
    final themes = <String, ForumHtmlThemeContext>{};
    for (final family in AppThemeFamily.values) {
      final lightTheme = AppTheme.build(
        family: family,
        brightness: Brightness.light,
      );
      final darkTheme = AppTheme.build(
        family: family,
        brightness: Brightness.dark,
      );
      themes['app:${family.name}:light'] = const ForumHtmlRenderThemeFactory()
          .fromNativeTheme(theme: lightTheme);
      themes['app:${family.name}:dark'] = const ForumHtmlRenderThemeFactory()
          .fromNativeTheme(theme: darkTheme);
    }
    const novelThemeResolver = NovelReaderThemeResolver();
    for (final preset in NovelReaderThemePreset.values) {
      final palette = novelThemeResolver.resolve(
        preferences: NovelReaderPreferences.defaults().copyWith(
          themePreset: preset,
        ),
        theme: AppTheme.light(),
      );
      themes['novel:${preset.name}'] = const NovelForumHtmlRenderThemeFactory()
          .fromPalette(palette);
    }

    const html =
        '<div id="locked" class="locked">测试用户，如果您要查看本帖隐藏内容请'
        '<a id="reply" href="forum.php?mod=post&amp;action=reply&amp;fid=33&amp;tid=580007">回复</a></div>'
        '<div id="showhide" class="showhide"><h4 id="sh-title">本帖隐藏的内容</h4>'
        '<p>解锁正文</p><a id="inner-link" href="https://bbs.yamibo.com/">链接</a></div>';

    for (final entry in themes.entries) {
      final theme = entry.value;
      final fragment = html_parser.parseFragment(html);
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

      final lockedStyles = policy.customStylesFor(
        fragment.querySelector('#locked')!,
      )!;
      final showHideStyles = policy.customStylesFor(
        fragment.querySelector('#showhide')!,
      )!;
      final titleStyles = policy.customStylesFor(
        fragment.querySelector('#sh-title')!,
      )!;
      final lockedBg = parseHexColor(lockedStyles['background-color']!);
      final showHideBg = parseHexColor(showHideStyles['background-color']!);
      final titleColor = parseHexColor(titleStyles['color']!);
      final replyColor = colorParser
          .parseOwn(fragment.querySelector('#reply')!)
          .foreground;
      final innerLinkColor = colorParser
          .parseOwn(fragment.querySelector('#inner-link')!)
          .foreground;

      expect(lockedStyles.containsKey('border'), isFalse, reason: entry.key);
      expect(showHideStyles.containsKey('border'), isFalse, reason: entry.key);
      expect(lockedStyles['border-radius'], '10px', reason: entry.key);
      expect(showHideStyles['border-radius'], '10px', reason: entry.key);
      expect(lockedBg, isNot(theme.surface), reason: entry.key);
      expect(showHideBg, isNot(theme.surface), reason: entry.key);
      expect(lockedBg, isNot(showHideBg), reason: entry.key);
      expect(
        visibleContrast(theme.foreground, lockedBg),
        greaterThanOrEqualTo(4.5 - 1e-6),
        reason: '${entry.key} body text on locked surface',
      );
      expect(
        visibleContrast(theme.foreground, showHideBg),
        greaterThanOrEqualTo(4.5 - 1e-6),
        reason: '${entry.key} body text on showhide surface',
      );
      expect(
        visibleContrast(titleColor, showHideBg),
        greaterThanOrEqualTo(4.5 - 1e-6),
        reason: '${entry.key} showhide title on showhide surface',
      );
      expect(replyColor, isNotNull, reason: entry.key);
      expect(
        visibleContrast(replyColor!, lockedBg),
        greaterThanOrEqualTo(4.5 - 1e-6),
        reason: '${entry.key} reply link on locked surface',
      );
      expect(innerLinkColor, isNotNull, reason: entry.key);
      expect(
        visibleContrast(innerLinkColor!, showHideBg),
        greaterThanOrEqualTo(4.5 - 1e-6),
        reason: '${entry.key} inner link on showhide surface',
      );
      expect(
        result.stats.minimumResultContrast,
        greaterThanOrEqualTo(4.5 - 1e-6),
        reason: entry.key,
      );
    }
  });

  test('novel pagination keeps block locked notices atomic while allowing showhide and inline locked spans to flow', () {
    const classifier = NovelReaderPaginationAtomClassifier();
    final theme = const ForumHtmlRenderThemeFactory().fromNativeTheme(
      theme: AppTheme.light(),
    );
    const anchor = NovelReaderTextAnchor(episodeId: 'ep-1');
    const baseStyle = TextStyle(fontSize: 18, height: 1.7);
    final readerPreferences = ForumHtmlReaderPreferences.defaults();

    NovelReaderPaginationAtom makeAtom(String id, String html) {
      return NovelReaderPaginationAtom(
        atomId: id,
        kind: NovelReaderPaginationAtomKind.lineBlock,
        html: html,
        startAnchor: anchor,
        endAnchor: anchor,
        textLength: 10,
        imageIndices: const <int>[],
        breakability: NovelReaderFlowUnitBreakability.text,
        imagePagePolicy: NovelReaderImagePagePolicy.inline,
      );
    }

    final lockedWithoutLink = classifier.classify(
      atom: makeAtom(
        'locked-plain',
        '<div class="locked">本帖隐藏内容需要积分高于 100 才可浏览</div>',
      ),
      baseStyle: baseStyle,
      preferences: readerPreferences,
      theme: theme,
    );
    final lockedWithLink = classifier.classify(
      atom: makeAtom(
        'locked-link',
        '<div class="locked">如果您要查看本帖隐藏内容请<a href="forum.php?mod=post&amp;action=reply">回复</a></div>',
      ),
      baseStyle: baseStyle,
      preferences: readerPreferences,
      theme: theme,
    );
    final inlineLockedSpan = classifier.classify(
      atom: makeAtom(
        'inline-locked',
        '<p>普通正文<span class="locked">行内标签</span>继续流式排版</p>',
      ),
      baseStyle: baseStyle,
      preferences: readerPreferences,
      theme: theme,
    );
    final showHide = classifier.classify(
      atom: makeAtom(
        'showhide',
        '<div class="showhide"><h4>本帖隐藏的内容</h4><p>很长的解锁正文段落，应当允许跨页切分。</p></div>',
      ),
      baseStyle: baseStyle,
      preferences: readerPreferences,
      theme: theme,
    );
    final collapseWithLocked = classifier.classify(
      atom: makeAtom(
        'collapse-locked',
        '<div class="showcollapse_box"><div class="showcollapse_title">推理</div>'
            '<div class="showcollapse_content"><div class="locked">隐藏内容请回复</div></div></div>',
      ),
      baseStyle: baseStyle,
      preferences: readerPreferences,
      theme: theme,
    );

    expect(lockedWithoutLink.route, NovelReaderPaginationRoute.atomicWidget);
    expect(lockedWithLink.route, NovelReaderPaginationRoute.atomicWidget);
    expect(
      inlineLockedSpan.route,
      NovelReaderPaginationRoute.flowableComplexText,
    );
    expect(showHide.route, NovelReaderPaginationRoute.flowableComplexText);
    expect(collapseWithLocked.route, NovelReaderPaginationRoute.collapseBlock);
  });
}
