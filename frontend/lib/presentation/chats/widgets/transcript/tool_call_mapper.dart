import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/attachments/tool_call_image_provider.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_block_mapper.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_tool_action.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_transcript_scope.dart';
import 'package:agentic_hive_frontend/presentation/shared/transcript_tool_call_details.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';

/// Shows a tool call as one row: its action and target, then its diffs,
/// input and result when expanded.
final class ToolCallMapper extends ChatBlockMapper<ChatBlockToolCall> {
  /// Creates the mapper.
  const new();

  @override
  HiveTranscriptToolCall map(
    ChatBlockToolCall block,
    ChatTranscriptScope scope, {
    int depth = 0,
  }) {
    final l10n = scope.l10n;
    final action = ChatToolAction.of(block);
    final running = scope.isRunning(block);
    final failed = block.status == 'failed';
    final exitCode = block.exitCode;
    final diffPaths = <String>{for (final diff in block.diffs) diff.path};
    // The diff is the result of an edit that worked.
    final hasResult = failed || block.diffs.isEmpty;
    final output = hasResult && block.output != null
        ? plainTerminalText(block.output!).trimRight()
        : null;
    final arguments = block.input == null
        ? null
        : plainTerminalText(block.input!);
    return HiveTranscriptToolCall(
      id: block.id,
      icon: action.icon,
      name: action.name(l10n, block),
      target: action.target(block),
      input: action.input(block),
      arguments: arguments,
      argumentsLabel: block.inputTruncated
          ? l10n.chatToolInputCut
          : l10n.chatToolInput,
      depth: depth,
      nestedLabel: block.parentToolCallId == null ? null : l10n.chatToolNested,
      status: failed
          ? HiveTranscriptToolStatus.failed
          : running
          ? HiveTranscriptToolStatus.running
          : HiveTranscriptToolStatus.none,
      statusLabel: failed
          ? exitCode == null || exitCode == 0
                ? l10n.chatToolFailed
                : l10n.chatToolFailedExitCode(exitCode)
          : running
          ? l10n.chatToolRunning
          : block.status == 'completed'
          ? null
          : l10n.chatToolNotFinished,
      statusBadge: failed && exitCode != null && exitCode != 0
          ? l10n.chatToolExitBadge(exitCode)
          : null,
      paths: <String>[
        for (final path in block.paths)
          if (!diffPaths.contains(path)) path,
      ],
      diffs: <HiveTranscriptDiff>[
        for (final d in block.diffs)
          HiveTranscriptDiff(
            path: d.path,
            diff: formatChatDiff(d.oldText, d.newText),
          ),
      ],
      images: <HiveTranscriptToolImage>[
        for (final image in block.images)
          () {
            final provider = ToolCallImageProvider(
              chatId: scope.chatId,
              blockId: block.id,
              imageId: image.id,
              getToolCallImage: scope.getToolCallImage,
            );
            return HiveTranscriptToolImage(
              fileName: image.fileName,
              image: provider,
              semanticLabel: l10n.chatToolImageOpen(image.fileName),
              errorSemanticLabel: l10n.chatToolImageUnavailable(image.fileName),
              onOpen: () => scope.onOpenToolImage(image.fileName, provider),
            );
          }(),
      ],
      result: output == null || output.isEmpty ? null : output,
      resultNote: hasResult
          ? _resultNote(l10n, block, output, running: running)
          : null,
    );
  }

  static String? _resultNote(
    AppLocalizations l10n,
    ChatBlockToolCall block,
    String? output, {
    required bool running,
  }) {
    if (output == null) {
      return running
          ? l10n.chatToolNoOutputYet
          : l10n.chatToolOutputNotRecorded;
    }
    if (output.isEmpty) return l10n.chatToolNoOutput;
    return block.outputTruncated ? l10n.chatToolOutputCut : null;
  }
}
