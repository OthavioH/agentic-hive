import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_active_turn.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_folder_store.dart';
import 'package:agentic_hive_backend/src/domain/chats/tool_image_files.dart';
import 'package:agentic_hive_backend/src/domain/chats/tool_input.dart';
import 'package:agentic_hive_backend/src/domain/chats/tool_output.dart';
import 'package:agentic_hive_backend/src/domain/chats/updates/chat_update_handler.dart';
import 'package:agentic_hive_backend/src/domain/chats/updates/plan_handler.dart';
import 'package:agentic_hive_backend/src/logging/log_event.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

/// Creates or updates the block of a tool call.
///
/// Live command output is held in memory and stored once, when the call or the
/// turn ends. Inline tool-result images are written under the chat's
/// `tool_images/` directory so raw base64 never enters SQLite.
final class ToolCallHandler extends ChatUpdateHandler<AcpToolCallUpdate> {
  /// Creates the handler.
  new(super.timeline, {this._folders, p.Context? pathContext})
    : _path = pathContext ?? p.context;

  static final Logger _log = Logger('chats');

  final ChatFolderStore? _folders;
  final p.Context _path;
  late final PlanHandler _plan = PlanHandler(timeline);

  @override
  Future<void> apply(
    String chatId,
    ChatActiveTurn turn,
    AcpToolCallUpdate update,
  ) async {
    final prev = turn.toolCalls[update.toolCallId];
    final arguments = update.toolArguments ?? prev?.arguments;
    // An update_steps call is the task list, so it goes to the plan. Follow-ups
    // may lack the name, so the stored block or the plan ids identify it too.
    final isSteps =
        update.toolName == updateStepsTool ||
        prev?.block.toolName == updateStepsTool ||
        turn.planCallIds.contains(update.toolCallId);
    if (isSteps) {
      final entries = stepsPlanEntries(arguments);
      if (entries != null) {
        turn.planCallIds.add(update.toolCallId);
        await _plan.applyEntries(chatId, turn, entries);
        return;
      }
      if (turn.planCallIds.contains(update.toolCallId)) return;
    }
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
    // Claude Code reports a failed command as exit 1 and writes its real code
    // at the start of the output; a Claude call is one that names its tool.
    final toolName = update.toolName ?? prev?.block.toolName;
    final claudeExit = status == 'failed' && toolName != null
        ? claudeExitCodeOf(output?.text ?? '')
        : null;
    final mcp = update.mcpTool;

    final fileImages = _mergeFileImages(
      existing: prev?.fileImages ?? const <ChatToolImage>[],
      candidates: <String>[...locationPaths, ...update.resourceLinkUris],
      rootDir: turn.targetPath,
    );
    final inlineImages = List<ChatToolImage>.of(
      prev?.inlineImages ?? const <ChatToolImage>[],
    );
    final inlineHashes = Set<String>.of(
      prev?.inlineImageHashes ?? const <String>{},
    );
    await _collectInlineImages(
      chatId: chatId,
      update: update,
      fileImages: fileImages,
      inlineImages: inlineImages,
      inlineHashes: inlineHashes,
    );
    final images = inlineImages.isNotEmpty ? inlineImages : fileImages;

    final call = ChatBlockToolCall(
      id: prev?.block.id ?? timeline.generateId(),
      sequence: prev?.block.sequence ?? turn.nextBlockSeq(),
      turnId: turn.turn.id,
      createdAt: prev?.block.createdAt ?? timeline.now(),
      toolCallId: update.toolCallId,
      title: update.title ?? prev?.block.title ?? '',
      kind: update.kind ?? prev?.block.kind ?? '',
      status: status,
      toolName: toolName,
      mcpServer: mcp?.server ?? prev?.block.mcpServer,
      mcpTool: mcp?.tool ?? prev?.block.mcpTool,
      parentToolCallId: update.parentToolCallId ?? prev?.block.parentToolCallId,
      exitCode: claudeExit ?? exitCode,
      output: output?.text,
      outputTruncated: output?.truncated ?? false,
      paths: paths,
      diffs: diffs,
      images: images,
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
      inlineImages: inlineImages,
      inlineImageHashes: inlineHashes,
      fileImages: fileImages,
    );
    // An update_steps call whose steps are not readable yet waits for them, so
    // it is not shown as a row that the plan would replace.
    final waiting = isSteps && !_isFinished(status);
    if (block != prev?.block && !waiting) {
      await timeline.saveBlock(chatId, block);
    }
  }

