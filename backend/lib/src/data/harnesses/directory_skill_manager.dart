import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/config/platform_paths.dart';
import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/harnesses/mcp_config_helpers.dart';
import 'package:agentic_hive_backend/src/data/skills/skill_scan_helpers.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_skill_commands.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_skill_manager.dart';
import 'package:agentic_hive_backend/src/domain/skills/skill_discovery_service.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;

/// One folder of skills. The harness does not read it itself when `loaded` is
/// `false`; the hive still offers its skills in the `/` menu (ADR 0047).
typedef SkillRoot = ({String path, SkillOrigin origin, bool loaded});

/// Tells whether a skill is switched on.
typedef SkillSwitches = bool Function(ScannedSkill skill);

/// The folders a request is about.
final class SkillScope {
  /// Creates a scope.
  const new({required this.home, required this.workspaces});

  /// The user's home folder, or `null` when unknown.
  final String? home;

  /// The chat's folder, then its parents up to the repository root. Empty for
  /// the user's own skills only.
  final List<String> workspaces;
}

typedef _FoundSkill = ({ScannedSkill skill, bool loaded});

/// Base of the managers of harnesses that read skills from folders and keep
/// their switches in a configuration file.
abstract base class DirectorySkillManager implements HarnessSkillManager {
  /// Creates a manager.
  const new({
    required this.platformPaths,
    this.maxSkillFileBytes = defaultMaxSkillFileBytes,
  });

  /// Home folder and path rules of this platform.
  final PlatformPaths platformPaths;

  /// Upper bound for reading a `SKILL.md`.
  final int maxSkillFileBytes;

  /// Path rules of this platform.
  p.Context get context => platformPaths.context;

  /// Folders to scan, in the harness's own order of precedence.
  List<SkillRoot> skillRoots(SkillScope scope);

  /// Reads the harness's switches. Throws a [FormatException] or a
  /// [FileSystemException] when the configuration cannot be read.
  SkillSwitches readSwitches(SkillScope scope);

  /// Stores a switch. Throws like [readSwitches].
  Future<void> writeSwitch(
    ScannedSkill skill, {
    required bool enabled,
    required SkillScope scope,
  });

  /// Where the switch of a loaded [skill] applies, or `null` without a switch.
  McpServerReach? reachOf(ScannedSkill skill, SkillScope scope);

  /// What the harness identifies a skill by. Later folders do not repeat a
  /// skill that an earlier one has.
  String identityOf(ScannedSkill skill);

  /// Skills shipped by the harness's installed plugins.
  Future<List<ScannedSkill>> scanPlugins(
    SkillScope scope,
    String? executablePath,
  );

  /// Name shown to the user.
  String displayNameOf(ScannedSkill skill) => skill.name;

  /// Whether the harness loads a skill without a valid name in `SKILL.md`,
  /// naming it after its folder.
  bool get allowMissingName => false;

  @override
  Future<Result<HarnessSkillsResponse>> listSkills({
    required String? executablePath,
    String? folderPath,
  }) async {
    final scope = _scopeOf(folderPath);
    final found = await _scanAll(scope, executablePath);
    var switches = _allOn;
    String? message;
    try {
      switches = readSwitches(scope);
    } on FormatException catch (e) {
      message = e.message;
    } on FileSystemException {
      message = 'Could not read the ${id.displayName} configuration.';
    }

    final skills =
        <SkillInfo>[
          for (final (:skill, :loaded) in found)
            SkillInfo(
              id: skillIdForPath(skill.skillFilePath, context),
              name: displayNameOf(skill),
              description: skill.description,
              origin: skill.origin,
              enabled: skill.pluginEnabled && (!loaded || switches(skill)),
              skillFilePath: skill.skillFilePath,
              pluginName: skill.pluginName,
              reach: loaded ? reachOf(skill, scope) : null,
            ),
        ]..sort((a, b) {
          final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
          return byName != 0
              ? byName
              : a.origin.index.compareTo(b.origin.index);
        });
    return Success(
      HarnessSkillsResponse(harnessId: id, skills: skills, message: message),
    );
  }

  @override
  Future<Result<void>> setSkillEnabled({
    required String skillId,
    required bool enabled,
    required String? executablePath,
    String? folderPath,
  }) async {
    final scope = _scopeOf(folderPath);
    final match = (await _scanAll(scope, executablePath))
        .where(
          (found) =>
              skillIdForPath(found.skill.skillFilePath, context) == skillId,
        )
        .firstOrNull;
    if (match == null) {
      return const FailureResult(
        NotFoundFailure('This skill no longer exists. Refresh the list.'),
      );
    }
    if (!match.loaded || reachOf(match.skill, scope) == null) {
      return FailureResult(
        ConflictFailure('${id.displayName} has no switch for this skill.'),
      );
    }
    try {
      await writeSwitch(match.skill, enabled: enabled, scope: scope);
      return const Success<void>(null);
    } on FormatException catch (e) {
      return FailureResult(ConflictFailure(e.message));
    } on FileSystemException catch (e) {
      return FailureResult(
        ConflictFailure(
          'Could not update the ${id.displayName} configuration: ${e.message}',
        ),
      );
    }
  }

  @override
  List<DiscoveredSkill> withoutSwitchedOff(
    List<DiscoveredSkill> skills, {
    String? folderPath,
  }) {
    final scope = _scopeOf(folderPath);
    final SkillSwitches switches;
    try {
      switches = readSwitches(scope);
    } on FormatException {
      return skills;
    } on FileSystemException {
      return skills;
    }
    final loaded = <ScannedSkill>[
      for (final found in _scanFolders(scope))
        if (found.loaded) found.skill,
    ];
    return <DiscoveredSkill>[
      for (final skill in skills)
        if (!_isSwitchedOff(skill, loaded, switches)) skill,
    ];
  }

  bool _isSwitchedOff(
    DiscoveredSkill skill,
    List<ScannedSkill> loaded,
    SkillSwitches switches,
  ) {
    final sameFile = loaded.where(
      (other) => context.equals(other.skillFilePath, skill.skillFilePath),
    );
    if (sameFile.isNotEmpty) return !switches(sameFile.first);
    final key = normalizeSkillCommandKey(skill.name);
    final sameName = loaded.where(
      (other) => normalizeSkillCommandKey(other.name) == key,
    );
    return sameName.isNotEmpty && !sameName.any(switches);
  }

  Future<List<_FoundSkill>> _scanAll(
    SkillScope scope,
    String? executablePath,
  ) async {
    final folders = _scanFolders(scope);
    final paths = {for (final found in folders) found.skill.skillFilePath};
    return <_FoundSkill>[
      ...folders,
      for (final skill in await scanPlugins(scope, executablePath))
        if (paths.add(skill.skillFilePath)) (skill: skill, loaded: true),
    ];
  }

  List<_FoundSkill> _scanFolders(SkillScope scope) {
    final roots = skillRoots(scope);
    final rootPaths = [for (final root in roots) root.path];
    final paths = <String>{};
    final identities = <String>{};
    return <_FoundSkill>[
      for (final root in roots)
        for (final skill in scanSkillsRoot(
          root.path,
          origin: root.origin,
          context: context,
          maxSkillFileBytes: maxSkillFileBytes,
          linkTargets: rootPaths,
          allowMissingName: allowMissingName,
        ))
          if (paths.add(skill.skillFilePath) &&
              identities.add(identityOf(skill)))
            (skill: skill, loaded: root.loaded),
    ];
  }

  SkillScope _scopeOf(String? folderPath) {
    String? home;
    try {
      home = platformPaths.homeDir();
    } on Object {
      home = null;
    }
    final folder = folderPath?.trim() ?? '';
    return SkillScope(
      home: home,
      workspaces: folder.isEmpty
          ? const <String>[]
          : _workspacesFrom(context.normalize(folder), home),
    );
  }

  /// Harnesses also read the skills of the parent folders inside the same
  /// repository.
  List<String> _workspacesFrom(String folder, String? home) {
    final chain = <String>[];
    var current = folder;
    while (home == null || !context.equals(current, home)) {
      chain.add(current);
      final gitPath = context.join(current, '.git');
      if (FileSystemEntity.typeSync(gitPath) != FileSystemEntityType.notFound) {
        return chain;
      }
      final parent = context.dirname(current);
      if (parent == current) break;
      current = parent;
    }
    return <String>[folder];
  }

  static bool _allOn(ScannedSkill _) => true;
}

