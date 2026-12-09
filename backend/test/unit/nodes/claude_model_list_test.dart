import 'dart:convert';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/nodes/claude_model_list.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

void main() {
  test('claudeListModelsRequestLine encodes list_models control_request', () {
    final line = claudeListModelsRequestLine();
    expect(line, endsWith('\n'));
    final decoded = jsonDecode(line.trimRight()) as Map<String, Object?>;
    expect(decoded, <String, Object?>{
      'type': 'control_request',
      'request_id': claudeListModelsRequestId,
      'request': <String, Object?>{'subtype': 'list_models'},
    });
  });

  group('parseClaudeModelList', () {
    test('parses normal list with effort levels and defaultModelId', () {
      const stdout = '''
{"type":"control_response","response":{"subtype":"success","request_id":"hive-list-models","response":{"models":[{"value":"default","displayName":"Default (recommended)","supportsEffort":true,"supportedEffortLevels":["low","medium","high","xhigh","max"]},{"value":"opus","displayName":"Opus","supportsEffort":true,"supportedEffortLevels":["high","custom"]}]}}}
''';

      final result = parseClaudeModelList(stdout);
      expect(result, isA<Success<ModelCatalog>>());
      final catalog = (result as Success<ModelCatalog>).value;
      expect(catalog.nodeType, NodeTypeId.claudeCode);
      expect(catalog.defaultModelId, 'default');
      expect(catalog.models, const <CatalogModel>[
        CatalogModel(
          id: 'default',
          label: 'Default (recommended)',
          levels: <EffortLevel>[
            EffortLevel(id: 'low', label: 'Low'),
            EffortLevel(id: 'medium', label: 'Medium'),
            EffortLevel(id: 'high', label: 'High'),
            EffortLevel(id: 'xhigh', label: 'Extra high'),
            EffortLevel(id: 'max', label: 'Max'),
          ],
        ),
        CatalogModel(
          id: 'opus',
          label: 'Opus',
          levels: <EffortLevel>[
            EffortLevel(id: 'high', label: 'High'),
            EffortLevel(id: 'custom', label: 'custom'),
          ],
        ),
      ]);
    });

    test('handles models without effort and without default entry', () {
      const stdout = '''
{"type":"control_response","response":{"subtype":"success","request_id":"hive-list-models","response":{"models":[{"value":"haiku","displayName":"Haiku","supportsEffort":false,"supportedEffortLevels":["low"]},{"value":"sonnet","displayName":"","supportsEffort":true}]}}}
''';

      final result = parseClaudeModelList(stdout);
      expect(result, isA<Success<ModelCatalog>>());
      final catalog = (result as Success<ModelCatalog>).value;
      expect(catalog.defaultModelId, isNull);
      expect(catalog.models, const <CatalogModel>[
        CatalogModel(id: 'haiku', label: 'Haiku'),
        CatalogModel(id: 'sonnet', label: 'sonnet'),
      ]);
    });

    test('ignores non-JSON and unrelated JSON lines before response', () {
      const stdout = '''
not json at all

{"type":"system","subtype":"init"}
{"type":"control_response","response":{"subtype":"success","request_id":"hive-list-models","response":{"models":[{"value":"default","displayName":"Default"}]}}}
''';

      final result = parseClaudeModelList(stdout);
      expect(result, isA<Success<ModelCatalog>>());
      final catalog = (result as Success<ModelCatalog>).value;
      expect(catalog.models.single.id, 'default');
    });

    test('returns failure on error control_response', () {
      const stdout = '''
{"type":"control_response","response":{"subtype":"error","request_id":"hive-list-models","error":"Unsupported control request subtype: list_models"}}
''';

      final result = parseClaudeModelList(stdout);
      expect(result.failureOrNull, isA<NodeExecutionFailure>());
      expect(result.failureOrNull!.message, contains('error control_response'));
    });

    test('returns no control_response on malformed, empty, or wrong id', () {
      for (final stdout in <String>[
        '{"type":"control_res',
        '',
        '''
{"type":"control_response","response":{"subtype":"success","request_id":"other-id","response":{"models":[{"value":"a"}]}}}
''',
      ]) {
        final result = parseClaudeModelList(stdout);
        expect(result.failureOrNull, isA<NodeExecutionFailure>());
        expect(result.failureOrNull!.message, 'no control_response');
      }
    });

    test('returns no models when models list is empty', () {
      const stdout = '''
{"type":"control_response","response":{"subtype":"success","request_id":"hive-list-models","response":{"models":[]}}}
''';

      final result = parseClaudeModelList(stdout);
      expect(result.failureOrNull, isA<NodeExecutionFailure>());
      expect(result.failureOrNull!.message, 'no models');
    });
  });
}
