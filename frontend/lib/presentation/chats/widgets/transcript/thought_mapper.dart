import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_block_mapper.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_transcript_scope.dart';
import 'package:agentic_hive_frontend/presentation/runs/utils/run_l10n.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';

/// Shows agent reasoning: its current subject while it runs, then how long it
/// took when that was recorded.
final class ThoughtMapper extends ChatBlockMapper<ChatBlockThought> {
  /// Creates the mapper.
  const new();

  @override
  HiveTranscriptBlock map(ChatBlockThought block, ChatTranscriptScope scope) {
    final endedAt = block.endedAt;
    final running = endedAt == null && block.id == scope.openBlockId;
    return HiveTranscriptThinking(
      id: block.id,
      text: block.text,
      title: running ? scope.l10n.chatThinking : scope.l10n.chatThought,
      detail: running
          ? thoughtSubject(block.text)
          : endedAt == null
          ? null
          : RunL10n.formatSpan(endedAt.difference(block.createdAt)),
      running: running,
    );
  }
}

final RegExp _heading = RegExp(
  r'^\s*(?:\*\*([^*\n]+)\*\*|#{1,6}[ \t]+([^\n]+?))\s*$',
  multiLine: true,
);

/// What the reasoning in [text] is about now: its latest heading, or its first
/// line when it has none. Null while there is no text to take it from.
String? thoughtSubject(String text) {
  final heading = _heading.allMatches(text).lastOrNull;
  final line =
      heading?.group(1) ??
      heading?.group(2) ??
      text.trimLeft().split('\n').first;
  final subject = line.replaceAll(RegExp('[*`#]'), '').trim();
  return subject.isEmpty ? null : subject;
}
