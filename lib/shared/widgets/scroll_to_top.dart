import 'dart:async';

import 'package:flutter/material.dart';

/// Smoothly scrolls the currently visible vertical [Scrollable] under [context]
/// back to its top offset.
///
/// Returns `true` when an eligible scrollable was found and scrolled.
bool scrollVisibleVerticalToTop(
  BuildContext context, {
  Duration duration = const Duration(milliseconds: 280),
  Curve curve = Curves.easeOutCubic,
}) {
  final rootBox = context.findRenderObject();
  if (rootBox is! RenderBox || !rootBox.attached || !rootBox.hasSize) {
    return false;
  }
  final viewportRect = rootBox.localToGlobal(Offset.zero) & rootBox.size;
  final disableAnimations = MediaQuery.disableAnimationsOf(context);

  ScrollPosition? target;

  void visit(Element element) {
    if (target != null) return;
    final widget = element.widget;
    if (widget is Offstage && widget.offstage) return;
    if (element is StatefulElement && element.state is ScrollableState) {
      final scrollable = element.state as ScrollableState;
      final position = scrollable.position;
      if (position.axis == Axis.vertical &&
          position.hasPixels &&
          position.pixels > position.minScrollExtent) {
        final renderObject = element.renderObject;
        if (renderObject is RenderBox &&
            renderObject.attached &&
            renderObject.hasSize &&
            renderObject.size.width > 0 &&
            renderObject.size.height > 0) {
          final rect =
              renderObject.localToGlobal(Offset.zero) & renderObject.size;
          if (rect.overlaps(viewportRect)) {
            target = position;
            return;
          }
        }
      }
    }
    element.visitChildren(visit);
  }

  context.visitChildElements(visit);

  final position = target;
  if (position == null) return false;

  if (disableAnimations || duration <= Duration.zero) {
    position.jumpTo(position.minScrollExtent);
  } else {
    unawaited(
      position.animateTo(
        position.minScrollExtent,
        duration: duration,
        curve: curve,
      ),
    );
  }
  return true;
}

/// Wraps an [AppBar] title so tapping it smoothly scrolls the enclosing
/// [Scaffold]'s currently visible vertical [Scrollable] back to the top.
class AppBarScrollToTopTitle extends StatelessWidget {
  const AppBarScrollToTopTitle({super.key, required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (onTap != null) {
          onTap!();
          return;
        }
        final scaffoldContext = Scaffold.maybeOf(context)?.context;
        if (scaffoldContext != null) {
          scrollVisibleVerticalToTop(scaffoldContext);
        }
      },
      child: child,
    );
  }
}
