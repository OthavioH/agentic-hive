import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/harnesses/harness_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Lists user-level MCP servers configured for one harness with secrets masked.
final class ListHarnessMcpServersUseCase {
  /// Creates a [ListHarnessMcpServersUseCase].
  const new(this._repository);

  final HarnessRepository _repository;

  /// Fetches MCP server configurations for [id].
  Future<Result<HarnessMcpConfigListResponse>> call(HarnessId id) =>
      _repository.listMcpServers(id);
}
