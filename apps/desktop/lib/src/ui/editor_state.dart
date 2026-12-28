import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:vae_core/vae_core.dart';
import 'package:vae_protocol/vae_protocol.dart';
import 'package:vae_service/vae_service.dart';

import '../preview/live_runner.dart';
import '../version.dart';
import 'recent_projects.dart';

enum LeftPanel { pages, toolbox, tree, theme, toolkits }

enum CenterView { canvas, code, split }

/// Project as seen by this front end (mirrors service state).
class ProjectView {
  ProjectView(this.name, this.root, this.config, {this.kind = 'flutter'});
  final String name;
  final String root;
  final String kind;
  ProjectConfig config;
  List<({String file, PageInfo page})> pages = [];
}

class ToolkitEntry {
  ToolkitEntry(Map<String, Object?> j)
      : id = j['id'] as String,
        name = j['name'] as String,
        package = j['package'] as String,
        importUri = j['import'] as String,
        loaded = j['loaded'] as bool? ?? false,
        count = j['count'] as int? ?? 0;
  final String id, name, package, importUri;
  final bool loaded;
  final int count;
}

/// All editor state. Everything about projects, documents and toolkits goes
/// through the editor protocol to the headless service (in-process by
/// default, or an external `vae_service` when VAE_SERVICE is set).
class EditorState extends ChangeNotifier {
  EditorState({RpcPeer? peer, RecentProjectsStore? recentStore})
      : _peer = peer,
        _recentStore = recentStore ?? RecentProjectsStore();

  RpcPeer? _peer;
  RpcPeer get peer => _peer!;
  final RecentProjectsStore _recentStore;
  Process? _serviceProcess;
  StreamSubscription<({String method, Map<String, Object?> params})>? _notifSub;

  final LiveRunner live = LiveRunner();
  final List<String> liveLog = [];
  final List<String> log = [];
  StreamSubscription<String>? _liveSub;

  ProjectView? project;
  List<RecentProjectEntry> recentProjects = [];
  String? file;
  String? pageName;
  PageInfo? page;
  String source = '';
  List<int>? selectedPath;
  List<WidgetSpec> palette = [];
  List<ToolkitEntry> toolkits = [];
  LeftPanel left = LeftPanel.tree;
  CenterView center = CenterView.canvas;
  double zoom = 0.8;
  bool deviceRotated = false;
  bool _autoFitPending = false;
  String status = 'Ready';
  String? error;

  // Loading & async activity flags
  bool isInitializing = false;
  bool isInitialized = false;
  bool isOpeningProject = false;
  String? openingProjectName;
  String? loadingStage;
  bool isSwitchingPage = false;
  bool isSaving = false;
  bool isRunningPubGet = false;
  bool isLiveStarting = false;
  final Set<String> loadingToolkits = {};

  final Set<String> dirty = {};
  final List<String> _undo = [];
  final List<String> _redo = [];

  bool get isBusy =>
      isInitializing || isOpeningProject || isSwitchingPage || isSaving || isRunningPubGet || loadingToolkits.isNotEmpty;

  bool get hasAutoFitPending => _autoFitPending;
  void clearAutoFitPending() => _autoFitPending = false;
  void requestAutoFit() {
    _autoFitPending = true;
    notifyListeners();
  }

  TreeNode? get selected => (page?.root == null || selectedPath == null) ? null : page!.root!.find(selectedPath!);

  DevicePreset get device {
    final base = DevicePresets.byId(project?.config.device ?? 'phone');
    if (deviceRotated && (base.mode == DeviceMode.phone || base.mode == DeviceMode.tablet)) {
      return DevicePreset(
        '${base.id}-rotated',
        '${base.label} (landscape)',
        base.mode,
        base.height,
        base.width,
        frame: base.frame,
        safeTop: 0,
        safeBottom: 0,
      );
    }
    return base;
  }

  bool get canRotateDevice {
    final mode = DevicePresets.byId(project?.config.device ?? 'phone').mode;
    return mode == DeviceMode.phone || mode == DeviceMode.tablet;
  }

  void toggleDeviceRotation() {
    if (!canRotateDevice) return;
    deviceRotated = !deviceRotated;
    _autoFitPending = true;
    notifyListeners();
  }

  Future<void> init() async {
    if (isInitialized || isInitializing) return;
    isInitializing = true;
    notifyListeners();
    try {
      recentProjects = await _recentStore.load();
      if (_peer == null) {
        final cmd = Platform.environment['VAE_SERVICE'];
        if (cmd != null && cmd.isNotEmpty) {
          final parts = cmd.split(' ');
          final proc = await Process.start(parts.first, parts.skip(1).toList(), runInShell: true);
          _serviceProcess = proc;
          _peer = RpcPeer(proc.stdout.transform(const MessageDecoder()), (m) => proc.stdin.add(encodeMessage(m)));
        } else {
          _peer = connectInProcess();
        }
      }
      _notifSub ??= peer.notifications.listen((n) {
        if (n.method == Methods.logMessage) {
          log.add('${n.params['message']}');
          notifyListeners();
        }
      });
      await peer.request(Methods.initialize, {'clientInfo': {'name': 'visual_app_editor', 'version': kVersion}});
      await _refreshToolkits();
      isInitialized = true;
    } catch (e) {
      error = 'Failed to initialize editor service: $e';
    } finally {
      isInitializing = false;
      notifyListeners();
    }
  }

