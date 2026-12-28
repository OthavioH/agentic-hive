import 'dart:async';

import 'package:agentic_hive_frontend/domain/chats/use_cases/get_chat_attachment.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/get_tool_call_image.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/agent_message_mapper.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_block_mapper.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_permission_block.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_question_block.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_tool_image_preview.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_transcript_scope.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_turn_author_block.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_turn_outcome_block.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/compaction_mapper.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/divider_mapper.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/edited_files_mapper.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/form_response_mapper.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/plan_mapper.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/subagent_started_mapper.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/thought_mapper.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/tool_call_group_block.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/tool_call_mapper.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/user_message_mapper.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// One mapper per kind of chat block.
const List<ChatBlockMapper> _blockMappers = <ChatBlockMapper>[
  UserMessageMapper(),
  AgentMessageMapper(),
  ThoughtMapper(),
  ToolCallMapper(),
  PlanMapper(),
  EditedFilesMapper(),
  DividerMapper(),
  CompactionMapper(),
  SubagentStartedMapper(),
  FormResponseMapper(),
];

/// Scrollable chat transcript rendering [ChatDetail] blocks, per-turn outcome
/// banners, and pending permission/question cards via [HiveTranscriptView].
class ChatTranscript extends StatefulWidget {
  /// Creates a [ChatTranscript].
  const new({
    required this.detail,
    required this.pendingPermissions,
    required this.pendingQuestions,
    required this.getAttachment,
    required this.getToolCallImage,
    required this.onRetry,
    this.answeringIds = const <String>{},
    this.onAnswerPermission,
    this.onAnswerQuestion,
    this.onTapLink,
    this.onOpenReviewComment,
    this.isRetrying = false,
    this.controller,
    super.key,
  });

  /// Full chat detail (turns, blocks, attachments).
  final ChatDetail detail;

  /// Pending permission requests keyed by `requestId`.
  final Map<String, ChatEventPermissionRequested> pendingPermissions;

  /// Pending human questions keyed by `questionId`.
  final Map<String, ChatEventQuestionRequested> pendingQuestions;

  /// Fetches the images sent in the chat.
  final GetChatAttachment getAttachment;

  /// Fetches images belonging to this chat's tool calls.
  final GetToolCallImage getToolCallImage;

  /// Request/question IDs currently submitting an answer.
  final Set<String> answeringIds;

  /// Called when the user selects an option on a pending permission card.
  final void Function(String requestId, String optionId)? onAnswerPermission;

  /// Called when the user submits answers on a pending question card.
  final void Function(String questionId, List<String> answers)?
  onAnswerQuestion;

  /// Opens the file of a sent review comment at its line.
  final void Function(ChatReviewComment comment)? onOpenReviewComment;

  /// Called when the user taps a link inside a Markdown message.
  final ValueChanged<String>? onTapLink;

  /// Called when the user clicks Retry on the latest failed turn. Null
  /// disables it.
  final VoidCallback? onRetry;

  /// Whether a retry request is in flight.
  final bool isRetrying;

  /// Optional external [HiveTranscriptController] (useful in tests/gallery).
  final HiveTranscriptController? controller;

  @override
  State<ChatTranscript> createState() => _ChatTranscriptState();
}

class _ChatTranscriptState extends State<ChatTranscript> {
  HiveTranscriptController? _ownedController;
  final Map<String, ({List<ChatFileDiff> diffs, HiveDiffDocument document})>
  _diffCache =
      <String, ({List<ChatFileDiff> diffs, HiveDiffDocument document})>{};

  HiveTranscriptController get _controller =>
      widget.controller ?? (_ownedController ??= HiveTranscriptController());

  @override
  void initState() {
    super.initState();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncBlocks();
  }

  @override
  void didUpdateWidget(ChatTranscript oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncBlocks();
  }

  @override
  void dispose() {
    _diffCache.clear();
    _ownedController?.dispose();
    super.dispose();
  }

