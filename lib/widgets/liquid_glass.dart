import 'dart:ui';
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Ambient blurred liquid orbs behind the entire app so BackdropFilter glass refracts real color & depth.
class LiquidBackground extends StatelessWidget {
  final Widget child;

  const LiquidBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    return RepaintBoundary(
      child: Stack(
        children: [
        Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: isLight
                  ? const [Color(0xFFDCEBFF), Color(0xFFEEE4FF), Color(0xFFD8F3FF)]
                  : const [Color(0xFF010207), Color(0xFF040814), Color(0xFF02040B)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
        ),
        // Top-left cyan liquid orb
        Positioned(
          top: -90,
          left: -70,
          child: _LiquidOrb(
            size: 280,
            color: (isLight ? const Color(0xFF38BDF8) : AppTheme.primary)
                .withValues(alpha: isLight ? 0.34 : 0.14),
          ),
        ),
        // Center-right electric violet orb
        Positioned(
          top: 220,
          right: -90,
          child: _LiquidOrb(
            size: 300,
            color: (isLight ? const Color(0xFFA855F7) : AppTheme.primaryGradientEnd)
                .withValues(alpha: isLight ? 0.28 : 0.14),
          ),
        ),
        // Bottom-left ocean blue orb
        Positioned(
          bottom: -80,
          left: -40,
          child: _LiquidOrb(
            size: 260,
            color: const Color(0xFF0284C7).withValues(alpha: isLight ? 0.26 : 0.14),
          ),
        ),
        child,
      ],
    ),
    );
  }
}

class _LiquidOrb extends StatelessWidget {
  final double size;
  final Color color;

  const _LiquidOrb({required this.size, required this.color});

  @override
  Widget build(BuildContext context) {
    // Zero-allocation radial gradient instead of heavy ImageFiltered offscreen blur
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [color, color.withValues(alpha: 0.0)],
          stops: const [0.0, 1.0],
        ),
      ),
    );
  }
}

/// iOS-style Liquid Glass card with specular water-droplet rim, soft inner sheen,
/// and optional BackdropFilter blur (enabled only on non-scrolling floating bars for 60fps on low-RAM phones).
class LiquidGlassCard extends StatelessWidget {
  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final Color? tintColor;
  final Color? rimColor;
  final bool glowing;
  final double blurSigma;
  final bool enableBlur;

  const LiquidGlassCard({
    super.key,
    required this.child,
    this.borderRadius = 24,
    this.padding = const EdgeInsets.all(16),
    this.tintColor,
    this.rimColor,
    this.glowing = false,
    this.blurSigma = 10,
    this.enableBlur = false,
  });

  @override
  Widget build(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    final tint = tintColor ?? Colors.white;
    final rim = rimColor ?? Colors.white;

    final inner = CustomPaint(
      painter: _SpecularRimPainter(
        radius: borderRadius,
        rimColor: rim,
        glowing: glowing,
      ),
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(borderRadius),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isLight
                ? [
                    tint.withValues(alpha: tintColor != null ? 0.24 : 0.44),
                    tint.withValues(alpha: tintColor != null ? 0.10 : 0.18),
                    tint.withValues(alpha: tintColor != null ? 0.18 : 0.32),
                  ]
                : [
                    tint.withValues(alpha: tintColor != null ? 0.22 : 0.12),
                    tint.withValues(alpha: tintColor != null ? 0.08 : 0.04),
                    tint.withValues(alpha: tintColor != null ? 0.14 : 0.08),
                  ],
          ),
        ),
        child: child,
      ),
    );

    return RepaintBoundary(
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(borderRadius),
          boxShadow: [
            BoxShadow(
              color: glowing
                  ? (tintColor ?? AppTheme.primary).withValues(alpha: isLight ? 0.20 : 0.18)
                  : Colors.black.withValues(alpha: isLight ? 0.06 : 0.28),
              blurRadius: glowing ? 12 : 8,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(borderRadius),
          child: (enableBlur && blurSigma > 0)
              ? BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
                  child: inner,
                )
              : inner,
        ),
      ),
    );
  }
}

