import 'dart:convert';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/nodes/codex_model_list.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

void main() {
  group('parseCodexModelListPage', () {
    test('parses single page with models, effort levels, and isDefault', () {
      const fixture = '''
{
  "data": [
    {
      "id": "gpt-6-luna",
      "model": "gpt-6-luna",
      "displayName": "GPT-6-Luna",
      "hidden": false,
      "supportedReasoningEfforts": [
        {"reasoningEffort": "none", "description": "No reasoning"},
        {"reasoningEffort": "minimal", "description": "Minimal"},
        {"reasoningEffort": "low", "description": "Fast"},
        {"reasoningEffort": "medium", "description": "Balanced"},
        {"reasoningEffort": "high", "description": "Thorough"},
        {"reasoningEffort": "xhigh", "description": "Extra high"},
        {"reasoningEffort": "max", "description": "Maximum"},
        {"reasoningEffort": "custom", "description": "Custom"}
      ],
      "defaultReasoningEffort": "medium",
      "isDefault": true
    },
    {
      "id": "gpt-5-mini",
      "model": "gpt-5-mini",
      "displayName": "GPT-5 Mini",
      "hidden": false,
      "supportedReasoningEfforts": [
        {"reasoningEffort": "low", "description": "Fast"},
        {"reasoningEffort": "high", "description": "Thorough"}
      ],
      "isDefault": false
    }
  ],
  "nextCursor": null
}
''';
      final result = parseCodexModelListPage(
        jsonDecode(fixture) as Map<String, Object?>,
      );

      final page = (result as Success<CodexModelListPage>).value;
      expect(page.nextCursor, isNull);
      expect(page.defaultModelId, 'gpt-6-luna');
      expect(page.models, [
        const CatalogModel(
          id: 'gpt-6-luna',
          label: 'GPT-6-Luna',
          levels: [
            EffortLevel(id: 'none', label: 'None'),
            EffortLevel(id: 'minimal', label: 'Minimal'),
            EffortLevel(id: 'low', label: 'Low'),
            EffortLevel(id: 'medium', label: 'Medium'),
            EffortLevel(id: 'high', label: 'High'),
            EffortLevel(id: 'xhigh', label: 'Extra high'),
            EffortLevel(id: 'max', label: 'Max'),
            EffortLevel(id: 'custom', label: 'custom'),
          ],
        ),
        const CatalogModel(
          id: 'gpt-5-mini',
          label: 'GPT-5 Mini',
          levels: [
            EffortLevel(id: 'low', label: 'Low'),
            EffortLevel(id: 'high', label: 'High'),
          ],
        ),
      ]);
    });

    test('returns nextCursor when present and non-empty', () {
      const fixture = '''
{
  "data": [
    {"id": "m1", "displayName": "M1"}
  ],
  "nextCursor": "c1"
}
''';
      final result = parseCodexModelListPage(
        jsonDecode(fixture) as Map<String, Object?>,
      );

      final page = (result as Success<CodexModelListPage>).value;
      expect(page.nextCursor, 'c1');
      expect(page.models.map((m) => m.id), ['m1']);
    });

    test(
      'treats missing or empty supportedReasoningEfforts as empty levels',
      () {
        const fixture = '''
{
  "data": [
    {"id": "no-efforts"},
    {"id": "empty-efforts", "supportedReasoningEfforts": []},
    {"id": "non-list-efforts", "supportedReasoningEfforts": "invalid"}
  ],
  "nextCursor": ""
}
''';
        final result = parseCodexModelListPage(
          jsonDecode(fixture) as Map<String, Object?>,
        );

        final page = (result as Success<CodexModelListPage>).value;
        expect(page.nextCursor, isNull);
        expect(page.models, [
          const CatalogModel(id: 'no-efforts', label: 'no-efforts'),
          const CatalogModel(id: 'empty-efforts', label: 'empty-efforts'),
          const CatalogModel(id: 'non-list-efforts', label: 'non-list-efforts'),
        ]);
      },
    );

    test(
      'falls back to model when id missing and to id when displayName missing',
      () {
        const fixture = '''
{
  "data": [
    {"model": "fallback-model"},
    {"id": "", "model": "empty-id-fallback", "displayName": ""},
    {"displayName": "No ID or Model"}
  ]
}
''';
        final result = parseCodexModelListPage(
          jsonDecode(fixture) as Map<String, Object?>,
        );

        final page = (result as Success<CodexModelListPage>).value;
        expect(page.models, [
          const CatalogModel(id: 'fallback-model', label: 'fallback-model'),
          const CatalogModel(
            id: 'empty-id-fallback',
            label: 'empty-id-fallback',
          ),
        ]);
      },
    );

    test('returns failure when data is missing or not a list', () {
      expect(
        parseCodexModelListPage(const <String, Object?>{}),
        isA<FailureResult<CodexModelListPage>>().having(
          (r) => r.failure,
          'failure',
          isA<NodeExecutionFailure>().having(
            (f) => f.message,
            'message',
            'malformed model/list result',
          ),
        ),
      );
      expect(
        parseCodexModelListPage(const <String, Object?>{'data': 'not-a-list'}),
        isA<FailureResult<CodexModelListPage>>(),
      );
    });

    test('returns null defaultModelId when no model has isDefault true', () {
      const fixture = '''
{
  "data": [
    {"id": "a", "displayName": "A", "isDefault": false},
    {"id": "b", "displayName": "B"}
  ]
}
''';
      final result = parseCodexModelListPage(
        jsonDecode(fixture) as Map<String, Object?>,
      );

      final page = (result as Success<CodexModelListPage>).value;
      expect(page.defaultModelId, isNull);
    });
  });
}
