import 'dart:convert';

import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

JsonMap _overTheWire(JsonMap json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

void main() {
  group('ModelCatalogChangedPayload', () {
    test('round-trips available, unavailable, and listing variants', () {
      const variants = <ModelCatalogResponse>[
        ModelCatalogResponse.available(
          catalog: ModelCatalog(
            nodeType: 'harness.codex',
            models: [CatalogModel(id: 'm1', label: 'M1')],
          ),
        ),
        ModelCatalogResponse.unavailable(
          nodeType: 'harness.codex',
          reason: ModelCatalogUnavailableReason.probeFailed,
          message: 'timeout',
        ),
        ModelCatalogResponse.listing(nodeType: 'harness.codex'),
      ];

      for (final response in variants) {
        final payload = ModelCatalogChangedPayload(
          nodeType: 'harness.codex',
          response: response,
        );
        final wire = _overTheWire(payload.toJson());
        expect(wire['nodeType'], 'harness.codex');
        expect(ModelCatalogChangedPayload.fromJson(wire), payload);
      }
    });

    test('WsMessageType.modelCatalogChanged has expected wire name', () {
      expect(WsMessageType.modelCatalogChanged, 'modelCatalog.changed');
    });
  });
}
