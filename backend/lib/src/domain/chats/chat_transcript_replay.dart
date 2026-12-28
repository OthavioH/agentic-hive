import 'package:agentic_hive_backend/src/domain/chats/chat_prompt_builder.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Maximum character count for a transcript replay prompt block.
const int chatReplayMaxChars = 200000;

const String _replayHeader =
    '# Conversation so far\n'
    'The messages below happened earlier in this chat. '
    'Continue from where it left off.';

/// Builds the Markdown "conversation so far" block, or `null` when [blocks]
/// has no turns.
String? buildChatTranscriptReplay(
  List<ChatBlock> blocks, {
  required Map<String, ({String path, String fileName})> attachments,
  int maxChars = chatReplayMaxChars,
}) {
  final byTurn = <String, List<ChatBlock>>{};
  for (final block in blocks) {
    final turnId = block.turnId;
    if (turnId == null) continue;
    (byTurn[turnId] ??= <ChatBlock>[]).add(block);
  }
  if (byTurn.isEmpty) return null;

  final turns = byTurn.values.toList()
    ..forEach((list) => list.sort((a, b) => a.sequence.compareTo(b.sequence)))
    ..sort((a, b) => a.first.sequence.compareTo(b.first.sequence));

  final renderedTurns = <String>[
    for (final turnBlocks in turns) _renderTurn(turnBlocks, attachments),
  ];

  for (var dropped = 0; dropped <= renderedTurns.length; dropped++) {
    final parts = <String>[
      _replayHeader,
      if (dropped > 0)
        '_$dropped earlier turn(s) omitted to fit the size limit._',
      for (var i = dropped; i < renderedTurns.length; i++)
        if (renderedTurns[i].isNotEmpty) renderedTurns[i],
    ];
    final candidate = parts.join('\n\n');
    if (candidate.length <= maxChars || dropped == renderedTurns.length) {
      return candidate;
    }
  }
  return _replayHeader;
}

String _renderTurn(
  List<ChatBlock> blocks,
  Map<String, ({String path, String fileName})> attachments,
) {
  final sections = <String>[];
  for (final block in blocks) {
    switch (block) {
      case ChatBlockUserMessage(
        :final text,
        :final attachmentIds,
        :final reviewComments,
      ):
        final lines = <String>['## User'];
        if (reviewComments.isNotEmpty) {
          lines.add(formatReviewCommentsMarkdown(reviewComments));
        }
        if (text.isNotEmpty) lines.add(text);
        final attLines = <String>[
          for (final id in attachmentIds)
            if (attachments[id] case final att?)
              '- ${att.path} (${att.fileName})',
        ];
        if (attLines.isNotEmpty) {
          lines
            ..add('Attachments:')
            ..addAll(attLines);
        }
        sections.add(lines.join('\n'));
      case ChatBlockAgentMessage(:final markdown):
        sections.add('## Agent\n$markdown');
      case ChatBlockToolCall(
        :final title,
        :final kind,
        :final status,
        :final paths,
      ):
        final name = title.isNotEmpty
            ? title
            : (kind != null && kind.isNotEmpty ? kind : 'tool');
        final state = status != null && status.isNotEmpty ? status : 'pending';
        final pathSuffix = paths.isNotEmpty ? ' — ${paths.join(', ')}' : '';
        sections.add('- Tool: $name [$state]$pathSuffix');
      case ChatBlockFormResponse(:final message, :final action, :final entries):
        if (action == ChatFormAction.dismissed) {
          sections.add('## Form dismissed\n$message');
        } else {
          final lines = <String>[
            '## Form submitted: $message',
            for (final entry in entries)
              '- ${entry.label}: ${entry.sensitive ? '[hidden]' : entry.value}',
          ];
          sections.add(lines.join('\n'));
        }
      case ChatBlockThought():
      case ChatBlockPlan():
      case ChatBlockEditedFiles():
      case ChatBlockDivider():
      case ChatBlockCompaction():
      case ChatBlockSubagentStarted():
        break;
    }
  }
  return sections.join('\n\n');
}
