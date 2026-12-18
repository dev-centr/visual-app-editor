/// KDL 2 (KDL Document Language) reader/writer used for Visual App Editor
/// configuration files (`*.kdl`) and legacy `*.sdl` project configs.
library;

class KdlNode {
  KdlNode(this.name, {List<Object?>? values, Map<String, Object?>? attributes, List<KdlNode>? children})
      : values = values ?? [],
        attributes = attributes ?? {},
        children = children ?? [];

  final String name;
  final List<Object?> values;
  final Map<String, Object?> attributes;
  final List<KdlNode> children;

  Object? get value => values.isEmpty ? null : values.first;
  String? get stringValue => value is String ? value as String : value?.toString();

  KdlNode? child(String name) {
    for (final c in children) {
      if (c.name == name) return c;
    }
    return null;
  }

  Iterable<KdlNode> all(String name) => children.where((c) => c.name == name);

  /// Value of the first child node named [name].
  Object? childValue(String name) => child(name)?.value;

  /// All values of every child node named [name], flattened.
  List<String> childStrings(String name) =>
      [for (final c in all(name)) for (final v in c.values) '$v'];
}

class KdlParseException implements Exception {
  KdlParseException(this.message, this.line);
  final String message;
  final int line;
  @override
  String toString() => 'KdlParseException(line $line): $message';
}

/// Parses a KDL 2 document into a synthetic root node whose children are the
/// top-level nodes.
KdlNode parseKdl(String source) => _KdlParser(source).parseDocument();

class _KdlParser {
  _KdlParser(this.s);
  final String s;
  int i = 0;
  int line = 1;

  KdlNode parseDocument() {
    final root = KdlNode('');
    _parseBody(root, topLevel: true);
    return root;
  }

  void _parseBody(KdlNode parent, {required bool topLevel}) {
    while (true) {
      _skipWsAndNewlines();
      if (i >= s.length) {
        if (!topLevel) throw KdlParseException('Missing }', line);
        return;
      }
      if (s[i] == '}') {
        if (topLevel) throw KdlParseException('Unexpected }', line);
        i++;
        return;
      }
      final node = _parseNode();
      if (node != null) parent.children.add(node);
    }
  }

  KdlNode? _parseNode() {
    var slashdashed = false;
    if (s.startsWith('/-', i)) {
      slashdashed = true;
      i += 2;
      _skipWsAndNewlines();
    }
    _skipTypeAnnotation();
    final name = _parseNodeName();
    final node = KdlNode(name);
    while (true) {
      _skipInlineWs();
      if (i >= s.length) break;
      final c = s[i];
      if (c == '\n' || c == ';') {
        i++;
        if (c == '\n') line++;
        break;
      }
      if (c == '}') break;
      if (c == '{') {
        i++;
        _parseBody(node, topLevel: false);
        break;
      }
      if (c == '\\') {
        final next = _tryConsumeLineContinuation();
        if (next) continue;
      }
      if (s.startsWith('/-', i)) {
        i += 2;
        _skipInlineWs();
        if (i < s.length && s[i] == '{') {
          i++;
          final dummy = KdlNode('');
          _parseBody(dummy, topLevel: false);
          continue;
        }
        _parseEntryOrSkip(null);
        continue;
      }
      _parseEntryOrSkip(node);
    }
    return slashdashed ? null : node;
  }

  void _parseEntryOrSkip(KdlNode? node) {
    _skipTypeAnnotation();
    if (i >= s.length) throw KdlParseException('Unexpected end of input', line);
    if (s[i] == '"' || s[i] == '#') {
      final atom = _parseAtom();
      _skipInlineWs();
      if (i < s.length && s[i] == '=' && atom is String) {
        i++;
        _skipInlineWs();
        final v = _parseAtom();
        if (node != null) node.attributes[atom] = v;
        return;
      }
      if (node != null) node.values.add(atom);
      return;
    }
    final start = i;
    while (i < s.length && _isIdentPart(s[i])) {
      i++;
    }
    if (i == start) throw KdlParseException('Expected value at "${s[i]}"', line);
    final word = s.substring(start, i);
    _skipInlineWs();
    if (i < s.length && s[i] == '=') {
      i++;
      _skipInlineWs();
      final v = _parseAtom();
      if (node != null) node.attributes[word] = v;
      return;
    }
    if (node != null) node.values.add(_interpretBareWord(word));
  }

