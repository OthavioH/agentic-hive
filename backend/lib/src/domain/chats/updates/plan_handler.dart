import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_active_turn.dart';
import 'package:agentic_hive_backend/src/domain/chats/updates/chat_update_handler.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Keeps the turn's plan block current.
final class PlanHandler extends ChatUpdateHandler<AcpPlanUpdate> {
  /// Creates the handler.
  const new(super.timeline);

  @override
  Future<void> apply(
    String chatId,
    ChatActiveTurn turn,
    AcpPlanUpdate update,
  ) async {
    await timeline.endOpenText(chatId, turn);
    final prev = turn.planBlock;
    final block = ChatBlockPlan(
      id: prev?.id ?? timeline.generateId(),
      sequence: prev?.sequence ?? turn.nextBlockSeq(),
      turnId: turn.turn.id,
      createdAt: prev?.createdAt ?? timeline.now(),
      items: [
        for (final entry in update.entries)
          ChatPlanItem(
            content: entry.content,
            status: switch (entry.status) {
              'in_progress' => ChatPlanItemStatus.inProgress,
              'completed' => ChatPlanItemStatus.completed,
              _ => ChatPlanItemStatus.pending,
            },
          ),
      ],
    );
    turn.planBlock = block;
    await timeline.saveBlock(chatId, block);
  }
}
