import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// The agent's active task list shown above the chat composer.
final class ChatTaskList {
  /// Creates a [ChatTaskList].
  const new({
    required this.items,
    required this.currentTask,
    required this.currentStatus,
    required this.completedCount,
  });

  /// Ordered plan items from the latest plan block.
  final List<ChatPlanItem> items;

  /// Description of the task highlighted in the collapsed one-line summary.
  final String currentTask;

  /// Status of [currentTask].
  final ChatPlanItemStatus currentStatus;

  /// Number of items with [ChatPlanItemStatus.completed].
  final int completedCount;

  /// Total number of items in the list.
  int get totalCount => items.length;
}

/// Derives the task list to display above the composer for [detail], or `null`
/// when none should be visible.
///
/// The task list stays visible while tasks remain incomplete (even after a turn
/// ends), and while all tasks are completed if the plan's turn is still active.
/// Once all tasks are completed and the turn has ended, it disappears.
ChatTaskList? activeChatTaskList(ChatDetail detail) {
  ChatBlockPlan? latestPlan;
  for (var i = detail.blocks.length - 1; i >= 0; i--) {
    final block = detail.blocks[i];
    if (block is ChatBlockPlan) {
      latestPlan = block;
      break;
    }
  }
  if (latestPlan == null || latestPlan.items.isEmpty) return null;

  final items = latestPlan.items;
  var completedCount = 0;
  ChatPlanItem? firstInProgress;
  ChatPlanItem? firstPending;
  for (final item in items) {
    switch (item.status) {
      case ChatPlanItemStatus.completed:
        completedCount++;
      case ChatPlanItemStatus.inProgress:
        firstInProgress ??= item;
      case ChatPlanItemStatus.pending:
        firstPending ??= item;
    }
  }

  final allCompleted = completedCount == items.length;
  if (allCompleted && !_isPlanTurnActive(detail, latestPlan.turnId)) {
    return null;
  }

  final current = firstInProgress ?? firstPending ?? items.last;
  return ChatTaskList(
    items: items,
    currentTask: current.content,
    currentStatus: current.status,
    completedCount: completedCount,
  );
}

bool _isPlanTurnActive(ChatDetail detail, String? turnId) {
  if (turnId == null) {
    return detail.turns.any((turn) => turn.status.isActive);
  }
  for (final turn in detail.turns) {
    if (turn.id == turnId) return turn.status.isActive;
  }
  return false;
}
