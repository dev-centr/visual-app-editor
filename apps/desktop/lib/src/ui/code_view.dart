import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'editor_state.dart';
import 'skeleton.dart';
import 'theme.dart';

/// Lightweight Dart syntax highlighter styled in the Bench dark slate-cobalt palette.
class _DartCodeController extends TextEditingController {
  static final _tokenRe = RegExp(
    r'(///[^\n]*|//[^\n]*|/\*[\s\S]*?\*/|'
    r"'(?:\\.|[^'\\])*'|"
    r'"(?:\\.|[^"\\])*"|'
    r'@[A-Za-z_]\w*|'
    r'\b(?:import|export|library|part|class|extends|implements|with|mixin|enum|final|const|var|late|static|void|return|if|else|for|in|while|switch|case|default|break|continue|new|true|false|null|this|super|required|override|async|await|try|catch|throw|dynamic|bool|int|double|num|String)\b|'
    r'\b[A-Z][A-Za-z0-9_]*\b|'
    r'\b\d+(?:\.\d+)?\b)',
  );

  static const _keywordSet = <String>{
    'import', 'export', 'library', 'part', 'class', 'extends', 'implements',
    'with', 'mixin', 'enum', 'final', 'const', 'var', 'late', 'static', 'void',
    'return', 'if', 'else', 'for', 'in', 'while', 'switch', 'case', 'default',
    'break', 'continue', 'new', 'true', 'false', 'null', 'this', 'super',
    'required', 'override', 'async', 'await', 'try', 'catch', 'throw',
  };

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    final base = style ?? const TextStyle(color: Bench.text);
    final src = text;
    if (src.isEmpty) return TextSpan(style: base, text: src);

    final spans = <TextSpan>[];
    var pos = 0;
    for (final m in _tokenRe.allMatches(src)) {
      if (m.start > pos) {
        spans.add(TextSpan(text: src.substring(pos, m.start)));
      }
      final tok = m.group(0)!;
      Color color = Bench.text;
      FontStyle? fontStyle;
      if (tok.startsWith('///')) {
        color = const Color(0xFF798996);
        fontStyle = FontStyle.italic;
      } else if (tok.startsWith('//') || tok.startsWith('/*')) {
        color = const Color(0xFF6B7985);
      } else if (tok.startsWith("'") || tok.startsWith('"')) {
        color = const Color(0xFF8FD18E);
      } else if (tok.startsWith('@')) {
        color = const Color(0xFFE3B341);
      } else if (_keywordSet.contains(tok)) {
        color = const Color(0xFF7AA2FF);
      } else if (tok.codeUnitAt(0) >= 48 && tok.codeUnitAt(0) <= 57) {
        color = const Color(0xFFE5C07B);
      } else {
        color = const Color(0xFF7CC4FF);
      }
      spans.add(TextSpan(text: tok, style: TextStyle(color: color, fontStyle: fontStyle)));
      pos = m.end;
    }
    if (pos < src.length) {
      spans.add(TextSpan(text: src.substring(pos)));
    }
    return TextSpan(style: base, children: spans);
  }
}

/// Source of the current file. Editable without soft-wrap so each logical line
/// aligns 1:1 with the synchronized line-number gutter.
class CodeView extends StatefulWidget {
  const CodeView(this.s, {super.key});
  final EditorState s;
  @override
  State<CodeView> createState() => _CodeViewState();
}

class _CodeViewState extends State<CodeView> {
  final _controller = _DartCodeController();
  final _editorScroll = ScrollController();
  final _hScroll = ScrollController();
  final _gutterScroll = ScrollController();
  String? _syncedSource;
  String? _syncedFile;
  bool _hasLocalEdits = false;
  bool _syncingScroll = false;
  bool _isSyncingController = false;

  @override
  void initState() {
    super.initState();
    _syncFromState();
    _controller.addListener(_onTextChanged);
    _editorScroll.addListener(() {
      if (_syncingScroll || !_gutterScroll.hasClients) return;
      _syncingScroll = true;
      _gutterScroll.jumpTo(_editorScroll.offset.clamp(0.0, _gutterScroll.position.maxScrollExtent));
      _syncingScroll = false;
    });
  }

  void _syncFromState() {
    final src = widget.s.source;
    final file = widget.s.file;
    if (_syncedSource != src || _syncedFile != file) {
      _syncedSource = src;
      _syncedFile = file;
      _isSyncingController = true;
      _controller.value = TextEditingValue(
        text: src,
        selection: const TextSelection.collapsed(offset: 0),
      );
      _isSyncingController = false;
      _hasLocalEdits = false;
    }
  }

  void _onTextChanged() {
    if (_isSyncingController) return;
    final dirty = _controller.text != (_syncedSource ?? '');
    if (dirty != _hasLocalEdits) {
      setState(() => _hasLocalEdits = dirty);
    } else {
      setState(() {});
    }
  }

  Future<void> _apply() async {
    if (!_hasLocalEdits) return;
    final ok = await widget.s.replaceCode(_controller.text);
    if (ok && mounted) {
      setState(() {
        _syncedSource = widget.s.source;
        _hasLocalEdits = false;
      });
    }
  }

