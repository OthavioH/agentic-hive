import 'dart:convert';

import 'package:acp_client/acp_client.dart';
import 'package:test/test.dart';

import 'acp_capture.dart';

String _fixtureLine(String direction, Map<String, Object?> message) =>
    jsonEncode({'direction': direction, 'message': message});

String? _sanitize(
  String direction,
  Map<String, Object?> message, {
  Map<String, String> replacements = const {},
}) => sanitizeAcpCaptureLine(
  _fixtureLine(direction, message),
  replacements: replacements,
);

Map<String, Object?> _sessionUpdate(String kind) => {
  'jsonrpc': '2.0',
  'method': 'session/update',
  'params': {
    'sessionId': 's1',
    'update': {'sessionUpdate': kind},
  },
};

void main() {
  group('encodeAcpCaptureLine', () {
    test('wraps the wire message with its direction', () {
      const raw = AcpRawLine(
        AcpLineDirection.outgoing,
        '{"jsonrpc":"2.0","id":1,"method":"initialize"}',
      );

      expect(
        encodeAcpCaptureLine(raw),
        _fixtureLine('outgoing', {
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'initialize',
        }),
      );
    });
  });

  group('sanitizeAcpCaptureLine', () {
    test('drops available_commands_update', () {
      expect(
        _sanitize('incoming', _sessionUpdate('available_commands_update')),
        isNull,
      );
    });

    test('drops user_message_chunk (echoed prompt)', () {
      expect(
        _sanitize('incoming', _sessionUpdate('user_message_chunk')),
        isNull,
      );
    });

    test('keeps agent_message_chunk', () {
      final message = _sessionUpdate('agent_message_chunk');

      expect(_sanitize('incoming', message), _fixtureLine('incoming', message));
    });

    test('replaces every outgoing session/prompt text with <prompt>', () {
      final line = _sanitize('outgoing', {
        'jsonrpc': '2.0',
        'id': 3,
        'method': 'session/prompt',
        'params': {
          'sessionId': 's1',
          'prompt': [
            {'type': 'text', 'text': 'secret instructions'},
            {'type': 'text', 'text': 'more secret'},
          ],
        },
      });

      expect(line, contains('"text":"<prompt>"'));
      expect(line, isNot(contains('secret')));
      expect(RegExp('"<prompt>"').allMatches(line!), hasLength(2));
    });

    test('removes _meta keys nested deep in the message', () {
      final line = _sanitize('incoming', {
        'jsonrpc': '2.0',
        'id': 2,
        'result': {
          'sessionId': 's1',
          '_meta': {'tier': 'pro'},
          'configOptions': [
            {
              'id': 'model',
              '_meta': {'account': 'a@b'},
            },
          ],
        },
      });

      expect(line, isNot(contains('_meta')));
      expect(line, isNot(contains('tier')));
      expect(line, isNot(contains('account')));
      expect(line, contains('"sessionId":"s1"'));
    });

    test('redacts session/new mcpServers env values', () {
      final line = _sanitize('outgoing', {
        'jsonrpc': '2.0',
        'id': 2,
        'method': 'session/new',
        'params': {
          'cwd': '/work',
          'mcpServers': [
            {
              'name': 'hive',
              'command': 'hive-mcp',
              'args': <String>[],
              'env': [
                {'name': 'TOKEN', 'value': 'abc123'},
              ],
            },
          ],
        },
      });

      expect(line, contains('{"name":"TOKEN","value":"<redacted>"}'));
      expect(line, isNot(contains('abc123')));
      expect(line, contains('"name":"hive"'));
    });

    test('replaces the longest replacement key first', () {
      const workspace = r'C:\Users\Ots\AppData\Local\acp-smoke-1';
      const home = r'C:\Users\Ots';

      final line = _sanitize(
        'incoming',
        {
          'jsonrpc': '2.0',
          'method': 'session/update',
          'params': {
            'sessionId': 's1',
            'update': {
              'sessionUpdate': 'tool_call',
              'toolCallId': 't1',
              'title': 'Write $workspace\\smoke.txt',
              'rawInput': {'cwd': home},
            },
          },
        },
        replacements: const {workspace: '<workspace>', home: '<home>'},
      );

      expect(line, contains(r'Write <workspace>\\smoke.txt'));
      expect(line, contains('"cwd":"<home>"'));
      expect(line, isNot(contains('Ots')));
    });

    test('keeps an unknown method unchanged', () {
      final message = {
        'jsonrpc': '2.0',
        'id': 9,
        'method': 'vendor/custom',
        'params': {'value': 'kept'},
      };

      expect(_sanitize('incoming', message), _fixtureLine('incoming', message));
    });

    test('returns null for malformed JSON', () {
      expect(
        sanitizeAcpCaptureLine('{"direction":"incoming",', replacements: {}),
        isNull,
      );
    });

    test('returns null for a line without a message object', () {
      expect(
        sanitizeAcpCaptureLine(
          '{"direction":"incoming"}',
          replacements: const {},
        ),
        isNull,
      );
    });

    test('is idempotent', () {
      final once = _sanitize(
        'outgoing',
        {
          'jsonrpc': '2.0',
          'id': 2,
          'method': 'session/new',
          'params': {
            'cwd': r'C:\Users\Ots\tmp',
            '_meta': {'tier': 'pro'},
            'mcpServers': [
              {
                'name': 'hive',
                'env': [
                  {'name': 'K', 'value': 'v'},
                ],
              },
            ],
          },
        },
        replacements: const {r'C:\Users\Ots\tmp': '<workspace>'},
      );

      expect(
        sanitizeAcpCaptureLine(
          once!,
          replacements: const {r'C:\Users\Ots\tmp': '<workspace>'},
        ),
        once,
      );
    });
  });
}
