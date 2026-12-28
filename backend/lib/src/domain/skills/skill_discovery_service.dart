import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Where a discovered `.agents/skills` skill came from.
enum DiscoveredSkillOrigin {
  /// Found under `<workspace>/.agents/skills`.
  workspace,

  /// Found under `<home>/.agents/skills`.
  global,
}

/// A validated skill found on disk in a `.agents/skills` folder.
///
/// Reused by both slash command merging/delivery (`#606`) and the skills
/// management UI (`#611`).
final class DiscoveredSkill {
  /// Creates a discovered skill record.
  const new({
    required this.name,
    required this.description,
    required this.directoryPath,
    required this.skillFilePath,
    required this.origin,
  });

  /// Validated skill name from `SKILL.md` frontmatter.
  final String name;

  /// Description from `SKILL.md` frontmatter, trimmed (`''` when absent).
  final String description;

  /// Canonical path of the skill directory on disk.
  final String directoryPath;

  /// Canonical path of the skill's `SKILL.md` file on disk.
  final String skillFilePath;

  /// Whether the skill came from the workspace or user-home `.agents/skills`.
  final DiscoveredSkillOrigin origin;
}

/// Discovers valid skills from workspace and user-home `.agents/skills`
/// folders without copying or creating any skill files (ADR 0047).
abstract interface class SkillDiscoveryService {
  /// Returns deduplicated valid skills for [workspaceDirectory] (when non-null)
  /// and the user's home directory.
  ///
  /// Workspace skills win over global skills of the same name. Malformed or
  /// unreadable skill folders are skipped without throwing. Skills switched
  /// off in [harnessId] are left out.
  List<DiscoveredSkill> discover({
    String? workspaceDirectory,
    HarnessId? harnessId,
  });
}
