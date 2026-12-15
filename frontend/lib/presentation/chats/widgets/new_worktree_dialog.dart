import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Opens a dialog prompting for an optional branch name for a new worktree.
///
/// Returns `null` if cancelled, or the trimmed branch string (which may be
/// empty when left optional) if created.
Future<String?> showNewWorktreeDialog(BuildContext context) {
  final l10n = AppLocalizations.of(context)!;
  return HiveDialog.show<String>(
    context: context,
    barrierLabel: l10n.chatCancel,
    builder: (_) => const _NewWorktreeDialog(),
  );
}

class _NewWorktreeDialog extends StatefulWidget {
  const new();

  @override
  State<_NewWorktreeDialog> createState() => _NewWorktreeDialogState();
}

class _NewWorktreeDialogState extends State<_NewWorktreeDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;

    return HiveDialog(
      title: l10n.chatNewWorktreeDialogTitle,
      content: Padding(
        padding: EdgeInsets.only(top: spacing.space1),
        child: HiveTextField(
          key: const Key('chat_new_worktree_branch_field'),
          controller: _controller,
          label: l10n.chatNewWorktreeBranchLabel,
          autofocus: true,
          onSubmitted: (value) => Navigator.of(context).pop(value.trim()),
        ),
      ),
      actions: <Widget>[
        HiveButton(
          label: l10n.chatCancel,
          variant: HiveButtonVariant.ghost,
          onPressed: () => Navigator.of(context).pop(),
        ),
        HiveButton(
          key: const Key('chat_new_worktree_create_button'),
          label: l10n.chatCreate,
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
        ),
      ],
    );
  }
}
