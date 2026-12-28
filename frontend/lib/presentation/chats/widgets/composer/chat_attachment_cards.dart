import 'dart:io';

import 'package:agentic_hive_frontend/domain/chats/chat_attachment_drafts.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/attachments/chat_attachment_preview.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Builds one removable card per staged attachment.
List<HiveAttachmentCard> chatAttachmentCards(
  AppLocalizations l10n,
  List<ChatAttachmentDraft> attachments, {
  required ValueChanged<int> onRemoveAt,
}) => <HiveAttachmentCard>[
  for (final (i, draft) in attachments.indexed)
    ChatAttachmentPreview.of(draft.mimeType).card(
      key: ValueKey<String>('chat_attachment_${draft.fileName}_$i'),
      fileName: draft.fileName,
      content: draft.bytes != null
          ? MemoryImage(draft.bytes!)
          : FileImage(File(draft.path!)),
      removeSemanticLabel: l10n.chatRemoveAttachment(draft.fileName),
      onRemoved: () => onRemoveAt(i),
    ),
];
