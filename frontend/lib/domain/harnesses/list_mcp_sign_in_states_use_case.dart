import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/harnesses/harness_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Lists active and latest completed MCP server sign-in states for a harness.
final class ListMcpSignInStatesUseCase {
  /// Creates a [ListMcpSignInStatesUseCase].
  const new(this._repository);

  final HarnessRepository _repository;

  /// Returns sign-in states for [id].
  Future<Result<List<McpSignInState>>> call(HarnessId id) =>
      _repository.listMcpSignInStates(id);
}
