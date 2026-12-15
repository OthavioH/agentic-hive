import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Subscribes to live chat events from the backend WebSocket.
final class WatchChatEvents {
  /// Creates a [WatchChatEvents] use case backed by [_repository].
  const new(this._repository);

  final ChatRepository _repository;

  /// Executes the use case.
  Stream<ChatEventPayload> call() => _repository.watchEvents();
}
