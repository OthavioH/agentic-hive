import 'dart:async';

import 'package:agentic_hive_frontend/core/backend/backend_client_provider.dart';
import 'package:agentic_hive_frontend/core/backend/backend_connection.dart';
import 'package:agentic_hive_frontend/core/backend/backend_web_socket_session.dart';
import 'package:agentic_hive_frontend/data/subagents/subagent_repository_impl.dart';
import 'package:agentic_hive_frontend/data/subagents/subagents_remote_data_source.dart';
import 'package:agentic_hive_frontend/domain/subagents/subagent_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'subagent_providers.g.dart';

/// Provides [SubagentsRemoteDataSource] backed by [backendClientProvider].
@riverpod
SubagentsRemoteDataSource subagentsRemoteDataSource(Ref ref) =>
    HttpSubagentsRemoteDataSource(ref.watch(backendClientProvider));

/// Provides [SubagentRepository] forwarding `subagent.event` WebSocket frames.
@riverpod
SubagentRepository subagentRepository(Ref ref) {
  final eventsController = StreamController<SubagentEventPayload>.broadcast();
  StreamSubscription<WsEnvelope>? sessionSub;
  BackendWebSocketSession? attachedSession;

  void attachSession(BackendConnectionState conn) {
    final session = conn.sessionOrNull;
    if (identical(session, attachedSession)) return;
    attachedSession = session;
    unawaited(sessionSub?.cancel());
    sessionSub = null;
    if (session == null) return;

    sessionSub = session.messages.listen((envelope) {
      if (envelope.type != WsMessageType.subagentEvent) return;
      try {
        eventsController.add(SubagentEventPayload.fromJson(envelope.payload));
      } on FormatException {
        // Ignore malformed WebSocket event payloads.
      }
    });
  }

  attachSession(ref.read(backendConnectionProvider));
  ref
    ..listen(backendConnectionProvider, (_, next) => attachSession(next))
    ..onDispose(() {
      unawaited(sessionSub?.cancel());
      unawaited(eventsController.close());
    });

  return SubagentRepositoryImpl(
    remoteDataSource: ref.watch(subagentsRemoteDataSourceProvider),
    eventsStream: eventsController.stream,
  );
}
