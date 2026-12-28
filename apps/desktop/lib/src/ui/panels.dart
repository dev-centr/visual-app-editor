import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:vae_core/vae_core.dart';

import 'editor_state.dart';
import 'skeleton.dart';
import 'theme.dart';

class PanelHeader extends StatelessWidget {
  const PanelHeader(this.title, {super.key, this.actions = const []});
  final String title;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) => Container(
        height: 40,
        padding: const EdgeInsets.only(left: 12, right: 6),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Bench.border))),
        child: Row(children: [
          Expanded(
            child: Text(
              title,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5, letterSpacing: 0.2),
            ),
          ),
          ...actions,
        ]),
      );
}

// ------------------------------------------------------------------ tree

class WidgetTreePanel extends StatefulWidget {
  const WidgetTreePanel(this.s, {super.key});
  final EditorState s;

  @override
  State<WidgetTreePanel> createState() => _WidgetTreePanelState();
}

class _WidgetTreePanelState extends State<WidgetTreePanel> {
  final Set<String> _collapsed = {};
  final _filterCtrl = TextEditingController();
  final _treeScroll = ScrollController();
  String _filter = '';

  static const _wrapTargets = ['Padding', 'Center', 'Container', 'SizedBox', 'Expanded', 'Column', 'Row', 'Card'];

  @override
  void dispose() {
    _filterCtrl.dispose();
    _treeScroll.dispose();
    super.dispose();
  }

  void _toggleCollapse(String key) {
    setState(() {
      if (!_collapsed.add(key)) _collapsed.remove(key);
    });
  }

  Future<void> _showContextMenu(BuildContext context, Offset globalPos, TreeNode node) async {
    final s = widget.s;
    s.select(node);
    final isRoot = node.path.length <= 1;
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(globalPos.dx, globalPos.dy, globalPos.dx, globalPos.dy),
      items: [
        if (!isRoot) const PopupMenuItem(value: 'up', child: Text('Move up')),
        if (!isRoot) const PopupMenuItem(value: 'down', child: Text('Move down')),
        if (!isRoot) const PopupMenuDivider(),
        for (final w in _wrapTargets) PopupMenuItem(value: 'wrap:$w', child: Text('Wrap with $w')),
        if (!isRoot) const PopupMenuDivider(),
        if (!isRoot)
          const PopupMenuItem(
            value: 'delete',
            child: Text('Delete', style: TextStyle(color: Bench.danger)),
          ),
      ],
    );
    if (choice == null) return;
    if (choice == 'up') s.moveSelected(-1);
    if (choice == 'down') s.moveSelected(1);
    if (choice == 'delete') s.removeSelected();
    if (choice.startsWith('wrap:')) s.wrapSelected(choice.substring(5));
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final isLoading = s.isOpeningProject || s.isSwitchingPage;
    final sel = s.selected;
    final root = s.page?.root;
    final canAct = sel != null && !isLoading;
    final parent = (sel != null && root != null) ? root.parentOf(sel) : null;
    final siblingIdx = (sel != null && parent != null) ? parent.children.indexOf(sel) : -1;
    final canMoveUp = canAct && sel.path.length > 1 && siblingIdx > 0;
    final canMoveDown = canAct && sel.path.length > 1 && parent != null && siblingIdx >= 0 && siblingIdx < parent.children.length - 1;
    final canDelete = canAct && sel.path.length > 1;
    final q = _filter.trim().toLowerCase();

