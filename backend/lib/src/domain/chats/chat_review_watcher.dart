import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Watches active chats' folders and emits debounced
/// [ChatEventReviewChanged] events when files or git state change.
abstract interface class ChatReviewWatcher {
  /// Broadcast stream of [ChatEventReviewChanged] events.
  Stream<ChatEventPayload> get events;

  /// Starts (or refreshes the idle timer for) watching [targetPath] for
  /// [chatId].
  void watchChat(String chatId, String targetPath);

  /// Stops watching [chatId] and releases its OS handles.
  void stopChat(String chatId);

  /// Stops all watchers and closes [events].
  Future<void> close();
}