  Future<void> removeRecent(String path) async {
    recentProjects = await _recentStore.remove(recentProjects, path);
    notifyListeners();
  }

  void clearError() {
    if (error == null) return;
    error = null;
    notifyListeners();
  }

  Future<T?> _call<T>(String method, [Map<String, Object?> params = const {}]) async {
    try {
      final r = await peer.request(method, params);
      error = null;
      return r as T?;
    } on RpcException catch (e) {
      error = e.message;
      notifyListeners();
      return null;
    }
  }

  ProjectConfig _cfg(Map j) => ProjectConfig(
        toolkits: [for (final x in j['toolkits'] as List) '$x'],
        device: j['device'] as String,
        seedColor: j['seedColor'] as int,
        dark: j['dark'] as bool,
        fontPreference: j['fontPreference'] as String? ?? 'mixed',
        uiSansFace: j['uiSansFace'] as String?,
        uiMonoFace: j['uiMonoFace'] as String?,
      );

  Future<void> openProject(String root) async {
    final trimmed = root.trim();
    if (trimmed.isEmpty) return;
    if (!isInitialized) {
      await init();
      if (!isInitialized) return;
    }

    isOpeningProject = true;
    openingProjectName = p.basename(trimmed);
    loadingStage = 'Scanning project files…';
    status = 'Opening $openingProjectName…';
    error = null;
    notifyListeners();

    // Yield a frame so content-slot skeletons paint immediately before AST work.
    await Future<void>.delayed(Duration.zero);

    try {
      final r = await _call<Map>(Methods.projectOpen, {'root': trimmed});
      if (r == null) {
        status = 'Could not open $openingProjectName';
        return;
      }

      loadingStage = 'Loading toolkits…';
      notifyListeners();

      final kind = (r['kind'] as String?) ?? detectProjectKind(trimmed).kind;
      final name = r['name'] as String;
      project = ProjectView(name, trimmed, _cfg(r['config'] as Map), kind: kind);
      deviceRotated = false;
      dirty.clear();
      _undo.clear();
      _redo.clear();
      await _refreshPages(r['pages'] as List);
      await _refreshToolkits();

      final pages = project!.pages;
      if (pages.isNotEmpty) {
        loadingStage = 'Parsing ${pages.first.page.name}…';
        notifyListeners();
        await selectPage(pages.first.file, pages.first.page.name, showSkeleton: false);
      } else {
        file = null;
        pageName = null;
        page = null;
        source = '';
      }

      recentProjects = await _recentStore.record(
        recentProjects,
        path: trimmed,
        name: name,
        kind: kind,
      );
      _autoFitPending = true;
      status = 'Opened ${project!.name}: ${pages.length} page(s), ${palette.length} widget constructors';
    } finally {
      isOpeningProject = false;
      openingProjectName = null;
      loadingStage = null;
      notifyListeners();
    }
  }

  void closeProject() {
    if (live.running) {
      live.stop();
      isLiveStarting = false;
    }
    project = null;
    file = null;
    pageName = null;
    page = null;
    source = '';
    selectedPath = null;
    dirty.clear();
    _undo.clear();
    _redo.clear();
    error = null;
    status = 'Ready';
    notifyListeners();
  }

  Future<void> _refreshPages([List? raw]) async {
    raw ??= await _call<List>(Methods.projectPages) ?? const [];
    project!.pages = [
      for (final x in raw)
        (file: (x as Map)['file'] as String, page: PageInfo.fromJson(x.cast())),
    ];
  }

  Future<void> _refreshToolkits() async {
    toolkits = [for (final t in await _call<List>(Methods.toolkitList) ?? const []) ToolkitEntry((t as Map).cast())];
    palette = [for (final w in await _call<List>(Methods.toolkitPalette) ?? const []) WidgetSpec.fromJson((w as Map).cast())];
  }

  Future<void> selectPage(String f, String name, {bool showSkeleton = true}) async {
    file = f;
    pageName = name;
    selectedPath = const [0];
    if (showSkeleton) {
      isSwitchingPage = true;
      loadingStage = 'Loading $name…';
      notifyListeners();
      await Future<void>.delayed(Duration.zero);
    }
    try {
      await _reloadDocument();
      status = 'Viewing $name';
    } finally {
      if (showSkeleton) {
        isSwitchingPage = false;
        loadingStage = null;
      }
      notifyListeners();
    }
  }

