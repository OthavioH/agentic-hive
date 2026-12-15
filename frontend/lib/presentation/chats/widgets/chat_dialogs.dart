import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Opens a dialog to rename a chat, returning the trimmed new title or `null`
/// when cancelled.
Future<String?> showRenameChatDialog(
  BuildContext context, {
  required String currentTitle,
}) {
  final l10n = AppLocalizations.of(context)!;
  return HiveDialog.show<String>(
    context: context,
    barrierLabel: l10n.chatCancel,
    builder: (dialogContext) => _RenameChatDialog(initialTitle: currentTitle),
  );
}

/// Shows the destructive confirmation dialog for deleting a chat.
///
/// Returns `true` if the user confirms deletion.
Future<bool> confirmDeleteChat(BuildContext context) async {
  final l10n = AppLocalizations.of(context)!;
  final choice = await showHiveConfirmDialog(
    context,
    title: l10n.chatDeleteConfirmTitle,
    message: l10n.chatDeleteConfirmMessage,
    confirmLabel: l10n.chatDeleteConfirmAction,
    cancelLabel: l10n.chatCancel,
    tone: HiveConfirmTone.destructive,
    icon: HiveIcons.delete,
  );
  return choice == HiveConfirmChoice.confirm;
}

class _RenameChatDialog extends StatefulWidget {
  const new({required this.initialTitle});

  final String initialTitle;

  @override
  State<_RenameChatDialog> createState() => _RenameChatDialogState();
}

class _RenameChatDialogState extends State<_RenameChatDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialTitle,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;

    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _controller,
      builder: (context, value, _) {
        final trimmed = value.text.trim();
        return HiveDialog(
          title: l10n.chatRenameDialogTitle,
          content: Padding(
            padding: EdgeInsets.only(top: spacing.space1),
            child: HiveTextField(
              key: const Key('chat_rename_title_field'),
              controller: _controller,
              label: l10n.chatTitleLabel,
              autofocus: true,
              onSubmitted: (_) {
                if (trimmed.isNotEmpty) {
                  Navigator.of(context).pop(trimmed);
                }
              },
            ),
          ),
          actions: <Widget>[
            HiveButton(
              label: l10n.chatCancel,
              variant: HiveButtonVariant.ghost,
              onPressed: () => Navigator.of(context).pop(),
            ),
            HiveButton(
              key: const Key('chat_rename_save_button'),
              label: l10n.chatSaveAction,
              onPressed: trimmed.isEmpty
                  ? null
                  : () => Navigator.of(context).pop(trimmed),
            ),
          ],
        );
      },
    );
  }
}