/// Reads the JSON object at [path]; a missing or empty file is an empty one.
///
/// Throws a [FormatException] with a message for the user when it is not a
/// JSON object, so that it is never overwritten.
Map<String, Object?> readJsonConfig(String path) {
  final file = File(path);
  if (!file.existsSync()) return <String, Object?>{};
  final source = file.readAsStringSync();
  if (source.trim().isEmpty) return <String, Object?>{};
  Object? decoded;
  try {
    decoded = jsonDecode(source);
  } on FormatException {
    decoded = null;
  }
  if (decoded is! Map<String, Object?>) {
    throw FormatException('Could not understand $path. It was not changed.');
  }
  return decoded;
}

/// Applies [update] to the JSON object at [path], keeping everything else, and
/// writes it back atomically with a `.bak` copy.
Future<void> updateJsonConfig(
  String path,
  void Function(Map<String, Object?> root) update,
) async {
  final root = readJsonConfig(path);
  update(root);
  const encoder = JsonEncoder.withIndent('  ');
  await writeFileAtomicallyWithBackup(path, '${encoder.convert(root)}\n');
}

/// Returns [root]`[key]` as an object, creating it when absent. Throws a
/// [FormatException] naming [path] when it holds something else.
Map<String, Object?> jsonSection(
  Map<String, Object?> root,
  String key,
  String path,
) => switch (root[key]) {
  null => root[key] = <String, Object?>{},
  final Map<String, Object?> section => section,
  _ => throw FormatException('Unexpected "$key" in $path. It was not changed.'),
};

/// Adds [value] to, or removes it from, the string list [root]`[key]`.
void setInJsonList(
  Map<String, Object?> root,
  String key,
  String value,
  String path, {
  required bool present,
}) {
  final current = root[key];
  if (current is! List<Object?>?) {
    throw FormatException('Unexpected "$key" in $path. It was not changed.');
  }
  root[key] = <Object?>[
    for (final item in current ?? const <Object?>[])
      if (item != value) item,
    if (present) value,
  ];
}
