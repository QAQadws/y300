import 'dart:async';

import 'package:flutter/material.dart';

/// Delays showing a loading indicator so quick reads do not flash feedback.
class DelayedLoadingView extends StatefulWidget {
  const DelayedLoadingView({
    super.key,
    required this.child,
    this.delay = defaultDelay,
    this.beforeDelay,
  });

  static const Duration defaultDelay = Duration(milliseconds: 180);

  final Widget child;
  final Duration delay;
  final Widget? beforeDelay;

  @override
  State<DelayedLoadingView> createState() => _DelayedLoadingViewState();
}

class _DelayedLoadingViewState extends State<DelayedLoadingView> {
  Timer? _delay;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    if (widget.delay <= Duration.zero) {
      _visible = true;
    } else {
      _delay = Timer(widget.delay, () {
        if (mounted) setState(() => _visible = true);
      });
    }
  }

  @override
  void dispose() {
    _delay?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return widget.beforeDelay ?? const SizedBox.shrink();
    return widget.child;
  }
}

/// Suppresses feedback for quick reads and keeps longer waits static.
class DelayedLoadingStatus extends StatelessWidget {
  const DelayedLoadingStatus({
    super.key,
    required this.label,
    this.beforeDelay,
  });

  static const Duration defaultDelay = DelayedLoadingView.defaultDelay;

  final String label;
  final Widget? beforeDelay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DelayedLoadingView(
      beforeDelay: beforeDelay,
      child: Semantics(
        liveRegion: true,
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
