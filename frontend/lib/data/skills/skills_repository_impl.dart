import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/skills/skills_remote_data_source.dart';
import 'package:agentic_hive_frontend/domain/skills/skills_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'skills_repository_impl.g.dart';

/// [SkillsRepository] backed by [SkillsRemoteDataSource].
final class SkillsRepositoryImpl implements SkillsRepository {
  /// Creates a [SkillsRepositoryImpl].
  const new(this._remoteDataSource);

  final SkillsRemoteDataSource _remoteDataSource;

  @override
  Future<Result<HarnessSkillsResponse>> listSkills(SkillsScope scope) =>
      _remoteDataSource.listSkills(scope);

  @override
  Future<Result<HarnessSkillsResponse>> setSkillEnabled(
    SkillsScope scope,
    String skillId, {
    required bool enabled,
  }) => _remoteDataSource.setSkillEnabled(
    scope,
    skillId,
    SetSkillEnabledRequest(enabled: enabled),
  );

  @override
  Future<Result<void>> openSkill(
    SkillsScope scope,
    String skillId,
    SkillOpenTarget target,
  ) => _remoteDataSource.openSkill(
    scope,
    skillId,
    OpenSkillRequest(target: target),
  );
}

/// Provides the [SkillsRepository] implementation.
@riverpod
SkillsRepository skillsRepository(Ref ref) =>
    SkillsRepositoryImpl(ref.watch(skillsRemoteDataSourceProvider));
