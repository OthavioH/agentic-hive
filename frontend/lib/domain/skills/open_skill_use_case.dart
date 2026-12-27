import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/skills/skills_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Opens the folder or the `SKILL.md` of a skill on this computer.
final class OpenSkillUseCase {
  /// Creates a [OpenSkillUseCase].
  const new(this._repository);

  final SkillsRepository _repository;

  /// Opens the folder or the `SKILL.md` of a skill on this computer.
  Future<Result<void>> call(
    SkillsScope scope,
    String skillId,
    SkillOpenTarget target,
  ) => _repository.openSkill(scope, skillId, target);
}
