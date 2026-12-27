import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_active_turn.dart';
import 'package:agentic_hive_backend/src/domain/chats/updates/chat_update_handler.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_mcp_manager.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Records the context compactions the harness reports.
///
/// The streamed summary is held in memory and stored once, when the
/// compaction ends.
final class CompactionHandler extends ChatUpdateHandler<AcpCompactionReport> {
  /// Creates the handler.
  const new(super.timeline);

  static const Map<String, ChatCompactionStatus> _statuses = {
    'in_progress': ChatCompactionStatus.inProgress,
    'completed': ChatCompactionStatus.completed,
    'failed': ChatCompactionStatus.failed,
    'cancelled': ChatCompactionStatus.cancelled,
  };

  @override
  Future<void> apply(
    String chatId,
    ChatActiveTurn turn,
    AcpCompactionReport update,
  ) async {
    final prev = turn.compactions[update.compactionId];
    switch (update) {
      case AcpCompactionSummaryChunk(:final text):
        prev?.streamed.write(text);
      case AcpCompactionUpdate():
        final status = _statuses[update.status];
        if (status == null) return;
        final ended =
            prev != null &&
            prev.block.status != ChatCompactionStatus.inProgress;
        if (ended && status == ChatCompactionStatus.inProgress) return;
        if (prev == null) await timeline.endOpenText(chatId, turn);
        final streamed = prev?.streamed ?? StringBuffer();
        final streamedText = streamed.toString().trim();
        final block = ChatBlockCompaction(
          id: prev?.block.id ?? timeline.generateId(),
          sequence: prev?.block.sequence ?? turn.nextBlockSeq(),
          turnId: turn.turn.id,
          createdAt: prev?.block.createdAt ?? timeline.now(),
          status: status,
          summary: status == ChatCompactionStatus.completed
              ? update.summary ??
                    prev?.block.summary ??
                    (streamedText.isEmpty ? null : streamedText)
              : null,
          error: sanitizeHarnessText(update.error) ?? prev?.block.error,
        );
        turn.compactions[update.compactionId] = (
          block: block,
          streamed: streamed,
        );
        if (block != prev?.block) await timeline.saveBlock(chatId, block);
    }
  }

  @override
  Future<void> endTurn(String chatId, ChatActiveTurn turn) async {
    for (final (:block, streamed: _) in turn.compactions.values) {
      if (block.status != ChatCompactionStatus.inProgress) continue;
      await timeline.saveBlock(
        chatId,
        block.copyWith(status: ChatCompactionStatus.cancelled),
      );
    }
  }
}
