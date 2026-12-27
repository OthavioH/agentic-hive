import 'package:agentic_hive_backend/src/config/platform_paths.dart';
import 'package:agentic_hive_backend/src/data/skills/skill_scan_helpers.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_skill_manager.dart';
import 'package:agentic_hive_backend/src/domain/skills/skill_discovery_service.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

export 'package:agentic_hive_backend/src/data/skills/skill_scan_helpers.dart'
    show defaultMaxSkillFileBytes;

/// Reads skills from `<workspace>/.agents/skills` and `<home>/.agents/skills`
/// using [PlatformPaths] for cross-platform home resolution and path rules.
final class LocalAgentsSkillDiscoveryService implements SkillDiscoveryService {
  /// Creates a local `.agents/skills` discovery service.
  const new({
    required this._platformPaths,
    this._managers,
    this._maxSkillFileBytes = defaultMaxSkillFileBytes,
  });

  final PlatformPaths _platformPaths;
  final HarnessSkillManagerRegistry? _managers;
  final int _maxSkillFileBytes;

  @override
  List<DiscoveredSkill> discover({
    String? workspaceDirectory,
    HarnessId? harnessId,
  }) {
    final context = _platformPaths.context;
    final seen = <String>{};
    final skills = <DiscoveredSkill>[];

    void scanRoot(String rootDir, DiscoveredSkillOrigin origin) {
      final skillsRoot = context.join(rootDir, '.agents', 'skills');
      final scannedOrigin = switch (origin) {
        DiscoveredSkillOrigin.workspace => SkillOrigin.workspace,
        DiscoveredSkillOrigin.global => SkillOrigin.global,
      };
      for (final skill in scanSkillsRoot(
        skillsRoot,
        origin: scannedOrigin,
        context: context,
        maxSkillFileBytes: _maxSkillFileBytes,
      )) {
        if (seen.add(skill.name.toLowerCase())) {
          skills.add(
            DiscoveredSkill(
              name: skill.name,
              description: skill.description,
              directoryPath: skill.directoryPath,
              skillFilePath: skill.skillFilePath,
              origin: origin,
            ),
          );
        }
      }
    }

    final workspace = workspaceDirectory?.trim();
    if (workspace != null && workspace.isNotEmpty) {
      scanRoot(workspace, DiscoveredSkillOrigin.workspace);
    }

    final home = _resolveHomeDir();
    if (home != null && home.isNotEmpty) {
      scanRoot(home, DiscoveredSkillOrigin.global);
    }

    skills.sort((a, b) {
      final byLower = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      return byLower != 0 ? byLower : a.name.compareTo(b.name);
    });
    final manager = harnessId == null ? null : _managers?[harnessId];
    return List<DiscoveredSkill>.unmodifiable(
      manager?.withoutSwitchedOff(skills, folderPath: workspaceDirectory) ??
          skills,
    );
  }

  String? _resolveHomeDir() {
    try {
      return _platformPaths.homeDir();
    } on Object {
      return null;
    }
  }
}
