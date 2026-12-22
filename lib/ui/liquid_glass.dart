import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../core/models.dart';

/// Shared tokens for the Bento Grid × Apple Liquid Glass visual system.
abstract final class LiquidGlassTokens {
  static const deepBase = Color(0xFF07080D);
  static const lightBase = Color(0xFFF3F5FA);

  static const orbViolet = Color(0xFF7C5CFF);
  static const orbPeach = Color(0xFFFF9E7D);
  static const orbCyan = Color(0xFF38BDF8);

  static const cardRadius = 22.0;
  static const blurSigma = 20.0;
  static const pillHeight = 62.0;
}

/// Propagates the active [UiStyleMode] down the widget tree so shared surfaces
/// (`StudioSurface`, `StudioPageBackground`, Gallery/Video cards) switch
/// immediately without threading `Studio` into every helper.
class LiquidUiScope extends InheritedWidget {
  const LiquidUiScope({
    super.key,
    required this.mode,
    this.ambientTint = 'violet',
    required super.child,
  });

  final UiStyleMode mode;
  final String ambientTint;

  static UiStyleMode of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LiquidUiScope>()?.mode ??
      UiStyleMode.minimal;

  static String tintOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LiquidUiScope>()?.ambientTint ??
      'violet';

  static bool isAdvanced(BuildContext context) =>
      of(context) == UiStyleMode.advanced;

  @override
  bool updateShouldNotify(LiquidUiScope oldWidget) =>
      oldWidget.mode != mode || oldWidget.ambientTint != ambientTint;
}

/// Drifting violet / peach / cyan radial mesh gradients over `#07080D`.
class AmbientMeshBackdrop extends StatefulWidget {
  const AmbientMeshBackdrop({
    super.key,
    required this.child,
    this.animate = true,
  });

  final Widget child;
  final bool animate;

  @override
  State<AmbientMeshBackdrop> createState() => _AmbientMeshBackdropState();
}

class _AmbientMeshBackdropState extends State<AmbientMeshBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 24),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = widget.animate && !MediaQuery.disableAnimationsOf(context);
    if (enabled && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!enabled && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final tint = LiquidUiScope.tintOf(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: CustomPaint(
            painter: _AmbientMeshPainter(
              animation: _controller,
              dark: dark,
              tint: tint,
            ),
            isComplex: true,
            willChange: widget.animate,
          ),
        ),
        widget.child,
      ],
    );
  }
}

class _AmbientMeshPainter extends CustomPainter {
  _AmbientMeshPainter({
    required this.animation,
    required this.dark,
    this.tint = 'violet',
  }) : super(repaint: animation);

  final Animation<double> animation;
  final bool dark;
  final String tint;

  (Color, Color, Color) get _palette => switch (tint) {
        'cyan' => (
          const Color(0xFF38BDF8),
          const Color(0xFF2DD4BF),
          const Color(0xFF6366F1),
        ),
        'amber' => (
          const Color(0xFFF59E0B),
          const Color(0xFFFB7185),
          const Color(0xFFA855F7),
        ),
        'silver' => (
          const Color(0xFFCBD5E1),
          const Color(0xFF94A3B8),
          const Color(0xFF60A5FA),
        ),
        _ => (
          LiquidGlassTokens.orbViolet,
          LiquidGlassTokens.orbPeach,
          LiquidGlassTokens.orbCyan,
        ),
      };

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..color = dark
            ? LiquidGlassTokens.deepBase
            : LiquidGlassTokens.lightBase,
    );

    final t = animation.value * 2 * math.pi;
    final shortest = size.shortestSide;
    final orbAlpha = dark ? 0.32 : 0.22;
    final (c1, c2, c3) = _palette;

    void drawOrb(Offset center, double radius, Color color, double alpha) {
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: alpha),
            color.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, paint);
    }

    drawOrb(
      Offset(
        size.width * (0.18 + 0.10 * math.sin(t)),
        size.height * (0.16 + 0.07 * math.cos(t * 0.8)),
      ),
      shortest * 0.90,
      c1,
      orbAlpha,
    );
    drawOrb(
      Offset(
        size.width * (0.86 + 0.08 * math.cos(t * 0.9)),
        size.height * (0.28 + 0.09 * math.sin(t * 1.1)),
      ),
      shortest * 0.78,
      c2,
      orbAlpha * 0.88,
    );
    drawOrb(
      Offset(
        size.width * (0.48 + 0.12 * math.sin(t * 0.7 + 1.4)),
        size.height * (0.86 + 0.06 * math.cos(t)),
      ),
      shortest * 0.95,
      c3,
      orbAlpha * 0.80,
    );
  }

  @override
  bool shouldRepaint(covariant _AmbientMeshPainter oldDelegate) =>
      oldDelegate.dark != dark || oldDelegate.tint != tint;
}

