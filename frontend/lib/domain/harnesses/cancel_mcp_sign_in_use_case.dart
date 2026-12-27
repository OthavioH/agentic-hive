import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/harnesses/harness_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Cancels an active MCP server sign-in attempt and awaits confirmed exit.
final class CancelMcpSignInUseCase {
  /// Creates a [CancelMcpSignInUseCase].
  const new(this._repository);

  final HarnessRepository _repository;

  /// Cancels sign-in for [serverName] in [id].
  Future<Result<McpSignInState>> call(HarnessId id, String serverName) =>
      _repository.cancelMcpSignIn(id, serverName);
}
