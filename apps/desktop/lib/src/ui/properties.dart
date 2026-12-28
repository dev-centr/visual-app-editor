import 'package:flutter/material.dart';
import 'package:vae_core/vae_core.dart';

import 'editor_state.dart';
import 'panels.dart';
import 'skeleton.dart';
import 'theme.dart';

/// Right-hand panel: ancestor breadcrumb, property filter, grouped constructor
/// parameters (Set / Common / More & Callbacks), and smart editors.
class PropertiesPanel extends StatefulWidget {
  const PropertiesPanel(this.s, {super.key});
  final EditorState s;

  @override
  State<PropertiesPanel> createState() => _PropertiesPanelState();
}

class _PropertiesPanelState extends State<PropertiesPanel> {
  final _filterCtrl = TextEditingController();
  String _filter = '';
  bool _moreExpanded = false;

  static const _commonNames = <String>{
    'style', 'textAlign', 'maxLines', 'overflow', 'softWrap',
    'color', 'backgroundColor', 'foregroundColor', 'surfaceTintColor',
    'padding', 'margin', 'width', 'height', 'constraints', 'alignment',
    'mainAxisAlignment', 'crossAxisAlignment', 'mainAxisSize', 'spacing', 'runSpacing',
    'direction', 'fit', 'flex', 'elevation', 'shadowColor', 'borderRadius',
    'decoration', 'shape', 'clipBehavior', 'centerTitle', 'leadingWidth',
    'title', 'subtitle', 'value', 'size', 'radius', 'icon', 'label',
    'opacity', 'thickness', 'indent', 'endIndent', 'obscureText', 'hintText',
    'labelText', 'border', 'shrinkWrap', 'scrollDirection', 'primary',
    'resizeToAvoidBottomInset', 'extendBody', 'extendBodyBehindAppBar',
    'floatingActionButtonLocation', 'tooltip', 'isDense', 'enabled', 'selected',
  };

  @override
  void dispose() {
    _filterCtrl.dispose();
    super.dispose();
  }

  List<TreeNode> _ancestors(TreeNode root, TreeNode target) {
    final chain = <TreeNode>[target];
    TreeNode? cur = root.parentOf(target);
    while (cur != null) {
      chain.add(cur);
      cur = root.parentOf(cur);
    }
    return chain.reversed.toList();
  }

  WidgetSpec? _ctor(EditorState s, WidgetSpec? spec, TreeNode n) {
    if (spec == null) return null;
    final parts = n.type.split('.');
    final ctor = parts.length > 1 ? parts[1] : null;
    for (final w in s.palette) {
      if (w.className == spec.className && w.constructorName == ctor) return w;
    }
    return spec;
  }

  static const _fallbackParamTypes = <String, String>{
    'mainAxisAlignment': 'MainAxisAlignment',
    'crossAxisAlignment': 'CrossAxisAlignment',
    'mainAxisSize': 'MainAxisSize',
    'verticalDirection': 'VerticalDirection',
    'textDirection': 'TextDirection',
    'textBaseline': 'TextBaseline',
    'clipBehavior': 'Clip',
    'spacing': 'double',
    'runSpacing': 'double',
    'textAlign': 'TextAlign',
    'overflow': 'TextOverflow',
    'fit': 'BoxFit',
    'alignment': 'AlignmentGeometry?',
    'padding': 'EdgeInsetsGeometry?',
    'margin': 'EdgeInsetsGeometry?',
    'color': 'Color?',
    'backgroundColor': 'Color?',
    'foregroundColor': 'Color?',
    'width': 'double?',
    'height': 'double?',
    'elevation': 'double?',
    'flex': 'int',
  };

  static const _fallbackDefaultValues = <String, String>{
    'spacing': '0.0',
    'runSpacing': '0.0',
    'flex': '1',
    'opacity': '1.0',
  };

  static const _childSlotNames = <String>{'child', 'children'};

  bool _isCallbackType(String type) {
    final t = type.toLowerCase();
    return t.contains('callback') || t.contains('function') || t.startsWith('valuechanged');
  }

