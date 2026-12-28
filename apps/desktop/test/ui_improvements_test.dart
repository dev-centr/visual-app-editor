import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:visual_app_editor/main.dart';
import 'package:visual_app_editor/src/ui/code_view.dart';
import 'package:visual_app_editor/src/ui/editor_state.dart';
import 'package:visual_app_editor/src/ui/recent_projects.dart';
import 'package:visual_app_editor/src/ui/skeleton.dart';

Directory _copySampleApp() {
  final tmp = Directory.systemTemp.createTempSync('vae_ui_test_');
  for (final f in Directory('assets/sample_app').listSync(recursive: true).whereType<File>()) {
    final out = File(p.join(tmp.path, p.relative(f.path, from: 'assets/sample_app')));
    out.parent.createSync(recursive: true);
    f.copySync(out.path);
  }
  return tmp;
}

void main() {
  test('RecentProjectsStore records, deduplicates, sorts, and removes entries', () async {
    final tmpDir = Directory.systemTemp.createTempSync('vae_recent_');
    addTearDown(() => tmpDir.deleteSync(recursive: true));
    final store = RecentProjectsStore(file: File(p.join(tmpDir.path, 'recent.json')), maxEntries: 3);

    var list = await store.load();
    expect(list, isEmpty);

    list = await store.record(list, path: p.join(tmpDir.path, 'a'), name: 'app_a', kind: 'flutter', now: DateTime.utc(2026, 12, 28, 1));
    list = await store.record(list, path: p.join(tmpDir.path, 'b'), name: 'app_b', kind: 'solid', now: DateTime.utc(2026, 12, 28, 2));
    list = await store.record(list, path: p.join(tmpDir.path, 'a'), name: 'app_a', kind: 'flutter', now: DateTime.utc(2026, 12, 28, 3));
    expect(list.length, 2);
    expect(list.first.name, 'app_a');

    final reloaded = await store.load();
    expect(reloaded.length, 2);
    expect(reloaded.first.name, 'app_a');
    expect(reloaded.last.kind, 'solid');

    list = await store.remove(list, p.join(tmpDir.path, 'a'));
    expect(list.length, 1);
    expect(list.first.name, 'app_b');
  });

  test('detectProjectKind detects flutter, solid, react, and unknown directories', () {
    final tmp = Directory.systemTemp.createTempSync('vae_detect_');
    addTearDown(() => tmp.deleteSync(recursive: true));

    final flutterDir = Directory(p.join(tmp.path, 'fl'))..createSync();
    File(p.join(flutterDir.path, 'pubspec.yaml')).writeAsStringSync('name: my_flutter_app\n');
    final f = detectProjectKind(flutterDir.path);
    expect(f.isSupported, isTrue);
    expect(f.kind, 'flutter');
    expect(f.name, 'my_flutter_app');

    final solidDir = Directory(p.join(tmp.path, 'so'))..createSync();
    File(p.join(solidDir.path, 'package.json')).writeAsStringSync('{"name":"my-solid","dependencies":{"solid-js":"^2.0.0"}}');
    final so = detectProjectKind(solidDir.path);
    expect(so.isSupported, isTrue);
    expect(so.kind, 'solid');
    expect(so.name, 'my-solid');

    final reactDir = Directory(p.join(tmp.path, 're'))..createSync();
    File(p.join(reactDir.path, 'package.json')).writeAsStringSync('{"name":"my-react","dependencies":{"react":"^19.0.0"}}');
    final re = detectProjectKind(reactDir.path);
    expect(re.isSupported, isTrue);
    expect(re.kind, 'react');

    final emptyDir = Directory(p.join(tmp.path, 'empty'))..createSync();
    final em = detectProjectKind(emptyDir.path);
    expect(em.exists, isTrue);
    expect(em.isSupported, isFalse);
  });

  testWidgets('Welcome screen uses native folder picker and shows recent projects', (tester) async {
    final sample = _copySampleApp();
    final recentFile = File(p.join(sample.path, 'recent.json'));
    addTearDown(() => sample.deleteSync(recursive: true));
    addTearDown(tester.view.reset);

    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;

    var pickerCalled = false;
    final store = RecentProjectsStore(file: recentFile);
    await tester.runAsync(() => store.record(
          const [],
          path: sample.path,
          name: 'sample_app',
          kind: 'flutter',
        ));

    final s = EditorState(recentStore: store);
    await tester.runAsync(s.init);

    await tester.pumpWidget(
      VisualAppEditorApp(
        s,
        staticLoadingPreview: true,
        pickDirectory: ({initialDirectory, confirmButtonText}) async {
          pickerCalled = true;
          return null; // Simulate cancel first
        },
      ),
    );
    await tester.pump();

    expect(find.text('Open Folder…'), findsOneWidget);
    expect(find.text('RECENT PROJECTS'), findsOneWidget);
    expect(find.text('sample_app'), findsOneWidget);

    await tester.tap(find.text('Open Folder…'));
    await tester.pump();
    expect(pickerCalled, isTrue);
    // Cancelling picker does not open a raw text input dialog.
    expect(find.text('Enter project path'), findsNothing);

    // Secondary Enter path… dialog validates live.
    await tester.tap(find.text('Enter path…'));
    await tester.pump();
    expect(find.text('Enter project path'), findsOneWidget);
    expect(find.text('Browse…'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, sample.path);
    await tester.pump();
    expect(find.textContaining('Flutter project detected'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pump();
  });

  testWidgets('Opening project state shows real chrome with content-slot skeletons', (tester) async {
    final tmp = Directory.systemTemp.createTempSync('vae_skel_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    addTearDown(tester.view.reset);

    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;

    final s = EditorState(recentStore: RecentProjectsStore(file: File(p.join(tmp.path, 'recent.json'))));
    s.isOpeningProject = true;
    s.openingProjectName = 'demo_app';
    s.loadingStage = 'Scanning project files…';

    await tester.pumpWidget(VisualAppEditorApp(s, staticLoadingPreview: true));
    await tester.pump(const Duration(milliseconds: 200));

    // Real chrome stays mounted while dynamic body slots show skeletons.
    expect(find.text('Widget Tree'), findsOneWidget);
    expect(find.text('Properties'), findsOneWidget);
    expect(find.text('Scanning project files…'), findsWidgets);
    expect(find.byType(WidgetTreeSkeleton), findsOneWidget);
    expect(find.byType(CanvasSkeleton), findsOneWidget);
    expect(find.byType(PropertiesSkeleton), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
  });

  testWidgets('Properties breadcrumb, grouping, ThemePanel scroll, and CodeView local edits work', (tester) async {
    final sample = _copySampleApp();
    addTearDown(() => sample.deleteSync(recursive: true));
    addTearDown(tester.view.reset);

    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;

    final s = EditorState(recentStore: RecentProjectsStore(file: File(p.join(sample.path, 'recent.json'))));
    await tester.runAsync(() async {
      await s.init();
      await s.openProject(sample.path);
    });
    s.selectedPath = [0, 1, 0]; // Column inside Padding inside Scaffold

    await tester.pumpWidget(VisualAppEditorApp(s, staticLoadingPreview: true));
    await tester.pump(const Duration(milliseconds: 200));

    // Breadcrumb & grouped properties
    expect(find.text('Scaffold'), findsWidgets);
    expect(find.textContaining('SET IN SOURCE'), findsOneWidget);
    expect(find.textContaining('MORE & CALLBACKS'), findsOneWidget);
    expect(find.text('Filter properties…'), findsOneWidget);

    // Switch to ThemePanel at 1280x720 — must scroll without overflow errors.
    s.setLeft(LeftPanel.theme);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('SEED COLOR'), findsOneWidget);
    expect(find.text('Dark preview'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Switch to CodeView and verify Modified + Revert + Apply flow.
    s.setCenter(CenterView.code);
    await tester.pump(const Duration(milliseconds: 100));
    final codeField = find.descendant(of: find.byType(CodeView), matching: find.byType(TextField));
    await tester.enterText(codeField, '${s.source}\n// local edit');
    await tester.pump();
    expect(find.text('Modified'), findsOneWidget);

    await tester.tap(find.text('Revert'));
    await tester.pump();
    expect(find.text('Modified'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
