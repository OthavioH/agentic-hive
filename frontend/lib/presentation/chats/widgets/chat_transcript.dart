import 'dart:async';

import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_model_settings_menu.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_permission_actions.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_question_card.dart';
import 'package:agentic_hive_frontend/presentation/shared/transcript_tool_call_details.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// Scrollable chat transcript rendering [ChatDetail] blocks, per-turn outcome
/// banners, and pending permission/question cards via [HiveTranscriptView].
class ChatTranscript extends StatefulWidget {
  /// Creates a [ChatTranscript].
  const new({
    required this.detail,
    required this.pendingPermissions,
    required this.pendingQuestions,
    required this.onRetry,
    this.answeringIds = const <String>{},
    this.onAnswerPermission,
    this.onAnswerQuestion,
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

  /// Request/question IDs currently submitting an answer.
  final Set<String> answeringIds;

  /// Called when the user selects an option on a pending permission card.
  final void Function(String requestId, String optionId)? onAnswerPermission;

  /// Called when the user submits answers on a pending question card.
  final void Function(String questionId, List<String> answers)?
  onAnswerQuestion;

  /// Called when the user clicks Retry on the latest failed turn.
  final VoidCallback onRetry;

  /// Whether a retry request is in flight.
  final bool isRetrying;

  /// Optional external [HiveTranscriptController] (useful in tests/gallery).
  final HiveTranscriptController? controller;

  @override
  State<ChatTranscript> createState() => _ChatTranscriptState();
}

class _ChatTranscriptState extends State<ChatTranscript> {
  HiveTranscriptController? _ownedController;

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
    _ownedController?.dispose();
    super.dispose();
  }

  void _syncBlocks() {
    final l10n = AppLocalizations.of(context)!;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final visualRegistry = context
        .dependOnInheritedWidgetOfExactType<NodeVisualScope>()
        ?.registry;
    final detail = widget.detail;
    final attachmentsByBlock = <String, List<String>>{};
    for (final att in detail.attachments) {
      final blockId = att.blockId;
      if (blockId == null) continue;
      attachmentsByBlock
          .putIfAbsent(blockId, () => <String>[])
          .add(att.fileName);
    }

    final blocksByTurn = <String?, List<ChatBlock>>{};
    for (final block in detail.blocks) {
      blocksByTurn.putIfAbsent(block.turnId, () => <ChatBlock>[]).add(block);
    }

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

    final mapped = <HiveTranscriptBlock>[];

    // Unassociated blocks (turnId == null), if any.
    for (final block in blocksByTurn[null] ?? const <ChatBlock>[]) {
      final converted = _toBlock(
        l10n,
        locale,
        block,
        attachmentsByBlock,
        includeMeta: false,
      );
      if (converted != null) mapped.add(converted);
    }

    final latestTurnId = detail.turns.isNotEmpty ? detail.turns.last.id : null;

    for (final turn in detail.turns) {
      final turnBlocks = blocksByTurn[turn.id] ?? const <ChatBlock>[];
      for (final block in turnBlocks) {
        if (block is! ChatBlockUserMessage) continue;
        final converted = _toBlock(l10n, locale, block, attachmentsByBlock);
        if (converted != null) mapped.add(converted);
      }

      mapped.add(_authorBlock(l10n, visualRegistry, turn));

      for (final block in turnBlocks) {
        if (block is ChatBlockUserMessage) continue;
        final converted = _toBlock(l10n, locale, block, attachmentsByBlock);
        if (converted != null) mapped.add(converted);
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
              meta: _meta(
                l10n,
                locale,
                turn.finishedAt!,
                agentMarkdowns.join('\n\n'),
              ),
            ),
          );
        }
      }

