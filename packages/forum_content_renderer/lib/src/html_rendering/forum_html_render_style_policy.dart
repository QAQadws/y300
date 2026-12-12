import 'package:flutter/material.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:html/dom.dart' as html_dom;
import '../helpers/discuz_font_size_policy.dart';
import '../models/forum_html_content_layout.dart';
import '../models/forum_html_render_options.dart';
import 'theme/css_inline_style_declarations.dart';
import 'theme/forum_html_hidden_block_surface.dart';
import 'theme/forum_html_theme_context.dart';

enum ForumHtmlBlockSpacingMode { paragraphLikeDivs, discuzLineDivs }

class ForumHtmlRenderStylePolicy {
  const ForumHtmlRenderStylePolicy(
    this.options, {
    required this.theme,
    this.blockSpacingMode = ForumHtmlBlockSpacingMode.paragraphLikeDivs,
    this.contentLayout = ForumHtmlContentLayout.document,
    this.hasTrailingContent = false,
    CssInlineStyleDeclarationCodec inlineStyleDeclarationCodec =
        const CssInlineStyleDeclarationCodec(),
  }) : _inlineStyleDeclarationCodec = inlineStyleDeclarationCodec;

  final ForumHtmlRenderOptions options;
  final ForumHtmlThemeContext theme;
  final ForumHtmlBlockSpacingMode blockSpacingMode;
  final ForumHtmlContentLayout contentLayout;
  final bool hasTrailingContent;
  final CssInlineStyleDeclarationCodec _inlineStyleDeclarationCodec;

  TextStyle baseTextStyle(BuildContext context) {
    final fallback = Theme.of(context).textTheme.bodyMedium;
    final baseFontSize = fallback?.fontSize ?? 14;
    return (fallback ?? const TextStyle()).copyWith(
      color: theme.foreground,
      fontSize: baseFontSize * options.fontScale,
      height: options.lineHeightScale,
    );
  }

  StylesMap? customStylesFor(html_dom.Element element) {
    final styles = _elementStyles(element);
    if (contentLayout != ForumHtmlContentLayout.compact ||
        isForumCollapseElement(element) ||
        isForumCollapseGatherElement(element)) {
      return styles;
    }
    final tag = element.localName?.toLowerCase();
    if (tag == 'p' || tag == 'div' || tag == 'blockquote') {
      // The HTML renderer otherwise gives every block an implicit 100% width.
      // `auto` preserves block flow while allowing bounded, natural sizing.
      return {...?styles, 'width': 'auto'};
    }
    return styles;
  }

  StylesMap? _elementStyles(html_dom.Element element) {
    if (isForumCollapseElement(element) ||
        isForumCollapseGatherElement(element)) {
      return {'display': 'none'};
    }
    if (_isHiddenNoticeSurface(element)) {
      return {
        'background-color': _toCssHex(
          ForumHtmlHiddenBlockSurface.locked(theme),
        ),
        'color': _toCssHex(theme.foreground),
        'border-radius': '10px',
        'padding': '10px 12px',
        'margin': _paragraphMargin(element),
      };
    }
    if (_isHiddenContentSurface(element)) {
      return {
        'background-color': _toCssHex(
          ForumHtmlHiddenBlockSurface.showHide(theme),
        ),
        'color': _toCssHex(theme.foreground),
        'border-radius': '10px',
        'padding': '10px 12px',
        'margin': _paragraphMargin(element),
      };
    }
    if (_isHiddenContentTitle(element)) {
      return {
        'margin': '0 0 6px',
        'font-size': '0.85em',
        'font-weight': '600',
        'color': _toCssHex(ForumHtmlHiddenBlockSurface.showHideTitle(theme)),
      };
    }
    if (_isQuoteSurface(element)) {
      return {
        'background-color': _toCssHex(theme.quoteSurface),
        'color': _toCssHex(theme.quoteForeground),
        'border-left': '3px solid ${_toCssHex(theme.link)}',
        'border-radius': '6px',
        'padding': '8px 10px',
        'margin': _paragraphMargin(element),
      };
    }
    if (_isQuoteBodyInsideSurface(element)) {
      return {'margin': '0'};
    }
    if (_isCodeLike(element)) {
      return {
        'background-color': _toCssHex(theme.codeSurface),
        'color': _toCssHex(theme.codeForeground),
        'font-family': 'monospace',
        'white-space': 'pre-wrap',
        'overflow-wrap': 'anywhere',
      };
    }
    if (_isTable(element)) {
      return {
        'border-collapse': 'collapse',
        'border-spacing': '0',
        'margin': _paragraphMargin(element),
        'max-width': '100%',
      };
    }
    if (_isTableCell(element)) {
      return {
        'border': '1px solid #d0d0d0',
        'padding': '4px 6px',
        'vertical-align': 'top',
      };
    }
    if (_isContentImage(element)) {
      return {'display': 'block', 'max-width': '100%'};
    }
    if (_isContentImageOnlyAnchor(element)) {
      return {'display': 'block'};
    }
    if (_isParagraphLike(element)) {
      return {'margin': _paragraphMargin(element)};
    }
    return null;
  }

