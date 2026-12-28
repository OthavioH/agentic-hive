import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_block_mapper.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_transcript_scope.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';

/// Shows a harness, agent or session boundary.
final class DividerMapper extends ChatBlockMapper<ChatBlockDivider> {
  /// Creates the mapper.
  const new();

  @override
  HiveTranscriptBlock map(ChatBlockDivider block, ChatTranscriptScope scope) {
    final ChatBlockDivider(:label) = block;
    return HiveTranscriptDivider(
      id: block.id,
      label: switch (block.kind) {
        ChatDividerKind.harnessChanged => scope.l10n.chatDividerSwitchedTo(
          label ?? '',
        ),
        ChatDividerKind.agentChanged =>
          label == null || label.isEmpty
              ? scope.l10n.chatDividerAgentCleared
              : scope.l10n.chatDividerAgentChanged(label),
        ChatDividerKind.sessionRestored =>
          scope.l10n.chatDividerSessionRestored,
        ChatDividerKind.backgroundShellCompleted =>
          scope.l10n.chatDividerBackgroundShellCompleted(label ?? ''),
        ChatDividerKind.backgroundShellStopped =>
          scope.l10n.chatDividerBackgroundShellStopped(label ?? ''),
        ChatDividerKind.backgroundShellFailed =>
          scope.l10n.chatDividerBackgroundShellFailed(label ?? ''),
      },
    );
  }
}
