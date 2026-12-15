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

/// Connected [BackendConnection] stub that returns [_session] without opening
/// a real socket.
final class FakeBackendConnection extends BackendConnection {
  /// Creates a [FakeBackendConnection] bound to [_session].
  new(this._session);

  static const StatusResponse _okStatus = StatusResponse(
    status: BackendStatus.ok,
    version: '0.1.0',
    uptimeSeconds: 10,
    dataDir: '/tmp/hive',
    database: DatabaseStatus(ok: true, schemaVersion: 1),
  );

  BackendWebSocketSession _session;

  @override
  BackendConnectionState build() =>
      BackendConnected(session: _session, status: _okStatus);

  /// Replaces the active session and transitions to a new [BackendConnected]
  /// state, simulating a reconnect.
  void reconnectWith(BackendWebSocketSession next) {
    _session = next;
    state = BackendConnected(session: next, status: _okStatus);
  }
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

/// Wraps [payload] in a `modelCatalog.changed` [WsEnvelope].
WsEnvelope modelCatalogChangedEnvelope(ModelCatalogChangedPayload payload) {
  _envelopeSeq++;
  return WsEnvelope(
    type: WsMessageType.modelCatalogChanged,
    id: 'evt-$_envelopeSeq',
    payload: payload.toJson(),
  );
}

/// Wraps a [RunEvent] of [type] for [runId] in a `run.event` [WsEnvelope].
WsEnvelope runEventEnvelope(RunEventType type, {String runId = 'run-1'}) {
  _envelopeSeq++;
  return WsEnvelope(
    type: WsMessageType.runEvent,
    id: 'evt-$_envelopeSeq',
    payload: RunEventPayload(
      event: RunEvent(
        id: 'ev-$_envelopeSeq',
        runId: runId,
        sequence: 1,
        type: type,
        createdAt: DateTime.utc(2026, 11, 22, 11, 55),
      ),
    ).toJson(),
  );
}
