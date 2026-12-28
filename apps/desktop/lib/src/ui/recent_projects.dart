import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Result of inspecting a candidate directory for a supported project manifest.
class DetectedProject {
  const DetectedProject({required this.name, required this.kind, required this.exists});

  final String name;
  /// `flutter`, `solid`, `react`, or `unknown`.
  final String kind;
  final bool exists;

  bool get isSupported => exists && kind != 'unknown';

  String get kindLabel => switch (kind) {
        'flutter' => 'Flutter',
        'solid' => 'SolidJS',
        'react' => 'React',
        _ => 'Unknown',
      };
}

/// Inspects [dirPath] for `pubspec.yaml` or `package.json` without mutating disk.
DetectedProject detectProjectKind(String dirPath) {
  final trimmed = dirPath.trim();
  if (trimmed.isEmpty) {
    return const DetectedProject(name: '', kind: 'unknown', exists: false);
  }
  final dir = Directory(trimmed);
  if (!dir.existsSync()) {
    return DetectedProject(name: p.basename(trimmed), kind: 'unknown', exists: false);
  }
  final pubspec = File(p.join(trimmed, 'pubspec.yaml'));
  if (pubspec.existsSync()) {
    var name = p.basename(trimmed);
    try {
      for (final line in pubspec.readAsLinesSync()) {
        if (line.startsWith('name:')) {
          final parsed = line.substring(5).trim();
          if (parsed.isNotEmpty) name = parsed;
          break;
        }
      }
    } catch (_) {}
    return DetectedProject(name: name, kind: 'flutter', exists: true);
  }
  final pkg = File(p.join(trimmed, 'package.json'));
  if (pkg.existsSync()) {
    var name = p.basename(trimmed);
    var kind = 'react';
    try {
      final decoded = jsonDecode(pkg.readAsStringSync());
      if (decoded is Map) {
        if (decoded['name'] is String && (decoded['name'] as String).trim().isNotEmpty) {
          name = (decoded['name'] as String).trim();
        }
        final deps = <String, Object?>{
          if (decoded['dependencies'] is Map) ...(decoded['dependencies'] as Map).cast<String, Object?>(),
          if (decoded['devDependencies'] is Map) ...(decoded['devDependencies'] as Map).cast<String, Object?>(),
        };
        if (deps.containsKey('solid-js') ||
            deps.containsKey('@solidjs/web') ||
            deps.containsKey('@solidjs/start') ||
            deps.containsKey('@solidjs/vite-plugin')) {
          kind = 'solid';
        }
      }
    } catch (_) {}
    return DetectedProject(name: name, kind: kind, exists: true);
  }
  return DetectedProject(name: p.basename(trimmed), kind: 'unknown', exists: true);
}

/// Persisted entry representing a previously opened project folder.
class RecentProjectEntry {
  const RecentProjectEntry({
    required this.path,
    required this.name,
    required this.kind,
    required this.lastOpened,
  });

  final String path;
  final String name;
  final String kind;
  final DateTime lastOpened;

  bool get exists => Directory(path).existsSync();

  String get kindLabel => switch (kind) {
        'flutter' => 'Flutter',
        'solid' => 'SolidJS',
        'react' => 'React',
        _ => 'Project',
      };

  Map<String, Object?> toJson() => {
        'path': path,
        'name': name,
        'kind': kind,
        'lastOpened': lastOpened.toUtc().toIso8601String(),
      };

  static RecentProjectEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final path = raw['path'];
    final name = raw['name'];
    if (path is! String || path.trim().isEmpty) return null;
    final kind = raw['kind'] is String ? raw['kind'] as String : 'flutter';
    final ts = raw['lastOpened'] is String ? DateTime.tryParse(raw['lastOpened'] as String) : null;
    return RecentProjectEntry(
      path: path,
      name: (name is String && name.trim().isNotEmpty) ? name.trim() : p.basename(path),
      kind: kind,
      lastOpened: ts ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }
}

/// Pure `dart:io` JSON persistence store for recently opened projects.
class RecentProjectsStore {
  RecentProjectsStore({File? file, this.maxEntries = 10}) : _file = file ?? defaultFile();

  final File _file;
  final int maxEntries;

  static File defaultFile() {
    if (Platform.isWindows) {
      final localAppData = Platform.environment['LOCALAPPDATA'] ?? Platform.environment['APPDATA'] ?? Directory.systemTemp.path;
      return File(p.join(localAppData, 'DevCentr', 'VisualAppEditor', 'recent_projects.json'));
    }
    if (Platform.isMacOS) {
      final home = Platform.environment['HOME'] ?? Directory.systemTemp.path;
      return File(p.join(home, 'Library', 'Application Support', 'VisualAppEditor', 'recent_projects.json'));
    }
    final xdg = Platform.environment['XDG_CONFIG_HOME'];
    final base = (xdg != null && xdg.isNotEmpty) ? xdg : p.join(Platform.environment['HOME'] ?? Directory.systemTemp.path, '.config');
    return File(p.join(base, 'visual-app-editor', 'recent_projects.json'));
  }

