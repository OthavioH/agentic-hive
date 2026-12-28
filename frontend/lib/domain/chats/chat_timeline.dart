import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Applies one [ChatEventPayload] to [detail] and returns the updated detail.
///
/// Events targeting another chat are ignored (returns [detail] unchanged).
/// Delta events whose target block is not yet in [detail] also return [detail]
/// unchanged so the caller can trigger a refetch.
ChatDetail applyChatEvent(ChatDetail detail, ChatEventPayload event) {
  if (event.chatId != detail.chat.id) {
    return detail;
  }

  return switch (event) {
    ChatEventBlockUpserted(:final block, :final attachments) => detail.copyWith(
      blocks: _upsertBlock(detail.blocks, block),
      attachments: _mergeAttachments(detail.attachments, attachments),
    ),
    ChatEventMarkdownDelta(:final blockId, :final text) => _appendToBlock(
      detail,
      blockId,
      (block) => switch (block) {
        ChatBlockAgentMessage(:final markdown) => block.copyWith(
          markdown: '$markdown$text',
        ),
        _ => null,
      },
    ),
    ChatEventThinkingDelta(:final blockId, :final text) => _appendToBlock(
      detail,
      blockId,
      (block) => switch (block) {
        ChatBlockThought(text: final existing) => block.copyWith(
          text: '$existing$text',
        ),
        _ => null,
      },
    ),
    ChatEventTurnStarted(:final turn) ||
    ChatEventTurnFinished(:final turn) => detail.copyWith(
      turns: _upsertTurn(detail.turns, turn),
      chat: detail.chat.copyWith(latestTurnStatus: turn.status),
    ),
    ChatEventContextUsageUpdated(:final contextUsage) => detail.copyWith(
      chat: detail.chat.copyWith(contextUsage: contextUsage),
    ),
    ChatEventBackgroundShellUpserted(:final shell) => detail.copyWith(
      backgroundShells: _upsertBackgroundShell(detail.backgroundShells, shell),
    ),
    ChatEventBackgroundShellOutputDelta(:final shellId, :final text) =>
      _appendBackgroundShellOutput(detail, shellId, text),
    ChatEventQueueUpdated(:final queue) => detail.copyWith(queue: queue),
    ChatEventReviewCommentsUpdated(:final comments) => detail.copyWith(
      reviewComments: comments,
    ),
    ChatEventSteeringSupportChanged(:final supported) => detail.copyWith(
      steeringSupported: supported,
    ),
    ChatEventPermissionRequested() ||
    ChatEventPermissionResolved() ||
    ChatEventQuestionRequested() ||
    ChatEventQuestionResolved() ||
    ChatEventFormRequested() ||
    ChatEventFormResolved() ||
    ChatEventAvailableCommandsUpdated() ||
    ChatEventReviewChanged() => detail,
  };
}

List<ChatAttachment> _mergeAttachments(
  List<ChatAttachment> existing,
  List<ChatAttachment> incoming,
) {
  if (incoming.isEmpty) return existing;
  final knownIds = {for (final a in existing) a.id};
  final added = [
    for (final a in incoming)
      if (!knownIds.contains(a.id)) a,
  ];
  if (added.isEmpty) return existing;
  return <ChatAttachment>[...existing, ...added];
}

List<ChatBlock> _upsertBlock(List<ChatBlock> blocks, ChatBlock incoming) {
  final next = <ChatBlock>[
    for (final block in blocks)
      if (block.id != incoming.id) block,
    incoming,
  ]..sort((a, b) => a.sequence.compareTo(b.sequence));
  return next;
}

ChatDetail _appendToBlock(
  ChatDetail detail,
  String blockId,
  ChatBlock? Function(ChatBlock block) update,
) {
  final index = detail.blocks.indexWhere((b) => b.id == blockId);
  if (index < 0) return detail;
  final updatedBlock = update(detail.blocks[index]);
  if (updatedBlock == null) return detail;
  final nextBlocks = List<ChatBlock>.of(detail.blocks);
  nextBlocks[index] = updatedBlock;
  return detail.copyWith(blocks: nextBlocks);
}

List<ChatTurn> _upsertTurn(List<ChatTurn> turns, ChatTurn incoming) {
  final next = <ChatTurn>[
    for (final turn in turns)
      if (turn.id != incoming.id) turn,
    incoming,
  ]..sort((a, b) => a.sequence.compareTo(b.sequence));
  return next;
}

List<ChatBackgroundShell> _upsertBackgroundShell(
  List<ChatBackgroundShell> shells,
  ChatBackgroundShell incoming,
) {
  final index = shells.indexWhere((s) => s.id == incoming.id);
  if (index < 0) return <ChatBackgroundShell>[...shells, incoming];
  final next = List<ChatBackgroundShell>.of(shells);
  next[index] = incoming;
  return next;
}

ChatDetail _appendBackgroundShellOutput(
  ChatDetail detail,
  String shellId,
  String text,
) {
  if (text.isEmpty) return detail;
  final index = detail.backgroundShells.indexWhere((s) => s.id == shellId);
  if (index < 0) return detail;
  final existing = detail.backgroundShells[index];
  final next = List<ChatBackgroundShell>.of(detail.backgroundShells);
  next[index] = existing.copyWith(output: '${existing.output}$text');
  return detail.copyWith(backgroundShells: next);
}
