import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_elicitation_parser.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

ParsedChatElicitation _parse(Map<String, Object?> params) =>
    parseChatElicitation(
      AcpAgentRequest.fromJsonRpc('elicitation/create', params)
          as AcpQuestionRequest,
    );

// Shapes taken from test/fixtures/acp/captures.
void main() {
  test('Claude Code AskUserQuestion becomes native questions', () {
    final parsed = _parse({
      'mode': 'form',
      'sessionId': 'sess-1',
      'message': 'Please answer the following questions.',
      'requestedSchema': {
        'type': 'object',
        'properties': {
          'question_0': {
            'type': 'string',
            'title': 'Color',
            'description': 'Which color?',
            'oneOf': [
              {'const': 'red', 'title': 'red'},
              {'const': 'blue', 'title': 'blue'},
            ],
          },
          'question_0_custom': {'type': 'string', 'title': 'Other'},
          'question_1': {
            'type': 'array',
            'title': 'Sizes',
            'description': 'Which sizes?',
            'items': {
              'anyOf': [
                {'const': 'S', 'title': 'S'},
                {'const': 'M', 'title': 'M'},
              ],
            },
          },
        },
      },
    });

    expect(parsed, isA<ParsedNativeQuestions>());
    final native = parsed as ParsedNativeQuestions;
    expect(native.questions.map((q) => q.question), [
      'Which color?',
      'Which sizes?',
    ]);
    expect(native.questions.first.suggestions, ['red', 'blue']);

    final encoded = native.encodeAnswers(['red', 'S, M']);
    expect(encoded.content, {
      'question_0': 'red',
      'question_1': ['S', 'M'],
    });
    expect(encoded.record.map((e) => e.value), ['red', 'S, M']);
  });

  test('Codex "None of the above" sends the custom answer as a note', () {
    final parsed = _parse({
      'sessionId': 'sess-1',
      'mode': 'form',
      'message': 'Which color?',
      'requestedSchema': {
        'type': 'object',
        'properties': {
          'question_0': {
            'title': 'Which color?',
            'type': 'string',
            'oneOf': [
              {'const': 'red', 'title': 'red'},
              {'const': 'None of the above', 'title': 'None of the above'},
            ],
          },
          'question_0_note': {'type': 'string', 'title': 'Note'},
        },
      },
      '_meta': {
        'codex': {'delivery': 'async'},
      },
    });

    final native = parsed as ParsedNativeQuestions;
    expect(native.isAsync, isTrue);
    expect(native.questions.single.suggestions, ['red']);
    expect(native.encodeAnswers(['green']).content, {
      'question_0': 'None of the above',
      'question_0_note': 'green',
    });
  });

  group('MCP form', () {
    final form = _parse({
      'mode': 'form',
      'sessionId': 'sess-1',
      'message': 'Pick a color',
      'requestedSchema': {
        'type': 'object',
        'properties': {
          'color': {
            'type': 'string',
            'title': 'Color',
            'enum': ['red', 'blue'],
          },
          'count': {'type': 'integer', 'title': 'How many', 'minimum': 1},
          'rush': {'type': 'boolean', 'title': 'Rush', 'default': false},
          'apiKey': {'type': 'string', 'title': 'API key'},
        },
        'required': ['color'],
      },
    }) as ParsedChatForm;

    test('maps each schema type to a field', () {
      expect(form.fields.map((f) => f.type), [
        ChatFormFieldType.choice,
        ChatFormFieldType.integer,
        ChatFormFieldType.boolean,
        ChatFormFieldType.text,
      ]);
      expect(form.fields.first.required, isTrue);
      expect(form.fields.last.sensitive, isTrue);
    });

    test('rejects a missing required field', () {
      expect(form.validateAndEncode({'count': 2}).isFailure, isTrue);
    });

    test('encodes values and hides sensitive ones in the record', () {
      final result = form.validateAndEncode({
        'color': 'red',
        'count': '2',
        'rush': true,
        'apiKey': 'sk-secret',
      });
      final encoded = result.valueOrNull!;
      expect(encoded.content, {
        'color': 'red',
        'count': 2,
        'rush': true,
        'apiKey': 'sk-secret',
      });
      final apiKey = encoded.record.last;
      expect(apiKey.sensitive, isTrue);
      expect(apiKey.value, isEmpty);
    });

    test('a rejected choice does not quote the submitted value', () {
      final result = form.validateAndEncode({'color': 'sk-secret'});
      expect(result.failureOrNull?.message, isNot(contains('sk-secret')));
    });

    test('rejects a number below the minimum', () {
      expect(
        form.validateAndEncode({'color': 'red', 'count': 0}).isFailure,
        isTrue,
      );
    });
  });

  test('a url elicitation is unsupported', () {
    expect(
      _parse({'mode': 'url', 'message': 'Sign in', 'url': 'https://x'}),
      isA<ParsedUnsupportedElicitation>(),
    );
  });
}