  String _resolvedType(String name, String rawType) {
    if (rawType.isNotEmpty && rawType != 'dynamic') return rawType;
    return _fallbackParamTypes[name] ?? rawType;
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final isLoading = s.isOpeningProject || s.isSwitchingPage;
    if (isLoading) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PanelHeader('Properties'),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
            child: TextField(
              enabled: false,
              style: const TextStyle(fontSize: 12),
              decoration: const InputDecoration(
                hintText: 'Filter properties…',
                prefixIcon: Icon(Icons.search, size: 16, color: Bench.muted),
              ),
            ),
          ),
          const Divider(height: 1),
          const Expanded(child: PropertiesSkeleton()),
        ],
      );
    }

    final n = s.selected;
    final root = s.page?.root;
    if (n == null) {
      return const Column(
        children: [
          PanelHeader('Properties'),
          Expanded(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.tune_outlined, size: 28, color: Bench.muted),
                  SizedBox(height: 8),
                  Text('Select a widget', style: TextStyle(color: Bench.muted, fontSize: 12.5)),
                ],
              ),
            ),
          ),
        ],
      );
    }

    final spec = s.findSpec(n.className);
    final ctorSpec = _ctor(s, spec, n);
    final known = <String>{};
    final setRows = <_PropEntry>[];
    final commonRows = <_PropEntry>[];
    final moreRows = <_PropEntry>[];
    final q = _filter.trim().toLowerCase();

    bool matches(String name, String type) =>
        q.isEmpty || name.toLowerCase().contains(q) || type.toLowerCase().contains(q);

    // Positional arguments first.
    final positionalParams = ctorSpec?.params.where((p) => !p.isNamed).toList() ?? const <WidgetParam>[];
    for (var i = 0; i < n.positional.length || i < positionalParams.length; i++) {
      final param = i < positionalParams.length ? positionalParams[i] : null;
      final name = param?.name ?? 'arg $i';
      final type = param?.type ?? '';
      final cur = i < n.positional.length ? n.positional[i].source : '';
      if (!matches(name, type)) continue;
      final entry = _PropEntry(
        key: ValueKey('${n.path.join('.')}#$i#$cur'),
        name: name,
        type: type,
        value: cur,
        isRequired: true,
        isPositional: true,
        onSubmit: (v) => s.setPositional(i, v),
      );
      if (cur.isNotEmpty) {
        setRows.add(entry);
      } else {
        commonRows.add(entry);
      }
    }

    final named = ctorSpec?.params.where((p) => p.isNamed).toList() ?? const <WidgetParam>[];
    for (final param in named) {
      known.add(param.name);
      if (param.takesWidget || param.isChildren || _childSlotNames.contains(param.name)) continue;
      final effectiveType = _resolvedType(param.name, param.type);
      final arg = n.arg(param.name);
      final cur = arg?.source ?? '';
      if (!matches(param.name, effectiveType)) continue;
      final entry = _PropEntry(
        key: ValueKey('${n.path.join('.')}/${param.name}/${arg?.source}'),
        name: param.name,
        type: effectiveType,
        value: cur,
        hint: param.defaultValue ?? _fallbackDefaultValues[param.name],
        isRequired: param.isRequired,
        onSubmit: (v) => s.setArgument(param.name, v),
      );
      if (cur.isNotEmpty) {
        setRows.add(entry);
      } else if (param.isRequired || (_commonNames.contains(param.name) && !_isCallbackType(effectiveType))) {
        commonRows.add(entry);
      } else {
        moreRows.add(entry);
      }
    }

    // Source arguments not present in the discovered constructor.
    for (final arg in n.args.where((a) =>
        a.name != null &&
        !known.contains(a.name) &&
        !_childSlotNames.contains(a.name) &&
        n.children.every((c) => c.slot != a.name))) {
      final effectiveType = _resolvedType(arg.name!, 'source');
      if (!matches(arg.name!, effectiveType)) continue;
      setRows.add(_PropEntry(
        key: ValueKey('${n.path.join('.')}/${arg.name}/${arg.source}'),
        name: arg.name!,
        type: effectiveType,
        value: arg.source,
        onSubmit: (v) => s.setArgument(arg.name!, v),
      ));
    }

    final slots = [
      for (final p in named)
        if (p.takesWidget || p.isChildren || _childSlotNames.contains(p.name)) p.name,
    ];
    final ancestors = root == null ? [n] : _ancestors(root, n);
    final showMoreExpanded = _moreExpanded || q.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PanelHeader('Properties'),
        // Ancestor breadcrumb.
        Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: const BoxDecoration(
            color: Bench.panelAlt,
            border: Border(bottom: BorderSide(color: Bench.borderSubtle)),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < ancestors.length; i++) ...[
                  if (i > 0)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 3),
                      child: Icon(Icons.chevron_right, size: 13, color: Bench.muted),
                    ),
                  InkWell(
                    borderRadius: BorderRadius.circular(4),
                    onTap: i == ancestors.length - 1 ? null : () => s.select(ancestors[i]),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                      child: Text(
                        ancestors[i].className,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: i == ancestors.length - 1 ? FontWeight.w600 : FontWeight.normal,
                          color: i == ancestors.length - 1 ? Bench.accent : Bench.muted,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        // Selected widget title + toolkit doc summary.
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  n.type,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
              ),
              if (spec != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Bench.panelAlt,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: Bench.border),
                  ),
                  child: Text(spec.toolkitId, style: const TextStyle(fontSize: 10, color: Bench.muted)),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            spec == null
                ? 'Not in a loaded toolkit; showing source arguments only.'
                : (spec.doc?.isNotEmpty == true ? spec.doc! : 'No documentation summary available.'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11, color: Bench.muted),
          ),
        ),
        if (slots.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
            child: Tooltip(
              message: slots.join(', '),
              child: Text(
                'Slots: ${slots.join(', ')}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 10.5, color: Bench.muted),
              ),
            ),
          ),
        // Search filter input.
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
          child: TextField(
            controller: _filterCtrl,
            style: const TextStyle(fontSize: 12),
            decoration: InputDecoration(
              hintText: 'Filter properties…',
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
        const Divider(height: 1),
        Expanded(
          child: (setRows.isEmpty && commonRows.isEmpty && moreRows.isEmpty)
              ? const Center(
                  child: Text('No matching properties', style: TextStyle(fontSize: 12, color: Bench.muted)),
                )
              : ListView(
                  padding: const EdgeInsets.only(bottom: 24),
                  children: [
                    if (setRows.isNotEmpty) ...[
                      _SectionLabel('Set in source', count: setRows.length, accent: true),
                      for (final e in setRows) _PropRow(entry: e),
                    ],
                    if (commonRows.isNotEmpty) ...[
                      _SectionLabel('Common', count: commonRows.length),
                      for (final e in commonRows) _PropRow(entry: e),
                    ],
                    if (moreRows.isNotEmpty) ...[
                      Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: () => setState(() => _moreExpanded = !_moreExpanded),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(10, 12, 12, 8),
                            child: Row(
                              children: [
                                Icon(
                                  showMoreExpanded ? Icons.expand_more : Icons.chevron_right,
                                  size: 16,
                                  color: Bench.muted,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'MORE & CALLBACKS (${moreRows.length})',
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    letterSpacing: 0.8,
                                    fontWeight: FontWeight.w600,
                                    color: Bench.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (showMoreExpanded)
                        for (final e in moreRows) _PropRow(entry: e),
                    ],
                  ],
                ),
        ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label, {required this.count, this.accent = false});
  final String label;
  final int count;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      child: Row(
        children: [
          if (accent) ...[
            Container(
              width: 6,
              height: 6,
              decoration: const BoxDecoration(color: Bench.accent, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
          ],
          Text(
            '${label.toUpperCase()} ($count)',
            style: TextStyle(
              fontSize: 10.5,
              letterSpacing: 0.8,
              fontWeight: FontWeight.w600,
              color: accent ? Bench.accent : Bench.muted,
            ),
          ),
        ],
      ),
    );
  }
}

class _PropEntry {
  const _PropEntry({
    required this.key,
    required this.name,
    required this.type,
    required this.value,
    required this.onSubmit,
    this.hint,
    this.isRequired = false,
    this.isPositional = false,
  });

  final Key key;
  final String name;
  final String type;
  final String value;
  final String? hint;
  final bool isRequired;
  final bool isPositional;
  final ValueChanged<String> onSubmit;
}

class _PropRow extends StatefulWidget {
  _PropRow({required this.entry}) : super(key: entry.key);
  final _PropEntry entry;

  @override
  State<_PropRow> createState() => _PropRowState();
}

class _PropRowState extends State<_PropRow> {
  late final TextEditingController _c = TextEditingController(text: widget.entry.value);

  static const _swatches = [
    'Colors.red', 'Colors.orange', 'Colors.amber', 'Colors.green', 'Colors.teal',
    'Colors.blue', 'Colors.indigo', 'Colors.purple', 'Colors.grey', 'Colors.black', 'Colors.white',
  ];

  static const _enumOptions = <String, List<String>>{
    'MainAxisAlignment': ['start', 'end', 'center', 'spaceBetween', 'spaceAround', 'spaceEvenly'],
    'CrossAxisAlignment': ['start', 'end', 'center', 'stretch', 'baseline'],
    'MainAxisSize': ['min', 'max'],
    'TextAlign': ['left', 'right', 'center', 'justify', 'start', 'end'],
    'Axis': ['horizontal', 'vertical'],
    'BoxFit': ['fill', 'contain', 'cover', 'fitWidth', 'fitHeight', 'none', 'scaleDown'],
    'FontWeight': ['w300', 'w400', 'w500', 'w600', 'w700', 'bold', 'normal'],
    'TextOverflow': ['clip', 'fade', 'ellipsis', 'visible'],
    'Brightness': ['light', 'dark'],
    'Clip': ['none', 'hardEdge', 'antiAlias', 'antiAliasWithSaveLayer'],
    'WrapAlignment': ['start', 'end', 'center', 'spaceBetween', 'spaceAround', 'spaceEvenly'],
  };

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.entry;
    final cleanType = e.type.replaceAll('?', '').trim();
    final isSet = e.value.isNotEmpty;
    final enumVals = _enumOptions[cleanType];
    final enumChoices = enumVals?.map((v) => '$cleanType.$v').toList();
    final canUseEnumDropdown = enumChoices != null && (e.value.isEmpty || enumChoices.contains(e.value));

    Widget editor;
    if (cleanType == 'bool') {
      editor = Row(
        children: [
          Switch(value: e.value == 'true', onChanged: (v) => e.onSubmit('$v')),
          const SizedBox(width: 6),
          Text(
            e.value.isEmpty ? 'default' : e.value,
            style: TextStyle(fontSize: 11.5, color: e.value.isEmpty ? Bench.muted : Bench.text),
          ),
        ],
      );
    } else if (canUseEnumDropdown) {
      editor = DropdownButtonFormField<String>(
        key: ValueKey('enum-${e.name}-${e.value}'),
        isDense: true,
        isExpanded: true,
        initialValue: e.value.isEmpty ? '' : e.value,
        style: const TextStyle(fontSize: 12, fontFamily: Bench.monoFamily, fontFamilyFallback: Bench.monoFallback, color: Bench.text),
        items: [
          DropdownMenuItem(
            value: '',
            child: Text(
              e.hint == null ? '— default —' : 'default: ${e.hint}',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Bench.muted,
                fontSize: 11.5,
                fontFamily: Bench.uiFamily,
                fontFamilyFallback: Bench.uiFallback,
              ),
            ),
          ),
          for (final choice in enumChoices)
            DropdownMenuItem(
              value: choice,
              child: Text(choice.split('.').last, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) => e.onSubmit(v ?? ''),
      );
    } else {
      editor = TextField(
        controller: _c,
        style: const TextStyle(fontSize: 12, fontFamily: Bench.monoFamily, fontFamilyFallback: Bench.monoFallback),
        decoration: InputDecoration(
          hintText: e.hint == null ? null : 'default: ${e.hint}',
        ),
        onSubmitted: e.onSubmit,
        onTapOutside: (_) {
          if (_c.text != e.value) e.onSubmit(_c.text);
        },
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Tooltip(
                  message: '${e.name} (${e.type})',
                  waitDuration: const Duration(milliseconds: 500),
                  child: Text(
                    e.name,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: isSet ? FontWeight.w600 : FontWeight.w500,
                      color: isSet ? Bench.text : Bench.text.withValues(alpha: 0.88),
                    ),
                  ),
                ),
              ),
              if (e.isRequired)
                const Padding(
                  padding: EdgeInsets.only(right: 4),
                  child: Text('*', style: TextStyle(color: Bench.danger, fontSize: 12)),
                ),
              if (isSet && !e.isPositional)
                Tooltip(
                  message: 'Reset ${e.name} to default',
                  child: Material(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(11),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(11),
                      hoverColor: Bench.text.withValues(alpha: 0.1),
                      onTap: () => e.onSubmit(''),
                      child: const SizedBox(
                        width: 22,
                        height: 22,
                        child: Icon(Icons.close, size: 13, color: Bench.muted),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (e.type.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 1, bottom: 4),
              child: Tooltip(
                message: e.type,
                child: Text(
                  e.type,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 10, color: Bench.muted, fontFamily: Bench.monoFamily, fontFamilyFallback: Bench.monoFallback),
                ),
              ),
            )
          else
            const SizedBox(height: 4),
          editor,
          if (cleanType == 'Color')
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                spacing: 5,
                runSpacing: 5,
                children: [
                  for (final sw in _swatches)
                    Tooltip(
                      message: sw,
                      child: Material(
                        color: _swatch(sw),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4),
                          side: BorderSide(
                            color: e.value == sw ? Colors.white : Bench.border,
                            width: e.value == sw ? 1.8 : 1,
                          ),
                        ),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(4),
                          onTap: () => e.onSubmit(sw),
                          child: const SizedBox(width: 18, height: 18),
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static Color _swatch(String s) => switch (s) {
        'Colors.red' => Colors.red,
        'Colors.orange' => Colors.orange,
        'Colors.amber' => Colors.amber,
        'Colors.green' => Colors.green,
        'Colors.teal' => Colors.teal,
        'Colors.blue' => Colors.blue,
        'Colors.indigo' => Colors.indigo,
        'Colors.purple' => Colors.purple,
        'Colors.grey' => Colors.grey,
        'Colors.black' => Colors.black,
        _ => Colors.white,
      };
}
