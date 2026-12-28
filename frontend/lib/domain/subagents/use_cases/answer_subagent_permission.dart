import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/subagents/subagent_repository.dart';

/// Answers a pending permission request on a hive subagent.
final class AnswerSubagentPermission {
  /// Creates an [AnswerSubagentPermission] use case.
  const new(this._repository);

  final SubagentRepository _repository;

  /// Submits [optionId] for [requestId] on subagent [id].
  Future<Result<void>> call(String id, String requestId, String optionId) =>
      _repository.answerPermission(id, requestId, optionId);
}
