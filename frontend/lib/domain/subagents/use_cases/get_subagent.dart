import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/subagents/subagent_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Loads a hive subagent and its read-only session blocks.
final class GetSubagent {
  /// Creates a [GetSubagent] use case.
  const new(this._repository);

  final SubagentRepository _repository;

  /// Fetches [id].
  Future<Result<SubagentDetail>> call(String id) => _repository.getSubagent(id);
}
