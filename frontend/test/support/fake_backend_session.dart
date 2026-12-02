import 'dart:async';

import 'package:agentic_hive_frontend/core/backend/backend_connection.dart';
import 'package:agentic_hive_frontend/core/backend/backend_web_socket_session.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// In-memory [BackendWebSocketSession] for tests that exercise real stream
/// sources without a socket.
final class FakeBackendSession implements BackendWebSocketSession {
  final StreamController<WsEnvelope> _messages =
      StreamController<WsEnvelope>.broadcast();
  final Completer<void> _done = Completer<void>();
  bool _closed = false;

  @override
  ServerHelloPayload get serverHello => const ServerHelloPayload(
    serverVersion: '0.1.0',
    protocolVersion: wsProtocolVersion,
  );

  @override
  Stream<WsEnvelope> get messages => _messages.stream;

  @override
  Future<void> get done => _done.future;

  @override
  bool get isClosed => _closed;

  /// Pushes [envelope] onto [messages] for active subscribers.
  void emit(WsEnvelope envelope) {
    if (!_closed && !_messages.isClosed) {
      _messages.add(envelope);
    }
  }

  @override
  Future<Result<void>> send(WsEnvelope envelope) async => const Success(null);

  @override
  Future<void> close([int? code, String? reason]) async {
    if (_closed) return;
    _closed = true;
    if (!_messages.isClosed) {
      await _messages.close();
    }
    if (!_done.isCompleted) {
      _done.complete();
    }
  }
}

/// Connected [BackendConnection] stub that returns [session] without opening
/// a real socket.
final class FakeBackendConnection extends BackendConnection {
  /// Creates a [FakeBackendConnection] bound to [session].
  new(this.session);

  /// Session exposed in [BackendConnected].
  final BackendWebSocketSession session;

  @override
  BackendConnectionState build() => BackendConnected(
    session: session,
    status: const StatusResponse(
      status: BackendStatus.ok,
      version: '0.1.0',
      uptimeSeconds: 10,
      dataDir: '/tmp/hive',
      database: DatabaseStatus(ok: true, schemaVersion: 1),
    ),
  );
}

int _envelopeSeq = 0;

/// Wraps [payload] in a `workflows.changed` [WsEnvelope].
WsEnvelope workflowsChangedEnvelope(WorkflowsChangedPayload payload) {
  _envelopeSeq++;
  return WsEnvelope(
    type: WsMessageType.workflowsChanged,
    id: 'evt-$_envelopeSeq',
    payload: payload.toJson(),
  );
}
