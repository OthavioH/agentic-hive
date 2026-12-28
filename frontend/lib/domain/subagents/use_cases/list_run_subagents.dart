import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/subagents/subagent_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Lists hive subagents started in a workflow run (optionally for one node).
final class ListRunSubagents {
  /// Creates a [ListRunSubagents] use case.
  const new(this._repository);

  final SubagentRepository _repository;

  /// Lists subagents for [runId].
  Future<Result<List<Subagent>>> call(
    String runId, {
    String? nodeId,
    int? attempt,
  }) => _repository.listRunSubagents(runId, nodeId: nodeId, attempt: attempt);
}
