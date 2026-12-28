import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/subagents/subagents_remote_data_source.dart';
import 'package:agentic_hive_frontend/domain/subagents/subagent_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// [SubagentRepository] backed by [SubagentsRemoteDataSource] and live
/// `subagent.event` WebSocket messages.
final class SubagentRepositoryImpl implements SubagentRepository {
  /// Creates a [SubagentRepositoryImpl].
  const new({required this._remoteDataSource, required this._eventsStream});

  final SubagentsRemoteDataSource _remoteDataSource;
  final Stream<SubagentEventPayload> _eventsStream;

  @override
  Future<Result<SubagentDetail>> getSubagent(String id) =>
      _remoteDataSource.getSubagent(id);

  @override
  Future<Result<List<Subagent>>> listRunSubagents(
    String runId, {
    String? nodeId,
    int? attempt,
  }) => _remoteDataSource.listRunSubagents(
    runId,
    nodeId: nodeId,
    attempt: attempt,
  );

  @override
  Future<Result<Subagent>> stopSubagent(String id) =>
      _remoteDataSource.stopSubagent(id);

  @override
  Future<Result<void>> answerPermission(
    String id,
    String requestId,
    String optionId,
  ) => _remoteDataSource.answerPermission(
    id,
    requestId,
    AnswerChatPermissionRequest(optionId: optionId),
  );

  @override
  Stream<SubagentEventPayload> watchEvents() => _eventsStream;
}