class _SpecularRimPainter extends CustomPainter {
  final double radius;
  final Color rimColor;
  final bool glowing;

  const _SpecularRimPainter({
    required this.radius,
    required this.rimColor,
    required this.glowing,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect.deflate(0.6), Radius.circular(radius));
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = glowing ? 1.4 : 1.1
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          rimColor.withValues(alpha: glowing ? 0.55 : 0.42),
          rimColor.withValues(alpha: 0.08),
          rimColor.withValues(alpha: 0.22),
        ],
      ).createShader(rect);
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(covariant _SpecularRimPainter oldDelegate) {
    return oldDelegate.radius != radius ||
        oldDelegate.rimColor != rimColor ||
        oldDelegate.glowing != glowing;
  }
}

OverlayEntry? _activeLiquidToast;

/// Shows a floating iOS Liquid Glass alert pill with a soft, fluid seaweed-like entrance & exit.
void showLiquidToast(
  BuildContext context,
  String message, {
  bool isError = false,
  bool isSuccess = false,
}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;

  _activeLiquidToast?.remove();
  _activeLiquidToast = null;

  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (ctx) => _LiquidToastBanner(
      message: message,
      isError: isError,
      isSuccess: isSuccess,
      onDismissed: () {
        if (_activeLiquidToast == entry) {
          _activeLiquidToast = null;
        }
        entry.remove();
      },
    ),
  );
  _activeLiquidToast = entry;
  overlay.insert(entry);
}

class _LiquidToastBanner extends StatefulWidget {
  final String message;
  final bool isError;
  final bool isSuccess;
  final VoidCallback onDismissed;

  const _LiquidToastBanner({
    required this.message,
    required this.isError,
    required this.isSuccess,
    required this.onDismissed,
  });

  @override
  State<_LiquidToastBanner> createState() => _LiquidToastBannerState();
}

class _LiquidToastBannerState extends State<_LiquidToastBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _fade;
  late final Animation<Offset> _slide;
  late final Animation<double> _scale;
  bool _dismissing = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
      reverseDuration: const Duration(milliseconds: 360),
    );
    final curved = CurvedAnimation(
      parent: _ctrl,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _fade = Tween<double>(begin: 0.0, end: 1.0).animate(curved);
    _slide = Tween<Offset>(
      begin: const Offset(0, -0.45),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _ctrl,
      curve: Curves.easeOutBack,
      reverseCurve: Curves.easeInCubic,
    ));
    _scale = Tween<double>(begin: 0.88, end: 1.0).animate(CurvedAnimation(
      parent: _ctrl,
      curve: Curves.easeOutBack,
    ));

    _ctrl.forward();
    Future.delayed(const Duration(milliseconds: 2600), _dismiss);
  }

  Future<void> _dismiss() async {
    if (_dismissing || !mounted) return;
    _dismissing = true;
    await _ctrl.reverse();
    if (mounted) widget.onDismissed();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    final accent = widget.isError
        ? AppTheme.accentError
        : (widget.isSuccess ? AppTheme.accentSuccess : AppTheme.primary);
    final icon = widget.isError
        ? Icons.error_outline_rounded
        : (widget.isSuccess ? Icons.check_circle_outline_rounded : Icons.auto_awesome_rounded);

    return Positioned(
      top: MediaQuery.of(context).padding.top + 12,
      left: 16,
      right: 16,
      child: Material(
        type: MaterialType.transparency,
        child: FadeTransition(
          opacity: _fade,
          child: SlideTransition(
            position: _slide,
            child: ScaleTransition(
              scale: _scale,
              child: GestureDetector(
                onTap: _dismiss,
                onVerticalDragEnd: (_) => _dismiss(),
                child: LiquidGlassCard(
                  borderRadius: 24,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  tintColor: accent,
                  rimColor: accent,
                  glowing: true,
                  enableBlur: true,
                  blurSigma: 14,
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: accent.withValues(alpha: 0.20),
                        ),
                        child: Icon(icon, size: 18, color: accent),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          widget.message,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: isLight ? const Color(0xFF0F172A) : Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
