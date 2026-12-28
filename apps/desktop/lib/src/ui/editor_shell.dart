import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vae_core/vae_core.dart';

import '../version.dart';
import 'canvas.dart';
import 'code_view.dart';
import 'editor_state.dart';
import 'panels.dart';
import 'properties.dart';
import 'recent_projects.dart';
import 'skeleton.dart';
import 'theme.dart';

/// Injectable directory picker callback (defaults to native OS folder dialog).
typedef DirectoryPicker = Future<String?> Function({
  String? initialDirectory,
  String? confirmButtonText,
});

Future<String?> _defaultDirectoryPicker({
  String? initialDirectory,
  String? confirmButtonText,
}) {
  return getDirectoryPath(
    initialDirectory: initialDirectory,
    confirmButtonText: confirmButtonText ?? 'Open Project',
  );
}

class EditorShell extends StatefulWidget {
  const EditorShell(
    this.s, {
    this.pickDirectory,
    this.staticLoadingPreview = false,
    super.key,
  });

  final EditorState s;
  final DirectoryPicker? pickDirectory;
  final bool staticLoadingPreview;

  @override
  State<EditorShell> createState() => _EditorShellState();
}

class _EditorShellState extends State<EditorShell> {
  double _leftWidth = 290;
  double _rightWidth = 340;
  double _splitRatio = 0.42;

  DirectoryPicker get _picker => widget.pickDirectory ?? _defaultDirectoryPicker;

  Future<void> _openWithPicker() async {
    final s = widget.s;
    final initial = resolveDefaultBrowseDir(s.project?.root, s.recentProjects);
    final selected = await _picker(
      initialDirectory: initial,
      confirmButtonText: 'Open Project',
    );
    if (selected != null && selected.trim().isNotEmpty) {
      await s.openProject(selected.trim());
    }
  }

  Future<void> _openByPathDialog() async {
    await openProjectPathDialog(context, widget.s, picker: _picker);
  }

  void _deleteIfNotEditingText() {
    final focus = FocusManager.instance.primaryFocus;
    final ctx = focus?.context;
    if (ctx != null) {
      final isEditable = ctx.widget is EditableText || ctx.findAncestorWidgetOfExactType<EditableText>() != null;
      if (isEditable) return;
    }
    widget.s.removeSelected();
  }

  Future<void> _createAndOpenSample() async {
    final dir = await createSampleProject();
    await widget.s.openProject(dir);
  }

