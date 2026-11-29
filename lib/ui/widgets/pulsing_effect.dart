import 'package:flutter/material.dart';

/// Repeating radar ripple/pulse ring for live map markers and urgent CTAs.
class PulsingRipple extends StatefulWidget {
  final Widget child;
  final Color color;
  final double minScale;
  final double maxScale;
  final Duration duration;

  const PulsingRipple({
    super.key,
    required this.child,
    required this.color,
    this.minScale = 1.0,
    this.maxScale = 1.65,
    this.duration = const Duration(milliseconds: 1400),
  });

  @override
  State<PulsingRipple> createState() => _PulsingRippleState();
}

class _PulsingRippleState extends State<PulsingRipple>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;
  late final Animation<double> _opacity;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration)
      ..repeat();
    _scale = Tween<double>(begin: widget.minScale, end: widget.maxScale).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOut),
    );
    _opacity = Tween<double>(begin: 0.55, end: 0.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        AnimatedBuilder(
          animation: _controller,
          builder: (_, __) => Transform.scale(
            scale: _scale.value,
            child: Opacity(
              opacity: _opacity.value,
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: widget.color, width: 2.5),
                  color: widget.color.withOpacity(0.2),
                ),
              ),
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}

/// Smooth slide + fade entrance animation for cards, feed items, and banners.
class AnimatedEntry extends StatelessWidget {
  final Widget child;
  final Offset beginOffset;
  final Duration duration;

  const AnimatedEntry({
    super.key,
    required this.child,
    this.beginOffset = const Offset(-0.12, 0),
    this.duration = const Duration(milliseconds: 260),
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (context, t, _) {
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(
              beginOffset.dx * (1.0 - t) * 80,
              beginOffset.dy * (1.0 - t) * 80,
            ),
            child: child,
          ),
        );
      },
    );
  }
}
