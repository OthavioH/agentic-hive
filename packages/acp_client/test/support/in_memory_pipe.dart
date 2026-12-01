import 'dart:async';
import 'dart:convert';

/// Two in-memory byte pipes standing in for an agent process.
///
/// [input] is what the client reads (the agent's stdout). [output] is what
/// the client writes (the agent's stdin). [nextMessage] reads the next line
/// the client wrote, decoded as JSON.
final class InMemoryPipe {
  new() {
    _lines = StreamIterator<String>(
      _fromClient.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter()),
    );
  }

  final StreamController<List<int>> _toClient = StreamController<List<int>>();
  final StreamController<List<int>> _fromClient = StreamController<List<int>>();
  late final StreamIterator<String> _lines;

  /// Bytes the agent sends to the client.
  Stream<List<int>> get input => _toClient.stream;

  /// Bytes the client sends to the agent.
  StreamSink<List<int>> get output => _fromClient.sink;

  /// Sends raw bytes to the client, without adding a newline.
  void sendBytes(List<int> bytes) => _toClient.add(bytes);

  /// Sends one raw line (without a trailing newline) to the client.
  void sendLine(String line) => _toClient.add(utf8.encode('$line\n'));

  /// Sends a JSON-RPC message from the agent to the client.
  void send(Map<String, Object?> message) => sendLine(jsonEncode(message));

  /// Answers a client request with a result.
  void reply(Object id, Object? result) =>
      send({'jsonrpc': '2.0', 'id': id, 'result': result});

  /// Answers a client request with an error.
  void replyError(Object id, int code, String message, [Object? data]) => send({
    'jsonrpc': '2.0',
    'id': id,
    'error': {'code': code, 'message': message, 'data': ?data},
  });

  /// Sends a notification from the agent to the client.
  void notify(String method, Map<String, Object?> params) =>
      send({'jsonrpc': '2.0', 'method': method, 'params': params});

  /// Sends a request from the agent to the client.
  void request(Object id, String method, Map<String, Object?> params) =>
      send({'jsonrpc': '2.0', 'id': id, 'method': method, 'params': params});

  /// Ends the agent's output, as if the process exited.
  Future<void> endInput() => _toClient.close();

  /// Fails the agent's output with [error].
  void failInput(Object error) => _toClient.addError(error);

  /// Reads the next line the client wrote and decodes it.
  Future<Map<String, Object?>> nextMessage() async {
    await _lines.moveNext();
    return jsonDecode(_lines.current) as Map<String, Object?>;
  }

  /// Reads the next line the client wrote, without decoding it.
  Future<String> nextLine() async {
    await _lines.moveNext();
    return _lines.current;
  }

  /// Closes both pipes. Call from `tearDown`. Not awaited: the paused
  /// [StreamIterator] would hold back the done event, so close never completes.
  void dispose() {
    unawaited(_toClient.close());
    unawaited(_fromClient.close());
  }
}