  void _showLiveLogDialog() {
    showDialog<void>(
      context: context,
      builder: (ctx) => ListenableBuilder(
        listenable: widget.s,
        builder: (_, __) => AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.terminal, size: 18, color: Bench.accent),
              const SizedBox(width: 8),
              const Expanded(child: Text('Live Runner Output')),
              if (widget.s.live.running)
                TextButton.icon(
                  onPressed: widget.s.live.hotReload,
                  icon: const Icon(Icons.bolt, size: 15),
                  label: const Text('Hot reload'),
                ),
            ],
          ),
          content: SizedBox(
            width: 680,
            height: 360,
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Bench.canvas,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Bench.border),
              ),
              child: SingleChildScrollView(
                reverse: true,
                child: SelectableText(
                  widget.s.liveLog.isEmpty ? 'Waiting for flutter run output…' : widget.s.liveLog.join('\n'),
                  style: const TextStyle(
                    fontFamily: Bench.monoFamily,
                    fontFamilyFallback: Bench.monoFallback,
                    fontSize: 11.5,
                    height: 1.4,
                    color: Bench.text,
                  ),
                ),
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final inEditor = s.project != null || s.isOpeningProject;
        return ShimmerScope(
          staticPreview: widget.staticLoadingPreview,
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.keyS, control: true): s.save,
              const SingleActivator(LogicalKeyboardKey.keyZ, control: true): s.undo,
              const SingleActivator(LogicalKeyboardKey.keyY, control: true): s.redo,
              const SingleActivator(LogicalKeyboardKey.keyO, control: true): _openWithPicker,
              const SingleActivator(LogicalKeyboardKey.keyO, control: true, shift: true): _openByPathDialog,
              const SingleActivator(LogicalKeyboardKey.digit1, control: true): () => s.setCenter(CenterView.canvas),
              const SingleActivator(LogicalKeyboardKey.digit2, control: true): () => s.setCenter(CenterView.split),
              const SingleActivator(LogicalKeyboardKey.digit3, control: true): () => s.setCenter(CenterView.code),
              const SingleActivator(LogicalKeyboardKey.equal, control: true): () => s.setZoom(s.zoom + 0.1),
              const SingleActivator(LogicalKeyboardKey.minus, control: true): () => s.setZoom(s.zoom - 0.1),
              const SingleActivator(LogicalKeyboardKey.digit0, control: true): s.requestAutoFit,
              const SingleActivator(LogicalKeyboardKey.arrowUp, alt: true): () => s.moveSelected(-1),
              const SingleActivator(LogicalKeyboardKey.arrowDown, alt: true): () => s.moveSelected(1),
              const SingleActivator(LogicalKeyboardKey.delete): _deleteIfNotEditingText,
            },
            child: Focus(
              autofocus: true,
              child: Scaffold(
                body: Column(
                  children: [
                    _Toolbar(
                      s,
                      onOpenFolder: _openWithPicker,
                      onOpenPath: _openByPathDialog,
                      staticLoadingPreview: widget.staticLoadingPreview,
                    ),
                    if (inEditor && s.error != null) _ErrorBanner(error: s.error!, onDismiss: s.clearError),
                    Expanded(
                      child: !inEditor
                          ? _Welcome(
                              s,
                              onOpenFolder: _openWithPicker,
                              onOpenPath: _openByPathDialog,
                              onOpenSample: _createAndOpenSample,
                            )
                          : Row(
                              children: [
                                _Rail(s),
                                Material(
                                  color: Bench.panel,
                                  child: Container(
                                    width: _leftWidth,
                                    decoration: const BoxDecoration(
                                      border: Border(right: BorderSide(color: Bench.border)),
                                    ),
                                    child: switch (s.left) {
                                      LeftPanel.tree => WidgetTreePanel(s),
                                      LeftPanel.toolbox => ToolboxPanel(s),
                                      LeftPanel.pages => PagesPanel(s),
                                      LeftPanel.theme => ThemePanel(s),
                                      LeftPanel.toolkits => ToolkitsPanel(s),
                                    },
                                  ),
                                ),
                                _ResizeHandle(
                                  onDrag: (dx) => setState(() => _leftWidth = (_leftWidth + dx).clamp(220.0, 440.0)),
                                ),
                                Expanded(
                                  child: switch (s.center) {
                                    CenterView.canvas => CanvasView(s),
                                    CenterView.code => CodeView(s),
                                    CenterView.split => LayoutBuilder(
                                        builder: (context, constraints) {
                                          final total = (constraints.maxWidth - 4).clamp(200.0, 10000.0);
                                          final canvasW = total * _splitRatio;
                                          return Row(
                                            children: [
                                              SizedBox(width: canvasW, child: CanvasView(s)),
                                              _ResizeHandle(
                                                onDrag: (dx) => setState(() {
                                                  _splitRatio = ((canvasW + dx) / total).clamp(0.30, 0.70);
                                                }),
                                              ),
                                              Expanded(child: CodeView(s)),
                                            ],
                                          );
                                        },
                                      ),
                                  },
                                ),
                                _ResizeHandle(
                                  onDrag: (dx) => setState(() => _rightWidth = (_rightWidth - dx).clamp(260.0, 480.0)),
                                ),
                                Material(
                                  color: Bench.panel,
                                  child: Container(
                                    width: _rightWidth,
                                    decoration: const BoxDecoration(
                                      border: Border(left: BorderSide(color: Bench.border)),
                                    ),
                                    child: PropertiesPanel(s),
                                  ),
                                ),
                              ],
                            ),
                    ),
                    _StatusBar(
                      s,
                      staticPreview: widget.staticLoadingPreview,
                      onOpenLiveLog: _showLiveLogDialog,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ResizeHandle extends StatefulWidget {
  const _ResizeHandle({required this.onDrag});
  final ValueChanged<double> onDrag;

  @override
  State<_ResizeHandle> createState() => _ResizeHandleState();
}

class _ResizeHandleState extends State<_ResizeHandle> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: (d) => widget.onDrag(d.delta.dx),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          width: 4,
          color: _hover ? Bench.accent.withValues(alpha: 0.55) : Colors.transparent,
          child: Center(
            child: AnimatedOpacity(
              opacity: _hover ? 1 : 0,
              duration: const Duration(milliseconds: 120),
              child: const Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(width: 2, height: 2, child: DecoratedBox(decoration: BoxDecoration(color: Bench.text, shape: BoxShape.circle))),
                  SizedBox(height: 3),
                  SizedBox(width: 2, height: 2, child: DecoratedBox(decoration: BoxDecoration(color: Bench.text, shape: BoxShape.circle))),
                  SizedBox(height: 3),
                  SizedBox(width: 2, height: 2, child: DecoratedBox(decoration: BoxDecoration(color: Bench.text, shape: BoxShape.circle))),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.error, required this.onDismiss});
  final String error;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Bench.danger.withValues(alpha: 0.14),
        border: Border(bottom: BorderSide(color: Bench.danger.withValues(alpha: 0.4))),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, size: 15, color: Bench.danger),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              error,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: Bench.text),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.copy, size: 14),
            tooltip: 'Copy error',
            constraints: const BoxConstraints.tightFor(width: 28, height: 28),
            padding: EdgeInsets.zero,
            onPressed: () => Clipboard.setData(ClipboardData(text: error)),
          ),
          IconButton(
            icon: const Icon(Icons.close, size: 15),
            tooltip: 'Dismiss',
            constraints: const BoxConstraints.tightFor(width: 28, height: 28),
            padding: EdgeInsets.zero,
            onPressed: onDismiss,
          ),
        ],
      ),
    );
  }
}