class _FresnelBorderPainter extends CustomPainter {
  const _FresnelBorderPainter({
    required this.radius,
    required this.dark,
    this.strokeWidth = 1.1,
    this.tint,
  });

  final double radius;
  final bool dark;
  final double strokeWidth;
  final Color? tint;

  @override
  void paint(Canvas canvas, Size size) {
    final inset = strokeWidth / 2;
    final rrect = RRect.fromRectAndRadius(
      Offset(inset, inset) &
          Size(size.width - strokeWidth, size.height - strokeWidth),
      Radius.circular(math.max(0, radius - inset)),
    );

    final highlight = tint ?? Colors.white;
    final shader = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: dark
          ? [
              highlight.withValues(alpha: 0.42),
              highlight.withValues(alpha: 0.12),
              highlight.withValues(alpha: 0.03),
              highlight.withValues(alpha: 0.16),
            ]
          : [
              highlight.withValues(alpha: 0.90),
              highlight.withValues(alpha: 0.45),
              highlight.withValues(alpha: 0.14),
              highlight.withValues(alpha: 0.32),
            ],
      stops: const [0.0, 0.32, 0.68, 1.0],
    ).createShader(rrect.outerRect);

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..shader = shader;

    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(covariant _FresnelBorderPainter oldDelegate) =>
      oldDelegate.radius != radius ||
      oldDelegate.dark != dark ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.tint != tint;
}

/// Liquid Glass container for both scrolling Bento tiles (`enableBlur: false`)
/// and floating chrome (`enableBlur: true`).
class LiquidGlassCard extends StatelessWidget {
  const LiquidGlassCard({
    super.key,
    required this.child,
    this.radius = LiquidGlassTokens.cardRadius,
    this.padding,
    this.enableBlur = false,
    this.blurSigma = LiquidGlassTokens.blurSigma,
    this.tint,
    this.borderWidth = 1.0,
    this.elevation = true,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final bool enableBlur;
  final double blurSigma;
  final Color? tint;
  final double borderWidth;
  final bool elevation;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final br = BorderRadius.circular(radius);
    final baseTint = tint ?? Colors.white;

    final fillGradient = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: enableBlur
          ? (dark
              ? [
                  baseTint.withValues(alpha: 0.14),
                  baseTint.withValues(alpha: 0.05),
                ]
              : [
                  baseTint.withValues(alpha: 0.72),
                  baseTint.withValues(alpha: 0.42),
                ])
          : (dark
              ? [
                  baseTint.withValues(alpha: 0.10),
                  baseTint.withValues(alpha: 0.045),
                  baseTint.withValues(alpha: 0.03),
                ]
              : [
                  baseTint.withValues(alpha: 0.86),
                  baseTint.withValues(alpha: 0.66),
                  baseTint.withValues(alpha: 0.56),
                ]),
    );

    final inner = Material(
      color: Colors.transparent,
      borderRadius: br,
      clipBehavior: Clip.antiAlias,
      child: padding == null ? child : Padding(padding: padding!, child: child),
    );

    Widget surface = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: br,
        gradient: fillGradient,
      ),
      child: RepaintBoundary(child: inner),
    );

    surface = CustomPaint(
      foregroundPainter: _FresnelBorderPainter(
        radius: radius,
        dark: dark,
        strokeWidth: borderWidth,
        tint: tint,
      ),
      child: surface,
    );

    if (enableBlur) {
      surface = ClipRRect(
        borderRadius: br,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
          child: surface,
        ),
      );
    }

    if (!elevation) return surface;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: br,
        boxShadow: [
          BoxShadow(
            color: dark ? const Color(0x55000000) : const Color(0x1407080D),
            blurRadius: enableBlur ? 28 : 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: surface,
    );
  }
}

class LiquidGlassPillItem {
  const LiquidGlassPillItem({
    this.key,
    required this.icon,
    required this.label,
    this.activeIcon,
  });