  List<ChatToolImage> _mergeFileImages({
    required List<ChatToolImage> existing,
    required List<String> candidates,
    required String rootDir,
  }) {
    if (rootDir.isEmpty || candidates.isEmpty) return existing;
    final byPath = <String, ChatToolImage>{
      for (final img in existing)
        if (img.path != null) _path.canonicalize(img.path!): img,
    };
    final merged = List<ChatToolImage>.of(existing);
    for (final raw in candidates) {
      final normalized = normalizeToolFilePath(
        raw,
        rootDir: rootDir,
        pathContext: _path,
      );
      if (normalized == null || !hasToolImageExtension(normalized, _path)) {
        continue;
      }
      if (!isToolImagePathInRoot(
        normalized,
        rootDir: rootDir,
        pathContext: _path,
      )) {
        continue;
      }
      final key = _path.canonicalize(normalized);
      if (byPath.containsKey(key)) continue;
      final image = ChatToolImage(
        id: timeline.generateId(),
        fileName: _path.basename(normalized),
        path: normalized,
      );
      byPath[key] = image;
      merged.add(image);
    }
    return merged;
  }

  Future<void> _collectInlineImages({
    required String chatId,
    required AcpToolCallUpdate update,
    required List<ChatToolImage> fileImages,
    required List<ChatToolImage> inlineImages,
    required Set<String> inlineHashes,
  }) async {
    final folders = _folders;
    final rawImages = update.toolResultImages;
    if (folders == null || rawImages.isEmpty) return;

    for (final raw in rawImages) {
      final decoded = decodeInlineToolImage(raw.data);
      final nextIndex = inlineImages.length + 1;
      if (decoded == null) {
        final fallbackName = fileImages.isNotEmpty && inlineImages.isEmpty
            ? fileImages.first.fileName
            : _fallbackInlineName(nextIndex, _extensionForMime(raw.mimeType));
        final unreadableKey = 'unreadable:$fallbackName:${raw.data.length}';
        if (inlineHashes.add(unreadableKey)) {
          inlineImages.add(
            ChatToolImage(
              id: timeline.generateId(),
              fileName: fallbackName,
              mimeType: raw.mimeType,
            ),
          );
        }
        continue;
      }
      if (!inlineHashes.add(decoded.sha256)) continue;

      final imageId = timeline.generateId();
      final fileName = fileImages.isNotEmpty && inlineImages.isEmpty
          ? fileImages.first.fileName
          : _fallbackInlineName(nextIndex, decoded.extension);
      final saved = await folders.writeToolImage(
        chatId,
        imageId: imageId,
        extension: decoded.extension,
        bytes: decoded.bytes,
      );
      if (saved case FailureResult<String>(:final failure)) {
        _log.warning(
          LogEvent(
            'chats.tool_image_write_failed',
            fields: {'chatId': chatId, 'imageId': imageId},
            userContent: failure.message,
          ),
        );
      }
      inlineImages.add(
        ChatToolImage(
          id: imageId,
          fileName: fileName,
          mimeType: decoded.mimeType,
        ),
      );
    }
  }

  static String _fallbackInlineName(int index, String ext) =>
      index == 1 ? 'image.$ext' : 'image-$index.$ext';

  static String _extensionForMime(String? mimeType) => switch (mimeType) {
    'image/jpeg' => 'jpg',
    'image/gif' => 'gif',
    'image/webp' => 'webp',
    _ => 'png',
  };

  @override
  Future<void> endTurn(String chatId, ChatActiveTurn turn) async {
    // An update_steps call that never read as steps is still a tool call.
    for (final entry in turn.toolCalls.entries) {
      final call = entry.value;
      if (call.block.toolName == updateStepsTool &&
          !turn.planCallIds.contains(entry.key) &&
          !_isFinished(call.block.status)) {
        await timeline.saveBlock(chatId, call.block);
      }
    }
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
