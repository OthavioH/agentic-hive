import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_block_mapper.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_transcript_scope.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';

/// Omits plan blocks from the conversation transcript; the agent's plan is
/// shown in `ChatTaskListPanel` above the composer instead.
final class PlanMapper extends ChatBlockMapper<ChatBlockPlan> {
  /// Creates the mapper.
  const new();

  @override
  HiveTranscriptBlock? map(ChatBlockPlan block, ChatTranscriptScope scope) =>
      null;
}