    return Column(children: [
      PanelHeader('Widget Tree', actions: [
        _icon(Icons.arrow_upward, 'Move up (Alt+Up)', canMoveUp ? () => s.moveSelected(-1) : null),
        _icon(Icons.arrow_downward, 'Move down (Alt+Down)', canMoveDown ? () => s.moveSelected(1) : null),
        PopupMenuButton<String>(
          tooltip: 'Wrap with',
          enabled: canAct,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 30, height: 30),
          icon: Icon(
            Icons.layers_outlined,
            size: 17,
            color: canAct ? Bench.muted : Bench.muted.withValues(alpha: 0.35),
          ),
          onSelected: s.wrapSelected,
          itemBuilder: (_) => [for (final w in _wrapTargets) PopupMenuItem(value: w, child: Text('Wrap with $w'))],
        ),
        _icon(Icons.delete_outline, 'Delete (Del)', canDelete ? s.removeSelected : null),
      ]),
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
        child: TextField(
          enabled: !isLoading && root != null,
          controller: _filterCtrl,
          style: const TextStyle(fontSize: 12),
          decoration: InputDecoration(
            hintText: 'Filter tree…',
            prefixIcon: const Icon(Icons.search, size: 16, color: Bench.muted),
            suffixIcon: _filter.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.close, size: 14),
                    tooltip: 'Clear filter',
                    onPressed: () {
                      _filterCtrl.clear();
                      setState(() => _filter = '');
                    },
                  ),
          ),
          onChanged: (v) => setState(() => _filter = v),
        ),
      ),
      Expanded(
        child: isLoading
            ? const WidgetTreeSkeleton()
            : root == null
                ? const Center(child: Text('No page selected', style: TextStyle(color: Bench.muted, fontSize: 12.5)))
                : Stack(
                    children: [
                      Scrollbar(
                        controller: _treeScroll,
                        child: ListView(
                          controller: _treeScroll,
                          padding: const EdgeInsets.only(top: 6, bottom: 20),
                          children: [
                            if (q.isEmpty) _TreeRow(s, s.page!.name, null, 0, hasChildren: false, collapsed: false),
                            ..._rows(s, root, q.isEmpty ? 1 : 0, q),
                          ],
                        ),
                      ),
                      // Faint bottom fade signaling more widget nodes below.
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: 18,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Bench.panel.withValues(alpha: 0),
                                  Bench.panel.withValues(alpha: 0.9),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
      ),
    ]);
  }

  List<Widget> _rows(EditorState s, TreeNode n, int depth, String q) {
    final key = '${s.file}:${s.pageName}:${n.path.join('.')}';
    final hasKids = n.children.isNotEmpty;
    final collapsed = q.isEmpty && _collapsed.contains(key);
    final label = (n.slot != null && n.slot != 'children' && n.slot != 'child') ? '${n.slot}: ${n.label}' : n.label;
    final selfMatch = q.isEmpty || label.toLowerCase().contains(q) || n.className.toLowerCase().contains(q);

    final childWidgets = collapsed ? const <Widget>[] : [for (final c in n.children) ..._rows(s, c, q.isEmpty ? depth + 1 : depth, q)];
    if (!selfMatch && childWidgets.isEmpty) return const [];

    return [
      if (selfMatch)
        _TreeRow(
          s,
          label,
          n,
          depth,
          hasChildren: hasKids,
          collapsed: collapsed,
          onToggle: hasKids ? () => _toggleCollapse(key) : null,
          onSecondaryTap: (pos) => _showContextMenu(context, pos, n),
        ),
      ...childWidgets,
    ];
  }

  static Widget _icon(IconData i, String tip, VoidCallback? f) => IconButton(
        icon: Icon(i, size: 17),
        tooltip: tip,
        onPressed: f,
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints.tightFor(width: 30, height: 30),
        padding: EdgeInsets.zero,
      );
}

class _TreeRow extends StatelessWidget {
  const _TreeRow(
    this.s,
    this.label,
    this.node,
    this.depth, {
    required this.hasChildren,
    required this.collapsed,
    this.onToggle,
    this.onSecondaryTap,
  });

  final EditorState s;
  final String label;
  final TreeNode? node;
  final int depth;
  final bool hasChildren;
  final bool collapsed;
  final VoidCallback? onToggle;
  final ValueChanged<Offset>? onSecondaryTap;

