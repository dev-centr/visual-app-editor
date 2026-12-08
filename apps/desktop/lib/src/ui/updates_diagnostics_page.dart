import 'package:app_essentials/app_essentials.dart';
import 'package:flutter/material.dart';

import '../version.dart';
import 'editor_state.dart';

AppEssentialsController createVaeEssentialsController(EditorState state) {
  return AppEssentialsController(
    AppEssentialsConfig(
      appId: 'visual-app-editor',
      appName: 'Visual App Editor',
      version: kVersion,
      buildId: kBuildId,
      repoSlug: 'dev-centr/visual-app-editor',
      toolkit: 'Flutter Desktop',
      daemonStatusProvider: () {
        if (state.live.running) {
          return 'live runner active (${state.project?.name ?? 'project'})';
        }
        return state.project != null
            ? 'vae_service ready (${state.project!.name})'
            : 'standalone';
      },
      onBeforeApplyUpdate: () => state.live.stop(),
    ),
  );
}

class UpdatesDiagnosticsPage extends StatelessWidget {
  const UpdatesDiagnosticsPage({super.key, required this.controller});

  final AppEssentialsController controller;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings — Updates & Diagnostics')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 780),
            child: UpdatesAndDiagnosticsSection(controller: controller),
          ),
        ),
      ),
    );
  }
}
