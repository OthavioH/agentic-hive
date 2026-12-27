import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/config/platform_paths.dart';
import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/skills/skill_scan_helpers.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_skill_manager.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// [HarnessSkillManager] for Antigravity CLI (`agy`).
///
/// Discovers workspace `.agents/skills`, global `.agents/skills`,
/// `~/.gemini/antigravity-cli/skills`, and installed plugins reported by
/// `agy plugin list --json` (falling back to local plugin folders when the CLI
/// is unavailable).
///
/// Verified against Antigravity CLI 1.6.4: there is no per-skill
/// enable/disable CLI command or `settings.json` toggle (`agy plugin disable`
/// toggles entire plugins, and we never rewrite user `SKILL.md` frontmatter),
/// so [canToggle] is `false`.
final class AntigravitySkillManager implements HarnessSkillManager {
  /// Creates an Antigravity skill manager.
  const new({
    required this._platformPaths,
    required this._processRunner,
    this._listTimeout = const Duration(seconds: 10),
    this._maxSkillFileBytes = defaultMaxSkillFileBytes,
  });

  static const String _unsupportedReason =
      'Antigravity CLI has no per-skill switch. Manage skills or plugins '
      'directly in Antigravity.';

  final PlatformPaths _platformPaths;
  final ProcessRunner _processRunner;
  final Duration _listTimeout;
  final int _maxSkillFileBytes;

  @override
  HarnessId get id => HarnessId.antigravity;

  @override
  bool get canToggle => false;

  @override
  Future<Result<HarnessSkillsResponse>> listSkills({
    required String? executablePath,
    String? folderPath,
  }) async {
    final context = _platformPaths.context;
    final found = <ScannedSkill>[];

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
            context.join(home, '.gemini', 'antigravity-cli', 'skills'),
            SkillOrigin.global,
            context,
            maxSkillFileBytes: _maxSkillFileBytes,
          ),
        )
        ..addAll(await _scanPlugins(home, executablePath));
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
      ),
    );
  }

  @override
  Future<Result<void>> setSkillEnabled({
    required SkillInfo skill,
    required bool enabled,
    String? folderPath,
  }) async => const FailureResult(ValidationFailure(_unsupportedReason));

  Future<List<ScannedSkill>> _scanPlugins(
    String home,
    String? executablePath,
  ) async {
    final context = _platformPaths.context;
    final allowedRoots = <String>[
      context.join(home, '.gemini', 'config', 'plugins'),
      context.join(home, '.gemini', 'antigravity-cli', 'plugins'),
    ];
    final cliPlugins = executablePath == null
        ? null
        : await _readPluginsFromCli(executablePath);
    if (cliPlugins != null) {
      final skills = <ScannedSkill>[];
      for (final plugin in cliPlugins) {
        final allowedRoot = allowedRoots.firstWhere(
          (root) => _isWithinOrEqual(plugin.path, root),
          orElse: () => '',
        );
        if (allowedRoot.isEmpty) continue;
        skills.addAll(
          scanPluginSkills(
            pluginDirPath: plugin.path,
            allowedRootPath: allowedRoot,
            pluginName: plugin.name,
            pluginEnabled: plugin.enabled,
            context: context,
            maxSkillFileBytes: _maxSkillFileBytes,
          ),
        );
      }
      return skills;
    }

    final skills = <ScannedSkill>[];
    for (final rootPath in allowedRoots) {
      final rootDir = Directory(rootPath);
      if (!rootDir.existsSync()) continue;
      final List<FileSystemEntity> entries;
      try {
        entries = rootDir.listSync(followLinks: false);
      } on FileSystemException {
        continue;
      }
      entries.sort(
        (a, b) => context.basename(a.path).compareTo(context.basename(b.path)),
      );
      for (final entry in entries) {
        final pluginName = context.basename(entry.path);
        if (pluginName.startsWith('.')) continue;
        if (FileSystemEntity.typeSync(entry.path, followLinks: false) !=
            FileSystemEntityType.directory) {
          continue;
        }
        skills.addAll(
          scanPluginSkills(
            pluginDirPath: entry.path,
            allowedRootPath: rootPath,
            pluginName: pluginName,
            pluginEnabled: true,
            context: context,
            maxSkillFileBytes: _maxSkillFileBytes,
          ),
        );
      }
    }
    return skills;
  }

  Future<List<({String name, String path, bool enabled})>?> _readPluginsFromCli(
    String executablePath,
  ) async {
    final result = await _processRunner.run(
      executablePath,
      const <String>['plugin', 'list', '--json'],
      timeout: _listTimeout,
    );
    if (result.timedOut || result.launchError != null || result.exitCode != 0) {
      return null;
    }
    try {
      final decoded = jsonDecode(result.stdout);
      if (decoded is! List<Object?>) return null;
      final plugins = <({String name, String path, bool enabled})>[];
      for (final item in decoded) {
        if (item is! Map<String, Object?>) continue;
        final name = item['name'];
        final path = item['path'];
        if (name is! String || name.trim().isEmpty) continue;
        if (path is! String || path.trim().isEmpty) continue;
        plugins.add((
          name: name.trim(),
          path: path.trim(),
          enabled: item['enabled'] != false,
        ));
      }
      return plugins;
    } on FormatException {
      return null;
    }
  }

  bool _isWithinOrEqual(String candidatePath, String rootPath) {
    final context = _platformPaths.context;
    try {
      final rootDir = Directory(rootPath);
      final candidateDir = Directory(candidatePath);
      if (!rootDir.existsSync() || !candidateDir.existsSync()) return false;
      final resolvedRoot = context.normalize(rootDir.resolveSymbolicLinksSync());
      final resolvedCandidate = context.normalize(
        candidateDir.resolveSymbolicLinksSync(),
      );
      return context.equals(resolvedRoot, resolvedCandidate) ||
          context.isWithin(resolvedRoot, resolvedCandidate);
    } on FileSystemException {
      return false;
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
