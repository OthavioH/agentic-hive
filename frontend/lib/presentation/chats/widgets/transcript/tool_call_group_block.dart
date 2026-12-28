import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_tool_action.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_transcript_scope.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/tool_call_mapper.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';

/// Maps [blocks] in order with [toBlock], putting two or more tool calls in a
/// row behind one line.
List<HiveTranscriptBlock> groupToolCalls(
  Iterable<ChatBlock> blocks,
  ChatTranscriptScope scope,
  HiveTranscriptBlock? Function(ChatBlock block) toBlock,
) {
  final mapped = <HiveTranscriptBlock>[];
  final run = <ChatBlockToolCall>[];
  void endRun() {
    if (run.length > 1) {
      mapped.add(_groupBlock(run, scope));
    } else if (run.isNotEmpty) {
      mapped.add(toBlock(run.single)!);
    }
    run.clear();
  }

  for (final block in blocks) {
    if (block is ChatBlockToolCall) {
      run.add(block);
      continue;
    }
    endRun();
    if (toBlock(block) case final converted?) mapped.add(converted);
  }
  endRun();
  return mapped;
}

/// Builds the line that stands for consecutive [calls].
HiveTranscriptToolGroup _groupBlock(
  List<ChatBlockToolCall> calls,
  ChatTranscriptScope scope,
) {
  final byAction = <ChatToolAction, List<ChatBlockToolCall>>{};
  for (final call in calls) {
    (byAction[ChatToolAction.of(call)] ??= <ChatBlockToolCall>[]).add(call);
  }
  final running = calls.any(scope.isRunning);
  final failed = calls.where((call) => call.status == 'failed').length;
  return HiveTranscriptToolGroup(
    id: 'tools_${calls.first.id}',
    title: <String>[
      for (final action in ChatToolAction.all)
        if (byAction[action] case final calls?)
          action.summary(scope.l10n, calls),
    ].join(' · '),
    running: running,
    statusLabel: running
        ? scope.l10n.chatToolRunning
        : failed > 0
        ? scope.l10n.chatToolsFailed(failed)
        : null,
    calls: <HiveTranscriptToolCall>[
      for (final (call, depth) in _nested(calls))
        const ToolCallMapper().map(call, scope, depth: depth),
    ],
  );
}

/// [calls] in order, with each call a subagent made placed under the
/// subagent's own call, and how deep it is.
List<(ChatBlockToolCall, int)> _nested(List<ChatBlockToolCall> calls) {
  final placed = <(ChatBlockToolCall, int)>[];
  for (final call in calls) {
    final parent = placed.indexWhere(
      (entry) => entry.$1.toolCallId == call.parentToolCallId,
    );
    if (parent == -1) {
      placed.add((call, 0));
      continue;
    }
    final parentDepth = placed[parent].$2;
    var end = parent + 1;
    while (end < placed.length && placed[end].$2 > parentDepth) {
      end++;
    }
    placed.insert(end, (call, parentDepth + 1));
  }
  return placed;
}
