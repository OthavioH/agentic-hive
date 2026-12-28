import 'dart:async';

import 'package:agentic_hive_backend/src/domain/chats/chat_active_turn.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Persists chat blocks and broadcasts chat events, for every part of a chat
/// session that adds to the timeline.
final class ChatTimeline {
  /// Creates a timeline over [chats].
  new({required this.chats, required this.generateId, required this.now});

  /// Where chats, turns and blocks are stored.
  final ChatRepository chats;

  /// Creates block and request ids.
  final String Function() generateId;

  /// The current UTC time.
  final DateTime Function() now;

  final StreamController<ChatEventPayload> _events =
      StreamController<ChatEventPayload>.broadcast();

  /// Broadcast stream of chat turn and block events.
  Stream<ChatEventPayload> get events => _events.stream;

  /// Broadcasts [payload], unless the timeline is closed.
  void emit(ChatEventPayload payload) {
    if (!_events.isClosed) {
      _events.add(payload);
    }
  }

  /// Persists [block] and broadcasts it whole.
  Future<void> saveBlock(String chatId, ChatBlock block) async {
    await chats.upsertBlock(chatId, block, now: now());
    emit(ChatEventPayload.blockUpserted(chatId: chatId, block: block));
  }

  /// Closes the text block [turn] is streaming, recording when a thought
  /// ended.
  Future<void> endOpenText(String chatId, ChatActiveTurn turn) async {
    final open = turn.openTextBlock;
    turn.openTextBlock = null;
    if (open is ChatBlockThought) {
      await saveBlock(chatId, open.copyWith(endedAt: now()));
    }
  }

  /// Closes [events].
  Future<void> close() => _events.close();
}
