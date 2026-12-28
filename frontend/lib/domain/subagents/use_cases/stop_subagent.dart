import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/subagents/subagent_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Stops a running hive subagent without stopping its main agent.
final class StopSubagent {
  /// Creates a [StopSubagent] use case.
  const new(this._repository);

  final SubagentRepository _repository;

  /// Stops subagent [id].
  Future<Result<Subagent>> call(String id) => _repository.stopSubagent(id);
}