class _Toolbar extends StatelessWidget {
  const _Toolbar(
    this.s, {
    required this.onOpenFolder,
    required this.onOpenPath,
    required this.staticLoadingPreview,
  });

  final EditorState s;
  final VoidCallback onOpenFolder;
  final VoidCallback onOpenPath;
  final bool staticLoadingPreview;

  Widget _divider() => Container(
        width: 1,
        height: 20,
        margin: const EdgeInsets.symmetric(horizontal: 8),
        color: Bench.border,
      );

  @override
  Widget build(BuildContext context) {
    final pages = s.project?.pages ?? const [];
    final inEditor = s.project != null || s.isOpeningProject;

    return Stack(
      children: [
        Container(
          height: 48,
          decoration: const BoxDecoration(
            color: Bench.rail,
            border: Border(bottom: BorderSide(color: Bench.border)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              const _Logo(),
              const SizedBox(width: 10),
              const Text('Visual App Editor', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
              if (inEditor) ...[
                _divider(),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) => SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minWidth: constraints.maxWidth),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            // Left group: project switcher + page dropdown
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                PopupMenuButton<String>(
                                  tooltip: 'Project actions',
                                  onSelected: (v) {
                                    if (v == 'open') {
                                      onOpenFolder();
                                    } else if (v == 'path') {
                                      onOpenPath();
                                    } else if (v == 'close') {
                                      s.closeProject();
                                    } else if (v.startsWith('recent:')) {
                                      s.openProject(v.substring(7));
                                    }
                                  },
                                  itemBuilder: (_) => [
                                    const PopupMenuItem(value: 'open', child: Text('Open folder…   Ctrl+O')),
                                    const PopupMenuItem(value: 'path', child: Text('Enter path…   Ctrl+Shift+O')),
                                    if (s.recentProjects.isNotEmpty) const PopupMenuDivider(),
                                    for (final r in s.recentProjects.take(5))
                                      PopupMenuItem(
                                        value: 'recent:${r.path}',
                                        child: Text(r.name, overflow: TextOverflow.ellipsis),
                                      ),
                                    const PopupMenuDivider(),
                                    const PopupMenuItem(value: 'close', child: Text('Close project')),
                                  ],
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: Bench.panel,
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: Bench.borderSubtle),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        ConstrainedBox(
                                          constraints: const BoxConstraints(maxWidth: 130),
                                          child: Text(
                                            s.isOpeningProject ? (s.openingProjectName ?? 'Opening…') : (s.project?.name ?? ''),
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(fontSize: 12.5, color: Bench.text, fontWeight: FontWeight.w500),
                                          ),
                                        ),
                                        const SizedBox(width: 2),
                                        const Icon(Icons.arrow_drop_down, size: 16, color: Bench.muted),
                                      ],
                                    ),
                                  ),
                                ),
                                if (pages.isNotEmpty && !s.isOpeningProject) ...[
                                  const SizedBox(width: 5),
                                  const Icon(Icons.chevron_right, size: 15, color: Bench.muted),
                                  const SizedBox(width: 5),
                                  PopupMenuButton<String>(
                                    tooltip: 'Switch page',
                                    onSelected: (v) {
                                      final pg = pages.firstWhere((x) => x.page.name == v);
                                      s.selectPage(pg.file, pg.page.name);
                                    },
                                    itemBuilder: (_) => [
                                      for (final p in pages)
                                        PopupMenuItem(
                                          value: p.page.name,
                                          child: Row(
                                            children: [
                                              Expanded(child: Text(p.page.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5))),
                                              if (s.dirty.contains(p.file)) ...[
                                                const SizedBox(width: 6),
                                                Container(width: 5, height: 5, decoration: const BoxDecoration(color: Bench.warning, shape: BoxShape.circle)),
                                              ],
                                            ],
                                          ),
                                        ),
                                    ],
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: Bench.panel,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: Bench.borderSubtle),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          ConstrainedBox(
                                            constraints: const BoxConstraints(maxWidth: 120),
                                            child: Text(
                                              s.pageName ?? '',
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(fontSize: 12.5, color: Bench.text, fontWeight: FontWeight.w500),
                                            ),
                                          ),
                                          if (s.file != null && s.dirty.contains(s.file)) ...[
                                            const SizedBox(width: 5),
                                            Container(width: 5, height: 5, decoration: const BoxDecoration(color: Bench.warning, shape: BoxShape.circle)),
                                          ],
                                          const SizedBox(width: 2),
                                          const Icon(Icons.arrow_drop_down, size: 16, color: Bench.muted),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            // Center group: view mode + device switcher
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SegmentedButton<CenterView>(
                                    segments: const [
                                      ButtonSegment(value: CenterView.canvas, icon: Icon(Icons.brush_outlined, size: 15), label: Text('Design')),
                                      ButtonSegment(value: CenterView.split, icon: Icon(Icons.vertical_split_outlined, size: 15), label: Text('Split')),
                                      ButtonSegment(value: CenterView.code, icon: Icon(Icons.code, size: 15), label: Text('Code')),
                                    ],
                                    selected: {s.center},
                                    onSelectionChanged: (v) => s.setCenter(v.first),
                                  ),
                                  _divider(),
                                  _DeviceSwitcher(s),
                                ],
                              ),
                            ),
                            // Right group: history, save, run, utility icons
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.undo, size: 18),
                                  tooltip: 'Undo (Ctrl+Z)',
                                  constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                                  padding: EdgeInsets.zero,
                                  onPressed: s.canUndo ? s.undo : null,
                                ),
                                IconButton(
                                  icon: const Icon(Icons.redo, size: 18),
                                  tooltip: 'Redo (Ctrl+Y)',
                                  constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                                  padding: EdgeInsets.zero,
                                  onPressed: s.canRedo ? s.redo : null,
                                ),
                                const SizedBox(width: 4),
                                OutlinedButton.icon(
                                  onPressed: (s.dirty.isEmpty || s.isSaving) ? null : s.save,
                                  icon: AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 180),
                                    child: s.isSaving
                                        ? const SizedBox(
                                            key: ValueKey('saving'),
                                            width: 14,
                                            height: 14,
                                            child: CircularProgressIndicator(strokeWidth: 2),
                                          )
                                        : Icon(
                                            s.dirty.isEmpty ? Icons.check : Icons.save_outlined,
                                            key: ValueKey('save-${s.dirty.isEmpty}'),
                                            size: 15,
                                          ),
                                  ),
                                  label: Text(
                                    s.isSaving
                                        ? 'Saving…'
                                        : s.dirty.isEmpty
                                            ? 'Saved'
                                            : 'Save (${s.dirty.length})',
                                  ),
                                ),
                                const SizedBox(width: 6),
                                FilledButton.icon(
                                  onPressed: s.isOpeningProject ? null : s.toggleLive,
                                  icon: AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 180),
                                    child: s.isLiveStarting
                                        ? const SizedBox(
                                            key: ValueKey('live-starting'),
                                            width: 14,
                                            height: 14,
                                            child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF0A1426)),
                                          )
                                        : Icon(
                                            s.live.running ? Icons.stop : Icons.play_arrow,
                                            key: ValueKey('live-${s.live.running}'),
                                            size: 16,
                                          ),
                                  ),
                                  label: Text(
                                    s.isLiveStarting
                                        ? 'Starting…'
                                        : s.live.running
                                            ? 'Stop'
                                            : 'Run',
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                // Utility actions pinned outside the horizontal scroll region so they never clip.
                _divider(),
                IconButton(
                  icon: const Icon(Icons.folder_open_outlined, size: 18),
                  tooltip: 'Open folder… (Ctrl+O)',
                  constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                  padding: EdgeInsets.zero,
                  onPressed: onOpenFolder,
                ),
                IconButton(
                  icon: const Icon(Icons.settings_outlined, size: 18),
                  tooltip: 'Settings — Updates & Diagnostics',
                  constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                  padding: EdgeInsets.zero,
                  onPressed: () => Navigator.of(context).pushNamed('/updates-diagnostics'),
                ),
                IconButton(
                  icon: const Icon(Icons.info_outline, size: 18),
                  tooltip: 'About',
                  constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                  padding: EdgeInsets.zero,
                  onPressed: () => showAbout(context),
                ),
              ] else ...[
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.settings_outlined, size: 18),
                  tooltip: 'Settings — Updates & Diagnostics',
                  onPressed: () => Navigator.of(context).pushNamed('/updates-diagnostics'),
                ),
                IconButton(
                  icon: const Icon(Icons.info_outline, size: 18),
                  tooltip: 'About',
                  onPressed: () => showAbout(context),
                ),
              ],
            ],
          ),
        ),
        // Zero-layout-shift 2px progress bar docked along the toolbar bottom border.
        if (s.isBusy)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: LinearProgressIndicator(
              value: staticLoadingPreview ? 0.28 : null,
              minHeight: 2,
              backgroundColor: Bench.accent.withValues(alpha: 0.16),
              valueColor: const AlwaysStoppedAnimation(Bench.accent),
            ),
          ),
      ],
    );
  }
}

