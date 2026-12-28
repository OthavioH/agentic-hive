import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/harnesses/harness_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Adds a user-level MCP server to one harness's configuration.
final class AddHarnessMcpServerUseCase {
  /// Creates an [AddHarnessMcpServerUseCase].
  const new(this._repository);

  final HarnessRepository _repository;

  /// Saves [request] into [id]'s configuration.
  Future<Result<HarnessMcpConfigListResponse>> call(
    HarnessId id,
    SaveMcpServerRequest request,
  ) => _repository.addMcpServer(id, request);
}
