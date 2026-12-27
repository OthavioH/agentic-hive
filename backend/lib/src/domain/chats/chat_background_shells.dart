import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_live_session.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_timeline.dart';
import 'package:agentic_hive_backend/src/domain/chats/tool_output.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Tracks live background shells spawned through the ACP `asyncTasks`
/// extension, streams their output (from `terminal_output_delta` or an
/// adapter-reported `outputFilePath`), and records finish notices in the
/// conversation timeline.
final class ChatBackgroundShells {
  /// Creates a background shell tracker.
  new({
    required this._timeline,
    required this._onShellFinishedDivider,
    required this._onShellCountChanged,
    this._pollInterval = const Duration(milliseconds: 500),
  });

  static const int _maxSingleReadBytes = toolOutputMaxChars * 4;

  final ChatTimeline _timeline;
  final Future<void> Function(
    String chatId,
    ChatDividerKind kind, {
    String? label,
  })
  _onShellFinishedDivider;
  final void Function(String chatId) _onShellCountChanged;
  final Duration _pollInterval;

  final Map<String, _ChatShellState> _byChat = <String, _ChatShellState>{};

  /// Returns all tracked background shells for [chatId] in spawn order.
  List<ChatBackgroundShell> list(String chatId) {
    final state = _byChat[chatId];
    if (state == null || state.shells.isEmpty) {
      return const <ChatBackgroundShell>[];
    }
    return List<ChatBackgroundShell>.unmodifiable([
      for (final live in state.shells.values) live.shell,
    ]);
  }

  /// Whether [chatId] has at least one background shell still running.
  bool hasRunning(String chatId) {
    final state = _byChat[chatId];
    if (state == null) return false;
    return state.shells.values.any((live) => live.shell.status.isRunning);
  }

  /// Records tool call metadata and forwards live terminal output for any
  /// background shell associated with `update.toolCallId`.
  void handleToolCallUpdate(String chatId, AcpToolCallUpdate update) {
    final state = _byChat.putIfAbsent(chatId, _ChatShellState.new);
    final prevInfo = state.toolCallInfo[update.toolCallId];
    final nextCommand = update.commandText ?? prevInfo?.command;
    final nextTitle = update.title ?? prevInfo?.title;
    state.toolCallInfo[update.toolCallId] = (
      command: nextCommand,
      title: nextTitle,
    );

    if (update.isBackgrounded) {
      state.detachedToolCalls.add(update.toolCallId);
    }

    final live = _findByToolCallId(state, update.toolCallId);
    if (live == null) return;

    var metadataChanged = false;
    if (update.commandText case final command?
        when command != live.shell.command) {
      live.shell = live.shell.copyWith(command: command);
      metadataChanged = true;
    }

    if (!update.isBackgrounded) {
      if (update.terminalOutputDelta case final delta? when delta.isNotEmpty) {
        live.output.append(delta);
        final stored = live.output.stored();
        live.shell = live.shell.copyWith(
          output: stored.text,
          outputTruncated: stored.truncated,
        );
        final plainDelta = plainTerminalText(delta);
        if (plainDelta.isNotEmpty) {
          _timeline.emit(
            ChatEventPayload.backgroundShellOutputDelta(
              chatId: chatId,
              shellId: live.shell.id,
              text: plainDelta,
            ),
          );
        }
      }
      if (update.terminalOutput case final full?) {
        live.output.replace(full);
        final stored = live.output.stored();
        live.shell = live.shell.copyWith(
          output: stored.text,
          outputTruncated: stored.truncated,
        );
        metadataChanged = true;
      }
    }

    if (update.exitCode case final code?
        when !state.detachedToolCalls.contains(update.toolCallId) &&
            live.shell.exitCode != code) {
      live.shell = live.shell.copyWith(exitCode: code);
      metadataChanged = true;
    }

    if (metadataChanged) {
      _timeline.emit(
        ChatEventPayload.backgroundShellUpserted(
          chatId: chatId,
          shell: live.shell,
        ),
      );
    }
  }

