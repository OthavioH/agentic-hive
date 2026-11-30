import 'dart:convert';

import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/domain/nodes/acp_log_filter.dart';
import 'package:test/test.dart';

AcpRawLine _in(Map<String, Object?> message) =>
    AcpRawLine(AcpLineDirection.incoming, jsonEncode(message));

AcpRawLine _out(Map<String, Object?> message) =>
    AcpRawLine(AcpLineDirection.outgoing, jsonEncode(message));

AcpRawLine _update(String kind) => _in({
  'method': 'session/update',
  'params': {
    'update': {'sessionUpdate': kind},
  },
});

void main() {
  late AcpLogFilter filter;

  setUp(() => filter = AcpLogFilter());

  final prompt = _out({
    'id': 2,
    'method': 'session/prompt',
    'params': {
      'prompt': [
        {'type': 'text', 'text': 'SECRET PROMPT'},
      ],
    },
  });

  test('never stores outgoing lines, so the prompt echo is dropped', () {
    expect(filter.filter(prompt), isNull);
    expect(
      filter.filter(_out({'id': 100, 'result': <String, Object?>{}})),
      isNull,
    );
  });

  for (final kind in [
    'available_commands_update',
    'user_message_chunk',
    'usage_update',
  ]) {
    test('drops $kind', () => expect(filter.filter(_update(kind)), isNull));
  }

  test('keeps other session updates', () {
    expect(filter.filter(_update('agent_message_chunk')), isNotNull);
    expect(filter.filter(_in({'method': 'session/update'})), isNotNull);
  });

  test('keeps only the prompt response, without _meta at any depth', () {
    // Before the prompt, no response is kept, not even one without an id.
    expect(
      filter.filter(
        _in({
          'id': 0,
          'result': {
            '_meta': {'tier': 'pro'},
          },
        }),
      ),
      isNull,
    );
    expect(filter.filter(_in({'result': <String, Object?>{}})), isNull);
    filter.filter(prompt);
    expect(
      filter.filter(_in({'id': 1, 'result': <String, Object?>{}})),
      isNull,
    );

    final kept = filter.filter(
      _in({
        'id': 2,
        'result': {
          'stopReason': 'end_turn',
          'nested': [
            {
              '_meta': {'tier': 'pro'},
              'a': 1,
            },
          ],
          '_meta': {'tier': 'pro'},
        },
      }),
    );

    expect(jsonDecode(kept!), {
      'id': 2,
      'result': {
        'stopReason': 'end_turn',
        'nested': [
          {'a': 1},
        ],
      },
    });
  });

  test('keeps agent requests, even with the id of the prompt', () {
    filter.filter(prompt);

    expect(
      filter.filter(
        _in({'id': 2, 'method': 'session/request_permission', 'params': {}}),
      ),
      isNotNull,
    );
  });

  test('drops other notifications and lines that are not JSON objects', () {
    expect(filter.filter(_in({'method': 'account/info'})), isNull);
    for (final line in ['tier: pro plan', '[1]', '']) {
      expect(
        filter.filter(AcpRawLine(AcpLineDirection.incoming, line)),
        isNull,
      );
    }
  });
}