  final Key? key;
  final IconData icon;
  final IconData? activeIcon;
  final String label;
}

/// Floating capsule navigation bar with a sliding refractive indicator.
class LiquidGlassPill extends StatelessWidget {
  const LiquidGlassPill({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
    this.height = LiquidGlassTokens.pillHeight,
    this.enableBlur = true,
  });

  final List<LiquidGlassPillItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final double height;
  final bool enableBlur;

  @override
  Widget build(BuildContext context) {
    assert(items.isNotEmpty);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final count = items.length;
    final safeIndex = selectedIndex.clamp(0, count - 1);

    return LiquidGlassCard(
      radius: height / 2,
      enableBlur: enableBlur,
      blurSigma: 24,
      padding: const EdgeInsets.all(5),
      child: SizedBox(
        height: height - 10,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final slotWidth = constraints.maxWidth / count;
            final indicatorRadius = (height - 10) / 2;
            return Stack(
              children: [
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 280),
                  curve: Curves.easeOutCubic,
                  left: safeIndex * slotWidth,
                  top: 0,
                  bottom: 0,
                  width: slotWidth,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(indicatorRadius),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: dark
                              ? [
                                  Colors.white.withValues(alpha: 0.24),
                                  Colors.white.withValues(alpha: 0.08),
                                ]
                              : [
                                  Colors.white.withValues(alpha: 0.96),
                                  Colors.white.withValues(alpha: 0.72),
                                ],
                        ),
                      ),
                      child: CustomPaint(
                        painter: _FresnelBorderPainter(
                          radius: indicatorRadius,
                          dark: dark,
                          strokeWidth: 0.9,
                        ),
                      ),
                    ),
                  ),
                ),
                Row(
                  children: [
                    for (var i = 0; i < count; i++)
                      Expanded(
                        child: _PillTabButton(
                          item: items[i],
                          selected: i == safeIndex,
                          dark: dark,
                          onTap: () => onSelected(i),
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _PillTabButton extends StatelessWidget {
  const _PillTabButton({
    required this.item,
    required this.selected,
    required this.dark,
    required this.onTap,
  });

  final LiquidGlassPillItem item;
  final bool selected;
  final bool dark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected
        ? (dark ? Colors.white : const Color(0xFF0B0D14))
        : (dark
            ? Colors.white.withValues(alpha: 0.62)
            : const Color(0xFF0B0D14).withValues(alpha: 0.56));

    return Semantics(
      selected: selected,
      button: true,
      label: item.label,
      child: InkWell(
        key: item.key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        splashColor: Colors.white.withValues(alpha: 0.08),
        highlightColor: Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    selected ? (item.activeIcon ?? item.icon) : item.icon,
                    size: 18,
                    color: color,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: color,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}


/// Presents a modal bottom sheet that automatically adopts Apple Liquid Glass
/// frosted translucent styling in Advanced UI mode and falls back to native
/// Material 3 in Minimal mode.
Future<T?> showLiquidBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  bool showDragHandle = false,
  bool useSafeArea = true,
}) {
  final advanced = LiquidUiScope.isAdvanced(context);
  if (!advanced) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: isScrollControlled,
      showDragHandle: showDragHandle,
      useSafeArea: useSafeArea,
      builder: builder,
    );
  }
  final dark = Theme.of(context).brightness == Brightness.dark;
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    showDragHandle: false,
    useSafeArea: useSafeArea,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.58),
    elevation: 0,
    builder: (sheetCtx) {
      final radius = const BorderRadius.vertical(top: Radius.circular(26));
      final surface = ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: dark
                    ? const [Color(0xEB181B2B), Color(0xF511131F)]
                    : const [Color(0xEBFFFFFF), Color(0xF5F3F5FA)],
              ),
              border: Border(
                top: BorderSide(
                  color: dark
                      ? Colors.white.withValues(alpha: 0.22)
                      : Colors.white.withValues(alpha: 0.90),
                  width: 1,
                ),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showDragHandle)
                  Padding(
                    padding: const EdgeInsets.only(top: 10, bottom: 4),
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: (dark ? Colors.white : Colors.black)
                            .withValues(alpha: 0.24),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                Flexible(child: builder(sheetCtx)),
              ],
            ),
          ),
        ),
      );
      return surface;
    },
  );
}