  @override
  Widget build(BuildContext context) {
    final n = node;
    final sel = n != null && s.selectedPath != null && n.path.join('.') == s.selectedPath!.join('.');
    final clampedDepth = depth > 12 ? 12 : depth;

    return DragTarget<WidgetSpec>(
      onWillAcceptWithDetails: (_) => n != null,
      onAcceptWithDetails: (d) => s.insert(d.data, target: n),
      builder: (context, cand, _) {
        final bg = cand.isNotEmpty
            ? Bench.accent.withValues(alpha: 0.25)
            : sel
                ? Bench.accentSoft
                : Colors.transparent;
        return Material(
          color: bg,
          child: GestureDetector(
            onSecondaryTapDown: onSecondaryTap == null ? null : (d) => onSecondaryTap!(d.globalPosition),
            child: InkWell(
              hoverColor: Bench.text.withValues(alpha: 0.05),
              onTap: n == null ? null : () => s.select(n),
              child: Container(
                height: 28,
                decoration: BoxDecoration(
                  border: Border(left: BorderSide(color: sel ? Bench.accent : Colors.transparent, width: 2.5)),
                ),
                child: Stack(
                  children: [
                    // Subtle vertical indent guide lines.
                    for (var g = 1; g < clampedDepth; g++)
                      Positioned(
                        left: 16.0 + g * 13.0,
                        top: 0,
                        bottom: 0,
                        child: Container(width: 1, color: Bench.borderSubtle),
                      ),
                    Padding(
                      padding: EdgeInsets.only(left: 6.0 + clampedDepth * 13.0, right: 8),
                      child: Row(children: [
                        if (hasChildren && onToggle != null)
                          InkWell(
                            borderRadius: BorderRadius.circular(3),
                            onTap: onToggle,
                            child: SizedBox(
                              width: 16,
                              height: 18,
                              child: Icon(
                                collapsed ? Icons.chevron_right : Icons.expand_more,
                                size: 13,
                                color: Bench.muted,
                              ),
                            ),
                          )
                        else
                          const SizedBox(width: 16),
                        Icon(
                          n == null ? Icons.description_outlined : _iconFor(n.className),
                          size: 14,
                          color: sel ? Bench.accent : Bench.muted,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            label,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: sel || n == null ? FontWeight.w600 : FontWeight.normal,
                              color: sel ? Bench.text : Bench.text.withValues(alpha: 0.9),
                            ),
                          ),
                        ),
                      ]),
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

IconData _iconFor(String t) => switch (t) {
      'Column' => Icons.view_agenda_outlined,
      'Row' => Icons.view_column_outlined,
      'Stack' => Icons.layers_outlined,
      'Text' || 'RichText' => Icons.text_fields,
      'Container' || 'SizedBox' || 'Padding' => Icons.crop_square,
      'Scaffold' => Icons.phone_android,
      'AppBar' => Icons.web_asset,
      'Icon' || 'IconButton' => Icons.emoji_symbols,
      'Image' => Icons.image_outlined,
      'ListView' => Icons.list,
      'Card' => Icons.credit_card,
      'TextField' || 'TextFormField' => Icons.input,
      _ when t.contains('Button') => Icons.smart_button_outlined,
      _ => Icons.widgets_outlined,
    };

// --------------------------------------------------------------- toolbox

class ToolboxPanel extends StatefulWidget {
  const ToolboxPanel(this.s, {super.key});
  final EditorState s;
  @override
  State<ToolboxPanel> createState() => _ToolboxPanelState();
}

class _ToolboxPanelState extends State<ToolboxPanel> {
  final _searchCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  String _q = '';
  bool _commonOnly = true;

  @override
  void dispose() {
    _searchCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  static int _toolkitRank(String id) => switch (id) {
        'material' => 0,
        'widgets' => 1,
        'cupertino' => 2,
        _ => 3,
      };

  static String _displayLabel(String toolkitId, String invocation) {
    if (toolkitId == 'cupertino' && invocation.startsWith('Cupertino') && invocation.length > 9) {
      return invocation.substring(9);
    }
    if (toolkitId == 'fluent_ui' && invocation.startsWith('Fluent') && invocation.length > 6) {
      return invocation.substring(6);
    }
    if (toolkitId == 'macos_ui' && invocation.startsWith('Macos') && invocation.length > 5) {
      return invocation.substring(5);
    }
    return invocation;
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final isLoading = s.isOpeningProject || s.loadingToolkits.isNotEmpty;
    final out = <Widget>[];
    var matchCount = 0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final tileWidth = math.max(96.0, (constraints.maxWidth - 26) / 2);

        if (!isLoading) {
          final sortedToolkits = s.toolkits.where((t) => t.loaded).toList()
            ..sort((a, b) {
              final r = _toolkitRank(a.id).compareTo(_toolkitRank(b.id));
              return r != 0 ? r : a.name.compareTo(b.name);
            });

          for (final t in sortedToolkits) {
            final all = [for (final w in s.palette) if (w.toolkitId == t.id) w];
            final ws = all.where((w) {
              if (_q.isNotEmpty) return w.invocation.toLowerCase().contains(_q.toLowerCase());
              return !_commonOnly || w.category != 'Other';
            }).toList();
            if (ws.isEmpty) continue;
            matchCount += ws.length;
            out.add(Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              child: Text(
                '${t.name.toUpperCase()}  ·  ${ws.length}/${all.length}',
                style: const TextStyle(fontSize: 10.5, color: Bench.muted, letterSpacing: 0.9, fontWeight: FontWeight.w600),
              ),
            ));
            final byCat = <String, List<WidgetSpec>>{};
            for (final w in ws) {
              (byCat[w.category] ??= []).add(w);
            }
            for (final e in byCat.entries) {
              out.add(Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 5),
                child: Text(e.key, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Bench.text)),
              ));
              out.add(Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final w in e.value.take(_q.isEmpty && !_commonOnly ? 200 : 400))
                      _Tile(s, w, width: tileWidth, displayLabel: _displayLabel(t.id, w.invocation)),
                  ],
                ),
              ));
            }
          }
        }

        return Column(children: [
          const PanelHeader('Toolbox'),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
            child: TextField(
              controller: _searchCtrl,
              enabled: !isLoading,
              style: const TextStyle(fontSize: 12),
              decoration: InputDecoration(
                hintText: 'Search widgets…',
                prefixIcon: const Icon(Icons.search, size: 17, color: Bench.muted),
                suffixIcon: _q.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close, size: 14),
                        tooltip: 'Clear search',
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _q = '');
                        },
                      ),
              ),
              onChanged: (v) => setState(() => _q = v),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 12, 6),
            child: Row(children: [
              FilterChip(
                label: const Text('Common', style: TextStyle(fontSize: 11)),
                selected: _commonOnly,
                onSelected: (v) => setState(() => _commonOnly = v),
              ),
              const Spacer(),
              Text(
                isLoading ? 'Loading…' : '$matchCount shown',
                style: const TextStyle(fontSize: 11, color: Bench.muted),
              ),
            ]),
          ),
          const Divider(height: 1),
          Expanded(
            child: isLoading
                ? const ToolboxSkeleton()
                : out.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            _q.isNotEmpty
                                ? 'No widgets matching "$_q"'
                                : 'Load a toolkit from the Toolkits tab',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Bench.muted, fontSize: 12.5),
                          ),
                        ),
                      )
                    : Stack(
                        children: [
                          Scrollbar(
                            controller: _scrollCtrl,
                            child: ListView(
                              controller: _scrollCtrl,
                              padding: const EdgeInsets.only(bottom: 20),
                              children: out,
                            ),
                          ),
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            height: 18,
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Bench.panel.withValues(alpha: 0),
                                      Bench.panel.withValues(alpha: 0.9),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
          ),
        ]);
      },
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.s, this.w, {required this.width, required this.displayLabel});
  final EditorState s;
  final WidgetSpec w;
  final double width;
  final String displayLabel;

  @override
  Widget build(BuildContext context) {
    final dotIdx = displayLabel.indexOf('.');
    final baseName = dotIdx > 0 ? displayLabel.substring(0, dotIdx) : displayLabel;
    final ctorSuffix = dotIdx > 0 ? displayLabel.substring(dotIdx) : null;

    Widget body({required bool interactive}) => Material(
          color: Bench.panelAlt,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(7),
            side: const BorderSide(color: Bench.border),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(7),
            hoverColor: Bench.accent.withValues(alpha: 0.12),
            splashColor: Bench.accent.withValues(alpha: 0.2),
            onTap: interactive ? () => s.insert(w) : null,
            child: SizedBox(
              width: width,
              height: 40,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 7),
                child: Row(
                  children: [
                    Icon(_iconFor(w.className), size: 14, color: Bench.muted),
                    const SizedBox(width: 6),
                    Expanded(
                      child: ctorSuffix == null
                          ? Text(
                              baseName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 11.2, height: 1.15),
                            )
                          : Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  baseName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 10.8, height: 1.1),
                                ),
                                Text(
                                  ctorSuffix,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 9.5, color: Color(0xFF7CC4FF), height: 1.1),
                                ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

    return Tooltip(
      message: '${w.invocation}\n${w.doc ?? ''}'.trim(),
      child: Draggable<WidgetSpec>(
        data: w,
        feedback: Material(color: Colors.transparent, child: Opacity(opacity: 0.9, child: body(interactive: false))),
        child: body(interactive: true),
      ),
    );
  }
}

