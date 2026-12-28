import 'dart:async';

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_permission_actions.dart';
import 'package:agentic_hive_frontend/presentation/subagents/controllers/subagent_session_controller.dart';
import 'package:agentic_hive_frontend/presentation/subagents/utils/subagent_l10n.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Read-only live session panel for one hive subagent (ADR 0052).
///
/// Reused in both the chat right-hand panel (#616) and the workflow run
/// inspector. Has no composer and shows a Stop button while the subagent runs.
class SubagentSessionPanel extends ConsumerStatefulWidget {
  /// Creates a [SubagentSessionPanel].
  const new({
    required this.subagentId,
    required this.offline,
    required this.onClose,
    super.key,
  });

  /// Identifier of the subagent to display.
  final String subagentId;

  /// Whether the backend connection is offline.
  final bool offline;

  /// Called when the user closes the panel (button or Escape).
  final VoidCallback onClose;

  @override
  ConsumerState<SubagentSessionPanel> createState() =>
      _SubagentSessionPanelState();
}

class _SubagentSessionPanelState extends ConsumerState<SubagentSessionPanel> {
  final HiveTranscriptController _transcriptController =
      HiveTranscriptController();

  @override
  void dispose() {
    _transcriptController.dispose();
    super.dispose();
  }

  void _syncBlocks(
    AppLocalizations l10n,
    SubagentSessionState sessionState,
    SubagentSessionController notifier,
  ) {
    final detail = sessionState.detail;
    final subagent = detail.subagent;
    final blocks = <HiveTranscriptBlock>[];

    for (final block in detail.blocks) {
      switch (block) {
        case ChatBlockUserMessage(:final id, :final text):
          blocks.add(HiveTranscriptUserMessage(id: id, text: text));
        case ChatBlockAgentMessage(:final id, :final markdown):
          blocks.add(
            HiveTranscriptMessage(
              id: id,
              markdown: markdown,
              streaming: subagent.status.isRunning,
            ),
          );
        case ChatBlockThought(:final id, :final text, :final endedAt):
          blocks.add(
            HiveTranscriptThinking(
              id: id,
              text: text,
              running: subagent.status.isRunning && endedAt == null,
            ),
          );
        case ChatBlockToolCall(
          :final id,
          :final title,
          :final toolName,
          :final input,
          :final output,
          :final status,
          :final paths,
        ):
          blocks.add(
            HiveTranscriptToolCall(
              id: id,
              name: toolName ?? title,
              input: input ?? '',
              result: output,
              status: status == 'failed'
                  ? HiveTranscriptToolStatus.failed
                  : HiveTranscriptToolStatus.none,
              statusLabel: status == 'failed'
                  ? l10n.subagentStatusFailed
                  : null,
              paths: paths,
            ),
          );
        case ChatBlockPlan(:final id, :final items):
          blocks.add(
            HiveTranscriptPlan(
              id: id,
              title: l10n.chatPlanTitle,
              items: [
                for (final item in items)
                  HiveTranscriptPlanItem(
                    text: item.content,
                    status: switch (item.status) {
                      ChatPlanItemStatus.pending =>
                        HiveTranscriptPlanStatus.pending,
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
          );
        case ChatBlockEditedFiles(:final id, :final paths):
          blocks.add(
            HiveTranscriptEditedFiles(
              id: id,
              title: l10n.chatEditedFilesTitle,
              paths: paths,
            ),
          );
        case ChatBlockDivider(:final id, :final label):
          blocks.add(HiveTranscriptDivider(id: id, label: label ?? ''));
        case ChatBlockCompaction(:final id, :final summary):
          blocks.add(
            HiveTranscriptDivider(id: id, label: summary ?? l10n.chatCompacted),
          );
        case ChatBlockFormResponse(:final id, :final message):
          blocks.add(HiveTranscriptDivider(id: id, label: message));
        case ChatBlockSubagentStarted(:final id, :final name):
          blocks.add(
            HiveTranscriptDivider(
              id: id,
              label: l10n.subagentStartedTitle(name),
            ),
          );
      }
    }

    for (final perm in detail.pendingPermissions) {
      blocks.add(
        HiveTranscriptPermissionRequest(
          id: 'subagent_perm_${perm.requestId}',
          title: l10n.subagentPermissionTitle(
            perm.subagentName ?? subagent.name,
            subagent.harnessId.displayName,
          ),
          statusLabel: l10n.chatPermissionWaiting,
          command: perm.details ?? perm.toolTitle,
          actions: <Widget>[
            ChatPermissionActions(
              event: perm,
              busy: sessionState.answeringIds.contains(perm.requestId),
              onSelected: widget.offline
                  ? null
                  : (optionId) => unawaited(
                      notifier.answerPermission(perm.requestId, optionId),
                    ),
            ),
          ],
        ),
      );
    }

    if (subagent.status.isRunning && detail.pendingPermissions.isEmpty) {
      blocks.add(
        HiveTranscriptWorking(
          id: 'subagent_working_${subagent.id}',
          label: l10n.subagentStatusRunning,
        ),
      );
    }

    if (subagent.errorMessage case final err?
        when !subagent.status.isRunning && err.isNotEmpty) {
      blocks.add(
        HiveTranscriptError(id: 'subagent_err_${subagent.id}', message: err),
      );
    }

    _transcriptController
      ..clear()
      ..upsertAll(blocks);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final radii = context.hiveRadii;
    final hairline = context.hiveElevation.hairline;

    final sessionAsync = ref.watch(
      subagentSessionControllerProvider(widget.subagentId),
    );
    final notifier = ref.read(
      subagentSessionControllerProvider(widget.subagentId).notifier,
    );

    final panelName = sessionAsync.asData?.value.detail.subagent.name ?? '';

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): widget.onClose,
      },
      child: Focus(
        autofocus: true,
        child: Semantics(
          key: Key('subagent_session_panel:${widget.subagentId}'),
          container: true,
          label: l10n.subagentSessionPanelLabel(panelName),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.surface1,
              borderRadius: radii.panel,
              border: Border.all(color: colors.borderSubtle, width: hairline),
            ),
            child: ClipRRect(
              borderRadius: radii.panel,
              child: sessionAsync.when(
                loading: () => Center(
                  child: HiveSpinner(
                    size: spacing.space4,
                    color: colors.accent,
                  ),
                ),
                error: (error, _) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _SimpleHeader(onClose: widget.onClose),
                    Expanded(
                      child: HiveEmptyState(
                        icon: HiveIcons.alert,
                        title: l10n.subagentSessionLoadError,
                        message: error is Failure
                            ? error.message
                            : error.toString(),
                      ),
                    ),
                  ],
                ),
                data: (sessionState) {
                  _syncBlocks(l10n, sessionState, notifier);
                  final subagent = sessionState.detail.subagent;
                  final statusText = SubagentL10n.statusLabel(
                    l10n,
                    subagent.status,
                  );

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Padding(
                        padding: EdgeInsets.all(spacing.space2),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                ExcludeSemantics(
                                  child: HiveIcon(
                                    HiveIcons.robot,
                                    size: spacing.space3,
                                    color: colors.onSurface,
                                  ),
                                ),
                                SizedBox(width: spacing.space1),
                                Expanded(
                                  child: Text(
                                    subagent.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: typography.titleSmall.copyWith(
                                      color: colors.onSurface,
                                    ),
                                  ),
                                ),
                                SizedBox(width: spacing.space1),
                                HiveBadge(
                                  label: statusText,
                                  tone: SubagentL10n.badgeTone(subagent.status),
                                ),
                                if (subagent.status.isRunning) ...<Widget>[
                                  SizedBox(width: spacing.space1),
                                  HiveButton(
                                    key: Key(
                                      'subagent_session_stop:${subagent.id}',
                                    ),
                                    label: l10n.subagentSessionStop,
                                    semanticLabel: l10n
                                        .subagentSessionStopSemantic(
                                          subagent.name,
                                        ),
                                    icon: HiveIcons.stop,
                                    variant: HiveButtonVariant.secondary,
                                    size: HiveButtonSize.small,
                                    loading: sessionState.isStopping,
                                    onPressed:
                                        widget.offline ||
                                            sessionState.isStopping
                                        ? null
                                        : () => unawaited(notifier.stop()),
                                  ),
                                ],
                                SizedBox(width: spacing.space1),
                                HiveIconButton(
                                  key: const Key('subagent_session_close'),
                                  icon: HiveIcons.close,
                                  size: HiveButtonSize.small,
                                  semanticLabel:
                                      l10n.subagentSessionCloseTooltip,
                                  onPressed: widget.onClose,
                                ),
                              ],
                            ),
                            SizedBox(height: spacing.space1),
                            Wrap(
                              spacing: spacing.space1,
                              runSpacing: spacing.spaceHalf,
                              children: <Widget>[
                                _MetaChip(
                                  label: l10n.subagentMetaHarness,
                                  value: subagent.harnessId.displayName,
                                ),
                                _MetaChip(
                                  label: l10n.subagentMetaModel,
                                  value: SubagentL10n.orDefault(
                                    l10n,
                                    subagent.model,
                                  ),
                                ),
                                _MetaChip(
                                  label: l10n.subagentMetaEffort,
                                  value: SubagentL10n.orDefault(
                                    l10n,
                                    subagent.effort,
                                  ),
                                ),
                                _MetaChip(
                                  label: l10n.subagentMetaAgent,
                                  value: SubagentL10n.orDefault(
                                    l10n,
                                    subagent.agentId,
                                  ),
                                ),
                                if (subagent.worktreeBranch case final branch?)
                                  _MetaChip(
                                    label: l10n.subagentMetaBranch,
                                    value: branch,
                                    mono: true,
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      Divider(height: hairline, color: colors.borderSubtle),
                      if (sessionState.actionError case final err?)
                        Padding(
                          padding: EdgeInsets.all(spacing.space1),
                          child: HiveBanner(
                            tone: HiveFeedbackTone.danger,
                            density: HiveBannerDensity.compact,
                            title: err.message,
                          ),
                        ),
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.all(spacing.space2),
                          child: HiveTranscriptView(
                            controller: _transcriptController,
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
                              emptyLabel: l10n.subagentSessionEmpty,
                              copyCode: l10n.markdownCopyCode,
                              mermaid: HiveMermaidLabels(
                                diagram: l10n.markdownMermaidDiagram,
                                showSource: l10n.markdownMermaidShowSource,
                                showDiagram: l10n.markdownMermaidShowDiagram,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SimpleHeader extends StatelessWidget {
  const new({required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    return Padding(
      padding: EdgeInsets.all(spacing.space2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: <Widget>[
          HiveIconButton(
            key: const Key('subagent_session_close'),
            icon: HiveIcons.close,
            size: HiveButtonSize.small,
            semanticLabel: l10n.subagentSessionCloseTooltip,
            onPressed: onClose,
          ),
        ],
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  const new({required this.label, required this.value, this.mono = false});

  final String label;
  final String value;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final typography = context.hiveTypography;
    return Text.rich(
      TextSpan(
        children: <InlineSpan>[
          TextSpan(
            text: '$label: ',
            style: typography.bodySmall.copyWith(color: colors.onSurfaceMuted),
          ),
          TextSpan(
            text: value,
            style: (mono ? typography.mono : typography.bodySmall).copyWith(
              color: colors.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}