void showAbout(BuildContext context) => showAboutDialog(
      context: context,
      applicationName: 'Visual App Editor',
      applicationVersion: '$kVersion (build $kBuildId)',
      applicationIcon: const _Logo(size: 40),
      applicationLegalese: 'MIT License. Offline visual UI builder for Flutter, React, and Solid.',
    );

class _Logo extends StatelessWidget {
  const _Logo({this.size = 26});
  final double size;
  @override
  Widget build(BuildContext context) => SizedBox(width: size, height: size, child: CustomPaint(painter: _LogoPainter()));
}

/// Painted twin of assets/logo.svg (stacked blocks on a bench).
class _LogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    final u = s.width / 64;
    final r = RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, s.width, s.height), Radius.circular(14 * u));
    canvas.drawRRect(r, Paint()..color = const Color(0xFF1B2A44));
    void block(double x, double y, double w, double h, Color c) =>
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x * u, y * u, w * u, h * u), Radius.circular(3 * u)), Paint()..color = c);
    block(14, 14, 22, 14, const Color(0xFF4B8BFF));
    block(38, 14, 12, 14, const Color(0xFF7CC4FF));
    block(14, 30, 36, 8, const Color(0xFF9FB4FF));
    block(10, 44, 44, 6, const Color(0xFFE6EAED));
    block(16, 50, 5, 6, const Color(0xFFE6EAED));
    block(43, 50, 5, 6, const Color(0xFFE6EAED));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Secondary fallback dialog allowing users to paste/type a project folder path
