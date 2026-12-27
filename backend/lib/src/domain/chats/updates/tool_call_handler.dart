import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_active_turn.dart';
import 'package:agentic_hive_backend/src/domain/chats/tool_input.dart';
import 'package:agentic_hive_backend/src/domain/chats/tool_output.dart';
import 'package:agentic_hive_backend/src/domain/chats/updates/chat_update_handler.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Creates or updates the block of a tool call.
///
/// Live command output is held in memory and stored once, when the call or the
/// turn ends.
final class ToolCallHandler extends ChatUpdateHandler<AcpToolCallUpdate> {
  /// Creates the handler.
  const new(super.timeline);

  @override
  Future<void> apply(
    String chatId,
    ChatActiveTurn turn,
    AcpToolCallUpdate update,
  ) async {
    final prev = turn.toolCalls[update.toolCallId];
    // Output that arrives while the agent writes again belongs to an earlier
    // block, so it does not split the text.
    if (prev == null) await timeline.endOpenText(chatId, turn);
    final locationPaths = update.locations != null
        ? [for (final loc in update.locations!) loc.path]
        : (prev?.locationPaths ?? const <String>[]);
    final diffs = update.content != null
        ? [
            for (final item in update.content!)
              if (item is AcpToolCallDiff)
                ChatFileDiff(
                  path: item.path,
                  oldText: item.oldText,
                  newText: item.newText,
                ),
          ]
        : (prev?.block.diffs ?? const <ChatFileDiff>[]);
    for (final diff in diffs) {
      turn.editedFilePaths.add(diff.path);
    }
    final paths = <String>{
      ...locationPaths,
      for (final diff in diffs) diff.path,
    }.toList();

    final terminal = prev?.terminal ?? ToolOutput();
    if (update.terminalOutputDelta case final data?) terminal.append(data);
    if (update.terminalOutput case final data?) terminal.replace(data);
    final result = prev?.result ?? ToolOutput();
    if (update.resultText case final text?) result.replace(text);

    final exitCode = update.exitCode ?? prev?.block.exitCode;
    final reported = update.status ?? prev?.block.status ?? 'pending';
    // Antigravity reports a command that failed as completed.
    final status = reported == 'completed' && (exitCode ?? 0) != 0
        ? 'failed'
        : reported;
    // Before the call ends, Claude Code sends its description as content.
    final output = _isFinished(status)
        ? (terminal.isEmpty ? result : terminal).stored()
        : null;
    final mcp = update.mcpTool;
    final arguments = update.toolArguments ?? prev?.arguments;

    final call = ChatBlockToolCall(
      id: prev?.block.id ?? timeline.generateId(),
      sequence: prev?.block.sequence ?? turn.nextBlockSeq(),
      turnId: turn.turn.id,
      createdAt: prev?.block.createdAt ?? timeline.now(),
      toolCallId: update.toolCallId,
      title: update.title ?? prev?.block.title ?? '',
      kind: update.kind ?? prev?.block.kind ?? '',
      status: status,
      toolName: update.toolName ?? prev?.block.toolName,
      mcpServer: mcp?.server ?? prev?.block.mcpServer,
      mcpTool: mcp?.tool ?? prev?.block.mcpTool,
      parentToolCallId: update.parentToolCallId ?? prev?.block.parentToolCallId,
      exitCode: exitCode,
      output: output?.text,
      outputTruncated: output?.truncated ?? false,
      paths: paths,
      diffs: diffs,
    );
    final input = arguments == null ? null : storedToolInput(call, arguments);
    final block = call.copyWith(
      input: input?.text,
      inputTruncated: input?.truncated ?? false,
    );
    turn.toolCalls[update.toolCallId] = (
      block: block,
      locationPaths: locationPaths,
      arguments: arguments,
      terminal: terminal,
      result: result,
    );
    if (block != prev?.block) await timeline.saveBlock(chatId, block);
  }

  @override
  Future<void> endTurn(String chatId, ChatActiveTurn turn) async {
    for (final call in turn.toolCalls.values) {
      if (_isFinished(call.block.status) || call.terminal.isEmpty) continue;
      final output = call.terminal.stored();
      await timeline.saveBlock(
        chatId,
        call.block.copyWith(
          output: output.text,
          outputTruncated: output.truncated,
        ),
      );
    }
  }

  static bool _isFinished(String? status) =>
      status == 'completed' || status == 'failed';
}
