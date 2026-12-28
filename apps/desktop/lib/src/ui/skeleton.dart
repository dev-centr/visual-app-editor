import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'theme.dart';

/// Shared ticker driving synchronized monochromatic light-sheen placeholders.
///
/// Honors `MediaQuery.disableAnimationsOf(context)` and exposes [staticPreview]
/// for deterministic frozen screenshots.
class ShimmerScope extends StatefulWidget {
  const ShimmerScope({
    super.key,
    required this.child,
    this.staticPreview = false,
  });

  final Widget child;
  final bool staticPreview;

  static Animation<double>? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<_ShimmerInherited>()?.animation;
  }

  static bool isStaticOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<_ShimmerInherited>()?.staticPreview ?? false;
  }

  @override
  State<ShimmerScope> createState() => _ShimmerScopeState();
}

class _ShimmerScopeState extends State<ShimmerScope> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1450),
  );

  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _syncPlayback();
  }

  @override
  void didUpdateWidget(covariant ShimmerScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.staticPreview != widget.staticPreview) {
      _syncPlayback();
    }
  }

  void _syncPlayback() {
    if (widget.staticPreview || _reduceMotion) {
      _controller.stop();
      _controller.value = 0.45;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _ShimmerInherited(
      animation: _controller,
      staticPreview: widget.staticPreview || _reduceMotion,
      child: widget.child,
    );
  }
}

class _ShimmerInherited extends InheritedWidget {
  const _ShimmerInherited({
    required this.animation,
    required this.staticPreview,
    required super.child,
  });

  final Animation<double> animation;
  final bool staticPreview;

  @override
  bool updateShouldNotify(covariant _ShimmerInherited oldWidget) =>
      animation != oldWidget.animation || staticPreview != oldWidget.staticPreview;
}

/// Monochromatic, surface-relative placeholder block with a soft 100deg sheen.
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({
    super.key,
    this.width,
    required this.height,
    this.radius = 5,
    this.strong = false,
    this.surfaceColor,
    this.baseColor,
    this.sheenColor,
  });

  final double? width;
  final double height;
  final double radius;
  final bool strong;
  final Color? surfaceColor;
  final Color? baseColor;
  final Color? sheenColor;

  @override
  Widget build(BuildContext context) {
    final surface = surfaceColor ?? Bench.panel;
    final base = baseColor ?? Color.lerp(surface, Bench.text, strong ? 0.13 : 0.075)!;
    final sheen = sheenColor ?? Color.lerp(surface, Colors.white, 0.14)!.withValues(alpha: 0.48);
    final anim = ShimmerScope.maybeOf(context);
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));

    return ClipPath(
      clipper: ShapeBorderClipper(shape: shape),
      child: SizedBox(
        width: width,
        height: height,
        child: anim == null
            ? ColoredBox(color: base)
            : AnimatedBuilder(
                animation: anim,
                builder: (_, __) => CustomPaint(
                  painter: _SheenPainter(
                    progress: anim.value,
                    baseColor: base,
                    sheenColor: sheen,
                  ),
                ),
              ),
      ),
    );
  }
}

class _SheenPainter extends CustomPainter {
  const _SheenPainter({
    required this.progress,
    required this.baseColor,
    required this.sheenColor,
  });

