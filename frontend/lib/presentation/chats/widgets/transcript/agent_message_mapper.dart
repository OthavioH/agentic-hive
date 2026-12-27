import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_block_mapper.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_transcript_scope.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';

/// Shows agent Markdown.
final class AgentMessageMapper extends ChatBlockMapper<ChatBlockAgentMessage> {
  /// Creates the mapper.
  const new();

  @override
  HiveTranscriptBlock map(
    ChatBlockAgentMessage block,
    ChatTranscriptScope scope,
  ) {
    return HiveTranscriptMessage(
      id: block.id,
      markdown: block.markdown,
      streaming: block.id == scope.openBlockId,
    );
  }
}
