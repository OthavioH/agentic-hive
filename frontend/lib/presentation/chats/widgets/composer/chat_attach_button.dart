import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Composer button that attaches files to the message.
class ChatAttachButton extends StatelessWidget {
  /// Creates a [ChatAttachButton].
  const new({required this.onPressed, super.key});

  /// Called to choose files; null disables the button.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return HiveToolChip(
      key: const Key('chat_attach_button'),
      icon: HiveIcons.add,
      label: l10n.chatAttach,
      semanticLabel: l10n.chatAttachFiles,
      showChevron: false,
      onPressed: onPressed,
    );
  }
}
