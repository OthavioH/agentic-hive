import 'package:agentic_hive_frontend/domain/chats/chat_task_list.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// The agent's current task list, shown above the chat composer. Takes no space
/// when there are no active or remaining tasks.
class ChatTaskListPanel extends StatelessWidget {
  /// Creates a [ChatTaskListPanel].
  const new({required this.detail, required this.maxHeight, super.key});

  /// Full chat detail used to derive the active task list.
  final ChatDetail detail;

  /// Height at which the expanded panel starts to scroll.
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    final taskList = activeChatTaskList(detail);
    if (taskList == null) return const SizedBox.shrink();

    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: EdgeInsets.only(top: context.hiveSpacing.space2),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: HiveTaskList(
          currentTask: taskList.currentTask,
          currentStatus: _mapStatus(taskList.currentStatus),
          progress: l10n.chatTaskListProgress(
            taskList.completedCount,
            taskList.totalCount,
          ),
          semanticLabel: l10n.chatTaskListSemanticLabel(
            taskList.completedCount,
            taskList.totalCount,
            taskList.currentTask,
          ),
          items: <HiveTaskItem>[
            for (final item in taskList.items)
              HiveTaskItem(
                text: item.content,
                status: _mapStatus(item.status),
                statusLabel: _statusLabel(l10n, item.status),
              ),
          ],
        ),
      ),
    );
  }

  static HiveTaskStatus _mapStatus(ChatPlanItemStatus status) =>
      switch (status) {
        ChatPlanItemStatus.pending => HiveTaskStatus.pending,
        ChatPlanItemStatus.inProgress => HiveTaskStatus.inProgress,
        ChatPlanItemStatus.completed => HiveTaskStatus.completed,
      };

  static String _statusLabel(
    AppLocalizations l10n,
    ChatPlanItemStatus status,
  ) => switch (status) {
    ChatPlanItemStatus.pending => l10n.chatPlanPending,
    ChatPlanItemStatus.inProgress => l10n.chatPlanInProgress,
    ChatPlanItemStatus.completed => l10n.chatPlanCompleted,
  };
}