  String _paragraphMargin(html_dom.Element element) {
    final trimEnd =
        contentLayout == ForumHtmlContentLayout.compact &&
        !hasTrailingContent &&
        _isAtContentEnd(element);
    final spacing = trimEnd ? 0.0 : options.paragraphSpacing;
    if (contentLayout == ForumHtmlContentLayout.compact) {
      // Keep all sides explicit: only a fragment's trailing gap is trimmed.
      return '0 0 ${spacing}px 0';
    }
    return '0 0 ${spacing}px';
  }

  bool _isAtContentEnd(html_dom.Element element) {
    // Follow nested wrappers to the fragment edge. Interior paragraph gaps and
    // explicit author margins still use the renderer's normal CSS cascade.
    html_dom.Node node = element;
    while (node.parentNode != null) {
      for (final sibling in node.parentNode!.nodes.reversed) {
        if (identical(sibling, node)) break;
        if (sibling is html_dom.Element ||
            sibling is html_dom.Text && sibling.data.trim().isNotEmpty) {
          return false;
        }
      }
      node = node.parentNode!;
    }
    return true;
  }

  bool isDiscuzEditStatusElement(html_dom.Element element) {
    return element.classes.contains('pstatus');
  }

  bool isForumCollapseElement(html_dom.Element element) {
    return element.classes.contains('showcollapse_box');
  }

  bool isForumCollapseGatherElement(html_dom.Element element) {
    return element.classes.contains('showcollapse_gather');
  }

  bool isForumCollapseInitiallyExpanded(html_dom.Element element) {
    return element.classes.contains('showcollapse_active');
  }

  void prepareFragment(html_dom.DocumentFragment fragment) {
    normalizeStructure(fragment);
    normalizeAuthorStyles(fragment);
  }

  void normalizeStructure(html_dom.DocumentFragment fragment) {
    for (final editStatus in fragment.querySelectorAll('.pstatus')) {
      _normalizeEditStatusSpacing(editStatus);
    }
  }

  void normalizeAuthorStyles(html_dom.DocumentFragment fragment) {
    if (!options.preserveAuthorFontSize || !options.preserveAuthorFontFamily) {
      for (final element in fragment.querySelectorAll('[style]')) {
        _sanitizeStyle(element);
      }
    }
    for (final element in fragment.querySelectorAll('font')) {
      _sanitizeFontElement(element);
    }
  }

  void _normalizeEditStatusSpacing(html_dom.Element editStatus) {
    final parent = editStatus.parentNode;
    if (parent == null) {
      return;
    }
    final editStatusIndex = parent.nodes.indexOf(editStatus);
    if (editStatusIndex < 0) {
      return;
    }
    final removable = <html_dom.Node>[];
    var hasStructuralBreak = false;
    for (
      var index = editStatusIndex + 1;
      index < parent.nodes.length;
      index++
    ) {
      final sibling = parent.nodes[index];
      final isWhitespace =
          sibling is html_dom.Text && sibling.data.trim().isEmpty;
      final isBreak =
          sibling is html_dom.Element &&
          sibling.localName?.toLowerCase() == 'br';
      if (!isWhitespace && !isBreak) {
        break;
      }
      removable.add(sibling);
      hasStructuralBreak = hasStructuralBreak || isBreak;
    }
    if (!hasStructuralBreak) {
      return;
    }
    for (final node in removable) {
      node.remove();
    }
  }

  bool _isParagraphLike(html_dom.Element element) {
    final tagName = element.localName?.toLowerCase();
    return tagName == 'p' ||
        tagName == 'blockquote' ||
        (tagName == 'div' &&
            blockSpacingMode == ForumHtmlBlockSpacingMode.paragraphLikeDivs);
  }

  bool _isHiddenNoticeSurface(html_dom.Element element) {
    return _isHiddenSurfaceContainer(element) &&
        element.classes.contains('locked');
  }

  bool _isHiddenContentSurface(html_dom.Element element) {
    return _isHiddenSurfaceContainer(element) &&
        element.classes.contains('showhide');
  }

