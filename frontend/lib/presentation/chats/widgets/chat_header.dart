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
    required this.onFullPermissionsChanged,
    required this.onRename,
    required this.onDelete,
    this.locked = false,
    super.key,
  });

  /// Active chat metadata.
  final Chat chat;

  /// Display name of the chat's workspace, or `null` when scratch.
  final String? workspaceName;

  /// Called when the Full permissions switch is toggled.
  final ValueChanged<bool>? onFullPermissionsChanged;

  /// Called when the user clicks Rename.
  final VoidCallback onRename;

  /// Called when the user clicks Delete.
  final VoidCallback onDelete;

  /// Whether settings changes are locked while a turn is active.
  final bool locked;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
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

    final actions = <Widget>[
      HiveSwitch(
        key: const Key('chat_header_full_permissions'),
        value: chat.fullPermissions,
        label: l10n.chatFullPermissions,
        onChanged: chat.folderMissing ? null : onFullPermissionsChanged,
      ),
      SizedBox(width: spacing.space1),
      HiveIconButton(
        key: const Key('chat_header_rename'),
        icon: HiveIcons.edit,
        semanticLabel: l10n.chatRenameAction,
        onPressed: onRename,
      ),
      HiveIconButton(
        key: const Key('chat_header_delete'),
        icon: HiveIcons.delete,
        semanticLabel: l10n.chatDeleteAction,
        onPressed: onDelete,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < spacing.space8 * 15) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              HivePageHeader(title: title, subtitle: targetLabel),
              Wrap(
                spacing: spacing.space1,
                runSpacing: spacing.space1,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: actions,
              ),
              SizedBox(height: spacing.space2),
            ],
          );
        }
        return HivePageHeader(
          title: title,
          subtitle: targetLabel,
          actions: actions,
        );
      },
    );
  }
}
