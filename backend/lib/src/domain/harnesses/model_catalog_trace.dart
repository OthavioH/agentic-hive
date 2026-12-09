import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_repository.dart';

/// Mutable sink filled by a node while listing its Model catalog (ADR 0045).
final class ModelCatalogTrace {
  /// Listing source used by the node.
  ModelCatalogSource source = ModelCatalogSource.acp;

  /// Executable the listing ran; overrides `Node.modelCatalogExecutable` for
  /// the fingerprint.
  String? executable;

  /// Completed phase timings in milliseconds (`spawnMs`, `initializeMs`, etc.).
  final Map<String, int> phasesMs = {};
}
