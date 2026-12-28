import 'package:agentic_hive_frontend/domain/harnesses/harness_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Subscribes to live MCP server sign-in state transitions.
final class WatchMcpSignInUpdatesUseCase {
  /// Creates a [WatchMcpSignInUpdatesUseCase].
  const new(this._repository);

  final HarnessRepository _repository;

  /// Returns the broadcast stream of [McpSignInState] updates.
  Stream<McpSignInState> call() => _repository.watchMcpSignInUpdates();
}
