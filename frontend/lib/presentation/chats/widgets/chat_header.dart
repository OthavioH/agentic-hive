import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_context_indicator.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Header for an active chat screen.
class ChatHeader extends StatelessWidget {
  /// Creates a [ChatHeader].
  const new({
    required this.chat,
    required this.workspaceName,
    required this.onRename,
    required this.onDelete,
    this.onOpenTools,
    this.onToggleReview,
    this.reviewOpen = false,
    this.userMessageCount = 0,
    this.agentMessageCount = 0,
    this.turnCount = 0,
    super.key,
  });

  /// Active chat metadata.
  final Chat chat;

  /// Display name of the chat's workspace, or `null` when scratch.
  final String? workspaceName;

  /// Called when the user clicks Rename.
  final VoidCallback onRename;

  /// Called when the user clicks Delete.
  final VoidCallback onDelete;

  /// Called when the user clicks Tools to view and switch MCP servers.
  final VoidCallback? onOpenTools;

  /// Called when the user clicks Changes to toggle the review panel.
  final VoidCallback? onToggleReview;

  /// Whether the review panel is currently open.
  final bool reviewOpen;

  /// Number of user messages recorded in the chat.
  final int userMessageCount;

  /// Number of agent message blocks recorded in the chat.
  final int agentMessageCount;

  /// Number of turns recorded in the chat.
  final int turnCount;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final colors = context.hiveColors;
    final title = chat.title.trim().isEmpty ? l10n.chatUntitled : chat.title;
    final targetLabel = switch (chat.targetKind) {
      ChatTargetKind.scratch => l10n.chatTargetScratch,
      ChatTargetKind.primaryCheckout =>
        '${workspaceName ?? l10n.chatsFilterNoWorkspace}'
            ' · ${l10n.chatTargetPrimary}',
      ChatTargetKind.worktree =>
        '${workspaceName ?? l10n.chatsFilterNoWorkspace}'
            ' · ${l10n.chatWorktreeLabel}',
    };

    final deleteButton = HiveIconButton(
      key: const Key('chat_header_delete'),
      icon: HiveIcons.delete,
      semanticLabel: l10n.chatDeleteAction,
      onPressed: onDelete,
    );

    return Padding(
      padding: EdgeInsets.only(bottom: spacing.space3),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact =
              constraints.maxWidth <
              MediaQuery.textScalerOf(context).scale(spacing.space8 * 10);
          final contextUsage = chat.contextUsage;
          final Widget? contextControl =
              (contextUsage != null && contextUsage.hasMetrics)
              ? ChatContextIndicator(
                  usage: contextUsage,
                  userMessageCount: userMessageCount,
                  agentMessageCount: agentMessageCount,
                  turnCount: turnCount,
                  compact: compact,
                )
              : null;
          final Widget? toolsControl = onOpenTools == null
              ? null
              : compact
              ? HiveTooltip(
                  message: l10n.chatToolsTooltip,
                  child: HiveIconButton(
                    key: const Key('chat_header_tools'),
                    icon: HiveIcons.mcpServer,
                    size: HiveButtonSize.small,
                    semanticLabel: l10n.chatToolsButton,
                    onPressed: onOpenTools,
                  ),
                )
              : HiveToolChip(
                  key: const Key('chat_header_tools'),
                  icon: HiveIcons.mcpServer,
                  label: l10n.chatToolsButton,
                  tooltip: l10n.chatToolsTooltip,
                  semanticLabel: l10n.chatToolsButton,
                  showChevron: false,
                  onPressed: onOpenTools,
                );
          final Widget? reviewControl = onToggleReview == null
              ? null
              : compact
              ? HiveTooltip(
                  message: reviewOpen
                      ? l10n.chatReviewCloseTooltip
                      : l10n.chatReviewOpenTooltip,
                  child: HiveIconButton(
                    key: const Key('chat_header_review'),
                    icon: HiveIcons.branch,
                    variant: reviewOpen
                        ? HiveButtonVariant.secondary
                        : HiveButtonVariant.ghost,
                    size: HiveButtonSize.small,
                    semanticLabel: reviewOpen
                        ? l10n.chatReviewCloseTooltip
                        : l10n.chatReviewButton,
                    onPressed: onToggleReview,
                  ),
                )
              : HiveToolChip(
                  key: const Key('chat_header_review'),
                  icon: HiveIcons.branch,
                  label: l10n.chatReviewButton,
                  tooltip: reviewOpen
                      ? l10n.chatReviewCloseTooltip
                      : l10n.chatReviewOpenTooltip,
                  semanticLabel: reviewOpen
                      ? l10n.chatReviewCloseTooltip
                      : l10n.chatReviewButton,
                  open: reviewOpen,
                  showChevron: false,
                  onPressed: onToggleReview,
                );

          final hasSecondaryControls =
              reviewControl != null ||
              toolsControl != null ||
              contextControl != null;

          return Row(
            crossAxisAlignment: compact
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.center,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Flexible(
                          child: Semantics(
                            header: true,
                            child: HiveTooltip(
                              message: title,
                              child: Text(
                                title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: typography.title.copyWith(
                                  color: colors.onSurface,
                                ),
                              ),
                            ),
                          ),
                        ),
                        SizedBox(width: spacing.spaceHalf),
                        HiveIconButton(
                          key: const Key('chat_header_rename'),
                          icon: HiveIcons.edit,
                          size: HiveButtonSize.small,
                          semanticLabel: l10n.chatRenameAction,
                          onPressed: onRename,
                        ),
                      ],
                    ),
                    SizedBox(height: spacing.spaceHalf),
                    Text(
                      targetLabel,
                      style: typography.body.copyWith(
                        color: colors.onSurfaceMuted,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: spacing.space1),
              if (compact && hasSecondaryControls)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    if (contextControl != null) ...<Widget>[
                      contextControl,
                      SizedBox(width: spacing.spaceHalf),
                    ],
                    if (toolsControl != null) ...<Widget>[
                      toolsControl,
                      SizedBox(width: spacing.spaceHalf),
                    ],
                    if (reviewControl != null) ...<Widget>[
                      reviewControl,
                      SizedBox(width: spacing.spaceHalf),
                    ],
                    deleteButton,
                  ],
                )
              else ...<Widget>[
                if (contextControl != null) ...<Widget>[
                  contextControl,
                  SizedBox(width: spacing.space1),
                ],
                if (toolsControl != null) ...<Widget>[
                  toolsControl,
                  SizedBox(width: spacing.space1),
                ],
                if (reviewControl != null) ...<Widget>[
                  reviewControl,
                  SizedBox(width: spacing.space1),
                ],
                deleteButton,
              ],
            ],
          );
        },
      ),
    );
  }
}