// ----------------------------------------------------------------- pages

class PagesPanel extends StatelessWidget {
  const PagesPanel(this.s, {super.key});
  final EditorState s;
  @override
  Widget build(BuildContext context) {
    final pages = s.project?.pages ?? const [];
    return Column(children: [
      PanelHeader('Pages', actions: [
        IconButton(
          icon: const Icon(Icons.add, size: 18),
          tooltip: 'New page',
          visualDensity: VisualDensity.compact,
          onPressed: () => _newPage(context),
        ),
      ]),
      Expanded(
        child: s.isOpeningProject
            ? const WidgetTreeSkeleton()
            : pages.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('No pages detected yet.\nClick + to create one.', textAlign: TextAlign.center, style: TextStyle(color: Bench.muted, fontSize: 12.5)),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    children: [
                      for (final p in pages)
                        _PageRow(
                          name: p.page.name,
                          file: p.file,
                          selected: p.page.name == s.pageName,
                          dirty: s.dirty.contains(p.file),
                          onTap: () => s.selectPage(p.file, p.page.name),
                        ),
                    ],
                  ),
      ),
    ]);
  }

  Future<void> _newPage(BuildContext context) async {
    final c = TextEditingController(text: 'NewPage');
    String? validationError;
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          void submit() {
            final v = c.text.trim();
            if (!RegExp(r'^[A-Z][A-Za-z0-9]*$').hasMatch(v)) {
              setState(() => validationError = 'Use PascalCase starting with a capital letter (e.g. ProfilePage).');
              return;
            }
            Navigator.pop(ctx, v);
          }

          return AlertDialog(
            title: const Text('New page'),
            content: SizedBox(
              width: 380,
              child: TextField(
                controller: c,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: 'Class name',
                  hintText: 'ProfilePage',
                  errorText: validationError,
                ),
                onChanged: (_) {
                  if (validationError != null) setState(() => validationError = null);
                },
                onSubmitted: (_) => submit(),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(onPressed: submit, child: const Text('Create')),
            ],
          );
        },
      ),
    );
    c.dispose();
    if (name != null) s.addPage(name);
  }
}

