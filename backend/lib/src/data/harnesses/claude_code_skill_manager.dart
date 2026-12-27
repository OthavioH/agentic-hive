import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/config/platform_paths.dart';
import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/skills/skill_scan_helpers.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_skill_manager.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// [HarnessSkillManager] for Claude Code.
///
/// Discovers workspace `.agents/skills`, global `.agents/skills`,
/// `~/.claude/skills`, and installed plugins from
/// `~/.claude/plugins/installed_plugins.json` (read-only).
///
/// Verified against Claude Code 2.1.347: `settings.json` has no per-skill
/// enable/disable toggle (`claude plugin disable` turns off entire plugins,
/// including MCP servers and rules), so [canToggle] is `false`.
final class ClaudeCodeSkillManager implements HarnessSkillManager {
  /// Creates a Claude Code skill manager.
  const new({
    required this._platformPaths,
    this._maxSkillFileBytes = defaultMaxSkillFileBytes,
  });

  static const String _unsupportedReason =
      'Claude Code has no per-skill switch. Manage skills or plugins directly '
      'in Claude Code.';

  final PlatformPaths _platformPaths;
  final int _maxSkillFileBytes;

  @override
  HarnessId get id => HarnessId.claudeCode;

  @override
  bool get canToggle => false;

  @override
  Future<Result<HarnessSkillsResponse>> listSkills({
    required String? executablePath,
    String? folderPath,
  }) async {
    final context = _platformPaths.context;
    final found = <ScannedSkill>[];
    String? message;

    final workspace = folderPath?.trim();
    if (workspace != null && workspace.isNotEmpty) {
      found.addAll(
        scanSkillsRoot(
          context.join(workspace, '.agents', 'skills'),
          SkillOrigin.workspace,
          context,
          maxSkillFileBytes: _maxSkillFileBytes,
        ),
      );
    }

    final home = _resolveHomeDir();
    if (home != null && home.isNotEmpty) {
      found
        ..addAll(
          scanSkillsRoot(
            context.join(home, '.agents', 'skills'),
            SkillOrigin.global,
            context,
            maxSkillFileBytes: _maxSkillFileBytes,
          ),
        )
        ..addAll(
          scanSkillsRoot(
            context.join(home, '.claude', 'skills'),
            SkillOrigin.global,
            context,
            maxSkillFileBytes: _maxSkillFileBytes,
          ),
        );
      final pluginRead = await _scanPlugins(home);
      found.addAll(pluginRead.skills);
      message = pluginRead.warning;
    }

    final deduped = deduplicateScannedSkills(found, context);
    final items = sortSkills([
      for (final skill in deduped)
        SkillInfo(
          id: skillIdForPath(skill.skillFilePath, context),
          name: skill.name,
          description: skill.description,
          origin: skill.origin,
          pluginName: skill.pluginName,
          enabled: skill.pluginEnabled,
          canToggle: false,
          directoryPath: skill.directoryPath,
          skillFilePath: skill.skillFilePath,
          toggleDisabledReason: _unsupportedReason,
        ),
    ]);

    return Success(
      HarnessSkillsResponse(
        harnessId: id,
        canToggle: false,
        skills: items,
        toggleUnsupportedReason: _unsupportedReason,
        message: message,
      ),
    );
  }

  @override
  Future<Result<void>> setSkillEnabled({
    required SkillInfo skill,
    required bool enabled,
    String? folderPath,
  }) async => const FailureResult(ValidationFailure(_unsupportedReason));

  Future<({List<ScannedSkill> skills, String? warning})> _scanPlugins(
    String home,
  ) async {
    final context = _platformPaths.context;
    final installedFile = File(
      context.join(home, '.claude', 'plugins', 'installed_plugins.json'),
    );
    if (!installedFile.existsSync()) {
      return (skills: const <ScannedSkill>[], warning: null);
    }

    final enabledPlugins = await _readEnabledPlugins(home);
    final Object? decoded;
    try {
      decoded = jsonDecode(await installedFile.readAsString());
    } on FormatException {
      return (
        skills: const <ScannedSkill>[],
        warning: 'Could not parse Claude Code installed_plugins.json.',
      );
    } on FileSystemException {
      return (
        skills: const <ScannedSkill>[],
        warning: 'Could not read Claude Code installed_plugins.json.',
      );
    }

    if (decoded is! Map<String, Object?>) {
      return (skills: const <ScannedSkill>[], warning: null);
    }
    final rawPlugins = decoded['plugins'];
    if (rawPlugins is! Map<String, Object?>) {
      return (skills: const <ScannedSkill>[], warning: null);
    }

    final cacheRoot = context.join(home, '.claude', 'plugins', 'cache');
    final skills = <ScannedSkill>[];
    for (final entry in rawPlugins.entries) {
      final pluginId = entry.key;
      final pluginDisplayName = pluginId.split('@').first;
      final pluginEnabled = enabledPlugins[pluginId] ?? true;
      final rawInstalls = entry.value;
      if (rawInstalls is! List<Object?>) continue;

      String? installPath;
      for (final item in rawInstalls) {
        if (item is! Map<String, Object?>) continue;
        final candidate = item['installPath'];
        if (candidate is! String || candidate.trim().isEmpty) continue;
        if (item['scope'] == 'user') {
          installPath = candidate.trim();
          break;
        }
        installPath ??= candidate.trim();
      }
      if (installPath == null) continue;

      skills.addAll(
        scanPluginSkills(
          pluginDirPath: installPath,
          allowedRootPath: cacheRoot,
          pluginName: pluginDisplayName,
          pluginEnabled: pluginEnabled,
          context: context,
          maxSkillFileBytes: _maxSkillFileBytes,
        ),
      );
    }
    return (skills: skills, warning: null);
  }

  Future<Map<String, bool>> _readEnabledPlugins(String home) async {
    final file = File(_platformPaths.context.join(home, '.claude', 'settings.json'));
    if (!file.existsSync()) return const <String, bool>{};
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, Object?>) return const <String, bool>{};
      final raw = decoded['enabledPlugins'];
      if (raw is! Map<String, Object?>) return const <String, bool>{};
      return <String, bool>{
        for (final entry in raw.entries)
          if (entry.value is bool) entry.key: entry.value! as bool,
      };
    } on FormatException {
      return const <String, bool>{};
    } on FileSystemException {
      return const <String, bool>{};
    }
  }

  String? _resolveHomeDir() {
    try {
      return _platformPaths.homeDir();
    } on Object {
      return null;
    }
  }
}