  String _parseNodeName() {
    if (i >= s.length) throw KdlParseException('Expected node name', line);
    if (s[i] == '"') return _parseString();
    if (s[i] == '#') {
      final raw = _tryParseRawString();
      if (raw != null) return raw;
    }
    final start = i;
    while (i < s.length && _isIdentPart(s[i])) {
      i++;
    }
    if (i == start) throw KdlParseException('Expected node name at "${s[i]}"', line);
    return s.substring(start, i);
  }

  void _skipTypeAnnotation() {
    if (i < s.length && s[i] == '(') {
      final close = s.indexOf(')', i + 1);
      if (close < 0) throw KdlParseException('Unterminated type annotation', line);
      line += '\n'.allMatches(s.substring(i, close + 1)).length;
      i = close + 1;
      _skipInlineWs();
    }
  }

  Object? _parseAtom() {
    _skipTypeAnnotation();
    if (i >= s.length) throw KdlParseException('Expected value', line);
    final c = s[i];
    if (c == '"') return _parseString();
    if (c == '#') {
      final raw = _tryParseRawString();
      if (raw != null) return raw;
      final start = i + 1;
      var j = start;
      while (j < s.length && _isIdentPart(s[j])) {
        j++;
      }
      final kw = s.substring(start, j);
      i = j;
      return switch (kw) {
        'true' => true,
        'false' => false,
        'null' => null,
        _ => throw KdlParseException('Unknown KDL keyword #$kw', line),
      };
    }
    final start = i;
    while (i < s.length && _isIdentPart(s[i])) {
      i++;
    }
    if (i == start) throw KdlParseException('Expected value at "${s[i]}"', line);
    return _interpretBareWord(s.substring(start, i));
  }

  Object? _interpretBareWord(String word) {
    switch (word) {
      case 'true':
      case 'on':
        return true;
      case 'false':
      case 'off':
        return false;
      case 'null':
        return null;
    }
    if (RegExp(r'^[+-]?[0-9][0-9_]*(\.[0-9_]+)?([eE][+-]?[0-9_]+)?$').hasMatch(word)) {
      final n = num.tryParse(word.replaceAll('_', ''));
      if (n != null) return n;
    }
    return word;
  }

  String? _tryParseRawString() {
    var hashes = 0;
    var j = i;
    while (j < s.length && s[j] == '#') {
      hashes++;
      j++;
    }
    if (j >= s.length || s[j] != '"') return null;
    final closing = '"${'#' * hashes}';
    j++;
    final end = s.indexOf(closing, j);
    if (end < 0) throw KdlParseException('Unterminated raw string', line);
    final v = s.substring(j, end);
    line += '\n'.allMatches(v).length;
    i = end + closing.length;
    return v;
  }

  String _parseString() {
    if (s.startsWith('"""', i)) {
      i += 3;
      if (i < s.length && s[i] == '\r' && i + 1 < s.length && s[i + 1] == '\n') {
        i += 2;
        line++;
      } else if (i < s.length && s[i] == '\n') {
        i++;
        line++;
      }
      final start = i;
      while (i < s.length && !s.startsWith('"""', i)) {
        if (s[i] == '\\' && i + 1 < s.length) {
          if (s[i + 1] == '\n') line++;
          i += 2;
        } else {
          if (s[i] == '\n') line++;
          i++;
        }
      }
      if (!s.startsWith('"""', i)) throw KdlParseException('Unterminated multiline string', line);
      final raw = s.substring(start, i).replaceAll('\r\n', '\n');
      i += 3;
      final lines = raw.split('\n');
      final last = lines.last;
      final indent = RegExp(r'^[ \t]*$').hasMatch(last) ? last : '';
      final body = indent.isEmpty ? lines : lines.sublist(0, lines.length - 1);
      return body.map((l) => indent.isNotEmpty && l.startsWith(indent) ? l.substring(indent.length) : l).join('\n').trim();
    }
    i++;
    final b = StringBuffer();
    while (i < s.length && s[i] != '"') {
      if (s[i] == '\\' && i + 1 < s.length) {
        i++;
        final e = s[i];
        b.write(switch (e) { 'n' => '\n', 't' => '\t', 'r' => '\r', _ => e });
      } else {
        if (s[i] == '\n') line++;
        b.write(s[i]);
      }
      i++;
    }
    if (i >= s.length) throw KdlParseException('Unterminated string', line);
    i++;
    return b.toString();
  }

