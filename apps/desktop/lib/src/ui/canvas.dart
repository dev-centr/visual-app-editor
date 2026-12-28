import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vae_core/vae_core.dart';

import '../preview/renderer.dart';
import 'editor_state.dart';
import 'skeleton.dart';
import 'theme.dart';

/// Center canvas: the page rendered in-process inside a responsive device frame.
class CanvasView extends StatefulWidget {
  const CanvasView(this.s, {super.key});
  final EditorState s;

  @override
  State<CanvasView> createState() => _CanvasViewState();
}

class _CanvasViewState extends State<CanvasView> {
  final _hScroll = ScrollController();
  final _vScroll = ScrollController();

  @override
  void dispose() {
    _hScroll.dispose();
    _vScroll.dispose();
    super.dispose();
  }

  double _computeFitZoom(BoxConstraints constraints, DevicePreset dev) {
    const outerPadX = 64.0;
    const outerPadY = 104.0; // room for floating device pill above bezel + bottom breathing room
    final frameW = dev.width + 24;
    final frameH = dev.height + 24;
    final availW = math.max(120.0, constraints.maxWidth - outerPadX);
    final availH = math.max(120.0, constraints.maxHeight - outerPadY);
    final fit = math.min(availW / frameW, availH / frameH);
    return fit.clamp(0.25, 1.0);
  }

  void _handleScrollZoom(PointerScrollEvent event) {
    final ctrl = HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed;
    if (!ctrl) return;
    final delta = event.scrollDelta.dy > 0 ? -0.08 : 0.08;
    widget.s.setZoom(widget.s.zoom + delta);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final root = s.page?.root;
    final dev = s.device;
    final cfg = s.project?.config;
    final isLoading = s.isOpeningProject || s.isSwitchingPage;
    final theme = ThemeData(
      useMaterial3: true,
      colorSchemeSeed: Color(cfg?.seedColor ?? 0xFF6750A4),
      brightness: (cfg?.dark ?? false) ? Brightness.dark : Brightness.light,
    );

    final frameW = dev.width + 24;
    final frameH = dev.height + 24;

    return LayoutBuilder(
      builder: (context, constraints) {
        final fitZoom = _computeFitZoom(constraints, dev);
        if (s.hasAutoFitPending) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            s.clearAutoFitPending();
            s.setZoom(fitZoom);
          });
        }

        final scaledW = frameW * s.zoom;
        final scaledH = frameH * s.zoom;

