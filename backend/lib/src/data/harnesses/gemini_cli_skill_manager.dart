import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/config/platform_paths.dart';
import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/harnesses/mcp_config_helpers.dart';
import 'package:agentic_hive_backend/src/data/skills/skill_scan_helpers.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_skill_manager.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// [HarnessSkillManager] for Gemini CLI.
///
/// Discovers workspace `.agents/skills` & `.gemini/skills`, global
/// `.agents/skills` & `~/.gemini/skills`, and extensions in
/// `~/.gemini/extensions/`.
///
/// Verified against Gemini CLI 0.41.2 (`skills.disabled` array in
/// `settings.json`):
/// - Without [folderPath] (Harnesses page), reads/writes
///   `~/.gemini/settings.json` (`SkillReach.allFolders`).
/// - With [folderPath] (chat Tools), reads both user and workspace settings and
///   writes `<folderPath>/.gemini/settings.json` (`SkillReach.thisFolder`).
///   Skills already disabled in user scope are shown read-only with
///   `SkillReach.allFolders` so a folder toggle never mutates global settings.
final class GeminiCliSkillManager implements HarnessSkillManager {
  /// Creates a Gemini CLI skill manager.
  const new({
    required this._platformPaths,
    this._maxSkillFileBytes = defaultMaxSkillFileBytes,
  });

  static const String _userDisabledNote =
      'Disabled for all folders in Gemini CLI user settings. Enable it on '
      'the Harnesses page.';

  final PlatformPaths _platformPaths;
  final int _maxSkillFileBytes;

  @override
  HarnessId get id => HarnessId.geminiCli;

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
    final hasWorkspace = workspace != null && workspace.isNotEmpty;
    if (hasWorkspace) {
      found
        ..addAll(
          scanSkillsRoot(
            context.join(workspace, '.agents', 'skills'),
            SkillOrigin.workspace,
            context,
            maxSkillFileBytes: _maxSkillFileBytes,
          ),
        )
        ..addAll(
          scanSkillsRoot(
            context.join(workspace, '.gemini', 'skills'),
            SkillOrigin.workspace,
            context,
            maxSkillFileBytes: _maxSkillFileBytes,
          ),
        );
    }

