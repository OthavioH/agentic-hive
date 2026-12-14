import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_events.dart';
import 'package:agentic_hive_backend/src/util/ids.dart';
import 'package:agentic_hive_backend/src/ws/connection_registry.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Model catalog event publisher that broadcasts `modelCatalog.changed` frames.
final class WsModelCatalogEvents implements ModelCatalogEvents {
  /// Creates a publisher that broadcasts through [_registry].
  new(this._registry, {String Function()? generateId})
    : _generateId = generateId ?? randomId;

  final ConnectionRegistry _registry;
  final String Function() _generateId;

  @override
  void catalogChanged(ModelCatalogResponse response) => _registry.broadcast(
    WsEnvelope(
      type: WsMessageType.modelCatalogChanged,
      id: _generateId(),
      payload: ModelCatalogChangedPayload(
        nodeType: modelCatalogNodeType(response),
        response: response,
      ).toJson(),
    ),
  );
}
