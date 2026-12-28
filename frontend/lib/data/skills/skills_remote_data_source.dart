import 'package:agentic_hive_frontend/core/backend/backend_client.dart';
import 'package:agentic_hive_frontend/core/backend/backend_client_provider.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/skills/skills_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'skills_remote_data_source.g.dart';

/// Skill endpoints of chats (`/api/v1/chats/:id/skills`) and harnesses
/// (`/api/v1/harnesses/:id/skills`).
final class SkillsRemoteDataSource {
  /// Creates a [SkillsRemoteDataSource].
  const new(this._client);

  final BackendClient _client;

  static String _path(SkillsScope scope) => switch (scope.chatId) {
    final chatId? => '/api/v1/chats/${Uri.encodeComponent(chatId)}/skills',
    null => '/api/v1/harnesses/${scope.harnessId.wireName}/skills',
  };

  /// Calls `GET .../skills`.
  Future<Result<HarnessSkillsResponse>> listSkills(SkillsScope scope) async =>
      _decode(await _client.getJson(_path(scope)));

  /// Calls `PUT .../skills/:skillId`.
  Future<Result<HarnessSkillsResponse>> setSkillEnabled(
    SkillsScope scope,
    String skillId,
    SetSkillEnabledRequest request,
  ) async => _decode(
    await _client.putJson(
      '${_path(scope)}/${Uri.encodeComponent(skillId)}',
      request.toJson(),
    ),
  );

  /// Calls `POST .../skills/:skillId/open`.
  Future<Result<void>> openSkill(
    SkillsScope scope,
    String skillId,
    OpenSkillRequest request,
  ) async => switch (await _client.postJson(
    '${_path(scope)}/${Uri.encodeComponent(skillId)}/open',
    body: request.toJson(),
  )) {
    Success<JsonMap>() => const Success<void>(null),
    FailureResult<JsonMap>(:final failure) => FailureResult<void>(failure),
  };

  static Result<HarnessSkillsResponse> _decode(Result<JsonMap> result) {
    switch (result) {
      case FailureResult<JsonMap>(:final failure):
        return FailureResult<HarnessSkillsResponse>(failure);
      case Success<JsonMap>(:final value):
        try {
          return Success(HarnessSkillsResponse.fromJson(value));
        } on FormatException catch (error) {
          return FailureResult(
            BackendFailure('Malformed skills payload: ${error.message}'),
          );
        }
    }
  }
}

/// Provides the [SkillsRemoteDataSource].
@riverpod
SkillsRemoteDataSource skillsRemoteDataSource(Ref ref) =>
    SkillsRemoteDataSource(ref.watch(backendClientProvider));
