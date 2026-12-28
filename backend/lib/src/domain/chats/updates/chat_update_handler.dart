import 'dart:async';

import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_active_turn.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_timeline.dart';

/// Applies one kind of ACP session update to the running turn.
///
/// Adding a kind means adding a subclass and registering it in
/// `ChatSessionManager`. Kinds without a handler are ignored.
abstract base class ChatUpdateHandler<T extends AcpSessionUpdate> {
  /// Creates a handler that writes to [timeline].
  const new(this.timeline);

  /// Where the resulting blocks and events go.
  final ChatTimeline timeline;

  /// Whether this handler applies [update].
  bool accepts(AcpSessionUpdate update) => update is T;

  /// Applies an accepted [update] after the updates queued before it.
  void handle(String chatId, ChatActiveTurn turn, T update) =>
      unawaited(turn.enqueue(() => apply(chatId, turn, update)));

  /// Writes the blocks and events for [update].
  Future<void> apply(String chatId, ChatActiveTurn turn, T update);

  /// Writes what this handler still holds when [turn] ends.
  Future<void> endTurn(String chatId, ChatActiveTurn turn) async {}
}
