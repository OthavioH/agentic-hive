import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Discovers and switches skills owned by a single CLI harness (ADR 0047).
///
/// One implementation exists per harness; callers look up managers through
/// [HarnessSkillManagerRegistry] rather than switching on [HarnessId].
abstract interface class HarnessSkillManager {
  /// The harness identifier this manager handles.
  HarnessId get id;

  /// Whether this harness genuinely supports enabling/disabling individual
  /// skills without deleting or modifying skill files.
  bool get canToggle;

  /// Lists discovered skills (`workspace`, `global`, `plugin`) for [id] and
  /// optional [folderPath].
  Future<Result<HarnessSkillsResponse>> listSkills({
    required String? executablePath,
    String? folderPath,
  });

  /// Enables or disables [skill] in this harness's own configuration,
  /// preserving everything else in it.
  ///
  /// Only invoked after the caller resolves [skill] from the current
  /// discovered list for [folderPath].
  Future<Result<void>> setSkillEnabled({
    required SkillInfo skill,
    required bool enabled,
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
