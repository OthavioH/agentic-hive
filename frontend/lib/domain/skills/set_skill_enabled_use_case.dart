import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/skills/skills_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Switches one skill in the harness configuration.
final class SetSkillEnabledUseCase {
  /// Creates a [SetSkillEnabledUseCase].
  const new(this._repository);

  final SkillsRepository _repository;

  /// Switches one skill in the harness configuration.
  Future<Result<HarnessSkillsResponse>> call(
    SkillsScope scope,
    String skillId, {
    required bool enabled,
  }) => _repository.setSkillEnabled(scope, skillId, enabled: enabled);
}
