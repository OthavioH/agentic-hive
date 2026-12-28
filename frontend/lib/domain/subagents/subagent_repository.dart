import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Repository port for reading, watching, and stopping hive subagents
/// (ADR 0052).
abstract interface class SubagentRepository {
  /// Fetches a subagent and its persisted transcript blocks.
  Future<Result<SubagentDetail>> getSubagent(String id);

  /// Lists subagents started in workflow [runId], optionally filtered by
  /// [nodeId] and [attempt].
  Future<Result<List<Subagent>>> listRunSubagents(
    String runId, {
    String? nodeId,
    int? attempt,
  });

  /// Requests stopping a running subagent [id].
  Future<Result<Subagent>> stopSubagent(String id);

  /// Answers a pending permission request [requestId] on subagent [id].
  Future<Result<void>> answerPermission(
    String id,
    String requestId,
    String optionId,
  );

  /// Broadcast stream of live `subagent.event` WebSocket messages.
  Stream<SubagentEventPayload> watchEvents();
}