  HiveDiffDocument _cachedDiff(String key, List<ChatFileDiff> diffs) {
    final existing = _diffCache[key];
    if (existing != null && listEquals(existing.diffs, diffs)) {
      return existing.document;
    }
    final document = HiveDiffDocument.fromEdits(<HiveDiffEdit>[
      for (final diff in diffs) (oldText: diff.oldText, newText: diff.newText),
    ]);
    _diffCache[key] = (diffs: List<ChatFileDiff>.of(diffs), document: document);
    return document;
  }

  void _syncBlocks() {
    final l10n = AppLocalizations.of(context)!;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final visualRegistry = context
        .dependOnInheritedWidgetOfExactType<NodeVisualScope>()
        ?.registry;
    final detail = widget.detail;
    final attachmentsByBlock = <String, List<ChatAttachment>>{};
    for (final att in detail.attachments) {
      final blockId = att.blockId;
      if (blockId == null) continue;
      attachmentsByBlock
          .putIfAbsent(blockId, () => <ChatAttachment>[])
          .add(att);
    }

    final blocksByTurn = <String?, List<ChatBlock>>{};
    final diffsByTurn = <String?, Map<String, List<ChatFileDiff>>>{};
    for (final block in detail.blocks) {
      blocksByTurn.putIfAbsent(block.turnId, () => <ChatBlock>[]).add(block);
      if (block is ChatBlockToolCall &&
          block.status != 'failed' &&
          block.diffs.isNotEmpty) {
        final byPath = diffsByTurn.putIfAbsent(
          block.turnId,
          () => <String, List<ChatFileDiff>>{},
        );
        for (final diff in block.diffs) {
          byPath.putIfAbsent(diff.path, () => <ChatFileDiff>[]).add(diff);
        }
      }
    }
    final usedDiffKeys = <String>{};

    final permissionsByTurn = <String, List<ChatEventPermissionRequested>>{};
    for (final p in widget.pendingPermissions.values) {
      permissionsByTurn
          .putIfAbsent(p.turnId, () => <ChatEventPermissionRequested>[])
          .add(p);
    }

    final questionsByTurn = <String, List<ChatEventQuestionRequested>>{};
    for (final q in widget.pendingQuestions.values) {
      questionsByTurn
          .putIfAbsent(q.turnId, () => <ChatEventQuestionRequested>[])
          .add(q);
    }

    final workingTurn = detail.turns
        .where(
          (turn) =>
              turn.status.isActive &&
              !permissionsByTurn.containsKey(turn.id) &&
              !questionsByTurn.containsKey(turn.id),
        )
        .lastOrNull;
    final openBlock = blocksByTurn[workingTurn?.id]?.lastOrNull;

    final scope = ChatTranscriptScope(
      l10n: l10n,
      chatId: detail.chat.id,
      activeTurnIds: <String>{
        for (final turn in detail.turns)
          if (turn.status.isActive) turn.id,
      },
      locale: locale,
      attachmentsByBlock: attachmentsByBlock,
      getAttachment: widget.getAttachment,
      getToolCallImage: widget.getToolCallImage,
      onOpenToolImage: (fileName, image) => unawaited(
        showChatToolImagePreview(context, fileName: fileName, image: image),
      ),
      onCopy: _copy,
      openBlockId: workingTurn == null ? null : openBlock?.id,
      onOpenReviewComment: widget.onOpenReviewComment,
      diffsByTurn: diffsByTurn,
      buildDiff: (key, diffs) {
        usedDiffKeys.add(key);
        return _cachedDiff(key, diffs);
      },
    );
    final mapped = <HiveTranscriptBlock>[];

    // Unassociated blocks (turnId == null), if any.
    for (final block in blocksByTurn[null] ?? const <ChatBlock>[]) {
      final converted = _toBlock(block, scope);
      if (converted != null) mapped.add(converted);
    }

    final latestTurnId = detail.turns.isNotEmpty ? detail.turns.last.id : null;

    for (final turn in detail.turns) {
      final turnBlocks = blocksByTurn[turn.id] ?? const <ChatBlock>[];
      for (final block in turnBlocks) {
        if (block is! ChatBlockUserMessage || block.steered) continue;
        final converted = _toBlock(block, scope);
        if (converted != null) mapped.add(converted);
      }

      mapped
        ..add(chatTurnAuthorBlock(l10n, visualRegistry, turn))
        ..addAll(
          groupToolCalls(
            turnBlocks.where(
              (block) =>
                  (block is! ChatBlockUserMessage || block.steered) &&
                  block is! ChatBlockPlan,
            ),
            scope,
            (block) => _toBlock(block, scope),
          ),
        );

      final showsItsProgress = switch (openBlock) {
        ChatBlockThought(:final endedAt) => endedAt == null,
        ChatBlockCompaction(:final status) =>
          status == ChatCompactionStatus.inProgress,
        _ => false,
      };
      if (turn == workingTurn && !showsItsProgress) {
        mapped.add(
          HiveTranscriptWorking(
            id: 'working_${turn.id}',
            label: l10n.chatWorking,
          ),
        );
      }

      if (!turn.status.isActive && turn.finishedAt != null) {
        final agentMarkdowns = <String>[
          for (final block in turnBlocks)
            if (block is ChatBlockAgentMessage) block.markdown,
        ];
        if (agentMarkdowns.isNotEmpty) {
          mapped.add(
            HiveTranscriptTurnMeta(
              id: 'meta_${turn.id}',
              meta: scope.meta(turn.finishedAt!, agentMarkdowns.join('\n\n')),
            ),
          );
        }
      }

      final outcome = chatTurnOutcomeBlock(
        l10n,
        turn,
        isLatest: turn.id == latestTurnId,
        isRetrying: widget.isRetrying,
        hasPendingQuestion: questionsByTurn.containsKey(turn.id),
        onRetry: detail.chat.folderMissing ? null : widget.onRetry,
      );
      if (outcome != null) mapped.add(outcome);

      final permHarness = (turn.harnessId ?? detail.chat.harnessId).displayName;
      for (final perm
          in permissionsByTurn[turn.id] ??
              const <ChatEventPermissionRequested>[]) {
        mapped.add(
          chatPermissionBlock(
            l10n,
            perm,
            harnessName: permHarness,
            busy: widget.answeringIds.contains(perm.requestId),
            onAnswer: widget.onAnswerPermission,
          ),
        );
      }

      for (final question
          in questionsByTurn[turn.id] ?? const <ChatEventQuestionRequested>[]) {
        mapped.add(
          chatQuestionBlock(
            question,
            busy: widget.answeringIds.contains(question.questionId),
            onAnswer: widget.onAnswerQuestion,
          ),
        );
      }
    }

    _diffCache.removeWhere((key, _) => !usedDiffKeys.contains(key));
    _controller
      ..clear()
      ..upsertAll(mapped);
  }