        return Container(
          color: Bench.canvas,
          child: Listener(
            onPointerSignal: (signal) {
              if (signal is PointerScrollEvent) _handleScrollZoom(signal);
            },
            child: Stack(children: [
              Positioned.fill(child: CustomPaint(painter: _DotGrid())),
              Positioned.fill(
                child: Scrollbar(
                  controller: _vScroll,
                  child: SingleChildScrollView(
                    controller: _vScroll,
                    padding: const EdgeInsets.fromLTRB(32, 52, 32, 56),
                    child: SingleChildScrollView(
                      controller: _hScroll,
                      scrollDirection: Axis.horizontal,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minWidth: math.max(0.0, constraints.maxWidth - 64),
                          minHeight: math.max(0.0, constraints.maxHeight - 108),
                        ),
                        child: Center(
                          child: SizedBox(
                            width: scaledW,
                            height: scaledH,
                            child: FittedBox(
                              fit: BoxFit.contain,
                              child: SizedBox(
                                width: frameW,
                                height: frameH,
                                child: Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF050607),
                                    borderRadius: BorderRadius.circular(dev.mode == DeviceMode.phone ? 48 : dev.frame ? 20 : 4),
                                    border: Border.all(color: const Color(0xFF3A444B), width: 2),
                                    boxShadow: const [
                                      BoxShadow(color: Color(0x99000000), blurRadius: 34, offset: Offset(0, 14)),
                                      BoxShadow(color: Color(0x224B8BFF), blurRadius: 1, spreadRadius: 0.5),
                                    ],
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(dev.mode == DeviceMode.phone ? 38 : dev.frame ? 10 : 0),
                                    child: isLoading
                                        ? CanvasSkeleton(
                                            stageLabel: 'Building preview…',
                                            dark: cfg?.dark ?? false,
                                          )
                                        : Theme(
                                            data: theme,
                                            child: Material(
                                              child: MediaQuery(
                                                data: MediaQueryData(
                                                  size: Size(dev.width, dev.height),
                                                  padding: EdgeInsets.only(top: dev.safeTop, bottom: dev.safeBottom),
                                                ),
                                                child: root == null
                                                    ? const _EmptyCanvasHint()
                                                    : _SafeBuild(
                                                        key: ValueKey('${s.file}:${s.pageName}:${s.source.hashCode}'),
                                                        builder: () => PreviewRenderer(selectedPath: s.selectedPath, onSelect: s.select).build(root),
                                                      ),
                                              ),
                                            ),
                                          ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              // Floating device info pill above the bezel.
              Positioned(
                top: 12,
                left: 0,
                right: 0,
                child: Center(
                  child: _DeviceInfoPill(
                    device: dev,
                    canRotate: s.canRotateDevice,
                    rotated: s.deviceRotated,
                    onRotate: s.toggleDeviceRotation,
                  ),
                ),
              ),
              // Floating zoom control pill.
              Positioned(
                right: 16,
                bottom: 16,
                child: _ZoomPill(
                  zoom: s.zoom,
                  onZoomOut: () => s.setZoom(s.zoom - 0.1),
                  onZoomIn: () => s.setZoom(s.zoom + 0.1),
                  onReset: () => s.setZoom(1.0),
                  onFit: () => s.setZoom(fitZoom),
                ),
              ),
            ]),
          ),
        );
      },
    );
  }
}

class _DeviceInfoPill extends StatelessWidget {
  const _DeviceInfoPill({
    required this.device,
    required this.canRotate,
    required this.rotated,
    required this.onRotate,
  });

  final DevicePreset device;
  final bool canRotate;
  final bool rotated;
  final VoidCallback onRotate;

  IconData get _icon => switch (device.mode) {
        DeviceMode.phone => Icons.smartphone,
        DeviceMode.tablet => Icons.tablet_mac,
        DeviceMode.desktop => Icons.desktop_windows_outlined,
        DeviceMode.web => Icons.language,
      };

  @override
  Widget build(BuildContext context) {
    final modeName = device.mode.name[0].toUpperCase() + device.mode.name.substring(1);
    return Material(
      color: Bench.panel.withValues(alpha: 0.92),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Bench.border),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(10, 4, canRotate ? 4 : 10, 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(_icon, size: 13, color: Bench.muted),
            const SizedBox(width: 6),
            Text(
              '$modeName · ${device.width.round()} × ${device.height.round()}',
              style: const TextStyle(fontSize: 11.5, color: Bench.text, fontWeight: FontWeight.w500),
            ),
            if (canRotate) ...[
              const SizedBox(width: 4),
              Tooltip(
                message: rotated ? 'Rotate to portrait' : 'Rotate to landscape',
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: onRotate,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      rotated ? Icons.screen_lock_landscape : Icons.crop_rotate,
                      size: 14,
                      color: rotated ? Bench.accent : Bench.muted,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ZoomPill extends StatelessWidget {
  const _ZoomPill({
    required this.zoom,
    required this.onZoomOut,
    required this.onZoomIn,
    required this.onReset,
    required this.onFit,
  });

  final double zoom;
  final VoidCallback onZoomOut;
  final VoidCallback onZoomIn;
  final VoidCallback onReset;
  final VoidCallback onFit;

  @override
  Widget build(BuildContext context) {
    final pct = '${(zoom * 100).round()}%';
    return Material(
      color: Bench.panel.withValues(alpha: 0.95),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: const BorderSide(color: Bench.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(Icons.remove, size: 15),
            tooltip: 'Zoom out (Ctrl+-)',
            constraints: const BoxConstraints.tightFor(width: 32, height: 32),
            padding: EdgeInsets.zero,
            onPressed: zoom <= 0.25 ? null : onZoomOut,
          ),
          Tooltip(
            message: 'Reset zoom to 100%',
            child: InkWell(
              onTap: onReset,
              borderRadius: BorderRadius.circular(4),
              child: Container(
                constraints: const BoxConstraints(minWidth: 44),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                child: Text(pct, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: Bench.text)),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.add, size: 15),
            tooltip: 'Zoom in (Ctrl+=)',
            constraints: const BoxConstraints.tightFor(width: 32, height: 32),
            padding: EdgeInsets.zero,
            onPressed: zoom >= 2.0 ? null : onZoomIn,
          ),
          Container(width: 1, height: 18, color: Bench.border),
          Tooltip(
            message: 'Fit device to canvas (Ctrl+0)',
            child: InkWell(
              onTap: onFit,
              borderRadius: const BorderRadius.horizontal(right: Radius.circular(7)),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                child: Text('Fit', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: Bench.accent)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyCanvasHint extends StatelessWidget {
  const _EmptyCanvasHint();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.layers_outlined, size: 32, color: Bench.muted),
            SizedBox(height: 10),
            Text('No page selected', style: TextStyle(fontWeight: FontWeight.w600)),
            SizedBox(height: 4),
            Text('Choose a page from the Pages panel or toolbar.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Bench.muted)),
          ],
        ),
      ),
    );
  }
}

class _SafeBuild extends StatelessWidget {
  const _SafeBuild({super.key, required this.builder});
  final Widget Function() builder;
  @override
  Widget build(BuildContext context) {
    try {
      return builder();
    } catch (e) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text('Preview error: $e', style: const TextStyle(color: Bench.danger, fontSize: 12)),
        ),
      );
    }
  }
}

class _DotGrid extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = const Color(0xFF1E252A);
    for (double x = 11; x < size.width; x += 22) {
      for (double y = 11; y < size.height; y += 22) {
        canvas.drawCircle(Offset(x, y), 1, p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
