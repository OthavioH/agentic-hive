import 'dart:io';

import 'package:agentic_hive_backend/src/config/platform_paths.dart';
import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/harnesses/mcp_config_helpers.dart';
import 'package:agentic_hive_backend/src/data/harnesses/toml_skill_config_helpers.dart';
import 'package:agentic_hive_backend/src/data/skills/skill_scan_helpers.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_skill_manager.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// [HarnessSkillManager] for OpenAI Codex.
///
/// Discovers workspace `.agents/skills`, global `.agents/skills`,
/// `$CODEX_HOME/skills` (including `.system`), and installed plugin skills from
/// `$CODEX_HOME/plugins/cache/`.
///
/// Verified against Codex CLI 0.171.0 (`codex debug prompt-input -c
/// skills.config=...`): switches write `[[skills.config]]` path entries in
/// `$CODEX_HOME/config.toml` (`~/.codex/config.toml`), applying to all folders
/// (ADR 0047).
final class CodexSkillManager implements HarnessSkillManager {
  /// Creates a Codex skill manager.
  new({
    required this._platformPaths,
    this._codexHomeOverride,
    this._environment,
    this._maxSkillFileBytes = defaultMaxSkillFileBytes,
  });

  final PlatformPaths _platformPaths;
  final String? _codexHomeOverride;
  final Map<String, String>? _environment;
  final int _maxSkillFileBytes;

  @override
  HarnessId get id => HarnessId.codex;

