import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:app_essentials/app_essentials.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'src/ui/editor_shell.dart';
import 'src/ui/editor_state.dart';
import 'src/ui/theme.dart';
import 'src/ui/updates_diagnostics_page.dart';
import 'src/version.dart';

final _shotKey = GlobalKey();

Future<void> main(List<String> args) async {
  if (args.contains('--version')) {
    stdout.writeln('visual_app_editor $kVersion ($kBuildId)');
    exit(0);
  }
  WidgetsFlutterBinding.ensureInitialized();
  final state = EditorState();
  final essentials = createVaeEssentialsController(state);
  final shotIdx = args.indexOf('--screenshot');
  final shotPath = shotIdx >= 0 && shotIdx + 1 < args.length ? args[shotIdx + 1] : null;
  final path = [
    for (var i = 0; i < args.length; i++)
      if (!args[i].startsWith('--') && (i == 0 || args[i - 1] != '--screenshot')) args[i],
  ].firstOrNull;

  if (shotPath != null) {
    await state.init();
    if (path != null) await state.openProject(path);
    runApp(RepaintBoundary(key: _shotKey, child: VisualAppEditorApp(state, essentials: essentials)));
    // Debug aid: render the window to a PNG once it settles, then quit.
    await Future<void>.delayed(const Duration(seconds: 4));
    final boundary = _shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File(shotPath).writeAsBytesSync(bytes!.buffer.asUint8List());
    exit(0);
  }

  // Render chrome immediately; initialize service and optional CLI project asynchronously.
  runApp(RepaintBoundary(key: _shotKey, child: VisualAppEditorApp(state, essentials: essentials)));
  unawaited(() async {
    await state.init();
    if (path != null) await state.openProject(path);
  }());
}

class VisualAppEditorApp extends StatelessWidget {
  const VisualAppEditorApp(
    this.state, {
    this.essentials,
    this.pickDirectory,
    this.staticLoadingPreview = false,
    super.key,
  });

  final EditorState state;
  final AppEssentialsController? essentials;
  final DirectoryPicker? pickDirectory;
  final bool staticLoadingPreview;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Visual App Editor',
        debugShowCheckedModeBanner: false,
        theme: Bench.theme(),
        routes: {
          '/updates-diagnostics': (_) => UpdatesDiagnosticsPage(
                controller: essentials ?? createVaeEssentialsController(state),
              ),
        },
        home: EditorShell(
          state,
          pickDirectory: pickDirectory,
          staticLoadingPreview: staticLoadingPreview,
        ),
      );
}
