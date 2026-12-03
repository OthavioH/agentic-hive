import 'dart:convert';

import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

JsonMap _overTheWire(JsonMap json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

void main() {
  group('ModelCatalogResponse', () {
    test('round-trips available union arm with nested models and levels', () {
      const response = ModelCatalogResponse.available(
        catalog: ModelCatalog(
          nodeType: 'harness.antigravity',
          defaultModelId: 'gemini-4-neon',
          models: [
            CatalogModel(
              id: 'gemini-4-neon',
              label: 'Gemini 4 Neon',
              levels: [
                EffortLevel(id: 'low', label: 'Low'),
                EffortLevel(id: 'high', label: 'High'),
              ],
            ),
            CatalogModel(
              id: 'gemini-4-orchestrator',
              label: 'Gemini 4 Orchestrator',
            ),
          ],
        ),
      );

      final wire = _overTheWire(response.toJson());
      expect(wire['status'], 'available');
      final catalogJson = wire['catalog']! as Map<String, Object?>;
      expect(catalogJson['nodeType'], 'harness.antigravity');
      expect(catalogJson['defaultModelId'], 'gemini-4-neon');

      final decoded = ModelCatalogResponse.fromJson(wire);
      expect(decoded, response);
    });

    test('round-trips unavailable union arm for every reason', () {
      const expectedWire = {
        ModelCatalogUnavailableReason.adapterMissing: 'adapter_missing',
        ModelCatalogUnavailableReason.notSignedIn: 'not_signed_in',
        ModelCatalogUnavailableReason.probeFailed: 'probe_failed',
        ModelCatalogUnavailableReason.empty: 'empty',
      };

      for (final reason in ModelCatalogUnavailableReason.values) {
        final response = ModelCatalogResponse.unavailable(
          nodeType: 'harness.codex',
          reason: reason,
          message: reason == ModelCatalogUnavailableReason.probeFailed
              ? 'timed out'
              : null,
        );

        final wire = _overTheWire(response.toJson());
        expect(wire['status'], 'unavailable');
        expect(wire['reason'], expectedWire[reason]);
        expect(ModelCatalogResponse.fromJson(wire), response);
      }
    });
  });

  group('ModelCatalog helpers', () {
    const catalog = ModelCatalog(
      nodeType: 'harness.claude_code',
      defaultModelId: 'default',
      models: [
        CatalogModel(
          id: 'default',
          label: 'Default',
          levels: [
            EffortLevel(id: 'default', label: 'Default'),
            EffortLevel(id: 'high', label: 'High'),
          ],
        ),
        CatalogModel(
          id: 'sonnet',
          label: 'Sonnet',
          levels: [EffortLevel(id: 'medium', label: 'Medium')],
        ),
        CatalogModel(id: 'orchestrator', label: 'Orchestrator'),
      ],
    );

    test('levelsFor returns levels for explicit or default model id', () {
      expect(catalog.levelsFor('sonnet'), const [
        EffortLevel(id: 'medium', label: 'Medium'),
      ]);
      expect(catalog.levelsFor(null), const [
        EffortLevel(id: 'default', label: 'Default'),
        EffortLevel(id: 'high', label: 'High'),
      ]);
      expect(catalog.levelsFor('unknown'), isEmpty);
      expect(catalog.levelsFor('orchestrator'), isEmpty);

      const noDefault = ModelCatalog(
        nodeType: 'harness.codex',
        models: [CatalogModel(id: 'm1', label: 'M1')],
      );
      expect(noDefault.levelsFor(null), isEmpty);
    });

    test('offersModel checks model membership', () {
      expect(catalog.offersModel('sonnet'), isTrue);
      expect(catalog.offersModel('unknown'), isFalse);
    });

    test(
      'offersEffort checks effort membership on explicit or default model',
      () {
        expect(catalog.offersEffort('sonnet', 'medium'), isTrue);
        expect(catalog.offersEffort('sonnet', 'high'), isFalse);
        expect(catalog.offersEffort(null, 'high'), isTrue);
        expect(catalog.offersEffort(null, 'medium'), isFalse);
        expect(catalog.offersEffort('unknown', 'high'), isFalse);
      },
    );
  });
}
