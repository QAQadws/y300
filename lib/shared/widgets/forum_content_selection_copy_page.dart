import 'package:flutter/material.dart';
import 'package:y300/app/theme/app_theme_semantics.dart';
import 'package:y300/core/clipboard/clipboard_text_writer.dart';
import 'package:y300/shared/widgets/forum_inline_selection_scope.dart';
import 'package:y300/shared/widgets/forum_native_surface.dart';

export 'package:y300/shared/widgets/forum_inline_selection_scope.dart'
    show ForumSelectionLinkOpener;

class ForumContentSelectionCopyPage extends StatelessWidget {
  const ForumContentSelectionCopyPage({
    super.key,
    required this.title,
    this.bodyKey,
    required this.child,
    this.resolveForumLink,
    this.onOpenForumLink,
    this.clipboardTextWriter,
    this.isCurrent,
  }) : assert((resolveForumLink == null) == (onOpenForumLink == null));

  final String title;
  final Key? bodyKey;
  final Widget child;

  /// Synchronous local eligibility, including proof that the source URL is
  /// complete. Return its original text, or null to retain the default menu.
  final String? Function(String selectedText)? resolveForumLink;
  final ForumSelectionLinkOpener? onOpenForumLink;
  final ClipboardTextWriter? clipboardTextWriter;
  final bool Function()? isCurrent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final native = theme.y300NativeContent;
    final content = ListView(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 18),
      children: [
        Container(
          key: bodyKey,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: native.card,
            borderRadius: BorderRadius.circular(12),
            boxShadow: ForumNativeSurfaceShadows.card(native.stateLayer),
          ),
          child: DefaultTextStyle.merge(
            style: theme.textTheme.bodyMedium?.copyWith(
              color: native.body,
              height: 1.5,
            ),
            child: child,
          ),
        ),
      ],
    );
    return Scaffold(
      backgroundColor: native.background,
      appBar: AppBar(centerTitle: false, title: Text(title)),
      body: ForumInlineSelectionScope(
        active: true,
        resolveForumLink: resolveForumLink,
        onOpenForumLink: onOpenForumLink,
        clipboardTextWriter: clipboardTextWriter,
        isCurrent: isCurrent,
        exitOnCopy: false,
        exitOnOpenLink: false,
        exitOnTapOutside: false,
        keepAliveWhenActive: false,
        showActiveHighlight: false,
        child: content,
      ),
    );
  }
}
