import 'dart:ui';

import 'package:html/dom.dart' as html_dom;

import 'forum_html_theme_context.dart';

/// Shared borderless tonal surfaces and container predicates for Discuz
/// `.blockcode`, `<pre>`, and inline `<code>` elements.
///
/// Interpolating from [ForumHtmlThemeContext.surface] toward
/// [ForumHtmlThemeContext.foreground] guarantees consistent, theme-tinted
/// separation across all light/dark app palettes and novel reader themes
/// without adding a box border.
abstract final class ForumHtmlCodeBlockSurface {
  static Color block(ForumHtmlThemeContext theme) {
    final weight = theme.brightness == ForumHtmlBrightness.dark ? 0.11 : 0.075;
    return Color.lerp(theme.surface, theme.foreground, weight) ??
        theme.codeSurface;
  }

  static Color inline(ForumHtmlThemeContext theme) {
    final weight = theme.brightness == ForumHtmlBrightness.dark ? 0.10 : 0.065;
    return Color.lerp(theme.surface, theme.foreground, weight) ??
        theme.codeSurface;
  }

  static bool isCodeBlockElement(html_dom.Element element) {
    final tagName = element.localName?.toLowerCase();
    if (tagName == 'pre') {
      return true;
    }
    return (tagName == 'div' ||
            tagName == 'p' ||
            tagName == 'blockquote' ||
            tagName == 'section') &&
        element.classes.contains('blockcode');
  }

  static bool hasCodeBlockAncestor(html_dom.Element element) {
    html_dom.Node? ancestor = element.parentNode;
    while (ancestor != null) {
      if (ancestor is html_dom.Element && isCodeBlockElement(ancestor)) {
        return true;
      }
      ancestor = ancestor.parentNode;
    }
    return false;
  }
}
