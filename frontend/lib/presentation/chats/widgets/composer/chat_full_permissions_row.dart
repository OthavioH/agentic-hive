import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/announce_chat_setting.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Builds the Full permissions switch of the composer settings.
Widget chatFullPermissionsRow(
  BuildContext context, {
  required bool fullPermissions,
  required bool locked,
  required ValueChanged<bool> onChanged,
}) {
  final l10n = AppLocalizations.of(context)!;
  final lockedReason = locked ? l10n.chatSelectorLockedReason : null;
  return HiveMenuSwitchRow(
    label: l10n.chatFullPermissions,
    value: fullPermissions,
    disabledReason: lockedReason,
    onChanged: locked
        ? null
        : (value) {
            announceChatSetting(
              context,
              l10n,
              l10n.chatFullPermissions,
              value.toString(),
            );
            onChanged(value);
          },
  );
}