  void _copy(String text) {
    unawaited(Clipboard.setData(ClipboardData(text: text)));
    if (mounted) {
      HiveToast.show(
        context,
        tone: HiveToastTone.success,
        message: AppLocalizations.of(context)!.chatCopied,
      );
    }
  }

  HiveTranscriptBlock? _toBlock(ChatBlock block, ChatTranscriptScope scope) =>
      _blockMappers.firstWhere((m) => m.accepts(block)).map(block, scope);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return HiveTranscriptView(
      controller: _controller,
      framed: false,
      onTapLink: widget.onTapLink,
      labels: HiveTranscriptLabels(
        semanticLabel: l10n.runDetailTabTranscript,
        jumpToBottom: l10n.runDetailOutputJumpToBottom,
        thinking: l10n.runDetailTranscriptThinking,
        toolResult: l10n.runDetailTranscriptToolResult,
        error: l10n.runDetailTranscriptError,
        stderr: l10n.runDetailOutputStderrLabel,
        showLess: l10n.runDetailShowLess,
        showAll: l10n.runDetailShowAll,
        emptyLabel: l10n.runDetailTranscriptEmpty,
        copyCode: l10n.markdownCopyCode,
        mermaid: HiveMermaidLabels(
          diagram: l10n.markdownMermaidDiagram,
          showSource: l10n.markdownMermaidShowSource,
          showDiagram: l10n.markdownMermaidShowDiagram,
        ),
      ),
    );
  }
}
