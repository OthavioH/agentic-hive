import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Builds the composer's trailing action: Stop while a turn is running, Send
/// otherwise.
///
/// [canSend] is whether the composer is enabled and holds something to send.
HiveChatComposerAction chatComposerAction(
  AppLocalizations l10n, {
  required bool isTurnActive,
  required bool isSending,
  required bool isStopping,
  required bool offline,
  required bool readOnly,
  required bool canSend,
  required VoidCallback onSend,
  required VoidCallback onStop,
}) {
  if (isTurnActive) {
    return HiveChatComposerStop(
      semanticLabel: l10n.chatStop,
      tooltip: l10n.chatStop,
      busy: isStopping,
      onPressed: isStopping ? null : onStop,
    );
  }
  final disabledReason = offline
      ? l10n.chatOffline
      : (readOnly ? l10n.chatFolderMissing : null);
  return HiveChatComposerSend(
    semanticLabel: l10n.chatSend,
    tooltip: l10n.chatSend,
    busy: isSending,
    disabledReason: disabledReason,
    onPressed: canSend && !isSending && !offline && !readOnly ? onSend : null,
  );
}
