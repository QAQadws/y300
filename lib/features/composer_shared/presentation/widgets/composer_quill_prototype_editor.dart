import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_quill/quill_delta.dart';
import 'package:y300/features/composer_shared/domain/models/composer_attachment_models.dart';
import 'package:y300/features/composer_shared/domain/models/composer_attachment_preview_models.dart';
import 'package:y300/features/composer_shared/domain/models/composer_insertion_models.dart';
import 'package:y300/features/composer_shared/domain/models/sticker_models.dart';
import 'package:forum_markup_core/forum_markup_core.dart';
import 'package:y300/features/composer_shared/domain/services/composer_attachment_preview_resolvers.dart';
import 'package:y300/features/composer_shared/presentation/quill/composer_quill_bbcode_codec.dart';
import 'package:y300/features/composer_shared/presentation/quill/composer_quill_collapse_editor_models.dart';
import 'package:y300/features/composer_shared/presentation/quill/composer_quill_document_sync_coordinator.dart';
import 'package:y300/features/composer_shared/presentation/quill/composer_quill_collapse_insertion_service.dart';
import 'package:y300/features/composer_shared/presentation/quill/composer_quill_embeds.dart';
import 'package:y300/features/composer_shared/presentation/quill/composer_quill_sticker_embed_builder.dart';
import 'package:y300/features/composer_shared/presentation/quill/composer_quill_size_mapping.dart';
import 'package:y300/features/composer_shared/presentation/quill/composer_quill_selection_adapter.dart';
import 'package:y300/features/composer_shared/presentation/quill/composer_quill_typing_style_snapshot.dart';
import 'package:y300/features/composer_shared/presentation/bbcode/forum_bbcode_renderer.dart';
import 'package:y300/features/composer_shared/presentation/widgets/composer_bbcode_color_picker_sheet.dart';
import 'package:y300/features/composer_shared/presentation/widgets/composer_link_sheet.dart';
import 'package:y300/features/composer_shared/presentation/widgets/composer_attachment_preview.dart';
import 'package:y300/features/composer_shared/presentation/widgets/composer_collapse_editor_page.dart';
import 'package:y300/features/composer_shared/presentation/widgets/composer_toolbar_action.dart';
import 'package:y300/l10n/app_localizations.dart';
import 'package:y300/features/composer_shared/presentation/widgets/composer_sticker_group_panel.dart';
import 'package:y300/shared/widgets/forum_content_spacing.dart';
import 'package:forum_content_renderer/forum_content_renderer.dart';

part 'composer_quill_prototype_editor_toolbar.dart';
part 'composer_quill_prototype_editor_embeds.dart';

const _quillEditorPadding = EdgeInsets.all(
  ForumContentSpacing.quillInnerHorizontal,
);
const _quillAttachmentImagePadding = EdgeInsets.symmetric(
  horizontal: 2,
  vertical: 4,
);
const _unboundedQuillAttachmentMaxWidth = 320.0;
const _collapseSerializer = ComposerCollapseSerializer();

Widget _defaultQuillAttachImageBuilder(File file, Key key) {
  return Image.file(
    file,
    key: key,
    fit: BoxFit.contain,
    errorBuilder: (_, _, _) => const SizedBox.shrink(),
  );
}

bool _defaultQuillAttachFileExists(File file) {
  return file.existsSync();
}

enum ComposerQuillToolPanel { format, align, sticker }

final class _ComposerQuillCommandTarget {
  const _ComposerQuillCommandTarget({
    required this.controller,
    required this.focusNode,
    required this.selection,
  });

  final QuillController controller;
  final FocusNode focusNode;
  final TextSelection selection;
}

class ComposerQuillPrototypeEditor extends StatelessWidget {
  const ComposerQuillPrototypeEditor({
    super.key,
    this.controller,
    this.initialBbCode,
    this.onBbCodeChanged,
    this.onImagePressed,
    this.localAttachmentInsertionBuilder,
    this.messageRevision = 0,
    this.lastMessageMutation,
    this.stickers = const <StickerItem>[],
    this.stickerGroups = const <StickerGroup>[],
    this.initialStickerGroupId,
    this.onStickerGroupChanged,
    this.imageAttachments = const <ComposerImageAttachment>[],
    this.attachmentResolver,
    this.collapseRenderer,
    this.capabilities = ComposerQuillCapabilities.message,
    this.isUploadingImages = false,
    this.imageUploadCurrent = 0,
    this.imageUploadTotal = 0,
    this.extraToolbarActions = const <ComposerToolbarAction>[],
    this.attachImageBuilder = _defaultQuillAttachImageBuilder,
    this.attachFileExists = _defaultQuillAttachFileExists,
    this.keyPrefix = 'composer-quill-prototype',
    this.minHeight = 220,
    this.expand = false,
    this.contentPadding = const EdgeInsets.fromLTRB(
      ForumContentSpacing.composerQuillSurfaceHorizontal,
      ForumContentSpacing.composerBodyTop,
      ForumContentSpacing.composerQuillSurfaceHorizontal,
      ForumContentSpacing.composerBodyBottom,
    ),
  });