  static String normalizePath(String raw) {
    final normalized = p.normalize(p.absolute(raw));
    return Platform.isWindows ? normalized.toLowerCase() : normalized;
  }

  Future<List<RecentProjectEntry>> load() async {
    try {
      if (!await _file.exists()) return const [];
      final raw = await _file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final entries = <RecentProjectEntry>[];
      final seen = <String>{};
      for (final item in decoded) {
        final entry = RecentProjectEntry.fromJson(item);
        if (entry == null) continue;
        final key = normalizePath(entry.path);
        if (seen.add(key)) entries.add(entry);
      }
      entries.sort((a, b) => b.lastOpened.compareTo(a.lastOpened));
      return entries.take(maxEntries).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> save(List<RecentProjectEntry> entries) async {
    try {
      await _file.parent.create(recursive: true);
      final encoded = const JsonEncoder.withIndent('  ').convert([for (final e in entries.take(maxEntries)) e.toJson()]);
      await _file.writeAsString(encoded);
    } catch (_) {
      // Non-fatal: failing to persist recents must never block opening a project.
    }
  }

  Future<List<RecentProjectEntry>> record(
    List<RecentProjectEntry> current, {
    required String path,
    required String name,
    required String kind,
    DateTime? now,
  }) async {
    final key = normalizePath(path);
    final updated = <RecentProjectEntry>[
      RecentProjectEntry(
        path: p.normalize(path),
        name: name,
        kind: kind,
        lastOpened: (now ?? DateTime.now()).toUtc(),
      ),
      for (final e in current)
        if (normalizePath(e.path) != key) e,
    ].take(maxEntries).toList();
    await save(updated);
    return updated;
  }

  Future<List<RecentProjectEntry>> remove(List<RecentProjectEntry> current, String path) async {
    final key = normalizePath(path);
    final updated = [for (final e in current) if (normalizePath(e.path) != key) e];
    await save(updated);
    return updated;
  }
}

/// Resolves a helpful starting directory for the native OS folder picker.
String? resolveDefaultBrowseDir(String? currentProjectRoot, List<RecentProjectEntry> recents) {
  String? existingParent(String? dirPath) {
    if (dirPath == null || dirPath.isEmpty) return null;
    final parent = p.dirname(dirPath);
    if (parent != dirPath && Directory(parent).existsSync()) return parent;
    return Directory(dirPath).existsSync() ? dirPath : null;
  }

  final fromCurrent = existingParent(currentProjectRoot);
  if (fromCurrent != null) return fromCurrent;

  for (final r in recents) {
    final fromRecent = existingParent(r.path);
    if (fromRecent != null) return fromRecent;
  }

  final codeRoot = Platform.environment['CODE_ROOT'] ?? Platform.environment['code'];
  if (codeRoot != null && codeRoot.isNotEmpty) {
    final gh = p.join(codeRoot, 'github.com');
    if (Directory(gh).existsSync()) return gh;
    if (Directory(codeRoot).existsSync()) return codeRoot;
  }

  if (Platform.isWindows && Directory(r'Z:\code\github.com').existsSync()) {
    return r'Z:\code\github.com';
  }

  final home = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
  if (home != null && home.isNotEmpty) {
    for (final sub in ['Projects', 'projects', 'code', 'Documents']) {
      final candidate = p.join(home, sub);
      if (Directory(candidate).existsSync()) return candidate;
    }
    if (Directory(home).existsSync()) return home;
  }
  return null;
}

/// Formats a compact human-readable relative timestamp for recent project rows.
String formatRelativeTime(DateTime timestamp, {DateTime? now}) {
  final ref = (now ?? DateTime.now()).toUtc();
  final target = timestamp.toUtc();
  if (target.millisecondsSinceEpoch <= 0) return '';
  final diff = ref.difference(target);
  if (diff.isNegative || diff.inMinutes < 1) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  if (diff.inDays == 1) return 'Yesterday';
  if (diff.inDays < 7) return '${diff.inDays}d ago';
  if (diff.inDays < 30) return '${(diff.inDays / 7).floor()}w ago';
  final m = target.month.toString().padLeft(2, '0');
  final d = target.day.toString().padLeft(2, '0');
  return '${target.year}-$m-$d';
}
