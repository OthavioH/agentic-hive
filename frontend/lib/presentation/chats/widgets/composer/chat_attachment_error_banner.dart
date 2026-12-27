import 'package:agentic_hive_frontend/domain/chats/chat_attachment_drafts.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Explains why files could not be attached.
class ChatAttachmentErrorBanner extends StatelessWidget {
  /// Creates a banner for [rejection].
  const new(this.rejection, {super.key});

  /// Why the files were rejected.
  final ChatAttachmentRejection rejection;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return HiveBanner(
      key: const Key('chat_attachment_error_banner'),
      tone: HiveFeedbackTone.danger,
      density: HiveBannerDensity.compact,
      title: switch (rejection) {
        ChatAttachmentRejection.tooLarge => l10n.chatAttachmentTooLarge,
        ChatAttachmentRejection.otherTooLarge =>
          l10n.chatAttachmentOtherTooLarge,
        ChatAttachmentRejection.unreadable => l10n.chatAttachmentUnreadable,
        ChatAttachmentRejection.limits => l10n.chatAttachmentLimits,
        ChatAttachmentRejection.clipboard => l10n.attachmentClipboardError,
      },
    );
  }
}