  final QuillController? controller;
  final String? initialBbCode;
  final ValueChanged<String>? onBbCodeChanged;
  final ComposerImageInsertCallback? onImagePressed;
  final ComposerLocalAttachmentInsertionBuilder?
  localAttachmentInsertionBuilder;
  final int messageRevision;
  final ComposerTextMutation? lastMessageMutation;
  final List<StickerItem> stickers;
  final List<StickerGroup> stickerGroups;
  final String? initialStickerGroupId;
  final ValueChanged<String>? onStickerGroupChanged;
  final List<ComposerImageAttachment> imageAttachments;
  final ComposerAttachmentPreviewResolver? attachmentResolver;
  final ForumBbCodeRenderer? collapseRenderer;
  final ComposerQuillCapabilities capabilities;
  final bool isUploadingImages;
  final int imageUploadCurrent;
  final int imageUploadTotal;
  final List<ComposerToolbarAction> extraToolbarActions;
  final ForumAttachPreviewImageBuilder? attachImageBuilder;
  final ForumAttachPreviewFileExists? attachFileExists;
  final String keyPrefix;
  final double minHeight;
  final bool expand;
  final EdgeInsetsGeometry contentPadding;

  @override
  Widget build(BuildContext context) {
    return ComposerQuillEditorSurface(
      controller: controller,
      initialBbCode: initialBbCode,
      onBbCodeChanged: onBbCodeChanged,
      onImagePressed: onImagePressed,
      localAttachmentInsertionBuilder: localAttachmentInsertionBuilder,
      messageRevision: messageRevision,
      lastMessageMutation: lastMessageMutation,
      stickers: stickers,
      stickerGroups: stickerGroups,
      initialStickerGroupId: initialStickerGroupId,
      onStickerGroupChanged: onStickerGroupChanged,
      imageAttachments: imageAttachments,
      attachmentResolver: attachmentResolver,
      collapseRenderer: collapseRenderer,
      capabilities: capabilities,
      isUploadingImages: isUploadingImages,
      imageUploadCurrent: imageUploadCurrent,
      imageUploadTotal: imageUploadTotal,
      extraToolbarActions: extraToolbarActions,
      attachImageBuilder: attachImageBuilder,
      attachFileExists: attachFileExists,
      keyPrefix: keyPrefix,
      minHeight: minHeight,
      expand: expand,
      contentPadding: contentPadding,
    );
  }
}

class ComposerQuillEditorSurface extends StatefulWidget {
  const ComposerQuillEditorSurface({
    super.key,
    this.controller,
    this.bbCode,
    this.initialBbCode,
    this.onBbCodeChanged,
    this.onImagePressed,
    this.localAttachmentInsertionBuilder,
    this.messageRevision = 0,
    this.lastMessageMutation,
    this.stickers = const <StickerItem>[],
    this.stickerGroups = const <StickerGroup>[],
    this.initialStickerGroupId,
    this.onStickerGroupChanged,
    this.imageAttachments = const <ComposerImageAttachment>[],
    this.attachmentResolver,
    this.collapseRenderer,
    this.capabilities = ComposerQuillCapabilities.message,
    this.isUploadingImages = false,
    this.imageUploadCurrent = 0,
    this.imageUploadTotal = 0,
    this.extraToolbarActions = const <ComposerToolbarAction>[],
    this.attachImageBuilder = _defaultQuillAttachImageBuilder,
    this.attachFileExists = _defaultQuillAttachFileExists,
    this.keyPrefix = 'composer-quill',
    this.minHeight = 220,
    this.expand = false,
    this.enabled = true,
    this.hintText,
    this.contentPadding = const EdgeInsets.fromLTRB(
      ForumContentSpacing.composerQuillSurfaceHorizontal,
      ForumContentSpacing.composerBodyTop,
      ForumContentSpacing.composerQuillSurfaceHorizontal,
      ForumContentSpacing.composerBodyBottom,
    ),
  });

  final QuillController? controller;
  final String? bbCode;
  final String? initialBbCode;
  final ValueChanged<String>? onBbCodeChanged;
  final ComposerImageInsertCallback? onImagePressed;
  final ComposerLocalAttachmentInsertionBuilder?
  localAttachmentInsertionBuilder;
  final int messageRevision;
  final ComposerTextMutation? lastMessageMutation;
  final List<StickerItem> stickers;
  final List<StickerGroup> stickerGroups;
  final String? initialStickerGroupId;
  final ValueChanged<String>? onStickerGroupChanged;
  final List<ComposerImageAttachment> imageAttachments;
  final ComposerAttachmentPreviewResolver? attachmentResolver;
  final ForumBbCodeRenderer? collapseRenderer;
  final ComposerQuillCapabilities capabilities;
  final bool isUploadingImages;
  final int imageUploadCurrent;
  final int imageUploadTotal;
  final List<ComposerToolbarAction> extraToolbarActions;
  final ForumAttachPreviewImageBuilder? attachImageBuilder;
  final ForumAttachPreviewFileExists? attachFileExists;
  final String keyPrefix;
  final double minHeight;
  final bool expand;
  final bool enabled;
  final String? hintText;
  final EdgeInsetsGeometry contentPadding;

  @override
  State<ComposerQuillEditorSurface> createState() {
    return _ComposerQuillEditorSurfaceState();
  }
}

