import 'dart:async';

import 'package:flutter/material.dart';
import 'package:y300/shared/widgets/delayed_loading_status.dart';

/// Fades content in once when an asynchronous first load completes.
///
/// By default ([preferFadeIn] = `true`), any asynchronous load that starts from
/// a loading state fades in smoothly regardless of latency, eliminating the
/// blank-to-pop-in gap on fast network responses. Cache-aware callers can pass
/// `preferFadeIn: false` for local snapshot hits so fast reads appear
/// immediately while slower loads past [fastReadThreshold] still fade in once
/// the delayed loading indicator has appeared.
///
/// Reduced-motion environments and already-loaded content reveal immediately,
/// and subsequent same-identity refreshes never replay the fade.
class NetworkContentReveal extends StatefulWidget {
  const NetworkContentReveal({
    super.key,
    required this.isLoading,
    required this.hasContent,
    required this.child,
    this.identity,
    this.preferFadeIn = true,
    this.duration = defaultDuration,
    this.fastReadThreshold = defaultFastReadThreshold,
    this.curve = Curves.easeOutCubic,
  });

  static const Duration defaultDuration = Duration(milliseconds: 150);
  static const Duration defaultFastReadThreshold =
      DelayedLoadingView.defaultDelay;

  final bool isLoading;
  final bool hasContent;
  final Object? identity;
  final bool preferFadeIn;
  final Duration duration;
  final Duration fastReadThreshold;
  final Curve curve;
  final Widget child;

  @override
  State<NetworkContentReveal> createState() => _NetworkContentRevealState();
}

class _NetworkContentRevealState extends State<NetworkContentReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
    value: 1,
  );
  late CurvedAnimation _opacity = _buildOpacity();

  Timer? _thresholdTimer;
  bool _isWaiting = false;
  bool _thresholdReached = false;
  bool _hasRevealed = false;

  CurvedAnimation _buildOpacity() =>
      CurvedAnimation(parent: _controller, curve: widget.curve);

  void _beginWaiting() {
    _isWaiting = true;
    _thresholdTimer?.cancel();
    _thresholdTimer = null;
    if (widget.fastReadThreshold <= Duration.zero) {
      _thresholdReached = true;
      return;
    }
    _thresholdReached = false;
    _thresholdTimer = Timer(widget.fastReadThreshold, () {
      _thresholdReached = true;
      _thresholdTimer = null;
    });
  }

  void _clearWaiting() {
    _isWaiting = false;
    _thresholdReached = false;
    _thresholdTimer?.cancel();
    _thresholdTimer = null;
  }

  @override
  void initState() {
    super.initState();
    _hasRevealed = widget.hasContent;
    if (!widget.hasContent && widget.isLoading) {
      _beginWaiting();
    }
  }

  @override
  void didUpdateWidget(covariant NetworkContentReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
    }
    if (oldWidget.curve != widget.curve) {
      _opacity.dispose();
      _opacity = _buildOpacity();
    }

    final identityChanged = oldWidget.identity != widget.identity;
    if (identityChanged) {
      _controller.stop();
      _controller.value = 1;
      _clearWaiting();
      _hasRevealed = widget.hasContent;
      if (!widget.hasContent && widget.isLoading) {
        _beginWaiting();
      }
      return;
    }

    // Track when a retry or deferred first load starts waiting.
    if (!_hasRevealed && !widget.hasContent) {
      if (widget.isLoading && !_isWaiting) {
        _beginWaiting();
      } else if (!widget.isLoading && _isWaiting) {
        _clearWaiting();
      }
      return;
    }

    if (!_hasRevealed && widget.hasContent) {
      _hasRevealed = true;
      final waited = _isWaiting;
      final thresholdReached = _thresholdReached;
      _clearWaiting();
      final shouldAnimate =
          waited &&
          (widget.preferFadeIn || thresholdReached) &&
          widget.duration > Duration.zero &&
          !MediaQuery.disableAnimationsOf(context);
      if (shouldAnimate) {
        _controller.forward(from: 0);
      } else {
        _controller.value = 1;
      }
    }
  }

  @override
  void dispose() {
    _clearWaiting();
    _opacity.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Keep FadeTransition permanently in the tree so completing the fade
    // never remounts stateful scrollables or loses scroll offsets.
    return FadeTransition(opacity: _opacity, child: widget.child);
  }
}