  void _revert() {
    _isSyncingController = true;
    _controller.value = TextEditingValue(
      text: _syncedSource ?? '',
      selection: const TextSelection.collapsed(offset: 0),
    );
    _isSyncingController = false;
    setState(() => _hasLocalEdits = false);
  }

  @override
  void dispose() {
    _controller.removeListener(_onTextChanged);
    _controller.dispose();
    _editorScroll.dispose();
    _hScroll.dispose();
    _gutterScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isLoading = widget.s.isOpeningProject || widget.s.isSwitchingPage;
    if (!isLoading) _syncFromState();

    final text = _controller.text;
    final rawLines = text.isEmpty ? const [''] : text.split('\n');
    final lineCount = rawLines.length;
    var maxLineLen = 0;
    for (final line in rawLines) {
      if (line.length > maxLineLen) maxLineLen = line.length;
    }
    final gutterText = [for (var i = 1; i <= lineCount; i++) '$i'].join('\n');

    final filePath = widget.s.file;
    final fileName = filePath == null ? 'No file' : p.basename(filePath);

    const codeStyle = TextStyle(
      fontFamily: Bench.monoFamily,
      fontFamilyFallback: Bench.monoFallback,
      fontSize: 12.5,
      height: 1.48,
      color: Bench.text,
    );

    return Container(
      color: Bench.canvas,
      child: Column(children: [
        Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: const BoxDecoration(
            color: Bench.panel,
            border: Border(bottom: BorderSide(color: Bench.border)),
          ),
          child: Row(children: [
            const Icon(Icons.description_outlined, size: 14, color: Bench.muted),
            const SizedBox(width: 6),
            Flexible(
              child: Tooltip(
                message: filePath ?? '',
                child: Text(
                  fileName,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: Bench.text, fontWeight: FontWeight.w600),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text('$lineCount lines', style: const TextStyle(fontSize: 11, color: Bench.muted)),
            if (_hasLocalEdits) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: Bench.warning.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Bench.warning.withValues(alpha: 0.45)),
                ),
                child: const Text('Modified', style: TextStyle(fontSize: 10.5, color: Bench.warning, fontWeight: FontWeight.w600)),
              ),
            ],
            const Spacer(),
            TextButton.icon(
              onPressed: _hasLocalEdits ? _revert : null,
              icon: const Icon(Icons.undo, size: 15),
              label: const Text('Revert'),
            ),
            const SizedBox(width: 4),
            FilledButton.tonalIcon(
              onPressed: _hasLocalEdits ? _apply : null,
              icon: const Icon(Icons.check, size: 15),
              label: const Text('Apply'),
            ),
          ]),
        ),
        Expanded(
          child: isLoading
              ? const CodeSkeleton()
              : CallbackShortcuts(
                  bindings: {
                    const SingleActivator(LogicalKeyboardKey.enter, control: true): _apply,
                  },
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final gutterW = math.max(44.0, '$lineCount'.length * 8.5 + 22);
                      final minCodeW = math.max(120.0, constraints.maxWidth - gutterW);
                      final contentW = math.max(minCodeW, maxLineLen * 7.6 + 64);

                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Line-number gutter synchronized strictly 1:1 with non-wrapping lines.
                          Container(
                            width: gutterW,
                            decoration: const BoxDecoration(
                              color: Bench.rail,
                              border: Border(right: BorderSide(color: Bench.borderSubtle)),
                            ),
                            child: SingleChildScrollView(
                              controller: _gutterScroll,
                              physics: const NeverScrollableScrollPhysics(),
                              padding: const EdgeInsets.fromLTRB(6, 14, 10, 28),
                              child: Text(
                                gutterText,
                                textAlign: TextAlign.right,
                                style: codeStyle.copyWith(color: Bench.muted.withValues(alpha: 0.62)),
                              ),
                            ),
                          ),
                          Expanded(
                            child: Stack(
                              children: [
                                Scrollbar(
                                  controller: _hScroll,
                                  thumbVisibility: contentW > minCodeW,
                                  child: SingleChildScrollView(
                                    controller: _hScroll,
                                    scrollDirection: Axis.horizontal,
                                    child: SizedBox(
                                      width: contentW,
                                      child: SingleChildScrollView(
                                        controller: _editorScroll,
                                        child: ConstrainedBox(
                                          constraints: BoxConstraints(minHeight: constraints.maxHeight),
                                          child: TextField(
                                            controller: _controller,
                                            maxLines: null,
                                            style: codeStyle,
                                            decoration: const InputDecoration(
                                              filled: true,
                                              fillColor: Bench.canvas,
                                              border: InputBorder.none,
                                              enabledBorder: InputBorder.none,
                                              focusedBorder: InputBorder.none,
                                              contentPadding: EdgeInsets.fromLTRB(14, 14, 24, 28),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                // Subtle right-edge fade hinting horizontal scroll in Split view.
                                if (contentW > minCodeW)
                                  Positioned(
                                    top: 0,
                                    bottom: 0,
                                    right: 0,
                                    width: 18,
                                    child: IgnorePointer(
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            begin: Alignment.centerLeft,
                                            end: Alignment.centerRight,
                                            colors: [
                                              Bench.canvas.withValues(alpha: 0),
                                              Bench.canvas.withValues(alpha: 0.85),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
        ),
      ]),
    );
  }
}