  /// Registers a newly spawned background shell from `async_task_spawned`.
  ///
  /// Non-shell tasks (such as Claude Code's `taskType: 'turn'`) are ignored.
  void handleSpawned(String chatId, AcpAsyncTaskSpawned update) {
    if (update.taskType != null && update.taskType != 'shell') return;
    final state = _byChat.putIfAbsent(chatId, _ChatShellState.new);
    final toolInfo = update.toolCallId == null
        ? null
        : state.toolCallInfo[update.toolCallId];
    final description = update.description?.trim();
    final rawName = update.name.trim();
    final command =
        toolInfo?.command ??
        (description != null && description.isNotEmpty ? description : null) ??
        toolInfo?.title ??
        rawName;
    final name = rawName.isNotEmpty ? rawName : command;

    final existing = state.shells[update.asyncTaskId];
    final shell = ChatBackgroundShell(
      id: update.asyncTaskId,
      name: name,
      command: command,
      status: ChatBackgroundShellStatus.running,
      startedAt: existing?.shell.startedAt ?? _timeline.now(),
      toolCallId: update.toolCallId,
      canStop: update.canStop,
      output: existing?.shell.output ?? '',
      outputTruncated: existing?.shell.outputTruncated ?? false,
    );
    if (existing != null) {
      existing.shell = shell;
    } else {
      state.shells[update.asyncTaskId] = _LiveShell(shell);
    }
    _timeline.emit(
      ChatEventPayload.backgroundShellUpserted(chatId: chatId, shell: shell),
    );
  }

  /// Handles `async_task_progress`, starting file polling when the adapter
  /// writes background output to [AcpAsyncTaskProgress.outputFilePath].
  void handleProgress(String chatId, AcpAsyncTaskProgress update) {
    final state = _byChat[chatId];
    final live = state?.shells[update.asyncTaskId];
    if (live == null || !live.shell.status.isRunning) return;
    final path = update.outputFilePath?.trim();
    if (path == null || path.isEmpty) return;

    if (live.outputFilePath != path) {
      live
        ..outputFilePath = path
        ..fileOffset = 0;
    }
    _pollOutputFile(chatId, live);
    live.pollTimer ??= Timer.periodic(
      _pollInterval,
      (_) => _pollOutputFile(chatId, live),
    );
  }

  /// Handles `async_task_state_update` for a tracked background shell.
  void handleStateUpdate(String chatId, AcpAsyncTaskStateUpdate update) {
    final state = _byChat[chatId];
    final live = state?.shells[update.asyncTaskId];
    if (live == null) return;
    final nextStatus = switch (update.state) {
      'completed' => ChatBackgroundShellStatus.completed,
      'stopped' ||
      'cancelled' ||
      'canceled' => ChatBackgroundShellStatus.stopped,
      'failed' || 'error' => ChatBackgroundShellStatus.failed,
      _ => null,
    };
    if (nextStatus == null) return;
    _finishShell(chatId, live, nextStatus);
  }

  /// Requests stopping background shell [shellId] in [chatId] over ACP.
  Future<Result<ChatBackgroundShell>> stop(
    String chatId,
    ChatLiveSession? session,
    String shellId,
  ) async {
    final state = _byChat[chatId];
    final live = state?.shells[shellId];
    if (live == null) {
      return FailureResult(
        NotFoundFailure('Background shell "$shellId" was not found.'),
      );
    }
    if (!live.shell.status.isRunning) {
      return Success(live.shell);
    }
    if (!live.shell.canStop) {
      return FailureResult(
        ValidationFailure('Background shell "$shellId" cannot be stopped.'),
      );
    }
    final sessionId = session?.sessionId;
    if (session == null || sessionId == null || session.killing != null) {
      return const FailureResult(ConflictFailure('Chat session is not live.'));
    }

    try {
      final stopped = await session.client.stopAsyncTask(
        sessionId: sessionId,
        asyncTaskId: shellId,
      );
      if (stopped && live.shell.status.isRunning) {
        _finishShell(chatId, live, ChatBackgroundShellStatus.stopped);
      }
      return Success(live.shell);
    } on AcpRpcError catch (e) {
      return FailureResult(
        ConflictFailure('Could not stop background shell: ${e.message}'),
      );
    } on AcpConnectionClosed {
      return const FailureResult(ConflictFailure('Chat session closed.'));
    }
  }

