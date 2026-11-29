import 'dart:async';
import 'dart:convert';

/// Direction of a line seen by [JsonRpcConnection.rawLines].
enum AcpLineDirection {
  /// A line the agent wrote.
  incoming,

  /// A line the client wrote, without the trailing newline.
  outgoing,
}

/// One line of the JSON-RPC stream, kept for logging.
final class AcpRawLine {
  /// Creates a raw line.
  const new(this.direction, this.line);

  /// Whether the agent or the client wrote the line.
  final AcpLineDirection direction;

  /// The line text, before any JSON decoding.
  final String line;
}

/// A JSON-RPC error object returned by the other side.
final class AcpRpcError implements Exception {
  /// Creates an error with [code], [message] and optional [data].
  const new(this.code, this.message, [this.data]);

  /// Creates the `-32601` error for an unknown [method].
  factory methodNotFound(String method) =>
      AcpRpcError(AcpRpcError.methodNotFoundCode, 'Method not found: $method');

  /// Error code for an unparsable message (JSON-RPC 2.0).
  static const int parseErrorCode = -32700;

  /// Error code for a message that is not a valid request.
  static const int invalidRequestCode = -32600;

  /// Error code for an unknown method.
  static const int methodNotFoundCode = -32601;

  /// Error code for invalid method parameters.
  static const int invalidParamsCode = -32602;

  /// Error code for an internal error, including a handler that threw.
  static const int internalErrorCode = -32603;

  /// JSON-RPC error code.
  final int code;

  /// Human-readable error message.
  final String message;

  /// Optional extra data from the error object.
  final Object? data;

  /// The JSON-RPC error object for this error.
  Map<String, Object?> toJson() => {
    'code': code,
    'message': message,
    if (data != null) 'data': data,
  };

  @override
  String toString() => 'AcpRpcError($code): $message';
}

/// The connection ended, or the output was closed, before a call completed.
final class AcpConnectionClosed implements Exception {
  /// Creates the error, with the underlying [cause] when there is one.
  const new([this.cause]);

  /// The error that closed the input, when there was one.
  final Object? cause;

  @override
  String toString() =>
      cause == null ? 'AcpConnectionClosed' : 'AcpConnectionClosed: $cause';
}

/// Answers a request from the other side. Return the result, or throw.
typedef JsonRpcRequestHandler = FutureOr<Object?> Function(
  String method,
  Map<String, Object?> params,
);

/// Receives a notification from the other side. Its errors are dropped.
typedef JsonRpcNotificationHandler = void Function(
  String method,
  Map<String, Object?> params,
);

/// JSON-RPC 2.0 over newline-delimited JSON.
///
/// Incoming malformed lines are skipped without a reply, because agents can
/// print stray output on stdout. Every incoming request gets exactly one
/// reply.
final class JsonRpcConnection {
  /// Starts reading [input] right away.
  new({
    required Stream<List<int>> input,
    required this._output,
    this._onRequest,
    this._onNotification,
  }) {
    _subscription = input
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(_onLine, onError: _shutdown, onDone: () => _shutdown(null));
  }

  final StreamSink<List<int>> _output;
  final JsonRpcRequestHandler? _onRequest;
  final JsonRpcNotificationHandler? _onNotification;
  final StreamController<AcpRawLine> _rawLines =
      StreamController<AcpRawLine>.broadcast();
  final Map<int, Completer<Object?>> _pending = {};
  final Completer<void> _done = Completer<void>();
  late final StreamSubscription<String> _subscription;
  int _nextId = 0;
  bool _closed = false;

  /// Every line in both directions, including malformed and blank ones.
  Stream<AcpRawLine> get rawLines => _rawLines.stream;

  /// Completes when the input ends, fails, or [close] runs.
  Future<void> get done => _done.future;

  /// Sends a request and completes with its result.
  ///
  /// Fails with [AcpConnectionClosed] when the connection is closed.
  Future<Object?> sendRequest(String method, [Map<String, Object?>? params]) {
    if (_closed) return Future.error(const AcpConnectionClosed());
    final id = _nextId++;
    final completer = Completer<Object?>();
    // Write first: if the output is already closed, nothing is left pending.
    final written = _write({
      'jsonrpc': '2.0',
      'id': id,
      'method': method,
      'params': ?params,
    });
    if (!written) return Future.error(const AcpConnectionClosed());
    _pending[id] = completer;
    return completer.future;
  }