class _ComposerQuillEditorSurfaceState
    extends State<ComposerQuillEditorSurface> {
  static const _codec = ComposerQuillBbCodeCodec();
  static const _selectionAdapter = ComposerQuillSelectionAdapter();
  static const _collapseInsertionService =
      ComposerQuillCollapseInsertionService();

  late final QuillController _controller;
  late final bool _ownsController;
  late final FocusNode _focusNode;
  late final ScrollController _scrollController;
  late final ComposerQuillDocumentSyncCoordinator _documentSync;
  String get _bbCodeText => _documentSync.bbCode;
  int get _documentGeneration => _documentSync.documentGeneration;
  int _nextCollapseId = 0;
  ComposerQuillToolPanel? _activePanel;
  Key? _activeExtraPanelKey;
  double _lastKeyboardHeight = 0;
  double? _pendingKeyboardToolbarOffset;
  ComposerQuillTypingStyleSnapshot? _pendingTypingStyleSnapshot;
  QuillController? _pendingTypingStyleController;
  _ComposerQuillCommandTarget? _toolbarCommandTarget;
  ComposerCollapseEditorHostController? _activeCollapseHost;
  bool _isCollapseHostSyncScheduled = false;
  int _editorTapGeneration = 0;
  bool _isWaitingForKeyboardDismissForPanel = false;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    if (widget.controller != null) {
      _controller = widget.controller!;
    } else {
      final document = _initialBbCode().isEmpty
          ? Document()
          : _codec.decodeDocument(_initialBbCode());
      final offset = (document.length - 1).clamp(0, document.length).toInt();
      _controller = QuillController(
        document: document,
        selection: TextSelection.collapsed(offset: offset),
      );
    }
    _focusNode = FocusNode();
    _focusNode.addListener(_handleEditorFocusChanged);
    _scrollController = ScrollController();
    _documentSync = ComposerQuillDocumentSyncCoordinator(
      controller: _controller,
      bbCode: widget.bbCode,
      scheduleAfterFrame: (callback) {
        WidgetsBinding.instance.addPostFrameCallback((_) => callback());
      },
      onBbCodeChanged: (value) {
        widget.onBbCodeChanged?.call(value);
        if (mounted) setState(() {});
      },
    );
  }

  String _initialBbCode() {
    return widget.bbCode ?? widget.initialBbCode ?? '';
  }

  @override
  void dispose() {
    _activeCollapseHost?.invalidate();
    _documentSync.close();
    if (_ownsController) {
      _controller.dispose();
    }
    _focusNode.removeListener(_handleEditorFocusChanged);
    _focusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final keyboardHeight = MediaQuery.viewInsetsOf(context).bottom;
    if (keyboardHeight > 0) {
      _lastKeyboardHeight = keyboardHeight;
      if (_pendingKeyboardToolbarOffset != null) {
        _pendingKeyboardToolbarOffset = null;
      }
    }
    final hasVisiblePanel =
        !(_isWaitingForKeyboardDismissForPanel && keyboardHeight > 0) &&
        _hasActiveToolPanel;
    final panelHeight = hasVisiblePanel ? _toolPanelHeight(context) : 0.0;
    final toolbarOffset = !hasVisiblePanel
        ? keyboardHeight > 0
              ? keyboardHeight
              : _pendingKeyboardToolbarOffset ?? 0.0
        : panelHeight;
    final toolbarHeight = _toolbarHeight(context);
    final bottomSpacer = toolbarOffset + toolbarHeight;
    final resolvedContentPadding = widget.contentPadding.resolve(
      Directionality.of(context),
    );
    return SizedBox(
      height: widget.expand ? double.infinity : null,
      child: Stack(
        children: [
          Positioned.fill(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                resolvedContentPadding.left,
                resolvedContentPadding.top,
                resolvedContentPadding.right,
                resolvedContentPadding.bottom + bottomSpacer,
              ),
              child: LayoutBuilder(
                builder: (context, editorConstraints) {
                  final editor = _buildEditor(
                    context,
                    attachmentMaxWidth: _attachmentMaxWidth(editorConstraints),
                  );
                  return widget.expand
                      ? editor
                      : SingleChildScrollView(child: editor);
                },
              ),
            ),
          ),
          if (hasVisiblePanel)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: panelHeight,
              child: _ToolPanelFrame(
                key: Key('${widget.keyPrefix}-tool-panel'),
                child: _buildToolPanel(context),
              ),
            ),
          AnimatedPositioned(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            left: 0,
            right: 0,
            bottom: toolbarOffset,
            child: _PrototypeToolbar(
              keyPrefix: widget.keyPrefix,
              enabled: widget.enabled,
              onFormatPressed: () =>
                  _toggleToolPanel(ComposerQuillToolPanel.format),
              onAlignPressed: () =>
                  _toggleToolPanel(ComposerQuillToolPanel.align),
              onQuotePressed: _toggleQuote,
              onLinkPressed: () => _openLinkSheet(context),
              onStickerPressed: () =>
                  _toggleToolPanel(ComposerQuillToolPanel.sticker),
              onImagePressed: _handleImagePressed,
              extraToolbarActions: _toolbarActions(context),
              onExtraActionPressed: _handleExtraToolbarAction,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEditor(
    BuildContext context, {
    required double attachmentMaxWidth,
  }) {
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: widget.minHeight),
      child: IgnorePointer(
        ignoring: !widget.enabled,
        child: QuillEditor.basic(
          key: Key('${widget.keyPrefix}-editor'),
          controller: _controller,
          focusNode: _focusNode,
          scrollController: _scrollController,
          config: QuillEditorConfig(
            placeholder:
                widget.hintText ??
                AppLocalizations.of(context).composerStartTypingHint,
            padding: _quillEditorPadding,
            showCursor: true,
            enableInteractiveSelection: true,
            onTapDown: (_, _) => _handleEditorTapDown(),
            onTapUp: (_, _) => _handleEditorTapUp(controller: _controller),
            embedBuilders: [
              ComposerQuillStickerEmbedBuilder(stickers: _stickerLookupItems()),
              _AttachEmbedBuilder(
                attachmentResolver: _attachmentResolver(),
                attachImageBuilder:
                    widget.attachImageBuilder ??
                    _defaultQuillAttachImageBuilder,
                attachFileExists:
                    widget.attachFileExists ?? _defaultQuillAttachFileExists,
                maxImageWidth: attachmentMaxWidth,
              ),
              _CollapseEmbedBuilder(
                renderer:
                    widget.collapseRenderer ??
                    const FlutterBbCodeForumRenderer(),
                stickers: _stickerLookupItems(),
                imageAttachments: widget.imageAttachments,
                attachmentResolver: _attachmentResolver(),
                showEditAction: widget.capabilities.canEditCollapse,
                editEnabled: widget.enabled,
                onEdit: _openCollapseEditor,
              ),
            ],
          ),
        ),
      ),
    );
  }

  double _attachmentMaxWidth(BoxConstraints editorConstraints) {
    if (!editorConstraints.maxWidth.isFinite) {
      return _unboundedQuillAttachmentMaxWidth;
    }
    final availableWidth =
        editorConstraints.maxWidth -
        _quillEditorPadding.horizontal -
        _quillAttachmentImagePadding.horizontal;
    return availableWidth > 0 ? availableWidth : 0;
  }

  Widget _buildToolPanel(BuildContext context) {
    final extraPanelKey = _activeExtraPanelKey;
    if (extraPanelKey != null) {
      final action = _extraPanelAction(extraPanelKey);
      return action?.panelBuilder?.call(context) ?? const SizedBox.shrink();
    }
    return switch (_activePanel) {
      ComposerQuillToolPanel.format => _FormatSheet(
        keyPrefix: widget.keyPrefix,
        controller: _currentToolbarCommandTarget().controller,
        embedded: true,
        onTypingStyleChanged: _captureTypingStyleSnapshot,
      ),
      ComposerQuillToolPanel.align => _AlignPanel(
        keyPrefix: widget.keyPrefix,
        onSelected: _applyAlign,
      ),
      ComposerQuillToolPanel.sticker => ComposerStickerGroupPanel(
        keyPrefix: widget.keyPrefix,
        groups: _visibleStickerGroups(),
        initialGroupId: widget.initialStickerGroupId,
        onGroupChanged: widget.onStickerGroupChanged ?? (_) {},
        onSelected: _insertStickerItem,
      ),
      null => const SizedBox.shrink(),
    };
  }

  bool get _hasActiveToolPanel =>
      _activePanel != null || _activeExtraPanelKey != null;

  ComposerToolbarAction? _extraPanelAction(Key key) {
    for (final action in widget.extraToolbarActions) {
      if (action.key == key && action.panelBuilder != null) {
        return action;
      }
    }
    return null;
  }

  List<StickerGroup> _visibleStickerGroups() {
    final groups = widget.stickerGroups
        .where((group) => group.stickers.isNotEmpty)
        .toList(growable: false);
    if (groups.isNotEmpty) {
      return groups;
    }
    return [
      if (widget.stickers.isNotEmpty)
        StickerGroup(id: 'all', title: 'all', stickers: widget.stickers),
    ];
  }

  List<StickerItem> _stickerLookupItems() {
    if (widget.stickers.isNotEmpty) {
      return widget.stickers;
    }
    return [
      for (final group in widget.stickerGroups)
        for (final sticker in group.stickers) sticker,
    ];
  }

  List<ComposerToolbarAction> _toolbarActions(BuildContext context) {
    return [
      if (widget.capabilities.canCreateCollapse)
        ComposerToolbarAction.command(
          key: ValueKey<String>('${widget.keyPrefix}-collapse-button'),
          icon: Icons.unfold_more,
          tooltip: AppLocalizations.of(context).composerCollapse,
          command: ComposerToolbarCommand.createCollapse,
        ),
      ...widget.extraToolbarActions.where(
        (action) =>
            widget.capabilities.canCreateCollapse ||
            action.command != ComposerToolbarCommand.createCollapse,
      ),
    ];
  }

  ComposerAttachmentPreviewResolver _attachmentResolver() {
    return widget.attachmentResolver ??
        UploadedComposerAttachmentPreviewResolver(
          imageAttachments: widget.imageAttachments,
        );
  }

  double _toolPanelHeight(BuildContext context) {
    final screenHeight = MediaQuery.sizeOf(context).height;
    final fallback = screenHeight * 0.32;
    if (_lastKeyboardHeight > 0) {
      return _lastKeyboardHeight.clamp(240.0, screenHeight * 0.55).toDouble();
    }
    return fallback.clamp(240.0, 360.0).toDouble();
  }

  double _toolbarHeight(BuildContext context) {
    return 56 + MediaQuery.paddingOf(context).bottom;
  }

  bool _handleEditorTapDown() {
    _editorTapGeneration += 1;
    _closeToolPanelForEditorInput();
    return false;
  }

  bool _handleEditorTapUp({required QuillController controller}) {
    final generation = _editorTapGeneration;
    final snapshot = _pendingTypingStyleSnapshot;
    if (snapshot == null) {
      return false;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _editorTapGeneration) {
        return;
      }
      final selection = controller.selection;
      final documentEnd = (controller.document.length - 1).clamp(
        0,
        controller.document.length,
      );
      if (selection.isCollapsed && selection.extentOffset == documentEnd) {
        snapshot.restore(controller);
      }
      _pendingTypingStyleSnapshot = null;
      _pendingTypingStyleController = null;
    });
    return false;
  }

  void _handleEditorFocusChanged() {
    if (_focusNode.hasFocus && _hasActiveToolPanel) {
      _closeToolPanelForEditorInput();
    }
  }

  _ComposerQuillCommandTarget _captureCommandTarget() {
    return _ComposerQuillCommandTarget(
      controller: _controller,
      focusNode: _focusNode,
      selection: _controller.selection,
    );
  }

  _ComposerQuillCommandTarget _currentToolbarCommandTarget() {
    final captured = _toolbarCommandTarget;
    if (captured != null && identical(captured.controller, _controller)) {
      return captured;
    }
    return _captureCommandTarget();
  }

  void _requestCommandFocus(_ComposerQuillCommandTarget target) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && identical(target.controller, _controller)) {
        target.focusNode.requestFocus();
      }
    });
  }

  void _captureTypingStyleSnapshot() {
    final controller = _currentToolbarCommandTarget().controller;
    _pendingTypingStyleController = controller;
    _pendingTypingStyleSnapshot = controller.selection.isCollapsed
        ? ComposerQuillTypingStyleSnapshot.capture(controller)
        : null;
  }

  void _restoreTypingStyleSnapshot() {
    final snapshot = _pendingTypingStyleSnapshot;
    _pendingTypingStyleSnapshot = null;
    final controller =
        _pendingTypingStyleController ??
        _currentToolbarCommandTarget().controller;
    _pendingTypingStyleController = null;
    snapshot?.restore(controller);
  }

  void _toggleToolPanel(ComposerQuillToolPanel panel) {
    if (!widget.enabled) {
      return;
    }
    if (_activePanel == panel && _activeExtraPanelKey == null) {
      final target = _currentToolbarCommandTarget();
      final panelHeight = _toolPanelHeight(context);
      setState(() {
        _activePanel = null;
        _activeExtraPanelKey = null;
        _isWaitingForKeyboardDismissForPanel = false;
        _pendingKeyboardToolbarOffset = panelHeight;
      });
      _restoreTypingStyleSnapshot();
      _toolbarCommandTarget = null;
      _requestCommandFocus(target);
      return;
    }
    _toolbarCommandTarget = _captureCommandTarget();
    _pendingKeyboardToolbarOffset = null;
    _isWaitingForKeyboardDismissForPanel =
        MediaQuery.viewInsetsOf(context).bottom > 0;
    FocusScope.of(context).unfocus();
    setState(() {
      _activePanel = panel;
      _activeExtraPanelKey = null;
    });
  }

  void _handleExtraToolbarAction(ComposerToolbarAction action) {
    if (action.command == ComposerToolbarCommand.createCollapse) {
      _openNewCollapseEditor();
      return;
    }
    final panelBuilder = action.panelBuilder;
    if (panelBuilder == null) {
      action.onPressed?.call();
      return;
    }
    if (!widget.enabled) {
      return;
    }
    if (_activeExtraPanelKey == action.key && _activePanel == null) {
      final target = _currentToolbarCommandTarget();
      final panelHeight = _toolPanelHeight(context);
      setState(() {
        _activePanel = null;
        _activeExtraPanelKey = null;
        _isWaitingForKeyboardDismissForPanel = false;
        _pendingKeyboardToolbarOffset = panelHeight;
      });
      _restoreTypingStyleSnapshot();
      _toolbarCommandTarget = null;
      _requestCommandFocus(target);
      return;
    }
    _toolbarCommandTarget = _captureCommandTarget();
    _pendingKeyboardToolbarOffset = null;
    _isWaitingForKeyboardDismissForPanel =
        MediaQuery.viewInsetsOf(context).bottom > 0;
    FocusScope.of(context).unfocus();
    setState(() {
      _activePanel = null;
      _activeExtraPanelKey = action.key;
    });
  }

  Future<void> _openNewCollapseEditor() async {
    if (!widget.enabled || !widget.capabilities.canCreateCollapse) {
      return;
    }
    final target = _captureCommandTarget();
    final controller = target.controller;
    final selection = target.selection;
    final canReplaceSelection = _selectionContainsOnlyPlainText(
      controller,
      selection,
    );
    final selectedBody = selection.isCollapsed || !canReplaceSelection
        ? ''
        : _codec.encodeDelta(
            controller.document.toDelta().slice(selection.start, selection.end),
          );
    final generation = _documentGeneration;
    final source = _bbCodeText;
    final id = _newCollapseId();
    await _showCollapseEditor(
      isNew: true,
      initialDraft: ComposerCollapseDraft(title: '', bodyBbCode: selectedBody),
      onSave: (draft) async {
        if (!mounted ||
            generation != _documentGeneration ||
            source != _bbCodeText) {
          return ComposerCollapseCommitStatus.conflict;
        }
        _runQuillMutationWithoutKeyboard(target, () {
          _collapseInsertionService.insert(
            controller: controller,
            selection: selection,
            embed: composerQuillCollapseEmbed(
              id: id,
              title: draft.title,
              body: draft.bodyBbCode,
            ),
            replaceSelection: selection.isCollapsed || canReplaceSelection,
          );
        });
        return ComposerCollapseCommitStatus.applied;
      },
    );
  }

  Future<void> _openCollapseEditor(Map<String, Object?> payload) async {
    if (!widget.enabled || !widget.capabilities.canEditCollapse) {
      return;
    }
    final handle = ComposerQuillCollapseHandle.fromPayload(payload);
    final generation = _documentGeneration;
    final target = _captureCommandTarget();
    await _showCollapseEditor(
      isNew: false,
      initialDraft: ComposerCollapseDraft(
        title: handle.title,
        bodyBbCode: handle.body,
      ),
      onSave: (draft) async {
        if (!mounted || generation != _documentGeneration) {
          return ComposerCollapseCommitStatus.conflict;
        }
        var applied = false;
        _runQuillMutationWithoutKeyboard(target, () {
          applied = _collapseInsertionService.replace(
            controller: _controller,
            expected: handle,
            replacement: composerQuillCollapseEmbed(
              id: handle.id,
              title: draft.title,
              body: draft.bodyBbCode,
              rawOpeningLine: handle.rawOpeningLine,
              rawClosing: handle.rawClosing,
            ),
          );
        });
        return applied
            ? ComposerCollapseCommitStatus.applied
            : ComposerCollapseCommitStatus.conflict;
      },
      onDelete: () async {
        if (!mounted || generation != _documentGeneration) {
          return ComposerCollapseCommitStatus.conflict;
        }
        var applied = false;
        _runQuillMutationWithoutKeyboard(target, () {
          applied = _collapseInsertionService.delete(
            controller: _controller,
            expected: handle,
          );
        });
        return applied
            ? ComposerCollapseCommitStatus.applied
            : ComposerCollapseCommitStatus.conflict;
      },
    );
  }

  Future<void> _showCollapseEditor({
    required bool isNew,
    required ComposerCollapseDraft initialDraft,
    required Future<ComposerCollapseCommitStatus> Function(
      ComposerCollapseDraft draft,
    )
    onSave,
    Future<ComposerCollapseCommitStatus> Function()? onDelete,
  }) async {
    if (!mounted || _activeCollapseHost != null) {
      return;
    }
    _closeToolPanelForEditorInput();
    FocusScope.of(context).unfocus();
    final host = ComposerCollapseEditorHostController(_collapseHostSnapshot());
    _activeCollapseHost = host;
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => ComposerCollapseEditorPage(
            isNew: isNew,
            initialDraft: initialDraft,
            hostController: host,
            bodyCapabilities: widget.capabilities.nestedBody,
            onSave: onSave,
            onDelete: onDelete,
            onImagePressed: widget.onImagePressed,
            stickers: widget.stickers,
            stickerGroups: widget.stickerGroups,
            initialStickerGroupId: widget.initialStickerGroupId,
            onStickerGroupChanged: widget.onStickerGroupChanged,
            collapseRenderer:
                widget.collapseRenderer ?? const FlutterBbCodeForumRenderer(),
            extraToolbarActions: widget.extraToolbarActions,
            attachImageBuilder: widget.attachImageBuilder,
            attachFileExists: widget.attachFileExists,
            keyPrefix: '${widget.keyPrefix}-collapse-editor',
          ),
        ),
      );
    } finally {
      host.invalidate();
      if (identical(_activeCollapseHost, host)) {
        _activeCollapseHost = null;
      }
      host.dispose();
    }
  }

  ComposerCollapseEditorHostSnapshot _collapseHostSnapshot() {
    return ComposerCollapseEditorHostSnapshot(
      enabled: widget.enabled,
      documentGeneration: _documentGeneration,
      isUploadingImages: widget.isUploadingImages,
      imageUploadCurrent: widget.imageUploadCurrent,
      imageUploadTotal: widget.imageUploadTotal,
      imageAttachments: List<ComposerImageAttachment>.unmodifiable(
        widget.imageAttachments,
      ),
      attachmentResolver: _attachmentResolver(),
    );
  }

  String _newCollapseId() {
    return 'collapse-editor-$_documentGeneration-${_nextCollapseId++}';
  }

  bool _selectionContainsOnlyPlainText(
    QuillController controller,
    TextSelection selection,
  ) {
    if (selection.isCollapsed) {
      return true;
    }
    var offset = 0;
    for (final operation in controller.document.toDelta().toList()) {
      final data = operation.data;
      final length = data is String ? data.length : 1;
      final overlaps =
          offset < selection.end && offset + length > selection.start;
      if (overlaps && operation.data is! String) {
        return false;
      }
      offset += length;
    }
    return true;
  }

  void _closeToolPanelForEditorInput() {
    if (!_hasActiveToolPanel) {
      return;
    }
    final panelHeight = _toolPanelHeight(context);
    setState(() {
      _activePanel = null;
      _activeExtraPanelKey = null;
      _isWaitingForKeyboardDismissForPanel = false;
      _pendingKeyboardToolbarOffset = panelHeight;
    });
    _toolbarCommandTarget = null;
  }

  void _resetTransientInteractionState() {
    _editorTapGeneration += 1;
    _pendingTypingStyleSnapshot = null;
    _pendingTypingStyleController = null;
    _toolbarCommandTarget = null;
    _pendingKeyboardToolbarOffset = null;
    _isWaitingForKeyboardDismissForPanel = false;
    if (_hasActiveToolPanel) {
      setState(() {
        _activePanel = null;
        _activeExtraPanelKey = null;
      });
    }
  }

  void _applyAlign(String align) {
    if (!widget.enabled) {
      return;
    }
    final attribute = switch (align) {
      'left' => Attribute.leftAlignment,
      'center' => Attribute.centerAlignment,
      'right' => Attribute.rightAlignment,
      _ => null,
    };
    if (attribute != null) {
      final target = _currentToolbarCommandTarget();
      _runQuillMutationWithoutKeyboard(target, () {
        target.controller.formatSelection(attribute);
      });
    }
  }

  Future<void> _openLinkSheet(BuildContext context) async {
    if (!widget.enabled) {
      return;
    }
    final target = _captureCommandTarget();
    _closeToolPanelForEditorInput();
    FocusScope.of(context).unfocus();
    final link = await showComposerLinkSheet(
      context: context,
      keyPrefix: widget.keyPrefix,
    );
    if (!mounted) {
      return;
    }
    if (link != null && identical(target.controller, _controller)) {
      _applyLink(link, target);
    }
    _restoreTypingStyleSnapshot();
    _requestCommandFocus(target);
  }

  void _applyLink(ComposerLinkDraft link, _ComposerQuillCommandTarget target) {
    if (!widget.enabled || !identical(target.controller, _controller)) {
      return;
    }
    _runQuillMutationWithoutKeyboard(target, () {
      final controller = target.controller;
      final selection = controller.selection;
      if (selection.isCollapsed) {
        final offset = selection.start;
        final restoredStyle = controller.toggledStyle.removeAll({
          Attribute.link,
        });
        controller.toggledStyle = const Style();
        controller.replaceText(
          offset,
          0,
          link.label,
          TextSelection(
            baseOffset: offset,
            extentOffset: offset + link.label.length,
          ),
        );
        controller.formatSelection(Attribute.clone(Attribute.link, link.url));
        controller.updateSelection(
          TextSelection.collapsed(offset: offset + link.label.length),
          ChangeSource.local,
        );
        controller.toggledStyle = restoredStyle;
      } else {
        controller.formatSelection(Attribute.clone(Attribute.link, link.url));
      }
    });
  }

  void _insertStickerItem(StickerItem sticker) {
    if (!widget.enabled) {
      return;
    }
    final target = _currentToolbarCommandTarget();
    _runQuillMutationWithoutKeyboard(target, () {
      _insertEmbed(
        target,
        composerQuillStickerEmbed(sticker.code),
        requestFocus: false,
      );
    });
  }

  void _runQuillMutationWithoutKeyboard(
    _ComposerQuillCommandTarget target,
    VoidCallback mutation,
  ) {
    if (!identical(target.controller, _controller)) {
      return;
    }
    final controller = target.controller;
    controller.skipRequestKeyboard = true;
    try {
      mutation();
    } finally {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          return;
        }
        if (controller.skipRequestKeyboard) {
          controller.skipRequestKeyboard = false;
        }
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final keyboardHeight = MediaQuery.viewInsetsOf(context).bottom;
    if (keyboardHeight > 0) {
      _lastKeyboardHeight = keyboardHeight;
      if (_hasActiveToolPanel && !_isWaitingForKeyboardDismissForPanel) {
        _activePanel = null;
        _activeExtraPanelKey = null;
        _toolbarCommandTarget = null;
        _pendingKeyboardToolbarOffset = null;
      }
    } else {
      _isWaitingForKeyboardDismissForPanel = false;
    }
  }

  @override
  void didUpdateWidget(covariant ComposerQuillEditorSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _resetTransientInteractionState();
    }
    final activeExtraPanelKey = _activeExtraPanelKey;
    if ((!widget.enabled && oldWidget.enabled) ||
        (activeExtraPanelKey != null &&
            _extraPanelAction(activeExtraPanelKey) == null)) {
      _resetTransientInteractionState();
    }
    if (oldWidget.bbCode != widget.bbCode ||
        oldWidget.messageRevision != widget.messageRevision ||
        oldWidget.lastMessageMutation != widget.lastMessageMutation) {
      _syncExternalBbCode();
    }
    _scheduleCollapseHostSnapshotSync();
  }

  void _scheduleCollapseHostSnapshotSync() {
    if (_activeCollapseHost == null || _isCollapseHostSyncScheduled) {
      return;
    }
    _isCollapseHostSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _isCollapseHostSyncScheduled = false;
      if (!mounted) {
        return;
      }
      _activeCollapseHost?.updateSnapshot(_collapseHostSnapshot());
    });
  }

  void _syncExternalBbCode() {
    final external = widget.bbCode;
    if (external == null || external == _bbCodeText) {
      return;
    }
    _resetTransientInteractionState();
    _documentSync.applyExternalBbCode(
      external,
      messageRevision: widget.messageRevision,
      mutation: widget.lastMessageMutation,
    );
    setState(() {});
  }

  Future<void> _insertImage(_ComposerQuillCommandTarget target) async {
    if (!widget.enabled || !identical(target.controller, _controller)) {
      return;
    }
    final callback = widget.onImagePressed;
    if (callback == null) {
      return;
    }
    final controller = target.controller;
    final sourceSelection = _selectionAdapter.toSourceSelection(
      source: _bbCodeText,
      document: controller.document,
      selection: target.selection,
    );
    final localInsertion = sourceSelection == null
        ? null
        : widget.localAttachmentInsertionBuilder?.call(
            selection: sourceSelection,
            baseRevision: widget.messageRevision,
          );
    final anchor = sourceSelection == null
        ? null
        : ComposerInsertionAnchor(
            baseRevision: widget.messageRevision,
            selection: sourceSelection,
            mode: ComposerEditorMode.quill,
            localAttachmentInsertion: localInsertion,
          );
    await callback(anchor);
  }

  Future<void> _handleImagePressed() async {
    final target = _captureCommandTarget();
    _closeToolPanelForEditorInput();
    await _insertImage(target);
    if (!mounted) {
      return;
    }
    _restoreTypingStyleSnapshot();
    _requestCommandFocus(target);
  }

  void _insertEmbed(
    _ComposerQuillCommandTarget target,
    Embeddable embed, {
    bool requestFocus = true,
    bool replaceSelection = true,
  }) {
    if (!widget.enabled || !identical(target.controller, _controller)) {
      return;
    }
    final controller = target.controller;
    final selection = controller.selection;
    final index = selection.start.clamp(0, controller.document.length).toInt();
    final length = replaceSelection ? selection.end - selection.start : 0;
    controller.replaceText(
      index,
      length < 0 ? 0 : length,
      embed,
      TextSelection.collapsed(offset: index + 1),
    );
    if (requestFocus) {
      _requestCommandFocus(target);
    }
  }

  void _toggleQuote() {
    if (!widget.enabled) {
      return;
    }
    final target = _captureCommandTarget();
    _closeToolPanelForEditorInput();
    _runQuillMutationWithoutKeyboard(target, () {
      final controller = target.controller;
      final line = _currentLine(controller);
      if (line == null) {
        return;
      }
      final isQuoted = _isLineQuoted(line);
      if (!isQuoted && _isEmptyUnquotedBoundaryAfterQuote(controller, line)) {
        _startQuoteAfterBoundaryLine(controller, line);
        return;
      }
      if (controller.selection.isCollapsed) {
        _formatCurrentLineQuote(controller, line, enable: !isQuoted);
      } else {
        controller.formatSelection(
          isQuoted
              ? Attribute.clone(Attribute.blockQuote, null)
              : Attribute.blockQuote,
        );
      }
    });
    _restoreTypingStyleSnapshot();
    _requestCommandFocus(target);
  }

  Line? _currentLine(QuillController controller) {
    final length = controller.document.length;
    final selectionStart = controller.selection.start;
    final index = selectionStart.clamp(0, length).toInt();
    final query = controller.document.queryChild(index);
    return query.node is Line ? query.node as Line : null;
  }

  bool _isLineQuoted(Line line) {
    return line.style.attributes[Attribute.blockQuote.key]?.value == true ||
        line.parent is Block &&
            (line.parent as Block)
                    .style
                    .attributes[Attribute.blockQuote.key]
                    ?.value ==
                true;
  }

  bool _isEmptyUnquotedBoundaryAfterQuote(
    QuillController controller,
    Line line,
  ) {
    if (_isLineQuoted(line) || line.isNotEmpty) {
      return false;
    }
    final previousLine = _previousLine(controller, line);
    return previousLine != null && _isLineQuoted(previousLine);
  }

  Line? _previousLine(QuillController controller, Line line) {
    final offset = line.documentOffset;
    if (offset <= 0) {
      return null;
    }
    final query = controller.document.queryChild(offset - 1);
    return query.node is Line ? query.node as Line : null;
  }

  void _startQuoteAfterBoundaryLine(
    QuillController controller,
    Line boundaryLine,
  ) {
    final insertOffset = boundaryLine.documentOffset;
    controller.replaceText(
      insertOffset,
      0,
      '\n',
      TextSelection.collapsed(offset: insertOffset + 1),
    );
    final quoteLineBreakOffset = insertOffset + 1;
    controller.formatText(quoteLineBreakOffset, 1, Attribute.blockQuote);
    controller.updateSelection(
      TextSelection.collapsed(offset: quoteLineBreakOffset),
      ChangeSource.local,
    );
  }

  void _formatCurrentLineQuote(
    QuillController controller,
    Line line, {
    required bool enable,
  }) {
    final lineBreakOffset = line.documentOffset + line.length - 1;
    controller.formatText(
      lineBreakOffset,
      1,
      enable
          ? Attribute.blockQuote
          : Attribute.clone(Attribute.blockQuote, null),
    );
    if (line.isEmpty) {
      controller.updateSelection(
        TextSelection.collapsed(offset: line.documentOffset),
        ChangeSource.local,
      );
    }
  }
}
