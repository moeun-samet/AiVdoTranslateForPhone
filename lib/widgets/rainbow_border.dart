import 'dart:math' as math;
import 'package:flutter/material.dart';

/// 7-color neon rainbow palette running smoothly around borders and body frame.
const List<Color> kRainbowColors = [
  Color(0xFF00E5FF), // 1. Neon Cyan
  Color(0xFF3B82F6), // 2. Electric Blue
  Color(0xFF6366F1), // 3. Indigo
  Color(0xFFA855F7), // 4. Vivid Violet
  Color(0xFFEC4899), // 5. Hot Pink
  Color(0xFFF59E0B), // 6. Amber Gold
  Color(0xFF10B981), // 7. Emerald
  Color(0xFF00E5FF), // Loop back seamlessly
];

/// Smooth 60fps animated 7-color RGB border container.
class RainbowBorderBox extends StatefulWidget {
  final Widget child;
  final double borderRadius;
  final double strokeWidth;
  final Color backgroundColor;
  final EdgeInsetsGeometry padding;
  final bool glow;
  final Duration duration;

  const RainbowBorderBox({
    super.key,
    required this.child,
    this.borderRadius = 20,
    this.strokeWidth = 1.6,
    this.backgroundColor = const Color(0xFF121521),
    this.padding = EdgeInsets.zero,
    this.glow = true,
    this.duration = const Duration(seconds: 4),
  });

  @override
  State<RainbowBorderBox> createState() => _RainbowBorderBoxState();
}

class _RainbowBorderBoxState extends State<RainbowBorderBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: widget.duration)..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, child) {
          return CustomPaint(
            painter: _RainbowBorderPainter(
              progress: _ctrl.value,
              radius: widget.borderRadius,
              strokeWidth: widget.strokeWidth,
              glow: widget.glow,
            ),
            child: child,
          );
        },
        child: Container(
          padding: widget.padding,
          decoration: BoxDecoration(
            color: widget.backgroundColor,
            borderRadius: BorderRadius.circular(widget.borderRadius),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

/// Subtle 7-color animated rainbow frame around the entire app body.
class RainbowBodyFrame extends StatefulWidget {
  final Widget child;

  const RainbowBodyFrame({super.key, required this.child});

  @override
  State<RainbowBodyFrame> createState() => _RainbowBodyFrameState();
}

class _RainbowBodyFrameState extends State<RainbowBodyFrame>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(seconds: 6))..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: _ctrl,
                builder: (context, _) {
                  return CustomPaint(
                    painter: _RainbowBorderPainter(
                      progress: _ctrl.value,
                      radius: 26,
                      strokeWidth: 2.0,
                      glow: false,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _RainbowBorderPainter extends CustomPainter {
  final double progress;
  final double radius;
  final double strokeWidth;
  final bool glow;

  _RainbowBorderPainter({
    required this.progress,
    required this.radius,
    required this.strokeWidth,
    required this.glow,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(strokeWidth * 0.5),
      Radius.circular(radius),
    );
    final shader = SweepGradient(
      colors: kRainbowColors,
      transform: GradientRotation(progress * 2 * math.pi),
    ).createShader(rect);

    if (glow) {
      final glowPaint = Paint()
        ..shader = shader
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth + 3.0
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
      canvas.drawRRect(rrect, glowPaint);
    }

    final paint = Paint()
      ..shader = shader
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(covariant _RainbowBorderPainter old) =>
      old.progress != progress || old.radius != radius || old.strokeWidth != strokeWidth;
}
