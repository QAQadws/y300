part of 'composer_quill_prototype_editor.dart';

class _CollapseEmbedBuilder extends EmbedBuilder {
  const _CollapseEmbedBuilder({
    required this.renderer,
    required this.stickers,
    required this.imageAttachments,
    required this.attachmentResolver,
    required this.showEditAction,
    required this.editEnabled,
    required this.onEdit,
  });

  final ForumBbCodeRenderer renderer;
  final List<StickerItem> stickers;
  final List<ComposerImageAttachment> imageAttachments;
  final ComposerAttachmentPreviewResolver attachmentResolver;
  final bool showEditAction;
  final bool editEnabled;
  final ValueChanged<Map<String, Object?>> onEdit;

  @override
  String get key => composerQuillCollapseEmbedType;

  @override
  bool get expanded => true;

  @override
  String toPlainText(Embed node) {
    final title = composerQuillCollapseEmbedTitle(node.value.data);
    final body = composerQuillCollapseEmbedBody(node.value.data);
    if (title == null || body == null) {
      return node.value.data.toString();
    }
    final payload = composerQuillCollapseEmbedPayload(node.value.data);
    return _collapseSerializer.serializeBlock(
      title: title,
      bodyBbCode: body,
      rawOpeningLine: payload?['rawOpeningLine'] as String?,
      rawClosing: payload?['rawClosing'] as String?,
    );
  }

  @override
  Widget build(BuildContext context, EmbedContext embedContext) {
    final payload = composerQuillCollapseEmbedPayload(
      embedContext.node.value.data,
    );
    if (payload == null) {
      return Text(embedContext.node.value.data.toString());
    }
    final id = payload['id']!.toString();
    final title = payload['title']!.toString();
    final body = payload['body']!.toString();
    final localizations = AppLocalizations.of(context);
    final collapse = ForumCollapseChrome(
      key: Key('composer-quill-collapse-$id'),
      sourceId: id,
      keyPrefix: 'composer-quill-collapse',
      initiallyExpanded: false,
      title: Text(
        title.isEmpty ? localizations.composerCollapseTitleHint : title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: title.isEmpty
            ? Theme.of(context).textTheme.bodyLarge
                  ?.copyWith(color: Theme.of(context).hintColor)
            : Theme.of(context).textTheme.bodyLarge,
      ),
      headerTrailing: showEditAction
          ? IconButton(
              key: Key('composer-quill-collapse-edit-$id'),
              tooltip: localizations.composerCollapseEditTitle,
              onPressed: editEnabled
                  ? () => onEdit(Map.unmodifiable(payload))
                  : null,
              icon: const Icon(Icons.edit_outlined, size: 18),
            )
          : null,
      contentBuilder: (_) => renderer.buildPreview(
        context,
        body,
        stickers: stickers,
        imageAttachments: imageAttachments,
        attachmentResolver: attachmentResolver,
      ),
      expandedSemanticsLabel: localizations.threadHtmlCollapseExpanded,
      collapsedSemanticsLabel: localizations.threadHtmlCollapseCollapsed,
    );
    if (!_hasAdjacentNextCollapse(embedContext.node)) {
      return collapse;
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        collapse,
        SizedBox(
          key: Key('composer-quill-collapse-gap-after-$id'),
          height: _preferredLineHeight(context, embedContext.textStyle),
        ),
      ],
    );
  }

  bool _hasAdjacentNextCollapse(Embed node) {
    final line = node.parent;
    if (line is! Line) {
      return false;
    }
    final nextLine = line.nextLine;
    if (nextLine == null || !nextLine.hasEmbed || nextLine.childCount != 1) {
      return false;
    }
    final next = nextLine.first;
    return next is Embed &&
        composerQuillCollapseEmbedPayload(next.value.data) != null;
  }

  double _preferredLineHeight(BuildContext context, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: 'M', style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    try {
      return painter.preferredLineHeight;
    } finally {
      painter.dispose();
    }
  }
}

class _AttachEmbedBuilder extends EmbedBuilder {
  const _AttachEmbedBuilder({
    required this.attachmentResolver,
    required this.attachImageBuilder,
    required this.attachFileExists,
    required this.maxImageWidth,
  });

  static const _grammar = ComposerAttachBbCodeGrammar();

  final ComposerAttachmentPreviewResolver attachmentResolver;
  final ForumAttachPreviewImageBuilder attachImageBuilder;
  final ForumAttachPreviewFileExists attachFileExists;
  final double maxImageWidth;

  @override
  String get key => composerQuillAttachEmbedType;

  @override
  bool get expanded => false;

  @override
  String toPlainText(Embed node) {
    final aid = composerQuillAttachEmbedAid(node.value.data);
    if (aid == null || aid.trim().isEmpty) {
      return node.value.data.toString();
    }
    return _grammar.codeFor(
      aid,
      composerQuillAttachEmbedTagKind(node.value.data),
    );
  }

  @override
  Widget build(BuildContext context, EmbedContext embedContext) {
    final aid =
        composerQuillAttachEmbedAid(embedContext.node.value.data) ??
        embedContext.node.value.data.toString();
    final resolution = attachmentResolver.resolve(aid);
    if (resolution.isAvailable) {
      final preview = resolution.preview;
      if (preview is! ComposerLocalImagePreview ||
          attachFileExists(File(preview.path))) {
        return Padding(
          key: Key('composer-quill-attach-$aid'),
          padding: _quillAttachmentImagePadding,
          child: ComposerAttachmentPreviewImage(
            key: Key('composer-quill-attach-preview-$aid'),
            imageKey: Key('composer-quill-attach-image-$aid'),
            resolution: resolution,
            maxWidth: maxImageWidth,
            localImageBuilder: attachImageBuilder,
            localFileExists: attachFileExists,
          ),
        );
      }
    }
    final label =
        resolution.label ??
        AppLocalizations.of(context).composerAttachmentFallback(aid);
    return Container(
      key: Key('composer-quill-attach-$aid'),
      margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.image_outlined,
            size: 16,
            color: Theme.of(context).colorScheme.onSecondaryContainer,
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSecondaryContainer,
            ),
          ),
        ],
      ),
    );
  }
}