      if (turn.status == ChatTurnStatus.failed) {
        final isLatest = turn.id == latestTurnId;
        mapped.add(
          HiveTranscriptSlot(
            id: 'slot_failed_${turn.id}',
            child: HiveBanner(
              key: ValueKey<String>('chat_turn_failed_${turn.id}'),
              tone: HiveFeedbackTone.danger,
              title: turn.errorMessage ?? l10n.chatsLoadError,
              actions: isLatest
                  ? <Widget>[
                      HiveButton(
                        key: const Key('chat_turn_retry_button'),
                        label: l10n.chatRetry,
                        variant: HiveButtonVariant.secondary,
                        loading: widget.isRetrying,
                        onPressed: widget.detail.chat.folderMissing
                            ? null
                            : widget.onRetry,
                      ),
                    ]
                  : const <Widget>[],
            ),
          ),
        );
      } else if (turn.status == ChatTurnStatus.cancelled) {
        mapped.add(
          HiveTranscriptSlot(
            id: 'slot_cancelled_${turn.id}',
            child: HiveBanner(
              key: ValueKey<String>('chat_turn_cancelled_${turn.id}'),
              tone: HiveFeedbackTone.info,
              title: l10n.chatTurnCancelled,
            ),
          ),
        );
      } else if (turn.status == ChatTurnStatus.interrupted) {
        mapped.add(
          HiveTranscriptSlot(
            id: 'slot_interrupted_${turn.id}',
            child: HiveBanner(
              key: ValueKey<String>('chat_turn_interrupted_${turn.id}'),
              tone: HiveFeedbackTone.warning,
              title: l10n.chatTurnInterrupted,
            ),
          ),
        );
      }

      final permHarness = (turn.harnessId ?? detail.chat.harnessId).displayName;
      for (final perm
          in permissionsByTurn[turn.id] ??
              const <ChatEventPermissionRequested>[]) {
        mapped.add(
          HiveTranscriptPermissionRequest(
            id: 'perm_${perm.requestId}',
            title: l10n.chatPermissionTitle(permHarness),
            statusLabel: l10n.chatPermissionWaiting,
            command: perm.details ?? perm.toolTitle,
            actions: <Widget>[
              ChatPermissionActions(
                event: perm,
                busy: widget.answeringIds.contains(perm.requestId),
                onSelected: widget.onAnswerPermission == null
                    ? null
                    : (optionId) =>
                          widget.onAnswerPermission!(perm.requestId, optionId),
              ),
            ],
          ),
        );
      }