  /// Sends a notification. Does nothing once the connection is closed.
  void sendNotification(String method, [Map<String, Object?>? params]) {
    if (_closed) return;
    _write({'jsonrpc': '2.0', 'method': method, 'params': ?params});
  }

  /// Stops reading input and fails pending calls. Leaves the output sink open.
  Future<void> close() async {
    _shutdown(null);
    await _subscription.cancel();
  }

  void _onLine(String line) {
    if (_closed) return;
    _rawLines.add(AcpRawLine(AcpLineDirection.incoming, line));
    if (line.trim().isEmpty) return;

    final Object? decoded;
    try {
      decoded = jsonDecode(line);
    } on FormatException {
      return;
    }
    if (decoded is! Map<String, Object?>) return;

    final id = decoded['id'];
    final method = decoded['method'];
    if (method is String) {
      if (id is int || id is String) {
        _handleRequest(id!, method, decoded['params']);
      } else {
        _handleNotification(method, decoded['params']);
      }
    } else if (id is int &&
        (decoded.containsKey('result') || decoded.containsKey('error'))) {
      _handleResponse(id, decoded);
    }
  }

  void _handleRequest(Object id, String method, Object? rawParams) {
    final handler = _onRequest;
    if (handler == null) {
      _reply(id, error: AcpRpcError.methodNotFound(method));
      return;
    }
    final params = _paramsOf(rawParams);
    try {
      final outcome = handler(method, params);
      if (outcome is Future<Object?>) {
        unawaited(
          outcome.then(
            (value) => _reply(id, result: value),
            onError: (Object error) => _replyFailure(id, error),
          ),
        );
      } else {
        _reply(id, result: outcome);
      }
    } on Object catch (error) {
      _replyFailure(id, error);
    }
  }

  void _handleNotification(String method, Object? rawParams) {
    final handler = _onNotification;
    if (handler == null) return;
    try {
      handler(method, _paramsOf(rawParams));
    } on Object {
      // A broken handler must not stop the rest of the stream.
    }
  }

  void _handleResponse(int id, Map<String, Object?> message) {
    final completer = _pending.remove(id);
    if (completer == null) return;
    final error = message['error'];
    if (error == null) {
      completer.complete(message['result']);
    } else if (error is Map<String, Object?>) {
      final code = error['code'];
      final errorMessage = error['message'];
      completer.completeError(
        AcpRpcError(
          code is int ? code : AcpRpcError.internalErrorCode,
          errorMessage is String ? errorMessage : '',
          error['data'],
        ),
      );
    } else {
      completer.completeError(
        AcpRpcError(AcpRpcError.internalErrorCode, error.toString()),
      );
    }
  }

  void _reply(Object id, {Object? result, AcpRpcError? error}) {
    _write({
      'jsonrpc': '2.0',
      'id': id,
      if (error != null) 'error': error.toJson() else 'result': result ?? {},
    });
  }

  void _replyFailure(Object id, Object error) {
    _reply(
      id,
      error: error is AcpRpcError
          ? error
          : AcpRpcError(AcpRpcError.internalErrorCode, error.toString()),
    );
  }

  /// Writes one message. Returns false when the output is closed.
  bool _write(Map<String, Object?> message) {
    final line = jsonEncode(message);
    try {
      _output.add(utf8.encode('$line\n'));
    } on Object catch (error) {
      _shutdown(error);
      return false;
    }
    _rawLines.add(AcpRawLine(AcpLineDirection.outgoing, line));
    return true;
  }

  void _shutdown(Object? cause) {
    if (_closed) return;
    _closed = true;
    final pending = _pending.values.toList();
    _pending.clear();
    for (final completer in pending) {
      completer.completeError(AcpConnectionClosed(cause));
    }
    _done.complete();
    unawaited(_rawLines.close());
  }

  static Map<String, Object?> _paramsOf(Object? raw) =>
      raw is Map<String, Object?> ? raw : const {};
}
