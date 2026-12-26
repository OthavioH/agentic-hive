import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_block_mapper.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_transcript_scope.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';

/// Shows the agent's plan.
final class PlanMapper extends ChatBlockMapper<ChatBlockPlan> {
  /// Creates the mapper.
  const new();

  @override
  HiveTranscriptBlock map(ChatBlockPlan block, ChatTranscriptScope scope) {
    return HiveTranscriptPlan(
      id: block.id,
      title: scope.l10n.chatPlanTitle,
      items: <HiveTranscriptPlanItem>[
        for (final item in block.items)
          HiveTranscriptPlanItem(
            text: item.content,
            status: switch (item.status) {
              ChatPlanItemStatus.pending => HiveTranscriptPlanStatus.pending,
              ChatPlanItemStatus.inProgress =>
                HiveTranscriptPlanStatus.inProgress,
              ChatPlanItemStatus.completed =>
                HiveTranscriptPlanStatus.completed,
            },
            statusLabel: switch (item.status) {
              ChatPlanItemStatus.pending => scope.l10n.chatPlanPending,
              ChatPlanItemStatus.inProgress => scope.l10n.chatPlanInProgress,
              ChatPlanItemStatus.completed => scope.l10n.chatPlanCompleted,
            },
          ),
      ],
    );
  }
}
