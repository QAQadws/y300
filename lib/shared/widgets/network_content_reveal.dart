import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Fades content in once when an asynchronous first load completes.
///
/// Fast reads (such as cache hits or short waits below [fastReadThreshold])
/// and reduced-motion environments reveal immediately without animation.
/// Subsequent same-identity refreshes never replay the fade.
class NetworkContentReveal extends StatefulWidget {
  const NetworkContentReveal({
    super.key,
    required this.isLoading,
    required this.hasContent,
    required this.child,
    this.identity,
    this.duration = defaultDuration,
    this.fastReadThreshold = defaultFastReadThreshold,
    this.curve = Curves.easeOutCubic,
  });

  static const Duration defaultDuration = Duration(milliseconds: 150);
  static const Duration defaultFastReadThreshold = Duration(milliseconds: 300);

  final bool isLoading;
  final bool hasContent;
  final Object? identity;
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

  Duration? _waitingSince;
  bool _hasRevealed = false;

  CurvedAnimation _buildOpacity() =>
      CurvedAnimation(parent: _controller, curve: widget.curve);

  @override
  void initState() {
    super.initState();
    _hasRevealed = widget.hasContent;
    if (!widget.hasContent && widget.isLoading) {
      _waitingSince = SchedulerBinding.instance.currentFrameTimeStamp;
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
      _hasRevealed = widget.hasContent;
      _waitingSince = !widget.hasContent && widget.isLoading
          ? SchedulerBinding.instance.currentFrameTimeStamp
          : null;
      return;
    }

    // Track when a retry or deferred first load starts waiting.
    if (!_hasRevealed && !widget.hasContent) {
      if (widget.isLoading && _waitingSince == null) {
        _waitingSince = SchedulerBinding.instance.currentFrameTimeStamp;
      } else if (!widget.isLoading) {
        _waitingSince = null;
      }
      return;
    }

    if (!_hasRevealed && widget.hasContent) {
      _hasRevealed = true;
      final waitingSince = _waitingSince;
      _waitingSince = null;
      final elapsed = waitingSince == null
          ? Duration.zero
          : SchedulerBinding.instance.currentFrameTimeStamp - waitingSince;
      final shouldAnimate =
          waitingSince != null &&
          elapsed >= widget.fastReadThreshold &&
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
