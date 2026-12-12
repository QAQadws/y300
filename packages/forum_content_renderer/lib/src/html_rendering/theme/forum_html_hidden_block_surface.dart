import 'dart:ui';

import 'forum_html_theme_context.dart';

/// Shared borderless tonal surfaces for Discuz `.locked` and `.showhide` blocks.
///
/// Interpolating from [ForumHtmlThemeContext.surface] toward
/// [ForumHtmlThemeContext.foreground] guarantees a consistent, theme-tinted
/// separation across all light/dark app palettes and novel reader themes
/// without adding a box border.
abstract final class ForumHtmlHiddenBlockSurface {
  static Color locked(ForumHtmlThemeContext theme) {
    final weight = theme.brightness == ForumHtmlBrightness.dark ? 0.09 : 0.06;
    return Color.lerp(theme.surface, theme.foreground, weight) ??
        theme.quoteSurface;
  }

  static Color showHide(ForumHtmlThemeContext theme) {
    final weight = theme.brightness == ForumHtmlBrightness.dark ? 0.07 : 0.045;
    return Color.lerp(theme.surface, theme.foreground, weight) ??
        theme.quoteSurface;
  }

  static Color showHideTitle(ForumHtmlThemeContext theme) {
    final surface = showHide(theme);
    return Color.lerp(theme.foreground, surface, 0.22) ?? theme.foreground;
  }
}
