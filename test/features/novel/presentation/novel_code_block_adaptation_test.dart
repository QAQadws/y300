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
import 'package:y300/features/novel/presentation/services/novel_reader_complex_html_flowability_inspector.dart';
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

  test('borderless code blocks keep clear tonal separation and >=4.5 contrast across all app themes and novel presets', () {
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
    for (final host in <String, ThemeData>{
      'lightHost': AppTheme.light(),
      'darkHost': AppTheme.dark(),
    }.entries) {
      for (final preset in NovelReaderThemePreset.values) {
        final palette = novelThemeResolver.resolve(
          preferences: NovelReaderPreferences.defaults().copyWith(
            themePreset: preset,
          ),
          theme: host.value,
        );
        themes['novel:${host.key}:${preset.name}'] =
            const NovelForumHtmlRenderThemeFactory().fromPalette(palette);
      }
    }

    const html =
        '<div id="locked" class="locked">隐藏提示</div>'
        '<div id="code" class="blockcode"><div id="code_abc"><ol>'
        '<li>https://bbs.yamibo.com/api/mobile/index.php?module=viewthread</li>'
        '</ol></div><em onclick="copycode(\$(\'code_abc\'));">复制代码</em></div>'
        '<p>行内 <code id="inline">code()</code></p>';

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
      final codeStyles = policy.customStylesFor(
        fragment.querySelector('#code')!,
      )!;
      final inlineStyles = policy.customStylesFor(
        fragment.querySelector('#inline')!,
      )!;
      final lockedBg = parseHexColor(lockedStyles['background-color']!);
      final codeBg = parseHexColor(codeStyles['background-color']!);
      final inlineBg = parseHexColor(inlineStyles['background-color']!);

      expect(codeStyles.containsKey('border'), isFalse, reason: entry.key);
      expect(codeStyles.containsKey('border-left'), isFalse, reason: entry.key);
      expect(codeStyles['border-radius'], '10px', reason: entry.key);
      expect(codeBg, isNot(theme.surface), reason: entry.key);
      expect(codeBg, isNot(lockedBg), reason: entry.key);
      expect(inlineBg, isNot(theme.surface), reason: entry.key);
      expect(
        visibleContrast(theme.codeForeground, codeBg),
        greaterThanOrEqualTo(4.5 - 1e-6),
        reason: '${entry.key} code foreground on blockcode',
      );
      expect(
        visibleContrast(theme.codeForeground, inlineBg),
        greaterThanOrEqualTo(4.5 - 1e-6),
        reason: '${entry.key} code foreground on inline code',
      );
      expect(
        result.stats.minimumResultContrast ?? 4.5,
        greaterThanOrEqualTo(4.5 - 1e-6),
        reason: '${entry.key} minimum adapted contrast',
      );
      // Inner code element carries no broken author overrides.
      expect(
        colorParser.parseOwn(fragment.querySelector('#code')!).background,
        isNull,
        reason: entry.key,
      );
    }
  });

  test('novel pagination treats Discuz blockcode without <code> or onclick as atomic without mutating DOM', () {
    const classifier = NovelReaderPaginationAtomClassifier();
    const inspector = DefaultNovelReaderComplexHtmlFlowabilityInspector();
    final theme = const ForumHtmlRenderThemeFactory().fromNativeTheme(
      theme: AppTheme.light(),
    );
    const codeHtml =
        '<div class="blockcode"><div><ol>'
        '<li>first line</li><li>second line</li>'
        '</ol></div></div>';

    final flowability = inspector.inspect(codeHtml);
    expect(flowability.isFlowable, isFalse);
    expect(
      flowability.failure,
      NovelReaderComplexHtmlFlowabilityFailure.containsAtomicWidget,
    );

    const anchor = NovelReaderTextAnchor(episodeId: 'ep-1');
    final atom = NovelReaderPaginationAtom(
      atomId: 'blockcode-plain',
      kind: NovelReaderPaginationAtomKind.lineBlock,
      html: codeHtml,
      startAnchor: anchor,
      endAnchor: anchor,
      textLength: 21,
      imageIndices: const <int>[],
      breakability: NovelReaderFlowUnitBreakability.text,
      imagePagePolicy: NovelReaderImagePagePolicy.inline,
    );

    final classified = classifier.classify(
      atom: atom,
      baseStyle: const TextStyle(fontSize: 16, height: 1.5),
      preferences: ForumHtmlReaderPreferences.defaults(),
      theme: theme,
    );
    expect(classified.route, NovelReaderPaginationRoute.atomicWidget);

    // Preparation preserves the original DOM structure and text nodes.
    final prepared = const DefaultForumHtmlRenderPreparer().prepare(
      html:
          '<div class="blockcode"><div id="code_1"><ol><li>abc</li></ol></div>'
          '<em onclick="copycode(\$(\'code_1\'));">复制代码</em></div>',
      preferences: ForumHtmlReaderPreferences.defaults(),
      theme: theme,
      sourceId: 'code-dom-check',
      threadId: null,
      imageCacheOwnerId: null,
    );
    expect(prepared.preparedHtml, contains('class="blockcode"'));
    expect(prepared.preparedHtml, contains('<li>abc</li>'));
    expect(prepared.preparedHtml, contains('复制代码'));
  });
}
