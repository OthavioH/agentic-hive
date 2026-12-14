import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/harnesses/model_catalog_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Fetches the effort levels supported by a specific harness model.
final class GetModelEffortsUseCase {
  /// Creates a [GetModelEffortsUseCase].
  const new(this._repository);

  final ModelCatalogRepository _repository;

  /// Reads effort levels for [modelId] on [nodeType].
  Future<Result<ModelEffortsResponse>> call(String nodeType, String modelId) =>
      _repository.readEfforts(nodeType, modelId);
}
