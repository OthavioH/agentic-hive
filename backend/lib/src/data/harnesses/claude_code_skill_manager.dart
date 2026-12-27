import 'dart:io';

import 'package:agentic_hive_backend/src/data/harnesses/directory_skill_manager.dart';
import 'package:agentic_hive_backend/src/data/skills/skill_scan_helpers.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Skills of Claude Code.
///
/// Claude Code reads `.claude/skills` and switches a skill with
/// `skillOverrides` in its settings files, keyed by the skill's folder name.
/// The switch of a chat goes to `.claude/settings.local.json`, where Claude
/// Code's own `/skills` menu saves it, so it applies to that folder only. The
/// one on the Harnesses page goes to the user settings. Plugin skills ignore
/// `skillOverrides`. Verified with Claude Code 2.1.347.
final class ClaudeCodeSkillManager extends DirectorySkillManager {
  /// Creates a Claude Code skill manager.
  const new({required super.platformPaths, super.maxSkillFileBytes});

  static const _overridesKey = 'skillOverrides';

  @override
  HarnessId get id => HarnessId.claudeCode;

  @override
  bool get allowMissingName => true;

  @override
  String displayNameOf(ScannedSkill skill) =>
      skill.origin == SkillOrigin.plugin ? skill.name : skill.folderName;

  @override
  String identityOf(ScannedSkill skill) => skill.folderName.toLowerCase();

  @override
  McpServerReach? reachOf(ScannedSkill skill, SkillScope scope) =>
      switch (skill.origin) {
        SkillOrigin.plugin => null,
        _ when scope.workspaces.isEmpty => McpServerReach.allFolders,
        _ => McpServerReach.thisFolder,
      };

  @override
  List<SkillRoot> skillRoots(SkillScope scope) => <SkillRoot>[
    if (scope.home case final home?)
      (
        path: context.join(home, '.claude', 'skills'),
        origin: SkillOrigin.global,
        loaded: true,
      ),
    for (final workspace in scope.workspaces)
      (
        path: context.join(workspace, '.claude', 'skills'),
        origin: SkillOrigin.workspace,
        loaded: true,
      ),
    if (scope.workspaces.firstOrNull case final folder?)
      (
        path: context.join(folder, '.agents', 'skills'),
        origin: SkillOrigin.workspace,
        loaded: false,
      ),
    if (scope.home case final home?)
      (
        path: context.join(home, '.agents', 'skills'),
        origin: SkillOrigin.global,
        loaded: false,
      ),
  ];

  /// Settings files from the strongest to the weakest.
  List<String> _settingsPaths(SkillScope scope) => <String>[
    if (scope.workspaces.firstOrNull case final folder?) ...<String>[
      context.join(folder, '.claude', 'settings.local.json'),
      context.join(folder, '.claude', 'settings.json'),
    ],
    if (scope.home case final home?)
      context.join(home, '.claude', 'settings.json'),
  ];

  static Object? _firstValue(
    List<Map<String, Object?>> layers,
    String section,
    String key,
  ) {
    for (final layer in layers) {
      final values = layer[section];
      if (values is Map<String, Object?> && values.containsKey(key)) {
        return values[key];
      }
    }
    return null;
  }

  @override
  SkillSwitches readSwitches(SkillScope scope) {
    final layers = _settingsPaths(scope).map(readJsonConfig).toList();
    return (skill) =>
        skill.origin == SkillOrigin.plugin ||
        _firstValue(layers, _overridesKey, skill.folderName) != 'off';
  }

  @override
  Future<void> writeSwitch(
    ScannedSkill skill, {
    required bool enabled,
    required SkillScope scope,
  }) {
    final paths = _settingsPaths(scope);
    if (paths.isEmpty) {
      throw const FileSystemException('The home folder is unknown.');
    }
    final weaker = paths.skip(1).map(readJsonConfig).toList();
    return updateJsonConfig(paths.first, (root) {
      final overrides = jsonSection(root, _overridesKey, paths.first);
      if (!enabled) {
        overrides[skill.folderName] = 'off';
      } else if (_firstValue(weaker, _overridesKey, skill.folderName) ==
          'off') {
        overrides[skill.folderName] = 'on';
      } else {
        overrides.remove(skill.folderName);
      }
    });
  }

  @override
  Future<List<ScannedSkill>> scanPlugins(
    SkillScope scope,
    String? executablePath,
  ) async {
    final home = scope.home;
    if (home == null) return const <ScannedSkill>[];
    final Map<String, Object?> installed;
    final List<Map<String, Object?>> layers;
    try {
      installed = readJsonConfig(
        context.join(home, '.claude', 'plugins', 'installed_plugins.json'),
      );
      layers = _settingsPaths(scope).map(readJsonConfig).toList();
    } on FormatException {
      return const <ScannedSkill>[];
    } on FileSystemException {
      return const <ScannedSkill>[];
    }
    final plugins = installed['plugins'];
    if (plugins is! Map<String, Object?>) return const <ScannedSkill>[];
    return <ScannedSkill>[
      for (final MapEntry(key: pluginId, value: installs) in plugins.entries)
        if (_installPath(installs, scope) case final path?)
          ...scanPluginSkills(
            pluginDirectory: path,
            manifestPaths: const <String>['.claude-plugin/plugin.json'],
            pluginName: pluginId.split('@').first,
            pluginEnabled:
                _firstValue(layers, 'enabledPlugins', pluginId) != false,
            context: context,
            maxSkillFileBytes: maxSkillFileBytes,
          ),
    ];
  }

  /// Folder of the install that applies here: a plugin can be installed for
  /// the user and again for single projects.
  String? _installPath(Object? installs, SkillScope scope) {
    if (installs is! List<Object?>) return null;
    for (final install in installs.whereType<Map<String, Object?>>()) {
      final path = install['installPath'];
      final project = install['projectPath'];
      final applies =
          project is! String ||
          scope.workspaces.any((folder) => context.equals(folder, project));
      if (path is String && applies) return path;
    }
    return null;
  }
}
