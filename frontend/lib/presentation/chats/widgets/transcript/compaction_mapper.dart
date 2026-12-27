import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_block_mapper.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_transcript_scope.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';

/// Shows a context compaction as a divider that opens its summary.
final class CompactionMapper extends ChatBlockMapper<ChatBlockCompaction> {
  /// Creates the mapper.
  const new();

  @override
  HiveTranscriptBlock map(
    ChatBlockCompaction block,
    ChatTranscriptScope scope,
  ) {
    // A backend restart can cut a turn before its compaction ends.
    final running =
        block.status == ChatCompactionStatus.inProgress &&
        scope.activeTurnIds.contains(block.turnId);
    return HiveTranscriptDivider(
      id: block.id,
      label: switch (block.status) {
        ChatCompactionStatus.inProgress when running =>
          scope.l10n.chatCompacting,
        ChatCompactionStatus.inProgress ||
        ChatCompactionStatus.cancelled => scope.l10n.chatCompactionStopped,
        ChatCompactionStatus.completed => scope.l10n.chatCompacted,
        ChatCompactionStatus.failed => scope.l10n.chatCompactionFailed,
      },
      running: running,
      markdown: block.summary ?? block.error,
    );
  }
}
