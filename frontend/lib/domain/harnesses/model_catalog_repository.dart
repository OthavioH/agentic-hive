import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Reads the model and effort catalog offered by a harness node type.
abstract interface class ModelCatalogRepository {
  /// Fetches the catalog for [nodeType], forcing a live probe when [refresh]
  /// is true.
  Future<Result<ModelCatalogResponse>> read(
    String nodeType, {
    required bool refresh,
  });

  /// Fetches the effort levels for [modelId] on [nodeType].
  Future<Result<ModelEffortsResponse>> readEfforts(
    String nodeType,
    String modelId,
  );
}
