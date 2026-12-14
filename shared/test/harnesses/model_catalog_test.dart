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

    test('round-trips available with stale and refreshing flags', () {
      const response = ModelCatalogResponse.available(
        catalog: ModelCatalog(
          nodeType: 'harness.codex',
          models: [CatalogModel(id: 'm1', label: 'M1')],
        ),
        stale: true,
        refreshing: true,
      );

      final wire = _overTheWire(response.toJson());
      expect(wire['stale'], isTrue);
      expect(wire['refreshing'], isTrue);
      expect(ModelCatalogResponse.fromJson(wire), response);
    });

    test(
      'decodes legacy available JSON without stale or refreshing as false',
      () {
        final legacyWire = <String, Object?>{
          'status': 'available',
          'catalog': <String, Object?>{
            'nodeType': 'harness.codex',
            'models': [
              <String, Object?>{'id': 'm1', 'label': 'M1'},
            ],
          },
        };

        final decoded = ModelCatalogResponse.fromJson(legacyWire);
        expect(
          decoded,
          const ModelCatalogResponse.available(
            catalog: ModelCatalog(
              nodeType: 'harness.codex',
              models: [CatalogModel(id: 'm1', label: 'M1')],
            ),
          ),
        );
        final available = decoded as ModelCatalogAvailable;
        expect(available.stale, isFalse);
        expect(available.refreshing, isFalse);
      },
    );

    test('round-trips listing union arm', () {
      const response = ModelCatalogResponse.listing(
        nodeType: 'harness.claude_code',
      );

      final wire = _overTheWire(response.toJson());
      expect(wire['status'], 'listing');
      expect(wire['nodeType'], 'harness.claude_code');
      expect(ModelCatalogResponse.fromJson(wire), response);
    });

    test('CatalogModel defaults levelsKnown to true and round-trips false', () {
      final legacyModel = CatalogModel.fromJson(const <String, Object?>{
        'id': 'm1',
        'label': 'M1',
      });
      expect(legacyModel.levelsKnown, isTrue);

      const unknownLevels = CatalogModel(
        id: 'm2',
        label: 'M2',
        levelsKnown: false,
      );
      final wire = _overTheWire(unknownLevels.toJson());
      expect(wire['levelsKnown'], isFalse);
      expect(CatalogModel.fromJson(wire), unknownLevels);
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

  group('ModelEffortsResponse', () {
    test('round-trips available with levels and empty levels', () {
      const withLevels = ModelEffortsResponse.available(
        nodeType: 'harness.claude_code',
        modelId: 'opus',
        levels: [
          EffortLevel(id: 'low', label: 'Low'),
          EffortLevel(id: 'high', label: 'High'),
        ],
      );
      final wireWithLevels = _overTheWire(withLevels.toJson());
      expect(wireWithLevels['status'], 'available');
      expect(wireWithLevels['nodeType'], 'harness.claude_code');
      expect(wireWithLevels['modelId'], 'opus');
      expect(ModelEffortsResponse.fromJson(wireWithLevels), withLevels);

      const emptyLevels = ModelEffortsResponse.available(
        nodeType: 'harness.antigravity',
        modelId: 'gemini-4-orchestrator',
      );
      final wireEmpty = _overTheWire(emptyLevels.toJson());
      expect(wireEmpty['status'], 'available');
      expect(wireEmpty['levels'], isEmpty);
      expect(ModelEffortsResponse.fromJson(wireEmpty), emptyLevels);
    });

    test('round-trips unavailable for every reason', () {
      const expectedWire = {
        ModelCatalogUnavailableReason.adapterMissing: 'adapter_missing',
        ModelCatalogUnavailableReason.notSignedIn: 'not_signed_in',
        ModelCatalogUnavailableReason.probeFailed: 'probe_failed',
        ModelCatalogUnavailableReason.empty: 'empty',
      };

      for (final reason in ModelCatalogUnavailableReason.values) {
        final response = ModelEffortsResponse.unavailable(
          nodeType: 'harness.codex',
          modelId: 'gpt-5.6-terra',
          reason: reason,
          message: reason == ModelCatalogUnavailableReason.probeFailed
              ? 'timed out'
              : null,
        );

        final wire = _overTheWire(response.toJson());
        expect(wire['status'], 'unavailable');
        expect(wire['nodeType'], 'harness.codex');
        expect(wire['modelId'], 'gpt-5.6-terra');
        expect(wire['reason'], expectedWire[reason]);
        expect(ModelEffortsResponse.fromJson(wire), response);
      }
    });
  });
}