/// with live manifest detection and an inline Browse button.
Future<void> openProjectPathDialog(
  BuildContext context,
  EditorState s, {
  DirectoryPicker? picker,
}) async {
  final c = TextEditingController(text: s.project?.root ?? '');
  final effectivePicker = picker ?? _defaultDirectoryPicker;

  final path = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final detected = detectProjectKind(c.text);
        final hasText = c.text.trim().isNotEmpty;
        final badgeColor = detected.isSupported
            ? Bench.success
            : hasText
                ? Bench.warning
                : Bench.muted;
        final badgeText = !hasText
            ? 'Expects a folder with pubspec.yaml or package.json'
            : !detected.exists
                ? 'Folder not found on disk'
                : detected.isSupported
                    ? '${detected.kindLabel} project detected: ${detected.name}'
                    : 'No pubspec.yaml or package.json found in this folder';

        return AlertDialog(
          title: const Text('Enter project path'),
          content: SizedBox(
            width: 520,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: c,
                        autofocus: true,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontFamily: Bench.monoFamily,
                          fontFamilyFallback: Bench.monoFallback,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Project folder path',
                          hintText: r'Z:\code\github.com\org\my-app',
                        ),
                        onChanged: (_) => setState(() {}),
                        onSubmitted: (_) {
                          if (detected.isSupported) Navigator.pop(ctx, c.text.trim());
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final picked = await effectivePicker(
                          initialDirectory: resolveDefaultBrowseDir(c.text.trim().isNotEmpty ? c.text.trim() : s.project?.root, s.recentProjects),
                          confirmButtonText: 'Select Folder',
                        );
                        if (picked != null && picked.isNotEmpty) {
                          c.text = picked;
                          setState(() {});
                        }
                      },
                      icon: const Icon(Icons.folder_open_outlined, size: 16),
                      label: const Text('Browse…'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Icon(
                      detected.isSupported
                          ? Icons.check_circle_outline
                          : hasText
                              ? Icons.warning_amber_rounded
                              : Icons.info_outline,
                      size: 15,
                      color: badgeColor,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        badgeText,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, color: badgeColor),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: detected.isSupported ? () => Navigator.pop(ctx, c.text.trim()) : null,
              child: const Text('Open'),
            ),
          ],
        );
      },
    ),
  );
  c.dispose();
  if (path != null && path.isNotEmpty) await s.openProject(path);
}

class _Rail extends StatelessWidget {
  const _Rail(this.s);
  final EditorState s;

