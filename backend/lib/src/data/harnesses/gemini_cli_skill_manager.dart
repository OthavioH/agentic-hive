import 'dart:io';

import 'package:agentic_hive_backend/src/data/harnesses/directory_skill_manager.dart';
import 'package:agentic_hive_backend/src/data/skills/skill_scan_helpers.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Skills of Gemini CLI.
///
/// Chats do not run on Gemini CLI, so only the user's own skills and settings
/// matter: `skills.disabled` in `~/.gemini/settings.json` lists the names that
/// are off, as `gemini skills disable --scope user` writes it. Verified with
/// Gemini CLI 0.41.2.
final class GeminiCliSkillManager extends DirectorySkillManager {
  /// Creates a Gemini CLI skill manager.
  const new({required super.platformPaths, super.maxSkillFileBytes});

  @override
  HarnessId get id => HarnessId.geminiCli;

  @override
  String identityOf(ScannedSkill skill) => skill.name.toLowerCase();

  @override
  McpServerReach? reachOf(ScannedSkill skill, SkillScope scope) =>
      skill.origin == SkillOrigin.plugin ? null : McpServerReach.allFolders;

  @override
  List<SkillRoot> skillRoots(SkillScope scope) => <SkillRoot>[
    if (scope.home case final home?)
      for (final folder in const <String>['.agents', '.gemini'])
        (
          path: context.join(home, folder, 'skills'),
          origin: SkillOrigin.global,
          loaded: true,
        ),
  ];

  String _settingsPath(SkillScope scope) {
    final home = scope.home;
    if (home == null) {
      throw const FileSystemException('The home folder is unknown.');
    }
    return context.join(home, '.gemini', 'settings.json');
  }

  @override
  SkillSwitches readSwitches(SkillScope scope) {
    final section = readJsonConfig(_settingsPath(scope))['skills'];
    final disabled = section is Map<String, Object?>
        ? section['disabled']
        : null;
    return (skill) =>
        skill.origin == SkillOrigin.plugin ||
        disabled is! List<Object?> ||
        !disabled.contains(skill.name);
  }

  @override
  Future<void> writeSwitch(
    ScannedSkill skill, {
    required bool enabled,
    required SkillScope scope,
  }) {
    final path = _settingsPath(scope);
    return updateJsonConfig(
      path,
      (root) => setInJsonList(
        jsonSection(root, 'skills', path),
        'disabled',
        skill.name,
        path,
        present: !enabled,
      ),
    );
  }

  // shortcut: extensions always count as enabled. Read
  // extension-enablement.json if chats ever run on Gemini CLI.
  @override
  Future<List<ScannedSkill>> scanPlugins(
    SkillScope scope,
    String? executablePath,
  ) async {
    final home = scope.home;
    if (home == null) return const <ScannedSkill>[];
    final extensions = Directory(context.join(home, '.gemini', 'extensions'));
    try {
      if (!extensions.existsSync()) return const <ScannedSkill>[];
      return <ScannedSkill>[
        for (final entry in extensions.listSync())
          if (entry is Directory)
            ...scanPluginSkills(
              pluginDirectory: entry.path,
              manifestPaths: const <String>[],
              pluginName: context.basename(entry.path),
              pluginEnabled: true,
              context: context,
              maxSkillFileBytes: maxSkillFileBytes,
            ),
      ];
    } on FileSystemException {
      return const <ScannedSkill>[];
    }
  }
}
