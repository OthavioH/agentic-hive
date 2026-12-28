import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_active_turn.dart';
import 'package:agentic_hive_backend/src/domain/chats/updates/chat_update_handler.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// The tool Antigravity calls with its whole task list, each time it changes.
const updateStepsTool = 'update_steps';

/// The plan entries of an `update_steps` call, or null when [arguments] do not
/// read as a steps list (each step needs a title and a known status).
List<AcpPlanEntry>? stepsPlanEntries(Map<String, Object?>? arguments) {
  final steps = arguments?['steps'];
  if (steps is! List<Object?>) return null;
  final entries = <AcpPlanEntry>[];
  for (final step in steps) {
    if (step case {
      'title': final String title,
      'status': final String status,
    }) {
      final mapped = switch (status) {
        'done' => 'completed',
        'in_progress' => 'in_progress',
        'pending' => 'pending',
        _ => null,
      };
      if (mapped == null) return null;
      entries.add(AcpPlanEntry(content: title, status: mapped));
    } else {
      return null;
    }
  }
  return entries;
}

/// Keeps the turn's plan block current.
final class PlanHandler extends ChatUpdateHandler<AcpPlanUpdate> {
  /// Creates the handler.
  const new(super.timeline);

  @override
  Future<void> apply(
    String chatId,
    ChatActiveTurn turn,
    AcpPlanUpdate update,
  ) => applyEntries(chatId, turn, update.entries);

  /// Replaces the turn's plan with [entries]. Also used for `update_steps`.
  Future<void> applyEntries(
    String chatId,
    ChatActiveTurn turn,
    List<AcpPlanEntry> entries,
  ) async {
    await timeline.endOpenText(chatId, turn);
    final prev = turn.planBlock;
    final block = ChatBlockPlan(
      id: prev?.id ?? timeline.generateId(),
      sequence: prev?.sequence ?? turn.nextBlockSeq(),
      turnId: turn.turn.id,
      createdAt: prev?.createdAt ?? timeline.now(),
      items: [
        for (final entry in entries)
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
