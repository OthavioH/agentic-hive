import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/harnesses/harness_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Removes a user-level MCP server from one harness's configuration.
final class RemoveHarnessMcpServerUseCase {
  /// Creates a [RemoveHarnessMcpServerUseCase].
  const new(this._repository);

  final HarnessRepository _repository;

  /// Removes [serverName] from [id]'s configuration.
  Future<Result<HarnessMcpConfigListResponse>> call(
    HarnessId id,
    String serverName,
  ) => _repository.removeMcpServer(id, serverName);
}
