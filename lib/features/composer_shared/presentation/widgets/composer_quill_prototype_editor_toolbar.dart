part of 'composer_quill_prototype_editor.dart';

class _PrototypeToolbar extends StatelessWidget {
  const _PrototypeToolbar({
    required this.keyPrefix,
    required this.enabled,
    required this.onFormatPressed,
    required this.onAlignPressed,
    required this.onQuotePressed,
    required this.onLinkPressed,
    required this.onStickerPressed,
    required this.onImagePressed,
    required this.onExtraActionPressed,
    this.extraToolbarActions = const <ComposerToolbarAction>[],
  });

  final String keyPrefix;
  final bool enabled;
  final VoidCallback onFormatPressed;
  final VoidCallback onAlignPressed;
  final VoidCallback onQuotePressed;
  final VoidCallback onLinkPressed;
  final VoidCallback onStickerPressed;
  final VoidCallback onImagePressed;
  final ValueChanged<ComposerToolbarAction> onExtraActionPressed;
  final List<ComposerToolbarAction> extraToolbarActions;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.symmetric(horizontal: 4),
      child: SizedBox(
        height: 56,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _ToolbarButton(
                key: Key('$keyPrefix-format-button'),
                tooltip: AppLocalizations.of(context).composerFormat,
                icon: Icons.text_fields,
                onPressed: enabled ? onFormatPressed : null,
              ),
              _ToolbarButton(
                key: Key('$keyPrefix-align-button'),
                tooltip: AppLocalizations.of(context).composerAlignment,
                icon: Icons.format_align_center,
                onPressed: enabled ? onAlignPressed : null,
              ),
              _ToolbarButton(
                key: Key('$keyPrefix-quote-button'),
                tooltip: AppLocalizations.of(context).composerQuote,
                icon: Icons.format_quote,
                onPressed: enabled ? onQuotePressed : null,
              ),
              _ToolbarButton(
                key: Key('$keyPrefix-link-button'),
                tooltip: AppLocalizations.of(context).composerLink,
                icon: Icons.add_link,
                onPressed: enabled ? onLinkPressed : null,
              ),
              _ToolbarButton(
                key: Key('$keyPrefix-sticker-button'),
                tooltip: AppLocalizations.of(context).composerSticker,
                icon: Icons.mood,
                onPressed: enabled ? onStickerPressed : null,
              ),
              _ToolbarButton(
                key: Key('$keyPrefix-image-button'),
                tooltip: AppLocalizations.of(context).composerImage,
                icon: Icons.image_outlined,
                onPressed: enabled ? onImagePressed : null,
              ),
              for (final action in extraToolbarActions)
                _ToolbarButton(
                  key: action.key,
                  tooltip: action.tooltip,
                  icon: action.icon,
                  onPressed: enabled && action.isAvailable
                      ? () => onExtraActionPressed(action)
                      : null,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ToolPanelFrame extends StatelessWidget {
  const _ToolPanelFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 8,
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(top: false, child: child),
    );
  }
}

class _AlignPanel extends StatelessWidget {
  const _AlignPanel({required this.keyPrefix, required this.onSelected});

  final String keyPrefix;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return ListView(
      key: Key('$keyPrefix-align-sheet'),
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 16),
      children: [
        ListTile(
          key: Key('$keyPrefix-align-left'),
          leading: const Icon(Icons.format_align_left),
          title: Text(AppLocalizations.of(context).composerAlignLeft),
          onTap: () => onSelected('left'),
        ),
        ListTile(
          key: Key('$keyPrefix-align-center'),
          leading: const Icon(Icons.format_align_center),
          title: Text(AppLocalizations.of(context).composerAlignCenter),
          onTap: () => onSelected('center'),
        ),
        ListTile(
          key: Key('$keyPrefix-align-right'),
          leading: const Icon(Icons.format_align_right),
          title: Text(AppLocalizations.of(context).composerAlignRight),
          onTap: () => onSelected('right'),
        ),
      ],
    );
  }
}

class _ToolbarButton extends StatelessWidget {
  const _ToolbarButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(tooltip: tooltip, icon: Icon(icon), onPressed: onPressed);
  }
}

