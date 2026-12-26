import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_block_mapper.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_transcript_scope.dart';
import 'package:agentic_hive_frontend/presentation/shared/transcript_tool_call_details.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';

/// Shows a tool call with its paths and diffs.
final class ToolCallMapper extends ChatBlockMapper<ChatBlockToolCall> {
  /// Creates the mapper.
  const new();

  @override
  HiveTranscriptBlock map(ChatBlockToolCall block, ChatTranscriptScope scope) {
    final ChatBlockToolCall(:kind, :status) = block;
    return HiveTranscriptToolCall(
      id: block.id,
      name: block.title,
      input: <String>[
        if (kind != null && kind.isNotEmpty) kind,
        if (status != null && status.isNotEmpty) status,
      ].join(' · '),
      paths: block.paths,
      diffs: <HiveTranscriptDiff>[
        for (final d in block.diffs)
          HiveTranscriptDiff(
            path: d.path,
            diff: formatChatDiff(d.oldText, d.newText),
          ),
      ],
    );
  }
}
