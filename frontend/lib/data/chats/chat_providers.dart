import 'dart:async';

import 'package:agentic_hive_frontend/core/backend/backend_client_provider.dart';
import 'package:agentic_hive_frontend/core/backend/backend_connection.dart';
import 'package:agentic_hive_frontend/core/backend/backend_web_socket_session.dart';
import 'package:agentic_hive_frontend/data/chats/chat_repository_impl.dart';
import 'package:agentic_hive_frontend/data/chats/chats_remote_data_source.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'chat_providers.g.dart';

/// Provides the [ChatsRemoteDataSource] backed by [backendClientProvider].
@riverpod
ChatsRemoteDataSource chatsRemoteDataSource(Ref ref) {
  return HttpChatsRemoteDataSource(ref.watch(backendClientProvider));
}

/// Provides the [ChatRepository] interface, forwarding `chat.event` WebSocket
/// frames from [backendConnectionProvider].
@riverpod
ChatRepository chatRepository(Ref ref) {
  final eventsController = StreamController<ChatEventPayload>.broadcast();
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
      if (envelope.type != WsMessageType.chatEvent) return;
      try {
        eventsController.add(ChatEventPayload.fromJson(envelope.payload));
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

  return ChatRepositoryImpl(
    remoteDataSource: ref.watch(chatsRemoteDataSourceProvider),
    eventsStream: eventsController.stream,
    sendEnvelope: ref.read(backendConnectionProvider.notifier).send,
  );
}
