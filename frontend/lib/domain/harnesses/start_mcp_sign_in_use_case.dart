import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/harnesses/harness_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Starts browser-based sign-in for one MCP server through its harness CLI.
final class StartMcpSignInUseCase {
  /// Creates a [StartMcpSignInUseCase].
  const new(this._repository);

  final HarnessRepository _repository;

  /// Starts sign-in for [serverName] in [id], optionally scoped to [chatId].
  Future<Result<McpSignInState>> call(
    HarnessId id,
    String serverName, {
    String? chatId,
  }) => _repository.startMcpSignIn(id, serverName, chatId: chatId);
}