  @override
  Widget build(BuildContext context) {
    Widget item(LeftPanel p, IconData i, String label) {
      final sel = s.left == p;
      return Tooltip(
        message: label,
        preferBelow: false,
        child: Material(
          color: sel ? Bench.accentSoft.withValues(alpha: 0.45) : Colors.transparent,
          child: InkWell(
            onTap: () => s.setLeft(p),
            child: Container(
              width: 56,
              height: 52,
              decoration: BoxDecoration(
                border: Border(left: BorderSide(color: sel ? Bench.accent : Colors.transparent, width: 3)),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(i, size: 19, color: sel ? Bench.accent : Bench.muted),
                  const SizedBox(height: 2),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: sel ? FontWeight.w600 : FontWeight.normal,
                      color: sel ? Bench.text : Bench.muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      width: 56,
      decoration: const BoxDecoration(
        color: Bench.rail,
        border: Border(right: BorderSide(color: Bench.borderSubtle)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 6),
          item(LeftPanel.pages, Icons.layers_outlined, 'Pages'),
          item(LeftPanel.toolbox, Icons.add_box_outlined, 'Toolbox'),
          item(LeftPanel.tree, Icons.account_tree_outlined, 'Tree'),
          item(LeftPanel.theme, Icons.palette_outlined, 'Theme'),
          item(LeftPanel.toolkits, Icons.extension_outlined, 'Toolkits'),
          const Spacer(),
        ],
      ),
    );
  }
}

class _StatusBar extends StatelessWidget {
  const _StatusBar(this.s, {required this.staticPreview, required this.onOpenLiveLog});
  final EditorState s;
  final bool staticPreview;
  final VoidCallback onOpenLiveLog;

  @override
  Widget build(BuildContext context) {
    final sel = s.selected;
    return Container(
      height: 26,
      decoration: const BoxDecoration(
        color: Bench.rail,
        border: Border(top: BorderSide(color: Bench.border)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: [
          if (s.error != null)
            const Icon(Icons.error_outline, size: 13, color: Bench.danger)
          else if (s.isBusy)
            StatusPulseDot(size: 6, staticPreview: staticPreview)
          else
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: Bench.success.withValues(alpha: 0.75), shape: BoxShape.circle),
            ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              s.error ?? (s.isOpeningProject ? (s.loadingStage ?? s.status) : s.status),
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: s.error != null ? Bench.danger : Bench.muted),
            ),
          ),
          if (sel != null && s.project != null && !s.isOpeningProject) ...[
            Text(
              '${sel.type}  [${sel.path.join('.')}]',
              style: const TextStyle(fontSize: 11, color: Bench.muted, fontFamily: Bench.monoFamily, fontFamilyFallback: Bench.monoFallback),
            ),
            const SizedBox(width: 12),
          ],
          if (s.project != null && !s.isOpeningProject) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: Bench.panelAlt,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: Bench.borderSubtle),
              ),
              child: Text(
                switch (s.project!.kind) {
                  'solid' => 'SolidJS',
                  'react' => 'React',
                  'flutter' => 'Flutter',
                  _ => s.project!.kind,
                },
                style: const TextStyle(fontSize: 10, color: Bench.muted),
              ),
            ),
            const SizedBox(width: 6),
          ],
          if (s.live.running || s.liveLog.isNotEmpty)
            Material(
              color: s.live.running ? Bench.accentSoft : Bench.panelAlt,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: onOpenLiveLog,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.terminal, size: 11, color: s.live.running ? Bench.accent : Bench.muted),
                      const SizedBox(width: 4),
                      Text(
                        s.isLiveStarting
                            ? 'live: starting…'
                            : s.live.running
                                ? 'live: running'
                                : 'live log',
                        style: TextStyle(fontSize: 10.5, color: s.live.running ? Bench.text : Bench.muted),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Welcome extends StatelessWidget {
  const _Welcome(
    this.s, {
    required this.onOpenFolder,
    required this.onOpenPath,
    required this.onOpenSample,
  });

  final EditorState s;
  final VoidCallback onOpenFolder;
  final VoidCallback onOpenPath;
  final VoidCallback onOpenSample;

  @override
  Widget build(BuildContext context) {
    final recents = s.recentProjects;
    return Container(
      decoration: const BoxDecoration(
        color: Bench.bg,
      ),
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const _Logo(size: 70),
                const SizedBox(height: 16),
                const Text(
                  'Visual App Editor',
                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: -0.4),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Offline visual UI builder for Flutter, React, and Solid projects.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13.5, color: Bench.muted),
                ),
                const SizedBox(height: 24),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: onOpenFolder,
                      icon: const Icon(Icons.folder_open, size: 17),
                      label: const Text('Open Folder…'),
                    ),
                    OutlinedButton.icon(
                      onPressed: onOpenSample,
                      icon: const Icon(Icons.auto_awesome_outlined, size: 16),
                      label: const Text('Try Sample App'),
                    ),
                    TextButton.icon(
                      onPressed: onOpenPath,
                      icon: const Icon(Icons.edit_outlined, size: 15),
                      label: const Text('Enter path…'),
                    ),
                  ],
                ),
                if (s.error != null) ...[
                  const SizedBox(height: 18),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: Bench.danger.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Bench.danger.withValues(alpha: 0.4)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.error_outline, size: 16, color: Bench.danger),
                        const SizedBox(width: 8),
                        Expanded(child: Text(s.error!, style: const TextStyle(fontSize: 12, color: Bench.text))),
                        IconButton(
                          icon: const Icon(Icons.close, size: 15),
                          onPressed: s.clearError,
                          constraints: const BoxConstraints.tightFor(width: 28, height: 28),
                          padding: EdgeInsets.zero,
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 30),
                if (recents.isNotEmpty)
                  _RecentProjectsCard(
                    entries: recents,
                    onOpen: (e) => s.openProject(e.path),
                    onRemove: (e) => s.removeRecent(e.path),
                  )
                else
                  const _QuickStartCard(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RecentProjectsCard extends StatelessWidget {
  const _RecentProjectsCard({
    required this.entries,
    required this.onOpen,
    required this.onRemove,
  });

  final List<RecentProjectEntry> entries;
  final ValueChanged<RecentProjectEntry> onOpen;
  final ValueChanged<RecentProjectEntry> onRemove;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Bench.panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Bench.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: Row(
              children: [
                const Text(
                  'RECENT PROJECTS',
                  style: TextStyle(fontSize: 10.5, letterSpacing: 0.9, fontWeight: FontWeight.w600, color: Bench.muted),
                ),
                const Spacer(),
                Text(
                  '${entries.length}',
                  style: const TextStyle(fontSize: 11, color: Bench.muted),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          for (var i = 0; i < entries.length; i++) ...[
            if (i > 0) const Divider(height: 1, color: Bench.borderSubtle),
            _RecentProjectRow(
              entry: entries[i],
              isLast: i == entries.length - 1,
              onTap: () => onOpen(entries[i]),
              onRemove: () => onRemove(entries[i]),
            ),
          ],
        ],
      ),
    );
  }
}

class _RecentProjectRow extends StatefulWidget {
  const _RecentProjectRow({
    required this.entry,
    required this.isLast,
    required this.onTap,
    required this.onRemove,
  });

