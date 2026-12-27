import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_active_turn.dart';
import 'package:agentic_hive_backend/src/domain/chats/updates/chat_update_handler.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Creates or updates the block of a tool call.
final class ToolCallHandler extends ChatUpdateHandler<AcpToolCallUpdate> {
  /// Creates the handler.
  const new(super.timeline);

  @override
  Future<void> apply(
    String chatId,
    ChatActiveTurn turn,
    AcpToolCallUpdate update,
  ) async {
    await timeline.endOpenText(chatId, turn);
    final prev = turn.toolCalls[update.toolCallId];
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

    final block = ChatBlockToolCall(
      id: prev?.block.id ?? timeline.generateId(),
      sequence: prev?.block.sequence ?? turn.nextBlockSeq(),
      turnId: turn.turn.id,
      createdAt: prev?.block.createdAt ?? timeline.now(),
      toolCallId: update.toolCallId,
      title: update.title ?? prev?.block.title ?? '',
      kind: update.kind ?? prev?.block.kind ?? '',
      status: update.status ?? prev?.block.status ?? 'pending',
      paths: paths,
      diffs: diffs,
    );
    turn.toolCalls[update.toolCallId] = (
      block: block,
      locationPaths: locationPaths,
    );
    await timeline.saveBlock(chatId, block);
  }
}
