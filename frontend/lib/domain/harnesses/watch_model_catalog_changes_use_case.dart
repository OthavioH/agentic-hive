import 'package:agentic_hive_frontend/domain/harnesses/model_catalog_changes_source.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Subscribes to live model catalog updates from the backend.
final class WatchModelCatalogChanges {
  /// Creates a [WatchModelCatalogChanges] use case backed by [_source].
  const new(this._source);

  final ModelCatalogChangesSource _source;

  /// Returns a stream of [ModelCatalogChangedPayload] events.
  Stream<ModelCatalogChangedPayload> call() => _source.changes;
}
