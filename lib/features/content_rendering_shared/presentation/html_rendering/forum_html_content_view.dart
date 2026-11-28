import 'package:y300/features/content_rendering_shared/presentation/contracts/forum_html_render_preparer.dart';
import 'package:y300/features/content_rendering_shared/application/forum_html_reader_preferences_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:y300/features/cache/domain/models/forum_image_load_spec.dart';
import 'package:forum_content_renderer/forum_content_renderer.dart';
import 'package:y300/features/content_rendering_shared/domain/models/forum_html_reader_preferences.dart';
import 'package:y300/features/content_rendering_shared/application/forum_html_render_preparer.dart';

import '../../application/forum_html_image_fade_state.dart';
import '../../application/forum_html_preparation_controller.dart';
import '../../application/forum_html_preparation_executor.dart';
import '../../application/forum_html_reader_font_binding.dart';
import 'forum_html_reader_text_style.dart';

import 'package:y300/features/content_rendering_shared/presentation/html_rendering/forum_html_widget_post_renderer.dart';

class ForumHtmlContentView extends ConsumerStatefulWidget {
  const ForumHtmlContentView({
    super.key,
    required this.html,
    required this.sourceId,
    this.imageReferer,
    this.imageCacheOwnerId,
    this.contentImageKind = ForumImageKind.blogInline,
    this.contentLayout = ForumHtmlContentLayout.document,
    this.onOpenLink,
    this.onOpenImage,
    this.theme,
    this.surfaceColor,
    this.foregroundColor,
    this.renderPreparer = const DefaultForumHtmlRenderPreparer(),
    this.preparationExecutor,
    this.linkBaseUri,
    this.useSharedReaderFont = false,
  });

  final String html;
  final String sourceId;
  final String? imageReferer;
  final String? imageCacheOwnerId;
  final ForumImageKind contentImageKind;
  final ForumHtmlContentLayout contentLayout;
  final ValueChanged<String>? onOpenLink;
  final void Function(ForumHtmlReadableImageSequence, ForumHtmlImageRequest)?
  onOpenImage;
  final ForumHtmlThemeContext? theme;
  final Color? surfaceColor;
  final Color? foregroundColor;
  final ForumHtmlRenderPreparer renderPreparer;
  final ForumHtmlPreparationExecutor? preparationExecutor;
  final Uri? linkBaseUri;
  final bool useSharedReaderFont;

  @override
  ConsumerState<ForumHtmlContentView> createState() =>
      _ForumHtmlContentViewState();
}

class _ForumHtmlContentViewState extends ConsumerState<ForumHtmlContentView> {
  late var _preparation = _createPreparation();
  late var _imageFade = ForumHtmlImageFadeState();

  ForumHtmlPreparationController _createPreparation() =>
      ForumHtmlPreparationController(executor: widget.preparationExecutor)
        ..addListener(_onPreparationChanged);

  void _onPreparationChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant ForumHtmlContentView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.preparationExecutor != widget.preparationExecutor) {
      _preparation.dispose();
      _preparation = _createPreparation();
    }
    if (oldWidget.sourceId != widget.sourceId ||
        oldWidget.imageCacheOwnerId != widget.imageCacheOwnerId ||
        oldWidget.html != widget.html) {
      _imageFade = ForumHtmlImageFadeState();
    }
    if (_preparation.hasError) _preparation.reset();
  }

  @override
  void dispose() {
    _preparation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final trimmedHtml = widget.html.trim();
    if (trimmedHtml.isEmpty) {
      _preparation.reset();
      return const SizedBox.shrink();
    }
    final ownerId = _ownerId();
    final fontBinding = widget.useSharedReaderFont
        ? ref.watch(forumHtmlReaderFontBindingProvider)
        : null;
    if (fontBinding != null && !fontBinding.isReady) {
      return const ForumHtmlPreparationPlaceholder();
    }
    final preferences =
        fontBinding?.preferences ??
        ref.watch(forumHtmlReaderPreferencesControllerProvider).value ??
        ForumHtmlReaderPreferences.defaults();
    final materialTheme = Theme.of(context);
    final renderTheme =
        widget.theme ??
        const ForumHtmlRenderThemeFactory().fromMaterialTheme(
          theme: materialTheme,
          surface: widget.surfaceColor ?? materialTheme.colorScheme.surface,
          foreground: widget.foregroundColor,
        );
    final sourceId = widget.sourceId.trim().isEmpty
        ? ownerId
        : widget.sourceId.trim();
    final document = _preparation.resolve(
      ForumHtmlPreparationRequest(
        html: trimmedHtml,
        preferences: preferences,
        theme: renderTheme,
        sourceId: sourceId,
        threadId: ownerId,
        imageCacheOwnerId: ownerId,
        preparer: widget.renderPreparer,
      ),
    );
    if (document == null) return const ForumHtmlPreparationPlaceholder();
    final sequence = document.sequence;
    final onOpenImage = widget.onOpenImage;
    return ForumHtmlWidgetPostRenderer(
      html: trimmedHtml,
      theme: renderTheme,
      sourceId: sourceId,
      threadId: ownerId,
      imageReferer: widget.imageReferer,
      imageCacheOwnerId: ownerId,
      preferences: preferences,
      preparedDocument: document,
      textStyle: fontBinding == null
          ? null
          : resolveForumHtmlReaderTextStyle(
              context,
              preferences: preferences,
              theme: renderTheme,
              font: fontBinding.resolvedFont,
            ),
      contentImageKind: widget.contentImageKind,
      imageFade: _imageFade,
      linkBaseUri: widget.linkBaseUri,
      contentLayout: widget.contentLayout,
      callbacks: ForumHtmlRenderCallbacks(
        onTapImage: onOpenImage == null
            ? null
            : (image) {
                if (mounted) onOpenImage(sequence, image);
              },
        onTapUrl: (url) {
          widget.onOpenLink?.call(url);
          return true;
        },
      ),
    );
  }

  String _ownerId() {
    final owner = widget.imageCacheOwnerId?.trim();
    if (owner != null && owner.isNotEmpty) {
      return owner;
    }
    final source = widget.sourceId.trim();
    return source.isEmpty ? 'html-content' : source;
  }
}