class _FormatSheet extends StatefulWidget {
  const _FormatSheet({
    required this.keyPrefix,
    required this.controller,
    this.embedded = false,
    this.onTypingStyleChanged,
  });

  final String keyPrefix;
  final QuillController controller;
  final bool embedded;
  final VoidCallback? onTypingStyleChanged;

  @override
  State<_FormatSheet> createState() => _FormatSheetState();
}

class _FormatSheetState extends State<_FormatSheet> {
  static final List<Attribute<dynamic>> _clearableAttributes =
      <Attribute<dynamic>>[
        Attribute.bold,
        Attribute.italic,
        Attribute.underline,
        Attribute.strikeThrough,
        Attribute.size,
        Attribute.color,
        Attribute.background,
      ];
  static const _textColorPalette = <Color>[
    Color(0xff000000),
    Color(0xffffffff),
    Color(0xff666666),
    Color(0xffd32f2f),
    Color(0xfff57c00),
    Color(0xfffbc02d),
    Color(0xff388e3c),
    Color(0xff0288d1),
    Color(0xff1976d2),
    Color(0xff7b1fa2),
    Color(0xffc2185b),
  ];
  static const _backgroundColorPalette = <Color>[
    Color(0xffffffff),
    Color(0xffeeeeee),
    Color(0xfffff3b0),
    Color(0xffffe0b2),
    Color(0xffffcdd2),
    Color(0xfff8bbd0),
    Color(0xffe1bee7),
    Color(0xffbbdefb),
    Color(0xffc8e6c9),
    Color(0xffb2ebf2),
  ];

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_handleControllerChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_handleControllerChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = widget.embedded
        ? 0.0
        : MediaQuery.viewInsetsOf(context).bottom;
    final currentSize = composerDiscuzSizeForQuillSize(
      _attributeValue(Attribute.size),
    );
    final currentColor = _attributeValue(Attribute.color)?.toString();
    final currentBackColor = _attributeValue(Attribute.background)?.toString();
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + bottomInset),
        child: Column(
          key: Key('${widget.keyPrefix}-format-sheet'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _FormatIconToggle(
                          key: Key('${widget.keyPrefix}-format-bold-toggle'),
                          icon: Icons.format_bold,
                          tooltip: AppLocalizations.of(context).composerBold,
                          selected: _isAttributeActive(Attribute.bold),
                          onSelected: (_) => _toggleAttribute(Attribute.bold),
                        ),
                        const SizedBox(width: 8),
                        _FormatIconToggle(
                          key: Key('${widget.keyPrefix}-format-italic-toggle'),
                          icon: Icons.format_italic,
                          tooltip: AppLocalizations.of(context).composerItalic,
                          selected: _isAttributeActive(Attribute.italic),
                          onSelected: (_) => _toggleAttribute(Attribute.italic),
                        ),
                        const SizedBox(width: 8),
                        _FormatIconToggle(
                          key: Key(
                            '${widget.keyPrefix}-format-underline-toggle',
                          ),
                          icon: Icons.format_underline,
                          tooltip: AppLocalizations.of(context)
                              .composerUnderline,
                          selected: _isAttributeActive(Attribute.underline),
                          onSelected: (_) =>
                              _toggleAttribute(Attribute.underline),
                        ),
                        const SizedBox(width: 8),
                        _FormatIconToggle(
                          key: Key('${widget.keyPrefix}-format-strike-toggle'),
                          icon: Icons.format_strikethrough,
                          tooltip: AppLocalizations.of(context)
                              .composerStrikethrough,
                          selected: _isAttributeActive(Attribute.strikeThrough),
                          onSelected: (_) =>
                              _toggleAttribute(Attribute.strikeThrough),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  key: Key('${widget.keyPrefix}-format-clear-state-button'),
                  onPressed: _hasClearableStyle ? _clearAllStyles : null,
                  child: Text(
                    AppLocalizations.of(context).composerClearFormatting,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Text(
                    AppLocalizations.of(context).composerFontSize,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                TextButton(
                  key: Key('${widget.keyPrefix}-format-clear-size-button'),
                  onPressed: currentSize == null
                      ? null
                      : () => _clearAttribute(Attribute.size),
                  child: Text(
                    AppLocalizations.of(context).composerClearFontSize,
                  ),
                ),
              ],
            ),
            SingleChildScrollView(
              key: Key('${widget.keyPrefix}-format-size-row'),
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var size = 1; size <= 7; size += 1) ...[
                    _FormatSizeChip(
                      key: Key('${widget.keyPrefix}-format-size-$size'),
                      size: size,
                      selected: currentSize == size.toString(),
                      onSelected: () => _toggleSize(size),
                    ),
                    if (size != 7) const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Text(
                    AppLocalizations.of(context).composerTextColor,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                TextButton(
                  key: Key('${widget.keyPrefix}-format-clear-color-button'),
                  onPressed: _attributeValue(Attribute.color) == null
                      ? null
                      : () => _clearAttribute(Attribute.color),
                  child: Text(
                    AppLocalizations.of(context).composerClearTextColor,
                  ),
                ),
              ],
            ),
            _HorizontalColorStrip(
              key: Key('${widget.keyPrefix}-format-color-strip'),
              keyPrefix: '${widget.keyPrefix}-format-color',
              colors: _textColorPalette,
              selectedHex: currentColor,
              onSelected: (color) => _setAttribute(
                Attribute.color,
                composerBbCodeColorToHex(color),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Text(
                    AppLocalizations.of(context).composerBackgroundColor,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                TextButton(
                  key: Key('${widget.keyPrefix}-format-clear-backcolor-button'),
                  onPressed: _attributeValue(Attribute.background) == null
                      ? null
                      : () => _clearAttribute(Attribute.background),
                  child: Text(
                    AppLocalizations.of(context).composerClearBackgroundColor,
                  ),
                ),
              ],
            ),
            _HorizontalColorStrip(
              key: Key('${widget.keyPrefix}-format-backcolor-strip'),
              keyPrefix: '${widget.keyPrefix}-format-backcolor',
              colors: _backgroundColorPalette,
              selectedHex: currentBackColor,
              onSelected: (color) => _setAttribute(
                Attribute.background,
                composerBbCodeColorToHex(color),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (!widget.embedded)
                  TextButton(
                    key: Key('${widget.keyPrefix}-format-close-button'),
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(AppLocalizations.of(context).commonClose),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _handleControllerChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  bool _isAttributeActive(Attribute<dynamic> attribute) {
    return _attributeValue(attribute) != null;
  }

  Object? _attributeValue(Attribute<dynamic> attribute) {
    return widget.controller
        .getSelectionStyle()
        .attributes[attribute.key]
        ?.value;
  }

  bool get _hasClearableStyle {
    final controller = widget.controller;
    if (controller.selection.isCollapsed) {
      return _containsClearableStyle(controller.getSelectionStyle());
    }
    return controller.getAllSelectionStyles().any(_containsClearableStyle);
  }

  bool _containsClearableStyle(Style style) {
    return _clearableAttributes.any(
      (attribute) => style.attributes[attribute.key]?.value != null,
    );
  }

  void _toggleAttribute(Attribute<dynamic> attribute) {
    _runQuillMutationWithoutKeyboard(() {
      widget.controller.formatSelection(
        _isAttributeActive(attribute)
            ? Attribute.clone(attribute, null)
            : attribute,
      );
    });
  }

  void _toggleSize(int size) {
    final value = size.toString();
    if (composerDiscuzSizeForQuillSize(_attributeValue(Attribute.size)) ==
        value) {
      _clearAttribute(Attribute.size);
      return;
    }
    final quillSize = composerQuillSizeForDiscuzSize(size);
    if (quillSize != null) {
      _setAttribute(Attribute.size, quillSize);
    }
  }

  void _setAttribute(Attribute<dynamic> attribute, Object value) {
    _runQuillMutationWithoutKeyboard(() {
      widget.controller.formatSelection(Attribute.clone(attribute, value));
    });
  }

  void _clearAttribute(Attribute<dynamic> attribute) {
    _runQuillMutationWithoutKeyboard(() {
      widget.controller.formatSelection(Attribute.clone(attribute, null));
    });
  }

  void _clearAllStyles() {
    _runQuillMutationWithoutKeyboard(() {
      final controller = widget.controller;
      final selection = controller.selection;
      if (selection.isCollapsed) {
        var style = controller.toggledStyle;
        for (final attribute in _clearableAttributes) {
          style = style.put(Attribute.clone(attribute, null));
        }
        controller.forceToggledStyle(style);
        return;
      }

      final clearedAttributes = <String, dynamic>{
        for (final attribute in _clearableAttributes) attribute.key: null,
      };
      final delta = Delta()
        ..retain(selection.start)
        ..retain(selection.end - selection.start, clearedAttributes);
      controller.compose(delta, selection, ChangeSource.local);
    });
  }

  void _runQuillMutationWithoutKeyboard(VoidCallback mutation) {
    widget.controller.skipRequestKeyboard = true;
    try {
      mutation();
      widget.onTypingStyleChanged?.call();
    } finally {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          return;
        }
        if (widget.controller.skipRequestKeyboard) {
          widget.controller.skipRequestKeyboard = false;
        }
      });
    }
  }
}

class _FormatIconToggle extends StatelessWidget {
  const _FormatIconToggle({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.selected,
    required this.onSelected,
  });

  final IconData icon;
  final String tooltip;
  final bool selected;
  final ValueChanged<bool> onSelected;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: IconButton.filledTonal(
        isSelected: selected,
        selectedIcon: Icon(icon),
        icon: Icon(icon),
        style: IconButton.styleFrom(
          fixedSize: const Size.square(44),
          backgroundColor: selected
              ? colorScheme.secondaryContainer
              : colorScheme.surfaceContainerHighest,
          foregroundColor: selected
              ? colorScheme.onSecondaryContainer
              : colorScheme.onSurfaceVariant,
        ),
        onPressed: () => onSelected(!selected),
      ),
    );
  }
}

class _FormatSizeChip extends StatelessWidget {
  const _FormatSizeChip({
    super.key,
    required this.size,
    required this.selected,
    required this.onSelected,
  });

  final int size;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 44,
      height: 40,
      child: ChoiceChip(
        label: Center(child: Text(size.toString())),
        selected: selected,
        onSelected: (_) => onSelected(),
        showCheckmark: false,
        visualDensity: VisualDensity.compact,
      ),
    );
  }
}