      for (final question
          in questionsByTurn[turn.id] ?? const <ChatEventQuestionRequested>[]) {
        mapped.add(
          HiveTranscriptSlot(
            id: 'slot_question_${question.questionId}',
            child: ChatQuestionCard(
              event: question,
              busy: widget.answeringIds.contains(question.questionId),
              onSubmit: widget.onAnswerQuestion == null
                  ? null
                  : (answers) =>
                        widget.onAnswerQuestion!(question.questionId, answers),
            ),
          ),
        );
      }
    }

    _controller
      ..clear()
      ..upsertAll(mapped);
  }

  HiveTranscriptTurnAuthor _authorBlock(
    AppLocalizations l10n,
    NodeVisualRegistry? registry,
    ChatTurn turn,
  ) {
    final harnessId = turn.harnessId;
    if (harnessId == null) {
      return HiveTranscriptTurnAuthor(
        id: 'author_${turn.id}',
        visual: NodeVisual.fallback,
        harnessName: l10n.chatAgentLabel,
      );
    }
    final harnessName = harnessId.displayName;
    final visual =
        registry?.resolve('harness.${harnessId.wireName}') ??
        NodeVisual.fallback;
    return HiveTranscriptTurnAuthor(
      id: 'author_${turn.id}',
      visual: visual,
      harnessName: harnessName,
      settingsLabel: chatModelSummary(
        harness: harnessName,
        model: turn.model,
        effort: turn.effort,
      ),
    );
  }

  HiveTranscriptMessageMeta _meta(
    AppLocalizations l10n,
    String locale,
    DateTime at,
    String copyText,
  ) {
    final local = at.toLocal();
    return HiveTranscriptMessageMeta(
      time: DateFormat.jm(locale).format(local),
      fullDateTime: DateFormat.yMMMMEEEEd(locale).add_jm().format(local),
      copyLabel: l10n.chatCopyMessage,
      onCopy: () {
        unawaited(Clipboard.setData(ClipboardData(text: copyText)));
        if (mounted) {
          HiveToast.show(
            context,
            tone: HiveToastTone.success,
            message: l10n.chatCopied,
          );
        }
      },
    );
  }

  HiveTranscriptBlock? _toBlock(
    AppLocalizations l10n,
    String locale,
    ChatBlock block,
    Map<String, List<String>> attachmentsByBlock, {
    bool includeMeta = true,
  }) {
    return switch (block) {
      ChatBlockUserMessage(:final id, :final text, :final createdAt) => () {
        final files = attachmentsByBlock[id] ?? const <String>[];
        if (text.trim().isEmpty && files.isEmpty) return null;
        return HiveTranscriptUserMessage(
          id: id,
          text: text,
          attachments: files,
          meta: includeMeta && text.trim().isNotEmpty
              ? _meta(l10n, locale, createdAt, text)
              : null,
        );
      }(),
      ChatBlockAgentMessage(:final id, :final markdown) =>
        HiveTranscriptMessage(id: id, markdown: markdown),
      ChatBlockThought(:final id, :final text) => HiveTranscriptThinking(
        id: id,
        text: text,
      ),
      ChatBlockToolCall(
        :final id,
        :final title,
        :final kind,
        :final status,
        :final paths,
        :final diffs,
      ) =>
        HiveTranscriptToolCall(
          id: id,
          name: title,
          input: <String>[
            if (kind != null && kind.isNotEmpty) kind,
            if (status != null && status.isNotEmpty) status,
          ].join(' · '),
          paths: paths,
          diffs: <HiveTranscriptDiff>[
            for (final d in diffs)
              HiveTranscriptDiff(
                path: d.path,
                diff: formatChatDiff(d.oldText, d.newText),
              ),
          ],
        ),
      ChatBlockPlan(:final id, :final items) => HiveTranscriptPlan(
        id: id,
        title: l10n.chatPlanTitle,
        items: <HiveTranscriptPlanItem>[
          for (final item in items)
            HiveTranscriptPlanItem(
              text: item.content,
              status: switch (item.status) {
                ChatPlanItemStatus.pending => HiveTranscriptPlanStatus.pending,
                ChatPlanItemStatus.inProgress =>
                  HiveTranscriptPlanStatus.inProgress,
                ChatPlanItemStatus.completed =>
                  HiveTranscriptPlanStatus.completed,
              },
              statusLabel: switch (item.status) {
                ChatPlanItemStatus.pending => l10n.chatPlanPending,
                ChatPlanItemStatus.inProgress => l10n.chatPlanInProgress,
                ChatPlanItemStatus.completed => l10n.chatPlanCompleted,
              },
            ),
        ],
      ),
      ChatBlockEditedFiles(:final id, :final paths) =>
        HiveTranscriptEditedFiles(
          id: id,
          title: l10n.chatEditedFilesTitle,
          paths: paths,
        ),
      ChatBlockDivider(:final id, :final kind, :final label) =>
        HiveTranscriptDivider(
          id: id,
          label: switch (kind) {
            ChatDividerKind.harnessChanged => l10n.chatDividerSwitchedTo(
              label ?? '',
            ),
            ChatDividerKind.agentChanged =>
              label == null || label.isEmpty
                  ? l10n.chatDividerAgentCleared
                  : l10n.chatDividerAgentChanged(label),
            ChatDividerKind.sessionRestored => l10n.chatDividerSessionRestored,
          },
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return HiveTranscriptView(
      controller: _controller,
      framed: false,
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
      ),
    );
  }
}
