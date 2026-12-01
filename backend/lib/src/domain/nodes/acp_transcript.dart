import 'dart:convert';

import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/domain/nodes/transcript_interpreter.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Turns the stored ACP lines of one attempt into transcript entries.
final class AcpTranscript {
  RunLogEntry? _runFirst;
  bool _runIsThought = false;
  final StringBuffer _runText = StringBuffer();
  final Map<String, ({RunLogEntry first, String name, JsonMap input})> _tools =
      <String, ({RunLogEntry first, String name, JsonMap input})>{};

  /// Interprets one incoming JSON-RPC [message]; null shows it as plain text.
  List<TranscriptEntry>? interpret(JsonMap message, RunLogEntry entry) {
    final params = message['params'];
    if (message['method'] == 'session/update' && params is JsonMap) {
      return _update(AcpSessionUpdate.fromParams(params), entry);
    }
    final result = message['result'];
    if (result is! JsonMap) return null;
    final response = AcpPromptResult.fromJson(result);
    if (response == null) return null;
    _runFirst = null;
    return <TranscriptEntry>[
      TranscriptEntry.finalResult(
        id: transcriptEntryId(entry),
        firstOffset: entry.offset,
        lastOffset: entry.offset,
        status: response.stopReason,
        inputTokens: response.usage?.inputTokens,
        outputTokens: response.usage?.outputTokens,
      ),
    ];
  }

  List<TranscriptEntry>? _update(AcpSessionUpdate update, RunLogEntry entry) {
    if (update is AcpMessageChunk) {
      return _chunk(update.text, entry, isThought: false);
    }
    if (update is AcpThoughtChunk) {
      return _chunk(update.text, entry, isThought: true);
    }
    // Any other update ends the current run of chunks.
    _runFirst = null;
    return switch (update) {
      AcpToolCallUpdate() => _toolCall(update, entry),
      AcpPlanUpdate() => <TranscriptEntry>[
        TranscriptEntry.plainText(
          id: transcriptEntryId(entry),
          firstOffset: entry.offset,
          lastOffset: entry.offset,
          stream: RunOutputStream.stdout,
          text: [
            'Plan:',
            for (final step in update.entries)
              '- [${step.status ?? 'pending'}] ${step.content}',
          ].join('\n'),
        ),
      ],
      AcpUsageUpdate() || AcpAvailableCommandsUpdate() => const [],
      _ => null,
    };
  }

  List<TranscriptEntry> _chunk(
    String text,
    RunLogEntry entry, {
    required bool isThought,
  }) {
    if (_runFirst == null || _runIsThought != isThought) {
      _runFirst = entry;
      _runIsThought = isThought;
      _runText.clear();
    }
    _runText.write(text);
    if (_runText.isEmpty) return const [];
    final first = _runFirst!;
    final build = isThought
        ? TranscriptEntry.thinking
        : TranscriptEntry.agentMessage;
    return <TranscriptEntry>[
      build(
        id: transcriptEntryId(first),
        firstOffset: first.offset,
        lastOffset: entry.offset,
        text: _runText.toString(),
      ),
    ];
  }

  List<TranscriptEntry> _toolCall(AcpToolCallUpdate update, RunLogEntry entry) {
    final known = _tools[update.toolCallId];
    final rawInput = update.raw['rawInput'];
    final tool = (
      first: known?.first ?? entry,
      name: update.title ?? known?.name ?? update.kind ?? 'tool',
      input: rawInput is JsonMap
          ? rawInput
          : known?.input ?? const <String, Object?>{},
    );
    _tools[update.toolCallId] = tool;
    final failed = update.status == 'failed';
    return <TranscriptEntry>[
      TranscriptEntry.toolCall(
        id: transcriptEntryId(tool.first),
        firstOffset: tool.first.offset,
        lastOffset: entry.offset,
        name: tool.name,
        input: tool.input,
        callId: update.toolCallId,
      ),
      if (failed || update.status == 'completed')
        TranscriptEntry.toolResult(
          id: transcriptEntryId(tool.first, 1),
          firstOffset: tool.first.offset,
          lastOffset: entry.offset,
          output: _toolOutput(update.raw),
          callId: update.toolCallId,
          isError: failed,
        ),
    ];
  }

  static String _toolOutput(JsonMap update) {
    final output = update['rawOutput'];
    if (output is String) return output;
    if (output != null) return jsonEncode(output);
    final content = update['content'];
    if (content is! List<Object?>) return '';
    return <String>[
      for (final item in content)
        if (item case {'content': {'text': final String text}}) text,
    ].join('\n');
  }
}
