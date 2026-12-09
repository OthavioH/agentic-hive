import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Extracts the harness `nodeType` from any [ModelCatalogResponse] variant.
String modelCatalogNodeType(ModelCatalogResponse response) =>
    switch (response) {
      ModelCatalogAvailable(:final catalog) => catalog.nodeType,
      ModelCatalogUnavailable(:final nodeType) => nodeType,
      ModelCatalogListing(:final nodeType) => nodeType,
    };

/// Domain event sink for Model catalog updates (ADR 0045).
abstract interface class ModelCatalogEvents {
  /// Broadcasts that a harness's Model catalog changed or a cold listing
  /// failed.
  void catalogChanged(ModelCatalogResponse response);
}
