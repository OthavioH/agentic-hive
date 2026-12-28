import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_block_mapper.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_transcript_scope.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';

/// Shows the record of an answered or dismissed form as a divider that opens
/// the answers, with sensitive values hidden.
final class FormResponseMapper extends ChatBlockMapper<ChatBlockFormResponse> {
  /// Creates the mapper.
  const new();

  @override
  HiveTranscriptBlock map(
    ChatBlockFormResponse block,
    ChatTranscriptScope scope,
  ) {
    final l10n = scope.l10n;
    final hidden = '*${l10n.chatFormHiddenValue}*';
    final answers = <String>[
      for (final entry in block.entries)
        '- **${entry.label}**: ${entry.sensitive ? hidden : entry.value}',
    ];
    return HiveTranscriptDivider(
      id: block.id,
      label: switch (block.action) {
        ChatFormAction.submitted => l10n.chatFormSubmitted(block.message),
        ChatFormAction.dismissed => l10n.chatFormDismissed(block.message),
      },
      markdown: answers.isEmpty ? null : answers.join('\n'),
    );
  }
}
