import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/harnesses/harness_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Updates an existing user-level MCP server in one harness's configuration.
final class UpdateHarnessMcpServerUseCase {
  /// Creates an [UpdateHarnessMcpServerUseCase].
  const new(this._repository);

  final HarnessRepository _repository;

  /// Updates [serverName] in [id]'s configuration using [request].
  Future<Result<HarnessMcpConfigListResponse>> call(
    HarnessId id,
    String serverName,
    SaveMcpServerRequest request,
  ) => _repository.updateMcpServer(id, serverName, request);
}
