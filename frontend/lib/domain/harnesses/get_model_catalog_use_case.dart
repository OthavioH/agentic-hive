import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/harnesses/model_catalog_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Fetches the model and effort catalog for a harness node type.
final class GetModelCatalogUseCase {
  /// Creates a [GetModelCatalogUseCase].
  const new(this._repository);

  final ModelCatalogRepository _repository;

  /// Reads the catalog for [nodeType], forcing a live probe when [refresh]
  /// is true.
  Future<Result<ModelCatalogResponse>> call(
    String nodeType, {
    bool refresh = false,
  }) => _repository.read(nodeType, refresh: refresh);
}
