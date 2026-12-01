import 'package:flutter/material.dart';

/// Unified Wumi Health motion tokens & curves.
///
/// Mirrors the platform motion language (`outExpo`, calm clinical cadence) and
/// honors `MediaQuery.disableAnimationsOf(context)` everywhere.
abstract final class WumiMotion {
  /// Exponential ease-out curve (`cubic-bezier(0.22, 1, 0.36, 1)`).
  static const Curve outExpo = Cubic(0.22, 1.0, 0.36, 1.0);

  /// Fast micro-interaction duration (toggles, chips, hover/press).
  static const Duration fast = Duration(milliseconds: 160);

  /// Standard UI entrance/transition duration (cards, banners, panels).
  static const Duration normal = Duration(milliseconds: 260);

  /// Chart & telemetry transition duration (`fl_chart` swaps).
  static const Duration chart = Duration(milliseconds: 500);
}

/// Subtle opacity + 8px vertical slide entrance using [WumiMotion.outExpo].
///
/// Immediately renders the static [child] when
/// `MediaQuery.disableAnimationsOf(context)` is true so reduced-motion users
/// and low-end handsets never pay an animation frame or motion penalty.
class WumiAnimatedEntrance extends StatefulWidget {
  const WumiAnimatedEntrance({
    super.key,
    required this.child,
    this.duration = WumiMotion.normal,
    this.delay = Duration.zero,
    this.offsetY = 8.0,
  });

  final Widget child;
  final Duration duration;
  final Duration delay;
  final double offsetY;

  @override
  State<WumiAnimatedEntrance> createState() => _WumiAnimatedEntranceState();
}

class _WumiAnimatedEntranceState extends State<WumiAnimatedEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<double> _translateY;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    );
    final curved = CurvedAnimation(
      parent: _controller,
      curve: WumiMotion.outExpo,
    );
    _opacity = Tween<double>(begin: 0.0, end: 1.0).animate(curved);
    _translateY = Tween<double>(begin: widget.offsetY, end: 0.0).animate(curved);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disableAnimations) {
      _controller.value = 1.0;
      return;
    }
    if (widget.delay == Duration.zero) {
      _controller.forward();
    } else {
      Future<void>.delayed(widget.delay, () {
        if (mounted) _controller.forward();
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disableAnimations) {
      return widget.child;
    }
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        return Opacity(
          opacity: _opacity.value,
          child: Transform.translate(
            offset: Offset(0, _translateY.value),
            child: child,
          ),
        );
      },
    );
  }
}