  /// Clears all background shells for [chatId] when its live session ends.
  void clearSession(String chatId, {required bool notify}) {
    final state = _byChat.remove(chatId);
    if (state == null) return;
    final stamp = _timeline.now();
    for (final live in state.shells.values) {
      live.pollTimer?.cancel();
      live.pollTimer = null;
      if (notify && live.shell.status.isRunning) {
        live.shell = live.shell.copyWith(
          status: ChatBackgroundShellStatus.stopped,
          finishedAt: stamp,
          canStop: false,
        );
        _timeline.emit(
          ChatEventPayload.backgroundShellUpserted(
            chatId: chatId,
            shell: live.shell,
          ),
        );
      }
    }
  }

  /// Stops all polling timers on backend shutdown.
  void dispose() {
    for (final state in _byChat.values) {
      for (final live in state.shells.values) {
        live.pollTimer?.cancel();
        live.pollTimer = null;
      }
    }
    _byChat.clear();
  }

  void _finishShell(
    String chatId,
    _LiveShell live,
    ChatBackgroundShellStatus status,
  ) {
    if (!live.shell.status.isRunning) return;
    live.pollTimer?.cancel();
    live.pollTimer = null;
    _pollOutputFile(chatId, live);

    live.shell = live.shell.copyWith(
      status: status,
      finishedAt: _timeline.now(),
      canStop: false,
    );
    _timeline.emit(
      ChatEventPayload.backgroundShellUpserted(
        chatId: chatId,
        shell: live.shell,
      ),
    );

    if (!live.finishNoticed) {
      live.finishNoticed = true;
      final kind = switch (status) {
        ChatBackgroundShellStatus.completed =>
          ChatDividerKind.backgroundShellCompleted,
        ChatBackgroundShellStatus.stopped =>
          ChatDividerKind.backgroundShellStopped,
        ChatBackgroundShellStatus.failed =>
          ChatDividerKind.backgroundShellFailed,
        ChatBackgroundShellStatus.running =>
          ChatDividerKind.backgroundShellCompleted,
      };
      final label = live.shell.name.isNotEmpty
          ? live.shell.name
          : live.shell.command;
      unawaited(_onShellFinishedDivider(chatId, kind, label: label));
    }
    _onShellCountChanged(chatId);
  }

  void _pollOutputFile(String chatId, _LiveShell live) {
    final path = live.outputFilePath;
    if (path == null) return;
    try {
      final file = File(path);
      if (!file.existsSync()) return;
      final length = file.lengthSync();
      if (length <= live.fileOffset) return;

      final startOffset = length - live.fileOffset > _maxSingleReadBytes
          ? length - _maxSingleReadBytes
          : live.fileOffset;
      final raf = file.openSync();
      final List<int> bytes;
      try {
        raf.setPositionSync(startOffset);
        bytes = raf.readSync(length - startOffset);
      } finally {
        raf.closeSync();
      }
      live.fileOffset = length;
      if (bytes.isEmpty) return;

      final chunk = const Utf8Decoder(allowMalformed: true).convert(bytes);
      live.output.append(chunk);
      final stored = live.output.stored();
      live.shell = live.shell.copyWith(
        output: stored.text,
        outputTruncated: stored.truncated,
      );
      final plainDelta = plainTerminalText(chunk);
      if (plainDelta.isNotEmpty) {
        _timeline.emit(
          ChatEventPayload.backgroundShellOutputDelta(
            chatId: chatId,
            shellId: live.shell.id,
            text: plainDelta,
          ),
        );
      }
    } on FileSystemException {
      // Output file may be created lazily or removed as the process exits.
    }
  }

  _LiveShell? _findByToolCallId(_ChatShellState state, String toolCallId) {
    for (final live in state.shells.values) {
      if (live.shell.toolCallId == toolCallId) return live;
    }
    return null;
  }
}

final class _ChatShellState {
  final Map<String, _LiveShell> shells = <String, _LiveShell>{};
  final Map<String, ({String? command, String? title})> toolCallInfo =
      <String, ({String? command, String? title})>{};
  final Set<String> detachedToolCalls = <String>{};
}

final class _LiveShell {
  new(this.shell);

  ChatBackgroundShell shell;
  final ToolOutput output = ToolOutput();
  String? outputFilePath;
  int fileOffset = 0;
  Timer? pollTimer;
  bool finishNoticed = false;
}