class _HorizontalColorStrip extends StatelessWidget {
  const _HorizontalColorStrip({
    super.key,
    required this.keyPrefix,
    required this.colors,
    required this.selectedHex,
    required this.onSelected,
  });

  final String keyPrefix;
  final List<Color> colors;
  final String? selectedHex;
  final ValueChanged<Color> onSelected;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final color in colors) ...[
            _ColorSwatchButton(
              key: Key('$keyPrefix-swatch-${_hexKey(color)}'),
              color: color,
              selected: selectedHex == composerBbCodeColorToHex(color),
              onPressed: () => onSelected(color),
            ),
            if (color != colors.last) const SizedBox(width: 10),
          ],
        ],
      ),
    );
  }

  String _hexKey(Color color) {
    return composerBbCodeColorToHex(color).substring(1);
  }
}

class _ColorSwatchButton extends StatelessWidget {
  const _ColorSwatchButton({
    super.key,
    required this.color,
    required this.selected,
    required this.onPressed,
  });

  final Color color;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final borderColor = selected
        ? colorScheme.primary
        : colorScheme.outlineVariant;
    return Tooltip(
      message: composerBbCodeColorToHex(color),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onPressed,
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color,
            border: Border.all(color: borderColor, width: selected ? 3 : 1),
          ),
          child: selected
              ? Icon(
                  Icons.check,
                  size: 18,
                  color:
                      ThemeData.estimateBrightnessForColor(color) ==
                          Brightness.dark
                      ? Colors.white
                      : Colors.black,
                )
              : null,
        ),
      ),
    );
  }
}
