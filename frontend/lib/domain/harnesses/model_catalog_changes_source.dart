import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Live feed of model catalog updates emitted by the backend.
abstract interface class ModelCatalogChangesSource {
  /// Emits a [ModelCatalogChangedPayload] each time the backend updates a
  /// harness model catalog.
  Stream<ModelCatalogChangedPayload> get changes;
}
