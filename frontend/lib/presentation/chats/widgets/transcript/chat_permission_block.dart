import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_permission_actions.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Builds the card of the pending permission request [perm].
HiveTranscriptPermissionRequest chatPermissionBlock(
  AppLocalizations l10n,
  ChatEventPermissionRequested perm, {
  required String harnessName,
  required bool busy,
  required void Function(String requestId, String optionId)? onAnswer,
}) {
  final subagentName = perm.subagentName;
  return HiveTranscriptPermissionRequest(
    id: 'perm_${perm.requestId}',
    title: subagentName != null && subagentName.isNotEmpty
        ? l10n.subagentPermissionTitle(subagentName, harnessName)
        : l10n.chatPermissionTitle(harnessName),
    statusLabel: l10n.chatPermissionWaiting,
    command: perm.details ?? perm.toolTitle,
    actions: <Widget>[
      ChatPermissionActions(
        event: perm,
        busy: busy,
        onSelected: onAnswer == null
            ? null
            : (optionId) => onAnswer(perm.requestId, optionId),
      ),
    ],
  );
}
