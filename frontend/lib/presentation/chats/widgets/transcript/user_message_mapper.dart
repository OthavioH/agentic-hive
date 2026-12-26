import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_block_mapper.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_transcript_scope.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';

/// Shows a user message with its attachments.
final class UserMessageMapper extends ChatBlockMapper<ChatBlockUserMessage> {
  /// Creates the mapper.
  const new();

  @override
  HiveTranscriptBlock? map(
    ChatBlockUserMessage block,
    ChatTranscriptScope scope,
  ) {
    final files = scope.attachmentsByBlock[block.id] ?? const <String>[];
    final text = block.text;
    if (text.trim().isEmpty && files.isEmpty) return null;
    return HiveTranscriptUserMessage(
      id: block.id,
      text: text,
      attachments: files,
      meta: block.turnId != null && text.trim().isNotEmpty
          ? scope.meta(block.createdAt, text)
          : null,
    );
  }
}
