import 'package:agentic_hive_backend/src/domain/nodes/antigravity_model_listing.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

void main() {
  group('parseAgyModels', () {
    test(
      'groups effort variants under base id and sorts levels minimal..max',
      () {
        const stdout =
            'gemini-4-neon-high\tGemini 4 Neon (High)\n'
            'gemini-4-neon-low\tGemini 4 Neon (Low)\n'
            'gemini-4-neon-medium\tGemini 4 Neon (Medium)\n'
            'gemini-4-hydrogen-max\tGemini 4 Hydrogen (Max)\n'
            'gemini-4-hydrogen-high\tGemini 4 Hydrogen (High)\n'
            'gemini-4-hydrogen-xhigh\tGemini 4 Hydrogen (XHigh)\n';

        final catalog = parseAgyModels(
          stdout,
          nodeType: NodeTypeId.antigravity,
        );

        expect(catalog, isNotNull);
        expect(catalog!.nodeType, NodeTypeId.antigravity);
        expect(catalog.defaultModelId, isNull);
        expect(catalog.models.map((m) => m.id).toList(), [
          'gemini-4-neon',
          'gemini-4-hydrogen',
        ]);
        expect(catalog.models[0].label, 'Gemini 4 Neon');
        expect(catalog.models[0].levelsKnown, isTrue);
        expect(catalog.models[0].levels, const [
          EffortLevel(id: 'low', label: 'Low'),
          EffortLevel(id: 'medium', label: 'Medium'),
          EffortLevel(id: 'high', label: 'High'),
        ]);
        expect(catalog.models[1].label, 'Gemini 4 Hydrogen');
        expect(catalog.models[1].levels, const [
          EffortLevel(id: 'high', label: 'High'),
          EffortLevel(id: 'xhigh', label: 'XHigh'),
          EffortLevel(id: 'max', label: 'Max'),
        ]);
      },
    );

    test('supports minimal and max levels and distinct level sets', () {
      const stdout =
          'fast-model-max\tFast Model (Max)\n'
          'fast-model-minimal\tFast Model (Minimal)\n'
          'tiny-model-low\tTiny Model (Low)\n';

      final catalog = parseAgyModels(stdout, nodeType: NodeTypeId.antigravity)!;

      expect(catalog.models[0].levels, const [
        EffortLevel(id: 'minimal', label: 'Minimal'),
        EffortLevel(id: 'max', label: 'Max'),
      ]);
      expect(catalog.models[1].levels, const [
        EffortLevel(id: 'low', label: 'Low'),
      ]);
    });

    test('keeps Orchestrator (Neon/Carbon/Argon) as separate models', () {
      const stdout =
          'gemini-pro-orchestrator-neon\tOrchestrator (Neon)\n'
          'gemini-pro-orchestrator-carbon\tOrchestrator (Carbon)\n'
          'gemini-pro-orchestrator-argon\tOrchestrator (Argon)\n';

      final catalog = parseAgyModels(stdout, nodeType: NodeTypeId.antigravity)!;

      expect(catalog.models.length, 3);
      expect(catalog.models.map((m) => m.id).toList(), [
        'gemini-pro-orchestrator-neon',
        'gemini-pro-orchestrator-carbon',
        'gemini-pro-orchestrator-argon',
      ]);
      expect(catalog.models.map((m) => m.label).toList(), [
        'Orchestrator (Neon)',
        'Orchestrator (Carbon)',
        'Orchestrator (Argon)',
      ]);
      for (final model in catalog.models) {
        expect(model.levels, isEmpty);
        expect(model.levelsKnown, isTrue);
      }
    });

    test(
      'requires matching id suffix and parenthetical level case-insensitively',
      () {
        const stdout =
            'x-high\tX (Low)\n'
            'y-high\tY\n'
            'z-HIGH\tZ (high)\n';

        final catalog = parseAgyModels(
          stdout,
          nodeType: NodeTypeId.antigravity,
        )!;

        expect(catalog.models.map((m) => m.id).toList(), [
          'x-high',
          'y-high',
          'z',
        ]);
        expect(catalog.models[0].levels, isEmpty);
        expect(catalog.models[0].label, 'X (Low)');
        expect(catalog.models[1].levels, isEmpty);
        expect(catalog.models[1].label, 'Y');
        expect(catalog.models[2].label, 'Z');
        expect(catalog.models[2].levels, const [
          EffortLevel(id: 'high', label: 'high'),
        ]);
      },
    );

    test('ignores banners, blank lines, bad lines, and handles CRLF', () {
      const stdout =
          'Fetching available models...\r\n'
          '\r\n'
          '   \tMissing Id\r\n'
          'no-tab-here\r\n'
          'bad id\tHas Space\r\n'
          'empty-name\t   \r\n'
          'claude-sonnet\tClaude Sonnet\r\n';

      final catalog = parseAgyModels(stdout, nodeType: NodeTypeId.antigravity)!;

      expect(catalog.models, const [
        CatalogModel(id: 'claude-sonnet', label: 'Claude Sonnet'),
      ]);
    });

    test('returns null on empty output or banner only', () {
      expect(parseAgyModels('', nodeType: NodeTypeId.antigravity), isNull);
      expect(
        parseAgyModels(
          'Fetching available models...\n\n',
          nodeType: NodeTypeId.antigravity,
        ),
        isNull,
      );
    });

    test('preserves first-appearance order, merges plain+variant, '
        'deduplicates levels', () {
      const stdout =
          'alpha-high\tAlpha (High)\n'
          'alpha-high\tAlpha (High)\n'
          'plain-mid\tPlain Mid\n'
          'alpha\tAlpha Plain\n'
          'beta\tBeta\n'
          'beta-low\tBeta (Low)\n';

      final catalog = parseAgyModels(stdout, nodeType: 'custom_node')!;

      expect(catalog.nodeType, 'custom_node');
      expect(catalog.defaultModelId, isNull);
      expect(catalog.models.map((m) => m.id).toList(), [
        'alpha',
        'plain-mid',
        'beta',
      ]);
      expect(catalog.models[0].label, 'Alpha');
      expect(catalog.models[0].levels, const [
        EffortLevel(id: 'high', label: 'High'),
      ]);
      expect(catalog.models[1].label, 'Plain Mid');
      expect(catalog.models[1].levels, isEmpty);
      expect(catalog.models[2].label, 'Beta');
      expect(catalog.models[2].levels, const [
        EffortLevel(id: 'low', label: 'Low'),
      ]);
    });
  });
}
