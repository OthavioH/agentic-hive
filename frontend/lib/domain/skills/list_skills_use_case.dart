import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/skills/skills_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Lists the skills of a chat or harness.
final class ListSkillsUseCase {
  /// Creates a [ListSkillsUseCase].
  const new(this._repository);

  final SkillsRepository _repository;

  /// Lists the skills of a chat or harness.
  Future<Result<HarnessSkillsResponse>> call(SkillsScope scope) =>
      _repository.listSkills(scope);
}
