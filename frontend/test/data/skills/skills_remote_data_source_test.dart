import 'package:agentic_hive_frontend/core/backend/backend_client.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/skills/skills_remote_data_source.dart';
import 'package:agentic_hive_frontend/data/skills/skills_repository_impl.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('calls the chat or harness routes with the skill id only', () async {
    final client = _RecordingClient();
    final repository = SkillsRepositoryImpl(SkillsRemoteDataSource(client));
    const chat = (harnessId: HarnessId.codex, chatId: 'c1');
    const harness = (harnessId: HarnessId.codex, chatId: null);

    final listed = await repository.listSkills(chat);
    expect(listed.valueOrNull?.harnessId, HarnessId.codex);
    await repository.listSkills(harness);
    await repository.setSkillEnabled(harness, 'id', enabled: false);
    final opened = await repository.openSkill(
      chat,
      'id',
      SkillOpenTarget.skillFile,
    );
    expect(opened.isSuccess, isTrue);
    expect(client.calls, <Object>[
      'GET /api/v1/chats/c1/skills null',
      'GET /api/v1/harnesses/codex/skills null',
      'PUT /api/v1/harnesses/codex/skills/id {enabled: false}',
      'POST /api/v1/chats/c1/skills/id/open {target: skill_file}',
    ]);
  });
}

final class _RecordingClient implements BackendClient {
  final List<String> calls = <String>[];

  Future<Result<JsonMap>> _record(String method, String path, Object? body) {
    calls.add('$method $path $body');
    return Future.value(
      Success(
        const HarnessSkillsResponse(
          harnessId: HarnessId.codex,
          skills: <SkillInfo>[],
        ).toJson(),
      ),
    );
  }

  @override
  Future<Result<JsonMap>> getJson(String path, {Duration? timeout}) =>
      _record('GET', path, null);

  @override
  Future<Result<JsonMap>> putJson(String path, JsonMap body) =>
      _record('PUT', path, body);

  @override
  Future<Result<JsonMap>> postJson(
    String path, {
    JsonMap? body,
    Duration? timeout,
  }) => _record('POST', path, body);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
