import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/skills/skill_discovery_service.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Lists and switches the skills of a single CLI harness (ADR 0047).
///
/// One implementation exists per harness; callers look managers up through
/// [HarnessSkillManagerRegistry] rather than switching on [HarnessId].
abstract interface class HarnessSkillManager {
  /// The harness this manager handles.
  HarnessId get id;

  /// Lists the skills found on disk for [folderPath], or only the user's own
  /// skills when it is `null`.
  Future<Result<HarnessSkillsResponse>> listSkills({
    required String? executablePath,
    String? folderPath,
  });

  /// Switches the skill [skillId] in the harness's own configuration,
  /// preserving everything else in it.
  ///
  /// [skillId] is resolved against freshly discovered skills.
  Future<Result<void>> setSkillEnabled({
    required String skillId,
    required bool enabled,
    required String? executablePath,
    String? folderPath,
  });

  /// Returns [skills] without the ones switched off in this harness, so the
  /// `/` menu does not offer them again.
  List<DiscoveredSkill> withoutSwitchedOff(
    List<DiscoveredSkill> skills, {
    String? folderPath,
  });
}

/// Registry of [HarnessSkillManager]s keyed by [HarnessId].
final class HarnessSkillManagerRegistry {
  /// Creates a registry from [managers].
  new(Iterable<HarnessSkillManager> managers)
    : _byId = {for (final manager in managers) manager.id: manager};

  final Map<HarnessId, HarnessSkillManager> _byId;

  /// Returns the manager for [id], or `null` if unsupported.
  HarnessSkillManager? operator [](HarnessId id) => _byId[id];
}
