import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/data/harnesses/directory_skill_manager.dart';
import 'package:agentic_hive_backend/src/data/skills/skill_scan_helpers.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Skills of Antigravity CLI.
///
/// A skill is switched off by listing its folder name under `exclude` in
/// `~/.gemini/config/skills.json`, for every folder. Verified over
/// `agy acp` 1.6.4, where the list also hides the CLI-only folders
/// (`~/.gemini/antigravity-cli/skills` and `~/.gemini/skills`). Plugins are
/// switched as a whole with `agy plugin`.
final class AntigravitySkillManager extends DirectorySkillManager {
  /// Creates an Antigravity skill manager.
  const new({
    required super.platformPaths,
    required this._processRunner,
    super.maxSkillFileBytes,
  });

  static const _excludeKey = 'exclude';

  final ProcessRunner _processRunner;

  @override
  HarnessId get id => HarnessId.antigravity;

  @override
  bool get allowMissingName => true;

  @override
  String identityOf(ScannedSkill skill) => skill.folderName.toLowerCase();

  @override
  McpServerReach? reachOf(ScannedSkill skill, SkillScope scope) =>
      skill.origin == SkillOrigin.plugin ? null : McpServerReach.allFolders;

  @override
  List<SkillRoot> skillRoots(SkillScope scope) {
    SkillRoot global(String home, List<String> parts) => (
      path: context.joinAll(<String>[home, ...parts]),
      origin: SkillOrigin.global,
      loaded: true,
    );
    final home = scope.home;
    return <SkillRoot>[
      if (home != null) ...<SkillRoot>[
        global(home, const <String>['.gemini', 'antigravity-cli', 'skills']),
        global(home, const <String>['.gemini', 'skills']),
      ],
      for (final workspace in scope.workspaces)
        (
          path: context.join(workspace, '.agents', 'skills'),
          origin: SkillOrigin.workspace,
          loaded: true,
        ),
      if (home != null) ...<SkillRoot>[
        global(home, const <String>['.gemini', 'config', 'skills']),
        global(home, const <String>['.agents', 'skills']),
      ],
    ];
  }

  String _manifestPath(SkillScope scope) {
    final home = scope.home;
    if (home == null) {
      throw const FileSystemException('The home folder is unknown.');
    }
    return context.join(home, '.gemini', 'config', 'skills.json');
  }

  // shortcut: a repository's own .agents/skills.json is not read, so skills it
  // adds or excludes show as the user's settings leave them. Read it when
  // repositories start to rely on it.
  @override
  SkillSwitches readSwitches(SkillScope scope) {
    final excluded = readJsonConfig(_manifestPath(scope))[_excludeKey];
    return (skill) =>
        skill.origin == SkillOrigin.plugin ||
        excluded is! List<Object?> ||
        !excluded.contains(skill.folderName);
  }

  @override
  Future<void> writeSwitch(
    ScannedSkill skill, {
    required bool enabled,
    required SkillScope scope,
  }) {
    final path = _manifestPath(scope);
    return updateJsonConfig(
      path,
      (root) => setInJsonList(
        root,
        _excludeKey,
        skill.folderName,
        path,
        present: !enabled,
      ),
    );
  }

  @override
  Future<List<ScannedSkill>> scanPlugins(
    SkillScope scope,
    String? executablePath,
  ) async {
    if (executablePath == null) return const <ScannedSkill>[];
    final result = await _processRunner.run(executablePath, const <String>[
      'plugin',
      'list',
      '--json',
    ], timeout: const Duration(seconds: 10));
    if (result.timedOut || result.launchError != null || result.exitCode != 0) {
      return const <ScannedSkill>[];
    }
    final Object? plugins;
    try {
      plugins = jsonDecode(result.stdout);
    } on FormatException {
      return const <ScannedSkill>[];
    }
    if (plugins is! List<Object?>) return const <ScannedSkill>[];
    return <ScannedSkill>[
      for (final plugin in plugins)
        if (plugin case {'name': final String name, 'path': final String path})
          ...scanPluginSkills(
            pluginDirectory: path,
            manifestPaths: const <String>[
              'plugin.json',
              '.antigravity-plugin/plugin.json',
              '.gemini-plugin/plugin.json',
            ],
            pluginName: name,
            pluginEnabled: plugin['enabled'] != false,
            context: context,
            maxSkillFileBytes: maxSkillFileBytes,
          ),
    ];
  }
}