    final home = _resolveHomeDir();
    var userDisabled = const <String>{};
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
            context.join(home, '.gemini', 'skills'),
            SkillOrigin.global,
            context,
            maxSkillFileBytes: _maxSkillFileBytes,
          ),
        )
        ..addAll(_scanExtensions(home));

      final userRead = await _readDisabledSkills(
        context.join(home, '.gemini', 'settings.json'),
        'user settings.json',
      );
      userDisabled = userRead.disabled;
      message = userRead.warning;
    }

    var workspaceDisabled = const <String>{};
    if (hasWorkspace) {
      final wsRead = await _readDisabledSkills(
        context.join(workspace, '.gemini', 'settings.json'),
        'workspace settings.json',
      );
      workspaceDisabled = wsRead.disabled;
      message ??= wsRead.warning;
    }

    final defaultReach =
        hasWorkspace ? SkillReach.thisFolder : SkillReach.allFolders;
    final deduped = deduplicateScannedSkills(found, context);
    final items = sortSkills([
      for (final skill in deduped)
        () {
          final disabledInUser = userDisabled.contains(skill.name);
          final disabledInWorkspace = workspaceDisabled.contains(skill.name);
          final lockedByUserScope = hasWorkspace && disabledInUser;
          return SkillInfo(
            id: skillIdForPath(skill.skillFilePath, context),
            name: skill.name,
            description: skill.description,
            origin: skill.origin,
            pluginName: skill.pluginName,
            enabled: !disabledInUser && !disabledInWorkspace,
            canToggle: !lockedByUserScope,
            reach: lockedByUserScope ? SkillReach.allFolders : defaultReach,
            directoryPath: skill.directoryPath,
            skillFilePath: skill.skillFilePath,
            toggleDisabledReason: lockedByUserScope ? _userDisabledNote : null,
          );
        }(),
    ]);

    return Success(
      HarnessSkillsResponse(
        harnessId: id,
        canToggle: true,
        defaultReach: defaultReach,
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
    final context = _platformPaths.context;
    final workspace = folderPath?.trim();
    final hasWorkspace = workspace != null && workspace.isNotEmpty;
    final String settingsPath;
    if (hasWorkspace) {
      settingsPath = context.join(workspace, '.gemini', 'settings.json');
    } else {
      final home = _resolveHomeDir();
      if (home == null || home.isEmpty) {
        return const FailureResult(
          HarnessMcpInstallFailure(
            'Could not locate user home directory for Gemini CLI settings.',
          ),
        );
      }
      settingsPath = context.join(home, '.gemini', 'settings.json');
    }

    final file = File(settingsPath);
    Map<String, Object?> root;
    if (file.existsSync()) {
      try {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is! Map<String, Object?>) {
          return const FailureResult(
            ValidationFailure('Unexpected Gemini CLI settings.json shape.'),
          );
        }
        root = Map<String, Object?>.of(decoded);
      } on FormatException {
        return const FailureResult(
          ValidationFailure('Could not parse Gemini CLI settings.json.'),
        );
      } on FileSystemException catch (e) {
        return FailureResult(
          HarnessMcpInstallFailure(
            'Failed to read Gemini CLI settings.json: ${e.message}',
          ),
        );
      }
    } else {
      root = <String, Object?>{};
    }

    final rawSkills = root['skills'];
    if (rawSkills != null && rawSkills is! Map<String, Object?>) {
      return const FailureResult(
        ValidationFailure('Unexpected Gemini CLI skills configuration shape.'),
      );
    }
    final skillsSection = rawSkills is Map<String, Object?>
        ? Map<String, Object?>.of(rawSkills)
        : <String, Object?>{};
    final rawDisabled = skillsSection['disabled'];
    final disabled = rawDisabled is List<Object?>
        ? rawDisabled.whereType<String>().toList()
        : <String>[];

    if (enabled) {
      disabled.removeWhere((name) => name == skill.name);
    } else if (!disabled.contains(skill.name)) {
      disabled.add(skill.name);
    }

    skillsSection['disabled'] = disabled;
    root['skills'] = skillsSection;

    try {
      const encoder = JsonEncoder.withIndent('  ');
      await writeFileAtomicallyWithBackup(
        settingsPath,
        '${encoder.convert(root)}\n',
      );
      return const Success<void>(null);
    } on FileSystemException catch (e) {
      return FailureResult(
        HarnessMcpInstallFailure(
          'Failed to write Gemini CLI settings.json: ${e.message}',
        ),
      );
    }
  }

  List<ScannedSkill> _scanExtensions(String home) {
    final context = _platformPaths.context;
    final extensionsRootPath = context.join(home, '.gemini', 'extensions');
    final extensionsRoot = Directory(extensionsRootPath);
    if (!extensionsRoot.existsSync()) return const <ScannedSkill>[];

    final List<FileSystemEntity> entries;
    try {
      entries = extensionsRoot.listSync(followLinks: false);
    } on FileSystemException {
      return const <ScannedSkill>[];
    }
    entries.sort(
      (a, b) => context.basename(a.path).compareTo(context.basename(b.path)),
    );

    final found = <ScannedSkill>[];
    for (final entry in entries) {
      final name = context.basename(entry.path);
      if (name.startsWith('.')) continue;
      if (FileSystemEntity.typeSync(entry.path, followLinks: false) !=
          FileSystemEntityType.directory) {
        continue;
      }
      found.addAll(
        scanPluginSkills(
          pluginDirPath: entry.path,
          allowedRootPath: extensionsRootPath,
          pluginName: name,
          pluginEnabled: true,
          context: context,
          maxSkillFileBytes: _maxSkillFileBytes,
        ),
      );
    }
    return found;
  }

  Future<({Set<String> disabled, String? warning})> _readDisabledSkills(
    String path,
    String label,
  ) async {
    final file = File(path);
    if (!file.existsSync()) {
      return (disabled: const <String>{}, warning: null);
    }
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, Object?>) {
        return (
          disabled: const <String>{},
          warning: 'Unexpected Gemini CLI $label shape.',
        );
      }
      final rawSkills = decoded['skills'];
      if (rawSkills is! Map<String, Object?>) {
        return (disabled: const <String>{}, warning: null);
      }
      final rawDisabled = rawSkills['disabled'];
      if (rawDisabled is! List<Object?>) {
        return (disabled: const <String>{}, warning: null);
      }
      return (disabled: rawDisabled.whereType<String>().toSet(), warning: null);
    } on FormatException {
      return (
        disabled: const <String>{},
        warning: 'Could not parse Gemini CLI $label.',
      );
    } on FileSystemException {
      return (
        disabled: const <String>{},
        warning: 'Could not read Gemini CLI $label.',
      );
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
