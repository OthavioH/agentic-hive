import 'dart:async';
import 'dart:convert';

import 'package:acp_client/acp_client.dart';
import 'package:test/test.dart';

import 'support/in_memory_pipe.dart';

void main() {
  late InMemoryPipe pipe;

  setUp(() => pipe = InMemoryPipe());
  tearDown(() => pipe.dispose());

  JsonRpcConnection connect({
    JsonRpcRequestHandler? onRequest,
    JsonRpcNotificationHandler? onNotification,
  }) => JsonRpcConnection(
    input: pipe.input,
    output: pipe.output,
    onRequest: onRequest,
    onNotification: onNotification,
  );

  test('writes a request as one JSON line with incrementing ids', () async {
    final connection = connect();
    final first = connection.sendRequest('ping', {'a': 1});
    final second = connection.sendRequest('pong');

    expect(jsonDecode(await pipe.nextLine()), {
      'jsonrpc': '2.0',
      'id': 0,
      'method': 'ping',
      'params': {'a': 1},
    });
    expect(await pipe.nextMessage(), {
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'pong',
    });
    pipe
      ..reply(0, 'a')
      ..reply(1, 'b');
    expect(await first, 'a');
    expect(await second, 'b');
    await connection.close();
  });

  test('a response split across two chunks completes the call', () async {
    final connection = connect();
    final result = connection.sendRequest('ping');
    await pipe.nextLine();

    pipe
      ..sendBytes(utf8.encode('{"jsonrpc":"2.0","id":0,"result":{"ok":'))
      ..sendBytes(utf8.encode('true}}\n'));

    expect(await result, {'ok': true});
    await connection.close();
  });

  test('two responses in one chunk complete both calls out of order', () async {
    final connection = connect();
    final first = connection.sendRequest('a');
    final second = connection.sendRequest('b');
    await pipe.nextLine();
    await pipe.nextLine();

    pipe.sendBytes(
      utf8.encode(
        '{"jsonrpc":"2.0","id":1,"result":"second"}\n'
        '{"jsonrpc":"2.0","id":0,"result":"first"}\n',
      ),
    );

    expect(await first, 'first');
    expect(await second, 'second');
    await connection.close();
  });

  test('a multi-byte UTF-8 character split across chunks decodes', () async {
    final connection = connect();
    final result = connection.sendRequest('ping');
    await pipe.nextLine();

    final bytes = utf8.encode('{"jsonrpc":"2.0","id":0,"result":"é€"}\n');
    final cut = bytes.indexOf(0xC3) + 1; // splits the two bytes of "é"
    pipe
      ..sendBytes(bytes.sublist(0, cut))
      ..sendBytes(bytes.sublist(cut));

    expect(await result, 'é€');
    await connection.close();
  });

  test('CRLF line endings are accepted', () async {
    final connection = connect();
    final result = connection.sendRequest('ping');
    await pipe.nextLine();

    pipe.sendBytes(utf8.encode('{"jsonrpc":"2.0","id":0,"result":1}\r\n'));

    expect(await result, 1);
    await connection.close();
  });

  test('malformed and blank lines are skipped without a reply', () async {
    final connection = connect();
    final result = connection.sendRequest('ping');
    await pipe.nextLine();

    pipe
      ..sendLine('not json')
      ..sendLine('[1,2]')
      ..sendLine('   ')
      ..reply(0, 'ok');

    expect(await result, 'ok');
    await connection.close();
    // Nothing was written in answer to the malformed lines.
    await expectLater(
      pipe.nextLine().timeout(const Duration(milliseconds: 50)),
      throwsA(isA<TimeoutException>()),
    );
  });

  test(
    'an error response becomes AcpRpcError with code, message and data',
    () async {
      final connection = connect();
      final result = connection.sendRequest('ping');
      await pipe.nextLine();

      pipe.replyError(0, -32000, 'boom', {'why': 'x'});

      await expectLater(
        result,
        throwsA(
          isA<AcpRpcError>()
              .having((e) => e.code, 'code', -32000)
              .having((e) => e.message, 'message', 'boom')
              .having((e) => e.data, 'data', {'why': 'x'}),
        ),
      );
      await connection.close();
    },
  );

  test('an invalid UTF-8 byte does not end the connection', () async {
    final connection = connect();
    final result = connection.sendRequest('ping');
    await pipe.nextLine();

    pipe
      ..sendBytes([0xFF, 0x0A])
      ..reply(0, 'ok');

    expect(await result, 'ok');
    await connection.close();
  });

  test('a non-map error object becomes -32603', () async {
    final connection = connect();
    final result = connection.sendRequest('ping');
    await pipe.nextLine();

    pipe.send({'jsonrpc': '2.0', 'id': 0, 'error': 'boom'});

    await expectLater(
      result,
      throwsA(
        isA<AcpRpcError>()
            .having((e) => e.code, 'code', -32603)
            .having((e) => e.message, 'message', 'boom'),
      ),
    );
    await connection.close();
  });

  group('incoming requests', () {
    test('a handler finishing after close writes nothing', () async {
      final answers = [Completer<Object?>(), Completer<Object?>()];
      var next = 0;
      final connection = connect(
        onRequest: (method, params) => answers[next++].future,
      );
      pipe
        ..request(1, 'slow', {})
        ..request(2, 'slow', {});
      await Future<void>.delayed(Duration.zero);

      await connection.close();
      answers[0].complete('late');
      answers[1].completeError(StateError('late'));

      // An unhandled error from either reply would fail this test.
      await expectLater(
        pipe.nextLine().timeout(const Duration(milliseconds: 50)),
        throwsA(isA<TimeoutException>()),
      );
    });

    test('an async result that cannot be encoded becomes -32603', () async {
      final connection = connect(onRequest: (_, _) async => Object());
      pipe.request(1, 'x', {});

      final reply = await pipe.nextMessage().timeout(
        const Duration(seconds: 1),
      );
      expect(reply['id'], 1);
      expect(reply['error'], containsPair('code', -32603));
      await connection.close();
    });

    test('error data that cannot be encoded becomes -32603', () async {
      final connection = connect(
        onRequest: (_, _) async =>
            throw const AcpRpcError(-32000, 'bad', Object()),
      );
      pipe.request(1, 'x', {});

      final reply = await pipe.nextMessage().timeout(
        const Duration(seconds: 1),
      );
      expect(reply['error'], containsPair('code', -32603));
      await connection.close();
    });

    test('without onRequest, replies -32601 with the same id', () async {
      final connection = connect();
      pipe
        ..request(7, 'fs/read', {})
        ..request('abc', 'fs/write', {});

      final first = await pipe.nextMessage();
      expect(first['id'], 7);
      expect(first['error'], containsPair('code', -32601));
      final second = await pipe.nextMessage();
      expect(second['id'], 'abc');
      expect(second['error'], containsPair('code', -32601));
      await connection.close();
    });

    test('a returned value becomes the result, null becomes {}', () async {
      final connection = connect(
        onRequest: (method, params) => method == 'value' ? 42 : null,
      );
      pipe
        ..request(1, 'value', {})
        ..request(2, 'nothing', {});

      expect(await pipe.nextMessage(), {
        'jsonrpc': '2.0',
        'id': 1,
        'result': 42,
      });
      expect(await pipe.nextMessage(), {
        'jsonrpc': '2.0',
        'id': 2,
        'result': <String, Object?>{},
      });
      await connection.close();
    });

    test('an AcpRpcError thrown by the handler is sent as is', () async {
      final connection = connect(
        onRequest: (method, params) => throw const AcpRpcError(
          AcpRpcError.invalidParamsCode,
          'bad',
          'why',
        ),
      );
      pipe.request(1, 'x', {});

      final reply = await pipe.nextMessage();
      expect(reply['error'], {'code': -32602, 'message': 'bad', 'data': 'why'});
      await connection.close();
    });

    test('another thrown error becomes -32603', () async {
      final connection = connect(
        onRequest: (method, params) => throw StateError('broken'),
      );
      pipe.request(1, 'x', {});

      final reply = await pipe.nextMessage();
      expect(reply['id'], 1);
      expect(reply['error'], containsPair('code', -32603));
      expect(
        (reply['error']! as Map<String, Object?>)['message'],
        contains('broken'),
      );
      await connection.close();
    });

    test('an async handler is answered exactly once', () async {
      var calls = 0;
      final connection = connect(
        onRequest: (method, params) async {
          calls++;
          await Future<void>.delayed(Duration.zero);
          return 'done';
        },
      );
      pipe.request(3, 'slow', {});

      expect(await pipe.nextMessage(), {
        'jsonrpc': '2.0',
        'id': 3,
        'result': 'done',
      });
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(calls, 1);
      await connection.close();
    });

    test('a non-map params value is passed as an empty map', () async {
      Map<String, Object?>? seen;
      final connection = connect(
        onRequest: (method, params) {
          seen = params;
          return null;
        },
      );
      pipe.sendLine('{"jsonrpc":"2.0","id":1,"method":"m","params":[1]}');

      await pipe.nextMessage();
      expect(seen, isEmpty);
      await connection.close();
    });
  });

  test('closing the input fails every pending call', () async {
    final connection = connect();
    final first = connection.sendRequest('a');
    final second = connection.sendRequest('b');
    await pipe.nextLine();
    await pipe.nextLine();

    await pipe.endInput();

    await expectLater(first, throwsA(isA<AcpConnectionClosed>()));
    await expectLater(second, throwsA(isA<AcpConnectionClosed>()));
    await connection.done;
    await connection.close();
  });

  test('a call after close fails immediately and writes nothing', () async {
    final connection = connect();
    await connection.close();

    await expectLater(
      connection.sendRequest('late'),
      throwsA(isA<AcpConnectionClosed>()),
    );
    connection.sendNotification('late');
    await expectLater(
      pipe.nextLine().timeout(const Duration(milliseconds: 50)),
      throwsA(isA<TimeoutException>()),
    );
  });

  test('an input error fails the pending calls and completes done', () async {
    final connection = connect();
    final result = connection.sendRequest('a');
    await pipe.nextLine();

    pipe.failInput(const FormatException('broken pipe'));

    await expectLater(
      result,
      throwsA(
        isA<AcpConnectionClosed>().having(
          (e) => e.cause,
          'cause',
          isA<FormatException>(),
        ),
      ),
    );
    await connection.done;
    await connection.close();
  });

  test('a closed output fails the call and writes nothing', () async {
    final connection = connect();
    unawaited(pipe.output.close());

    await expectLater(
      connection.sendRequest('ping'),
      throwsA(isA<AcpConnectionClosed>()),
    );
    await connection.done;
    await connection.close();
  });

  test('a response with an unknown id is ignored', () async {
    final connection = connect();
    final result = connection.sendRequest('a');
    await pipe.nextLine();

    pipe
      ..reply(99, 'stray')
      ..reply(0, 'real');

    expect(await result, 'real');
    await connection.close();
  });

  test('rawLines reports incoming and outgoing lines with direction', () async {
    final connection = connect();
    final seen = <AcpRawLine>[];
    final subscription = connection.rawLines.listen(seen.add);

    final result = connection.sendRequest('ping');
    await pipe.nextLine();
    pipe
      ..sendLine('not json')
      ..reply(0, 1);
    await result;
    await Future<void>.delayed(Duration.zero);

    expect(seen.map((l) => l.direction), [
      AcpLineDirection.outgoing,
      AcpLineDirection.incoming,
      AcpLineDirection.incoming,
    ]);
    expect(seen[1].line, 'not json');
    expect(seen[0].line.endsWith('\n'), isFalse);
    await subscription.cancel();
    await connection.close();
  });

  test(
    'a notification handler that throws does not stop later lines',
    () async {
      final received = <String>[];
      final connection = connect(
        onNotification: (method, params) {
          received.add(method);
          if (method == 'first') throw StateError('handler failed');
        },
      );

      pipe
        ..notify('first', {})
        ..notify('second', {});
      await Future<void>.delayed(Duration.zero);

      expect(received, ['first', 'second']);
      await connection.close();
    },
  );
}