  final RecentProjectEntry entry;
  final bool isLast;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  State<_RecentProjectRow> createState() => _RecentProjectRowState();
}

class _RecentProjectRowState extends State<_RecentProjectRow> {
  bool _hover = false;

  IconData get _kindIcon => switch (widget.entry.kind) {
        'flutter' => Icons.flutter_dash,
        'solid' => Icons.hexagon_outlined,
        'react' => Icons.code,
        _ => Icons.folder_outlined,
      };

  Color get _kindColor => switch (widget.entry.kind) {
        'flutter' => const Color(0xFF54C5F8),
        'solid' => const Color(0xFF76B3E1),
        'react' => const Color(0xFF61DAFB),
        _ => Bench.muted,
      };

  @override
  Widget build(BuildContext context) {
    final e = widget.entry;
    final missing = !e.exists;
    final rel = formatRelativeTime(e.lastOpened);

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Material(
        color: Colors.transparent,
        borderRadius: widget.isLast ? const BorderRadius.vertical(bottom: Radius.circular(11)) : BorderRadius.zero,
        child: InkWell(
          borderRadius: widget.isLast ? const BorderRadius.vertical(bottom: Radius.circular(11)) : BorderRadius.zero,
          onTap: missing ? null : widget.onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: _kindColor.withValues(alpha: missing ? 0.06 : 0.14),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: _kindColor.withValues(alpha: missing ? 0.15 : 0.3)),
                  ),
                  child: Icon(_kindIcon, size: 17, color: missing ? Bench.muted : _kindColor),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              e.name,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: missing ? Bench.muted : Bench.text,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                            decoration: BoxDecoration(
                              color: Bench.panelAlt,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: Bench.borderSubtle),
                            ),
                            child: Text(
                              missing ? 'Missing' : e.kindLabel,
                              style: TextStyle(
                                fontSize: 10,
                                color: missing ? Bench.warning : Bench.muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        e.path,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: Bench.muted.withValues(alpha: 0.78),
                          fontFamily: Bench.monoFamily,
                          fontFamilyFallback: Bench.monoFallback,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                if (rel.isNotEmpty)
                  Text(rel, style: const TextStyle(fontSize: 11, color: Bench.muted)),
                const SizedBox(width: 6),
                SizedBox(
                  width: 28,
                  height: 28,
                  child: (_hover || missing)
                      ? Tooltip(
                          message: 'Remove from recent',
                          child: IconButton(
                            icon: const Icon(Icons.close, size: 15),
                            constraints: const BoxConstraints.tightFor(width: 28, height: 28),
                            padding: EdgeInsets.zero,
                            onPressed: widget.onRemove,
                          ),
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _QuickStartCard extends StatelessWidget {
  const _QuickStartCard();

  @override
  Widget build(BuildContext context) {
    Widget tip(IconData icon, String title, String desc) => Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 17, color: Bench.accent),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(desc, style: const TextStyle(fontSize: 11.5, color: Bench.muted, height: 1.35)),
                  ],
                ),
              ),
            ],
          ),
        );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Bench.panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Bench.border),
      ),
      child: Row(
        children: [
          tip(
            Icons.folder_open_outlined,
            'Open any local app',
            'Pick a folder with pubspec.yaml or package.json. Your real source stays intact.',
          ),
          const SizedBox(width: 20),
          tip(
            Icons.layers_outlined,
            'Inspect & round-trip',
            'Edit widget properties visually, switch device sizes, and hot-reload on save.',
          ),
        ],
      ),
    );
  }
}