class _PageRow extends StatelessWidget {
  const _PageRow({
    required this.name,
    required this.file,
    required this.selected,
    required this.dirty,
    required this.onTap,
  });

  final String name;
  final String file;
  final bool selected;
  final bool dirty;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? Bench.accentSoft : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: selected ? Bench.accent : Colors.transparent, width: 2.5)),
          ),
          child: Row(
            children: [
              Icon(Icons.phone_android, size: 16, color: selected ? Bench.accent : Bench.muted),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            name,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5, fontWeight: selected ? FontWeight.w600 : FontWeight.w500),
                          ),
                        ),
                        if (dirty) ...[
                          const SizedBox(width: 6),
                          Container(
                            width: 6,
                            height: 6,
                            decoration: const BoxDecoration(color: Bench.warning, shape: BoxShape.circle),
                          ),
                        ],
                      ],
                    ),
                    Text(file, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, color: Bench.muted)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------- theme

class ThemePanel extends StatelessWidget {
  const ThemePanel(this.s, {super.key});
  final EditorState s;

  static const _seeds = <(int, String)>[
    (0xFF6750A4, 'Material Violet'),
    (0xFF4B8BFF, 'Cobalt Blue'),
    (0xFF0F9D58, 'Forest Green'),
    (0xFFE91E63, 'Rose'),
    (0xFFFF9800, 'Amber'),
    (0xFF009688, 'Teal'),
    (0xFF795548, 'Umber'),
    (0xFF37474F, 'Blue Grey'),
  ];

