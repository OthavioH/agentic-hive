import 'dart:io';

import 'package:agentic_hive_backend/src/data/harnesses/codex_skill_config.dart';
import 'package:agentic_hive_backend/src/data/harnesses/directory_skill_manager.dart';
import 'package:agentic_hive_backend/src/data/harnesses/mcp_config_helpers.dart';
import 'package:agentic_hive_backend/src/data/skills/skill_scan_helpers.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Skills of Codex.
///
/// A skill is switched with a `[[skills.config]]` rule on the path of its
/// `SKILL.md` in `$CODEX_HOME/config.toml`, for every folder. Verified with
/// `codex debug prompt-input` 0.171.0 for user, repository, system and plugin
/// skills.
final class CodexSkillManager extends DirectorySkillManager {
  /// Creates a Codex skill manager.
  const new({
    required super.platformPaths,
    this._environment,
    super.maxSkillFileBytes,
  });

  final Map<String, String>? _environment;

  @override
  HarnessId get id => HarnessId.codex;

  // Codex lists skills of the same name side by side.
  @override
  String identityOf(ScannedSkill skill) => skill.skillFilePath;

  @override
  McpServerReach? reachOf(ScannedSkill skill, SkillScope scope) =>
      skill.pluginEnabled ? McpServerReach.allFolders : null;

  String? _codexHome(SkillScope scope) {
    final override =
        (_environment ?? Platform.environment)['CODEX_HOME']?.trim() ?? '';
    if (override.isNotEmpty) return override;
    final home = scope.home;
    return home == null ? null : context.join(home, '.codex');
  }

  @override
  List<SkillRoot> skillRoots(SkillScope scope) => <SkillRoot>[
    for (final workspace in scope.workspaces)
      (
        path: context.join(workspace, '.agents', 'skills'),
        origin: SkillOrigin.workspace,
        loaded: true,
      ),
    if (scope.home case final home?)
      (
        path: context.join(home, '.agents', 'skills'),
        origin: SkillOrigin.global,
        loaded: true,
      ),
    if (_codexHome(scope) case final codexHome?) ...<SkillRoot>[
      (
        path: context.join(codexHome, 'skills'),
        origin: SkillOrigin.global,
        loaded: true,
      ),
      (
        path: context.join(codexHome, 'skills', '.system'),
        origin: SkillOrigin.global,
        loaded: true,
      ),
    ],
  ];

  String _configPath(SkillScope scope) {
    final codexHome = _codexHome(scope);
    if (codexHome == null) {
      throw const FileSystemException('The home folder is unknown.');
    }
    return context.join(codexHome, 'config.toml');
  }

  CodexSkillConfig _readConfig(SkillScope scope) {
    final file = File(_configPath(scope));
    return CodexSkillConfig.parse(
      file.existsSync() ? file.readAsStringSync() : '',
      context,
    );
  }

  @override
  SkillSwitches readSwitches(SkillScope scope) {
    final config = _readConfig(scope);
    return (skill) => config.isEnabled(skill.skillFilePath, skill.name);
  }

  @override
  Future<void> writeSwitch(
    ScannedSkill skill, {
    required bool enabled,
    required SkillScope scope,
  }) => writeFileAtomicallyWithBackup(
    _configPath(scope),
    _readConfig(scope)
        .withSkill(skill.skillFilePath, skill.name, enabled: enabled),
  );

  @override
  Future<List<ScannedSkill>> scanPlugins(
    SkillScope scope,
    String? executablePath,
  ) async {
    final codexHome = _codexHome(scope);
    if (codexHome == null) return const <ScannedSkill>[];
    final Map<String, bool> plugins;
    try {
      plugins = _readConfig(scope).plugins;
    } on FormatException {
      return const <ScannedSkill>[];
    } on FileSystemException {
      return const <ScannedSkill>[];
    }
    final cache = context.join(codexHome, 'plugins', 'cache');
    return <ScannedSkill>[
      for (final MapEntry(key: pluginId, value: enabled) in plugins.entries)
        if (pluginId.split('@') case [final name, final marketplace])
          if (_latestVersion(context.join(cache, marketplace, name))
              case final directory?)
            ...scanPluginSkills(
              pluginDirectory: directory,
              manifestPaths: const <String>[
                '.codex-plugin/plugin.json',
                '.claude-plugin/plugin.json',
              ],
              pluginName: name,
              pluginEnabled: enabled,
              context: context,
              maxSkillFileBytes: maxSkillFileBytes,
            ),
    ];
  }

  /// Codex keeps one folder per installed version; the newest one is in use.
  static String? _latestVersion(String pluginPath) {
    try {
      final directory = Directory(pluginPath);
      if (!directory.existsSync()) return null;
      final versions =
          directory.listSync(followLinks: false).whereType<Directory>().toList()
            ..sort(
              (a, b) => b.statSync().modified.compareTo(a.statSync().modified),
            );
      return versions.firstOrNull?.path;
    } on FileSystemException {
      return null;
    }
  }
}