/// Writes the bundled sample project into the user's documents folder.
Future<String> createSampleProject() async {
  final home = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'] ?? Directory.systemTemp.path;
  final root = Directory('$home${Platform.pathSeparator}VisualAppEditor${Platform.pathSeparator}sample_app');
  for (final f in ['pubspec.yaml', 'visual_app_editor.kdl', 'lib/main.dart', 'lib/pages/home_page.dart', 'lib/pages/settings_page.dart']) {
    final out = File('${root.path}/$f');
    if (out.existsSync()) continue;
    out.parent.createSync(recursive: true);
    out.writeAsStringSync(await rootBundle.loadString('assets/sample_app/$f'));
  }
  return root.path;
}

/// Mode switcher (phone / tablet / desktop / web) plus the size presets of
/// the chosen mode. Modes only pick a logical size: layouts stay responsive.
class _DeviceSwitcher extends StatelessWidget {
  const _DeviceSwitcher(this.s);
  final EditorState s;

  static const _icons = {
    DeviceMode.phone: Icons.smartphone,
    DeviceMode.tablet: Icons.tablet_mac,
    DeviceMode.desktop: Icons.desktop_windows_outlined,
    DeviceMode.web: Icons.language,
  };

  @override
  Widget build(BuildContext context) {
    final dev = s.device;
    final baseId = DevicePresets.byId(s.project?.config.device ?? 'phone').id;
    final presets = DevicePresets.forMode(dev.mode);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final m in DeviceMode.values)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 1),
            child: Material(
              color: dev.mode == m ? Bench.accentSoft : Colors.transparent,
              borderRadius: BorderRadius.circular(7),
              child: IconButton(
                tooltip: m.name[0].toUpperCase() + m.name.substring(1),
                isSelected: dev.mode == m,
                constraints: const BoxConstraints.tightFor(width: 30, height: 30),
                padding: EdgeInsets.zero,
                icon: Icon(_icons[m], size: 16, color: dev.mode == m ? Bench.accent : Bench.muted),
                onPressed: () => s.setDevice(DevicePresets.forMode(m).first.id),
              ),
            ),
          ),
        const SizedBox(width: 6),
        PopupMenuButton<String>(
          tooltip: 'Device size preset',
          onSelected: s.setDevice,
          itemBuilder: (_) => [
            for (final d in presets)
              PopupMenuItem(
                value: d.id,
                child: Text(
                  d.label.replaceAllMapped(RegExp(r'(\d)x(\d)'), (m) => '${m[1]} × ${m[2]}'),
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: d.id == baseId ? FontWeight.w600 : FontWeight.normal,
                    color: d.id == baseId ? Bench.accent : Bench.text,
                  ),
                ),
              ),
          ],
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: Bench.panel,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: Bench.borderSubtle),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 124),
                  child: Text(
                    (presets.firstWhere((d) => d.id == baseId, orElse: () => presets.first).label)
                        .replaceAllMapped(RegExp(r'(\d)x(\d)'), (m) => '${m[1]} × ${m[2]}'),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: Bench.text, fontWeight: FontWeight.w500),
                  ),
                ),
                const SizedBox(width: 2),
                const Icon(Icons.arrow_drop_down, size: 16, color: Bench.muted),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