  static final _catalog = TypefaceCatalog.bundled();

  List<TypefaceEntry> _sansChoices(String preference) {
    if (preference == 'retail') return _catalog.faces.where((f) => f.isRetail).toList();
    if (preference == 'oss') return _catalog.ossWithRecommend('oss_ui_sans').toList();
    return [
      ..._catalog.ossWithRecommend('oss_ui_sans'),
      ..._catalog.faces.where((f) => f.isRetail),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final c = s.project?.config;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const PanelHeader('Theme'),
      Expanded(
        child: c == null
            ? const Center(child: Text('Open a project to configure theme', style: TextStyle(color: Bench.muted, fontSize: 12.5)))
            : ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(12, 12, 12, 8),
                    child: Text('SEED COLOR', style: TextStyle(fontSize: 10.5, letterSpacing: 0.8, fontWeight: FontWeight.w600, color: Bench.muted)),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Wrap(
                      spacing: 7,
                      runSpacing: 7,
                      children: [
                        for (final (value, label) in _seeds)
                          Tooltip(
                            message: '$label (#${(value & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()})',
                            child: Material(
                              color: Color(value),
                              shape: CircleBorder(
                                side: BorderSide(
                                  color: c.seedColor == value ? Colors.white : Bench.border,
                                  width: c.seedColor == value ? 2 : 1,
                                ),
                              ),
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: () => s.setTheme(seed: value),
                                child: SizedBox(
                                  width: 25,
                                  height: 25,
                                  child: c.seedColor == value
                                      ? const Icon(Icons.check, size: 14, color: Colors.white)
                                      : null,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                    title: const Text('Dark preview', style: TextStyle(fontSize: 12.5)),
                    subtitle: const Text('Matches device canvas brightness', style: TextStyle(fontSize: 10.5, color: Bench.muted)),
                    value: c.dark,
                    onChanged: (v) => s.setTheme(dark: v),
                  ),
                  const Divider(height: 20),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(12, 0, 12, 8),
                    child: Text('TYPOGRAPHY (PROJECT LOCK)', style: TextStyle(fontSize: 10.5, letterSpacing: 0.8, fontWeight: FontWeight.w600, color: Bench.muted)),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Preference', style: TextStyle(fontSize: 11, color: Bench.muted, fontWeight: FontWeight.w500)),
                        const SizedBox(height: 5),
                        DropdownButtonFormField<String>(
                          key: ValueKey('font-pref-${c.fontPreference}'),
                          isDense: true,
                          isExpanded: true,
                          initialValue: c.fontPreference,
                          items: const [
                            DropdownMenuItem(value: 'mixed', child: Text('Mixed (OSS + retail)')),
                            DropdownMenuItem(value: 'oss', child: Text('Open / OSS only')),
                            DropdownMenuItem(value: 'retail', child: Text('Retail (licensed)')),
                          ],
                          onChanged: (v) => v == null ? null : s.setTypography(fontPreference: v),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('UI sans (catalog id)', style: TextStyle(fontSize: 11, color: Bench.muted, fontWeight: FontWeight.w500)),
                        const SizedBox(height: 5),
                        DropdownButtonFormField<String>(
                          key: ValueKey('ui-sans-${c.uiSansFace}-${c.fontPreference}'),
                          isDense: true,
                          isExpanded: true,
                          initialValue: c.uiSansFace,
                          items: [
                            const DropdownMenuItem(value: null, child: Text('— not set —', style: TextStyle(color: Bench.muted))),
                            for (final f in _sansChoices(c.fontPreference))
                              DropdownMenuItem(
                                value: f.id,
                                child: Text('${f.display} (${f.tier})', overflow: TextOverflow.ellipsis),
                              ),
                          ],
                          onChanged: (v) => s.setTypography(uiSansFace: v ?? ''),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Code mono (catalog id)', style: TextStyle(fontSize: 11, color: Bench.muted, fontWeight: FontWeight.w500)),
                        const SizedBox(height: 5),
                        DropdownButtonFormField<String>(
                          key: ValueKey('ui-mono-${c.uiMonoFace}'),
                          isDense: true,
                          isExpanded: true,
                          initialValue: c.uiMonoFace,
                          items: [
                            const DropdownMenuItem(value: null, child: Text('— not set —', style: TextStyle(color: Bench.muted))),
                            for (final f in _catalog.faces.where((f) => f.isOss && (f.recommendTags.contains('oss_code_mono') || f.id.contains('mono'))))
                              DropdownMenuItem(value: f.id, child: Text(f.display, overflow: TextOverflow.ellipsis)),
                          ],
                          onChanged: (v) => s.setTypography(uiMonoFace: v ?? ''),
                        ),
                      ],
                    ),
                  ),
                  if (c.uiSansFace != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                      child: Text(
                        _catalog.byId(c.uiSansFace!)?.fontsourceNpm != null
                            ? 'Web pin: ${_catalog.byId(c.uiSansFace!)!.fontsourceNpm}'
                            : _catalog.byId(c.uiSansFace!)?.foundryUrl ?? '',
                        style: const TextStyle(fontSize: 10.5, color: Bench.muted),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Bench.panelAlt.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Bench.borderSubtle),
                      ),
                      child: const Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.info_outline, size: 14, color: Bench.muted),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Stored in visual_app_editor.kdl (typography). Mirror in .devcentr/fonts.kdl for DevCentr. Does not alter app ThemeData or install npm packages yet.',
                              style: TextStyle(fontSize: 10.5, color: Bench.muted, height: 1.4),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
      ),
    ]);
  }
}

// -------------------------------------------------------------- toolkits

class ToolkitsPanel extends StatelessWidget {
  const ToolkitsPanel(this.s, {super.key});
  final EditorState s;
  @override
  Widget build(BuildContext context) {
    return Column(children: [
      PanelHeader('Toolkits', actions: [
        TextButton.icon(
          onPressed: (s.project == null || s.isRunningPubGet) ? null : s.pubGet,
          icon: s.isRunningPubGet
              ? const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.8))
              : const Icon(Icons.download_outlined, size: 15),
          label: Text(s.isRunningPubGet ? 'Running…' : 'pub get'),
        ),
      ]),
      Expanded(
        child: ListView(
          children: [
            for (final m in s.toolkits)
              CheckboxListTile(
                dense: true,
                value: m.loaded,
                onChanged: s.loadingToolkits.contains(m.id) ? null : (v) => s.toggleToolkit(m.id, v ?? false),
                secondary: s.loadingToolkits.contains(m.id)
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : null,
                title: Text(m.name, style: const TextStyle(fontSize: 12.5)),
                subtitle: Text(
                  s.loadingToolkits.contains(m.id)
                      ? 'Scanning constructors…'
                      : m.loaded
                          ? '${m.count} constructors · ${m.importUri}'
                          : 'package:${m.package}',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 10.5, color: Bench.muted),
                ),
              ),
            const Divider(),
            const Padding(
              padding: EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Text('SERVICE LOG', style: TextStyle(fontSize: 10.5, letterSpacing: 0.8, fontWeight: FontWeight.w600, color: Bench.muted)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 2, 12, 16),
              child: s.log.isEmpty
                  ? const Text('No toolkit events yet.', style: TextStyle(fontSize: 11, color: Bench.muted))
                  : SelectableText(
                      s.log.reversed.take(12).join('\n'),
                      style: const TextStyle(
                        fontSize: 11,
                        color: Bench.muted,
                        fontFamily: Bench.monoFamily,
                        fontFamilyFallback: Bench.monoFallback,
                        height: 1.4,
                      ),
                    ),
            ),
          ],
        ),
      ),
    ]);
  }
}