  final double progress;
  final Color baseColor;
  final Color sheenColor;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = baseColor);

    // Wide, gentle 100deg diagonal sheen band without harsh stripe edges.
    final bandWidth = math.max(112.0, size.width * 0.78);
    final travel = size.width + bandWidth * 2;
    final centerX = -bandWidth + travel * progress;

    final shader = LinearGradient(
      begin: const Alignment(-1.0, -0.18),
      end: const Alignment(1.0, 0.18),
      colors: [
        sheenColor.withValues(alpha: 0),
        sheenColor.withValues(alpha: sheenColor.a * 0.45),
        sheenColor,
        sheenColor.withValues(alpha: sheenColor.a * 0.45),
        sheenColor.withValues(alpha: 0),
      ],
      stops: const [0.0, 0.25, 0.5, 0.75, 1.0],
    ).createShader(Rect.fromLTWH(centerX - bandWidth / 2, 0, bandWidth, size.height));

    canvas.drawRect(rect, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(covariant _SheenPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.baseColor != baseColor ||
      oldDelegate.sheenColor != sheenColor;
}

/// Subtle breathing status dot for active background work in headers/status bar.
/// Automatically pauses inside a static [ShimmerScope] or under reduced motion.
class StatusPulseDot extends StatefulWidget {
  const StatusPulseDot({super.key, this.color = Bench.accent, this.size = 7, this.staticPreview = false});

  final Color color;
  final double size;
  final bool staticPreview;

  @override
  State<StatusPulseDot> createState() => _StatusPulseDotState();
}

class _StatusPulseDotState extends State<StatusPulseDot> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scopeStatic = ShimmerScope.isStaticOf(context);
    if (widget.staticPreview || scopeStatic || MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
      _controller.value = 0.85;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (_, __) {
        final alpha = 0.45 + 0.55 * _controller.value;
        return Container(
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: widget.color.withValues(alpha: alpha),
            boxShadow: [
              BoxShadow(
                color: widget.color.withValues(alpha: alpha * 0.45),
                blurRadius: 6,
                spreadRadius: 0.5,
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Indented tree row placeholders mimicking a real Scaffold widget hierarchy.
class WidgetTreeSkeleton extends StatelessWidget {
  const WidgetTreeSkeleton({super.key});

  static const _rows = <(int depth, double width, bool strong)>[
    (0, 92, true),
    (1, 76, false),
    (2, 118, false),
    (3, 132, false),
    (3, 96, false),
    (4, 72, false),
    (2, 110, false),
    (3, 84, false),
    (4, 148, false),
    (4, 64, false),
    (4, 160, false),
    (4, 116, false),
    (5, 102, false),
    (6, 88, false),
    (6, 128, false),
    (4, 112, false),
    (5, 92, false),
    (4, 104, false),
  ];

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: _rows.length,
      itemBuilder: (_, i) {
        final (depth, w, strong) = _rows[i];
        final left = 22.0 + depth * 13.0;
        return SizedBox(
          height: 28,
          child: Padding(
            padding: EdgeInsets.only(left: left, right: 12),
            child: Row(children: [
              SkeletonBox(width: 12, height: 12, radius: 4, strong: strong),
              const SizedBox(width: 8),
              Flexible(child: SkeletonBox(width: w, height: 10.5, radius: 4, strong: strong)),
            ]),
          ),
        );
      },
    );
  }
}

/// Category headers + responsive 2-column tile placeholders inside Toolbox chrome.
class ToolboxSkeleton extends StatelessWidget {
  const ToolboxSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final colW = math.max(88.0, (constraints.maxWidth - 26) / 2);

        Widget section(double titleWidth, int count) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                  child: SkeletonBox(width: titleWidth, height: 10.5, radius: 3, strong: true),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (var i = 0; i < count; i++)
                        Container(
                          width: colW,
                          height: 36,
                          decoration: BoxDecoration(
                            color: Bench.panelAlt,
                            borderRadius: BorderRadius.circular(7),
                            border: Border.all(color: Bench.borderSubtle),
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 9),
                          child: const Row(
                            children: [
                              SkeletonBox(width: 14, height: 14, radius: 4, surfaceColor: Bench.panelAlt),
                              SizedBox(width: 8),
                              Expanded(child: SkeletonBox(height: 10, radius: 3, surfaceColor: Bench.panelAlt)),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            );

        return ListView(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            section(92, 6),
            section(78, 6),
          ],
        );
      },
    );
  }
}

/// Property row placeholders beneath the real Properties chrome and filter bar.
class PropertiesSkeleton extends StatelessWidget {
  const PropertiesSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    Widget row(double labelW, double typeW, {double inputH = 34}) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SkeletonBox(width: labelW, height: 11, radius: 3),
              const SizedBox(height: 4),
              SkeletonBox(width: typeW, height: 9, radius: 3),
              const SizedBox(height: 6),
              SkeletonBox(width: double.infinity, height: inputH, radius: 6, strong: true),
            ],
          ),
        );

    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 16, top: 8),
      children: [
        row(108, 68),
        row(88, 54),
        row(124, 62),
        row(76, 48),
        row(96, 72),
        row(84, 44),
      ],
    );
  }
}

/// Content-slot preview skeleton rendered inside the real device bezel frame.
class CanvasSkeleton extends StatelessWidget {
  const CanvasSkeleton({super.key, this.stageLabel, this.dark = false});

  final String? stageLabel;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final surface = dark ? const Color(0xFF1A1E24) : const Color(0xFFF3F5F8);
    final base = dark ? const Color(0xFF282F38) : const Color(0xFFE0E5EB);
    final baseStrong = dark ? const Color(0xFF323B46) : const Color(0xFFD5DCE5);
    final sheen = dark ? const Color(0x24FFFFFF) : const Color(0x2EFFFFFF);

    Widget block(double? w, double h, {double r = 6, bool strong = false}) => SkeletonBox(
          width: w,
          height: h,
          radius: r,
          baseColor: strong ? baseStrong : base,
          sheenColor: sheen,
        );

    return ColoredBox(
      color: surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 56,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: dark ? const Color(0xFF262C34) : const Color(0xFFE3E7EC))),
            ),
            child: Row(children: [
              block(128, 16, r: 4, strong: true),
              const Spacer(),
              block(24, 24, r: 12),
            ]),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  block(184, 26, r: 6, strong: true),
                  const SizedBox(height: 10),
                  block(220, 12, r: 4),
                  const SizedBox(height: 22),
                  block(double.infinity, 72, r: 12),
                  const SizedBox(height: 12),
                  block(double.infinity, 72, r: 12),
                  const SizedBox(height: 20),
                  block(136, 38, r: 19, strong: true),
                  const Spacer(),
                  if (stageLabel != null && stageLabel!.isNotEmpty)
                    Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                        decoration: BoxDecoration(
                          color: Bench.panel.withValues(alpha: 0.94),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: Bench.border),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const StatusPulseDot(size: 6),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                stageLabel!,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11.5, color: Bench.text, decoration: TextDecoration.none),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact shimmering lines for switching pages inside the code view slot.
class CodeSkeleton extends StatelessWidget {
  const CodeSkeleton({super.key});

  static const _widths = <double>[
    220, 140, 0, 190, 260, 120, 240, 300, 160, 210, 280, 140, 250, 175, 95,
  ];

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Bench.canvas,
      child: ListView.builder(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        itemCount: _widths.length,
        itemBuilder: (_, i) {
          final w = _widths[i];
          if (w == 0) return const SizedBox(height: 16);
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(children: [
              const SkeletonBox(width: 24, height: 10, radius: 2, surfaceColor: Bench.canvas),
              const SizedBox(width: 16),
              SkeletonBox(width: w, height: 11, radius: 3, surfaceColor: Bench.canvas),
            ]),
          );
        },
      ),
    );
  }
}