  Future<void> _reloadDocument() async {
    final f = file;
    if (f == null) return;
    final src = await _call<Map>(Methods.documentSource, {'file': f});
    source = src?['source'] as String? ?? '';
    final tree = await _call<Map>(Methods.documentTree, {'file': f, 'page': pageName});
    page = tree == null ? null : PageInfo.fromJson(tree.cast());
  }

  void select(TreeNode n) {
    selectedPath = n.path;
    notifyListeners();
  }

  void setLeft(LeftPanel p) {
    left = p;
    notifyListeners();
  }

  void setCenter(CenterView v) {
    center = v;
    notifyListeners();
  }

  void setZoom(double z) {
    zoom = z.clamp(0.25, 2.0);
    notifyListeners();
  }

  Future<void> _setConfig(Map<String, Object?> patch) async {
    final r = await _call<Map>(Methods.projectSetConfig, patch);
    if (r != null) project!.config = _cfg(r);
    notifyListeners();
  }

  Future<void> setDevice(String id) {
    deviceRotated = false;
    _autoFitPending = true;
    return _setConfig({'device': id});
  }

  Future<void> setTheme({int? seed, bool? dark}) =>
      _setConfig({if (seed != null) 'seedColor': seed, if (dark != null) 'dark': dark});

  Future<void> setTypography({String? fontPreference, String? uiSansFace, String? uiMonoFace}) {
    final patch = <String, Object?>{};
    if (fontPreference != null) patch['fontPreference'] = fontPreference;
    if (uiSansFace != null) patch['uiSansFace'] = uiSansFace;
    if (uiMonoFace != null) patch['uiMonoFace'] = uiMonoFace;
    return _setConfig(patch);
  }

  /// Sends one edit op to the service; keeps a source snapshot for undo.
  Future<bool> edit(String label, EditOp op, {bool recordUndo = true}) async {
    final f = file;
    if (f == null) return false;
    final before = source;
    final r = await _call<Map>(Methods.documentEdit, {'file': f, 'page': pageName, 'op': op.toJson()});
    if (r == null) return false;
    source = r['source'] as String;
    page = r['page'] == null ? page : PageInfo.fromJson((r['page'] as Map).cast());
    if (recordUndo) {
      _undo.add(before);
      _redo.clear();
    }
    dirty.add(f);
    status = label;
    _fixSelection();
    notifyListeners();
    return true;
  }

  void _fixSelection() {
    if (selected == null) {
      final s = selectedPath;
      selectedPath = (s != null && s.length > 1) ? s.sublist(0, s.length - 1) : const [0];
      if (selected == null) selectedPath = const [0];
    }
  }

  Future<void> undo() async {
    if (_undo.isEmpty) return;
    final target = _undo.removeLast();
    _redo.add(source);
    await edit('Undo', ReplaceSource(target), recordUndo: false);
  }

  Future<void> redo() async {
    if (_redo.isEmpty) return;
    final target = _redo.removeLast();
    _undo.add(source);
    await edit('Redo', ReplaceSource(target), recordUndo: false);
  }

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  WidgetSpec? findSpec(String className, [String? ctor]) {
    WidgetSpec? any;
    for (final w in palette) {
      if (w.className != className) continue;
      if (w.constructorName == ctor) return w;
      any ??= w;
    }
    return any;
  }

  Future<void> setArgument(String name, String value) async {
    final n = selected;
    if (n == null) return;
    await edit('Set ${n.type}.$name', value.trim().isEmpty ? RemoveArgument(n.path, name) : SetArgument(n.path, name, value));
  }

  Future<void> setPositional(int index, String value) async {
    final n = selected;
    if (n == null) return;
    await edit('Set ${n.type} argument', SetPositional(n.path, index, value));
  }

  Future<void> insert(WidgetSpec spec, {TreeNode? target}) =>
      insertSnippet(spec.snippet(), target: target, label: 'Insert ${spec.invocation}');

  static const _singleChild = {
    'Container', 'Padding', 'Center', 'Align', 'SizedBox', 'Card', 'Expanded', 'Flexible', 'SingleChildScrollView',
    'Opacity', 'ElevatedButton', 'FilledButton', 'OutlinedButton', 'TextButton', 'FloatingActionButton', 'CircleAvatar',
  };

  bool _accepts(TreeNode n) {
    if (n.arg('children') != null) return true;
    if (n.arg('child') != null) return false;
    final spec = findSpec(n.className);
    if (spec != null) return spec.acceptsChild && spec.param('child') != null;
    return _singleChild.contains(n.type);
  }