  bool _tryConsumeLineContinuation() {
    var j = i + 1;
    while (j < s.length && (s[j] == ' ' || s[j] == '\t' || s[j] == '\r')) {
      j++;
    }
    if (s.startsWith('//', j)) {
      while (j < s.length && s[j] != '\n') {
        j++;
      }
    }
    if (j < s.length && s[j] == '\n') {
      i = j + 1;
      line++;
      return true;
    }
    return false;
  }

  void _skipInlineWs() {
    while (i < s.length) {
      final c = s[i];
      if (c == ' ' || c == '\t' || c == '\r') {
        i++;
      } else if (_startsComment()) {
        _skipComment(stopAtNewline: true);
      } else {
        return;
      }
    }
  }

  void _skipWsAndNewlines() {
    while (i < s.length) {
      final c = s[i];
      if (c == ' ' || c == '\t' || c == '\r' || c == ';') {
        i++;
      } else if (c == '\n') {
        line++;
        i++;
      } else if (_startsComment()) {
        _skipComment(stopAtNewline: false);
      } else {
        return;
      }
    }
  }

  bool _startsComment() => s.startsWith('//', i) || s.startsWith('/*', i);

  void _skipComment({required bool stopAtNewline}) {
    if (s.startsWith('/*', i)) {
      var depth = 1;
      i += 2;
      while (i < s.length && depth > 0) {
        if (s.startsWith('/*', i)) {
          depth++;
          i += 2;
        } else if (s.startsWith('*/', i)) {
          depth--;
          i += 2;
        } else {
          if (s[i] == '\n') line++;
          i++;
        }
      }
      return;
    }
    while (i < s.length && s[i] != '\n') {
      i++;
    }
  }

  static bool _isIdentPart(String c) => !' \t\r\n;{}()[]/\\"#='.contains(c);
}

/// Serialises nodes back to KDL 2 text.
String writeKdl(Iterable<KdlNode> nodes, {int indent = 0}) {
  final b = StringBuffer();
  final pad = '    ' * indent;
  for (final n in nodes) {
    b.write(pad);
    b.write(_identOrQuoted(n.name));
    for (final v in n.values) {
      b.write(' ${_lit(v)}');
    }
    n.attributes.forEach((k, v) => b.write(' ${_identOrQuoted(k)}=${_lit(v)}'));
    if (n.children.isNotEmpty) {
      b.writeln(' {');
      b.write(writeKdl(n.children, indent: indent + 1));
      b.writeln('$pad}');
    } else {
      b.writeln();
    }
  }
  return b.toString();
}

String _identOrQuoted(String s) {
  if (s.isNotEmpty &&
      RegExp(r'^[A-Za-z_][A-Za-z0-9_\-.:]*$').hasMatch(s) &&
      s != 'true' &&
      s != 'false' &&
      s != 'null') {
    return s;
  }
  return _lit(s);
}

String _lit(Object? v) {
  if (v == null) return '#null';
  if (v is bool) return v ? '#true' : '#false';
  if (v is String) return '"${v.replaceAll('\\', r'\\').replaceAll('"', r'\"').replaceAll('\n', r'\n')}"';
  return '$v';
}