  @override
  bool get canToggle => true;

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
      found.addAll(
        scanSkillsRoot(
          context.join(home, '.agents', 'skills'),
          SkillOrigin.global,
          context,
          maxSkillFileBytes: _maxSkillFileBytes,
        ),
      );
    }

    final codexHome = _resolveCodexHome();
    var rules = const <TomlSkillConfigRule>[];
    var pluginsEnabled = const <String, bool>{};

    if (codexHome != null && codexHome.isNotEmpty) {
      found.addAll(
        scanSkillsRoot(
          context.join(codexHome, 'skills'),
          SkillOrigin.global,
          context,
          maxSkillFileBytes: _maxSkillFileBytes,
          includeDotSystem: true,
        ),
      );

      final configFile = File(context.join(codexHome, 'config.toml'));
      if (configFile.existsSync()) {
        try {
          final parsed = parseTomlSkillConfig(await configFile.readAsString());
          rules = parsed.rules;
          pluginsEnabled = parsed.pluginsEnabled;
        } on FileSystemException {
          message = 'Could not read Codex config.toml.';
        }
      }

      found.addAll(_scanPlugins(codexHome, pluginsEnabled));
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
          enabled:
              skill.pluginEnabled &&
              evaluateCodexSkillEnabled(
                rules: rules,
                skillFilePath: skill.skillFilePath,
                skillName: skill.name,
                pathContext: context,
              ),
          canToggle: skill.pluginEnabled,
          reach: skill.pluginEnabled ? SkillReach.allFolders : null,
          directoryPath: skill.directoryPath,
          skillFilePath: skill.skillFilePath,
          toggleDisabledReason: skill.pluginEnabled
              ? null
              : 'Plugin is disabled in Codex.',
        ),
    ]);

    return Success(
      HarnessSkillsResponse(
        harnessId: id,
        canToggle: true,
        defaultReach: SkillReach.allFolders,
        skills: items,
        message: message,
      ),
    );
  }

  @override
  Future<Result<void>> setSkillEnabled({
    required SkillInfo skill,
    required bool enabled,
    String? folderPath,
  }) async {
    final codexHome = _resolveCodexHome();
    if (codexHome == null || codexHome.isEmpty) {
      return const FailureResult(
        HarnessMcpInstallFailure(
          'Could not locate Codex configuration directory.',
        ),
      );
    }

    final configPath = _platformPaths.context.join(codexHome, 'config.toml');
    final file = File(configPath);
    String original;
    try {
      original = file.existsSync() ? await file.readAsString() : '';
    } on FileSystemException catch (e) {
      return FailureResult(
        HarnessMcpInstallFailure('Failed to read Codex config.toml: ${e.message}'),
      );
    }

    final updated = setTomlSkillEnabled(
      original,
      skillFilePath: skill.skillFilePath,
      enabled: enabled,
      pathContext: _platformPaths.context,
    );
    try {
      await writeFileAtomicallyWithBackup(configPath, updated);
      return const Success<void>(null);
    } on FileSystemException catch (e) {
      return FailureResult(
        HarnessMcpInstallFailure(
          'Failed to update Codex config.toml: ${e.message}',
        ),
      );
    }
  }

  List<ScannedSkill> _scanPlugins(
    String codexHome,
    Map<String, bool> pluginsEnabled,
  ) {
    final context = _platformPaths.context;
    final cacheRootPath = context.join(codexHome, 'plugins', 'cache');
    final cacheRoot = Directory(cacheRootPath);
    if (!cacheRoot.existsSync()) return const <ScannedSkill>[];

    final skills = <ScannedSkill>[];
    final List<FileSystemEntity> marketplaces;
    try {
      marketplaces = cacheRoot.listSync(followLinks: false);
    } on FileSystemException {
      return const <ScannedSkill>[];
    }

    marketplaces.sort(
      (a, b) => context.basename(a.path).compareTo(context.basename(b.path)),
    );

    for (final marketplace in marketplaces) {
      final marketplaceName = context.basename(marketplace.path);
      if (marketplaceName.startsWith('.')) continue;
      if (FileSystemEntity.typeSync(marketplace.path, followLinks: false) !=
          FileSystemEntityType.directory) {
        continue;
      }

      final List<FileSystemEntity> plugins;
      try {
        plugins = Directory(marketplace.path).listSync(followLinks: false);
      } on FileSystemException {
        continue;
      }
      plugins.sort(
        (a, b) => context.basename(a.path).compareTo(context.basename(b.path)),
      );

      for (final plugin in plugins) {
        final pluginName = context.basename(plugin.path);
        if (pluginName.startsWith('.')) continue;
        if (FileSystemEntity.typeSync(plugin.path, followLinks: false) !=
            FileSystemEntityType.directory) {
          continue;
        }
        final pluginId = '$pluginName@$marketplaceName';
        final isEnabled = pluginsEnabled[pluginId] ?? true;

        final List<FileSystemEntity> versions;
        try {
          versions = Directory(plugin.path).listSync(followLinks: false)
            ..sort(
              (a, b) =>
                  context.basename(b.path).compareTo(context.basename(a.path)),
            );
        } on FileSystemException {
          continue;
        }
        final latestVersion = versions
            .where(
              (e) =>
                  !context.basename(e.path).startsWith('.') &&
                  FileSystemEntity.typeSync(e.path, followLinks: false) ==
                      FileSystemEntityType.directory,
            )
            .firstOrNull;
        if (latestVersion == null) continue;

        skills.addAll(
          scanPluginSkills(
            pluginDirPath: latestVersion.path,
            allowedRootPath: cacheRootPath,
            pluginName: pluginName,
            pluginEnabled: isEnabled,
            context: context,
            maxSkillFileBytes: _maxSkillFileBytes,
          ),
        );
      }
    }
    return skills;
  }

  String? _resolveCodexHome() {
    if (_codexHomeOverride != null) return _codexHomeOverride;
    final env = _environment ?? Platform.environment;
    final codexHome = env['CODEX_HOME']?.trim();
    if (codexHome != null && codexHome.isNotEmpty) return codexHome;
    final home = _resolveHomeDir();
    if (home == null || home.isEmpty) return null;
    return _platformPaths.context.join(home, '.codex');
  }

  String? _resolveHomeDir() {
    try {
      return _platformPaths.homeDir();
    } on Object {
      return null;
    }
  }
}