  Future<void> insertSnippet(String snippet, {TreeNode? target, String label = 'Insert widget'}) async {
    final t = target ?? selected;
    final root = page?.root;
    if (t == null || root == null) return;
    TreeNode? cur = t;
    while (cur != null && !_accepts(cur)) {
      cur = root.parentOf(cur);
    }
    if (cur == null) {
      error = 'No container above ${t.type} can take another child. Wrap something in a Column first.';
      notifyListeners();
      return;
    }
    final path = cur.path;
    if (await edit(label, InsertChild(path, snippet))) {
      final nd = page?.root?.find(path);
      if (nd != null && nd.children.isNotEmpty) {
        selectedPath = nd.children.last.path;
        notifyListeners();
      }
    }
  }

  Future<void> removeSelected() async {
    final n = selected;
    if (n == null || n.path.length <= 1) return;
    await edit('Delete ${n.type}', RemoveNode(n.path));
  }

  Future<void> wrapSelected(String wrapper) async {
    final n = selected;
    if (n == null) return;
    const multi = {'Column', 'Row', 'Stack', 'Wrap', 'ListView'};
    final extra = switch (wrapper) {
      'Padding' => 'padding: const EdgeInsets.all(8)',
      'SizedBox' => 'width: 100',
      _ => '',
    };
    await edit('Wrap in $wrapper', WrapNode(n.path, wrapper, slot: multi.contains(wrapper) ? 'children' : 'child', extraArgs: extra));
  }

  Future<void> moveSelected(int delta) async {
    final n = selected;
    if (n == null || n.path.length <= 1) return;
    if (await edit('Move ${n.type}', MoveInList(n.path, delta))) {
      final path = [...n.path];
      path[path.length - 1] = path.last + delta;
      selectedPath = path;
      if (selected == null) selectedPath = n.path;
      notifyListeners();
    }
  }

  Future<bool> replaceCode(String text) => edit('Edit code', ReplaceSource(text));

  Future<void> save() async {
    if (project == null || isSaving || dirty.isEmpty) return;
    isSaving = true;
    status = 'Saving…';
    notifyListeners();
    try {
      final r = await _call<Map>(Methods.documentSave, {});
      if (r == null) return;
      status = 'Saved ${(r['saved'] as List).length} file(s)';
      dirty.clear();
      if (live.running) live.hotReload();
    } finally {
      isSaving = false;
      notifyListeners();
    }
  }

  Future<void> addPage(String className) async {
    final r = await _call<Map>(Methods.projectAddPage, {'className': className});
    if (r == null) return;
    await _refreshPages();
    await selectPage(r['file'] as String, className);
    status = 'Created ${r['file']}';
    notifyListeners();
  }

  Future<void> toggleToolkit(String id, bool on) async {
    if (loadingToolkits.contains(id)) return;
    loadingToolkits.add(id);
    status = on ? 'Loading toolkit $id…' : 'Unloading toolkit $id…';
    notifyListeners();
    try {
      await _call(on ? Methods.toolkitLoad : Methods.toolkitUnload, {'id': id});
      await _refreshToolkits();
      status = on ? 'Loaded toolkit $id' : 'Unloaded toolkit $id';
    } finally {
      loadingToolkits.remove(id);
      notifyListeners();
    }
  }

  Future<void> toggleLive() async {
    final proj = project;
    if (proj == null) return;
    if (live.running) {
      isLiveStarting = false;
      await live.stop();
      status = 'Live preview stopped';
      notifyListeners();
      return;
    }
    isLiveStarting = true;
    liveLog.clear();
    status = 'Starting live preview…';
    notifyListeners();
    try {
      _liveSub ??= live.log.listen((l) {
        liveLog.add(l);
        if (liveLog.length > 400) liveLog.removeAt(0);
        if (isLiveStarting && (l.contains('VM Service') || l.contains('Flutter run key commands') || l.contains('exited'))) {
          isLiveStarting = false;
        }
        if (l.contains('exited')) {
          isLiveStarting = false;
        }
        notifyListeners();
      });
      await live.start(proj.root);
    } catch (e) {
      isLiveStarting = false;
      error = 'Could not start live runner: $e';
    }
    notifyListeners();
  }

  Future<void> pubGet() async {
    final proj = project;
    if (proj == null || isRunningPubGet) return;
    isRunningPubGet = true;
    status = 'Running flutter pub get…';
    notifyListeners();
    try {
      final r = await Process.run('flutter', ['pub', 'get'], workingDirectory: proj.root, runInShell: true);
      status = r.exitCode == 0 ? 'pub get done' : 'pub get failed';
      if (r.exitCode != 0) error = '${r.stderr}';
      await openProject(proj.root);
    } finally {
      isRunningPubGet = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _notifSub?.cancel();
    _liveSub?.cancel();
    live.stop();
    _peer?.request(Methods.shutdown).ignore();
    _serviceProcess?.kill();
    super.dispose();
  }
}
