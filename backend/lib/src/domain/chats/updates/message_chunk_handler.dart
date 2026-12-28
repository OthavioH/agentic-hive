import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_active_turn.dart';
import 'package:agentic_hive_backend/src/domain/chats/updates/chat_update_handler.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Streams agent text into the open message block.
final class MessageChunkHandler extends ChatUpdateHandler<AcpMessageChunk> {
  /// Creates the handler.
  const new(super.timeline);

  @override
  Future<void> apply(
    String chatId,
    ChatActiveTurn turn,
    AcpMessageChunk update,
  ) async {
    final text = update.text;
    if (text.isEmpty) return;

    final open = turn.openTextBlock;
    if (open is ChatBlockAgentMessage) {
      final updated = open.copyWith(markdown: '${open.markdown}$text');
      turn.openTextBlock = updated;
      await timeline.chats.upsertBlock(chatId, updated, now: timeline.now());
      timeline.emit(
        ChatEventPayload.markdownDelta(
          chatId: chatId,
          turnId: turn.turn.id,
          blockId: updated.id,
          text: text,
        ),
      );
    } else {
      await timeline.endOpenText(chatId, turn);
      final block = ChatBlockAgentMessage(
        id: timeline.generateId(),
        sequence: turn.nextBlockSeq(),
        turnId: turn.turn.id,
        createdAt: timeline.now(),
        markdown: text,
      );
      turn.openTextBlock = block;
      await timeline.saveBlock(chatId, block);
    }
  }
}
