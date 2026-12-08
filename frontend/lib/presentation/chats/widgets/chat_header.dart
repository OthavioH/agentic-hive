import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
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

    return Padding(
      padding: EdgeInsets.only(bottom: spacing.space3),
      child: Row(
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
                        child: Text(
                          title,
                          style: typography.title.copyWith(
                            color: colors.onSurface,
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
                  style: typography.body.copyWith(color: colors.onSurfaceMuted),
                ),
              ],
            ),
          ),
          SizedBox(width: spacing.space1),
          HiveIconButton(
            key: const Key('chat_header_delete'),
            icon: HiveIcons.delete,
            semanticLabel: l10n.chatDeleteAction,
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}