  bool _isHiddenContentTitle(html_dom.Element element) {
    if (element.localName?.toLowerCase() != 'h4') {
      return false;
    }
    final parent = element.parent;
    return parent != null && _isHiddenContentSurface(parent);
  }

  bool _isHiddenSurfaceContainer(html_dom.Element element) {
    final tagName = element.localName?.toLowerCase();
    return tagName == 'div' ||
        tagName == 'p' ||
        tagName == 'blockquote' ||
        tagName == 'section';
  }

  bool _isQuoteSurface(html_dom.Element element) {
    if (element.classes.contains('quote')) {
      return true;
    }
    return element.localName?.toLowerCase() == 'blockquote' &&
        !_hasQuoteContainerAncestor(element);
  }

  bool _isQuoteBodyInsideSurface(html_dom.Element element) {
    return element.localName?.toLowerCase() == 'blockquote' &&
        _hasQuoteContainerAncestor(element);
  }

  bool _hasQuoteContainerAncestor(html_dom.Element element) {
    html_dom.Node? ancestor = element.parentNode;
    while (ancestor != null) {
      if (ancestor is html_dom.Element && ancestor.classes.contains('quote')) {
        return true;
      }
      ancestor = ancestor.parentNode;
    }
    return false;
  }

  String _toCssHex(Color color) {
    final rgb = color.toARGB32() & 0x00FFFFFF;
    return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  bool _isCodeLike(html_dom.Element element) {
    final tagName = element.localName?.toLowerCase();
    return tagName == 'pre' ||
        tagName == 'code' ||
        element.classes.contains('blockcode');
  }

  bool _isTable(html_dom.Element element) {
    return element.localName?.toLowerCase() == 'table';
  }

  bool _isTableCell(html_dom.Element element) {
    final tagName = element.localName?.toLowerCase();
    return tagName == 'td' || tagName == 'th';
  }

  bool _isContentImage(html_dom.Element element) {
    return element.localName?.toLowerCase() == 'img' &&
        !_isForumStickerImage(element);
  }

  bool _isContentImageOnlyAnchor(html_dom.Element element) {
    if (element.localName?.toLowerCase() != 'a' ||
        element.text.trim().isNotEmpty ||
        element.children.isEmpty) {
      return false;
    }
    return element.children.every(_isContentImage);
  }

  bool _isForumStickerImage(html_dom.Element element) {
    final source = [
      element.attributes['src'],
      element.attributes['data-src'],
      element.attributes['data-original'],
      element.attributes['file'],
      element.attributes['zoomfile'],
    ].whereType<String>().join(' ').toLowerCase();
    return source.contains('static/image/smiley/');
  }

  void _sanitizeStyle(html_dom.Element element) {
    final style = element.attributes['style'];
    if (style == null || style.trim().isEmpty) {
      return;
    }
    final parsed = _inlineStyleDeclarationCodec.tryParse(style);
    if (parsed == null) {
      return;
    }
    final kept = CssInlineStyleDeclarationList(
      parsed.declarations.where(
        (declaration) => !_shouldDropStyleProperty(declaration.property),
      ),
    );
    if (kept.declarations.length == parsed.declarations.length) {
      return;
    }
    if (kept.declarations.isEmpty) {
      element.attributes.remove('style');
    } else {
      element.attributes['style'] = kept.toCss();
    }
  }

  void _sanitizeFontElement(html_dom.Element element) {
    if (element.localName?.toLowerCase() != 'font') {
      return;
    }
    if (!options.preserveAuthorFontFamily) {
      element.attributes.remove('face');
    }
    if (!options.preserveAuthorFontSize) {
      element.attributes.remove('size');
    } else {
      _normalizeDiscuzFontSize(element);
    }
  }

  void _normalizeDiscuzFontSize(html_dom.Element element) {
    final size = element.attributes['size']?.trim();
    if (size == null || size.isEmpty) {
      return;
    }
    final percent = DiscuzFontSizePolicy.cssPercentFor(size);
    if (percent == null) {
      element.attributes.remove('size');
      return;
    }
    if (_upsertStyleDeclaration(element, 'font-size', percent)) {
      element.attributes.remove('size');
    }
  }

  bool _upsertStyleDeclaration(
    html_dom.Element element,
    String property,
    String value,
  ) {
    final parsed = _inlineStyleDeclarationCodec.tryParse(
      element.attributes['style'] ?? '',
    );
    if (parsed == null) {
      return false;
    }
    element.attributes['style'] = parsed
        .upsert(property: property, value: value)
        .toCss();
    return true;
  }

  bool _shouldDropStyleProperty(String property) {
    return !options.preserveAuthorFontSize && property == 'font-size' ||
        !options.preserveAuthorFontFamily && property == 'font-family';
  }
}
