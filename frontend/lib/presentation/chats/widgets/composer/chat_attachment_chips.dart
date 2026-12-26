import 'package:agentic_hive_frontend/domain/chats/chat_attachment_drafts.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Builds one removable chip per staged attachment.
List<Widget> chatAttachmentChips(
  AppLocalizations l10n,
  List<ChatAttachmentDraft> attachments, {
  required ValueChanged<int> onRemoveAt,
}) => <Widget>[
  for (var i = 0; i < attachments.length; i++)
    HiveChip.removable(
      key: ValueKey<String>('chat_attachment_${attachments[i].fileName}_$i'),
      label: attachments[i].fileName,
      removeSemanticLabel: l10n.chatRemoveAttachment(attachments[i].fileName),
      onRemoved: () => onRemoveAt(i),
    ),
];
