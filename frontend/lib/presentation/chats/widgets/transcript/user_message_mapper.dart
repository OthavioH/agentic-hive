import 'package:agentic_hive_frontend/presentation/chats/widgets/attachments/chat_attachment_preview.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/attachments/sent_attachment_image.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/review/chat_review_format.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_block_mapper.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_transcript_scope.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';

/// Shows a user message with its attachments.
final class UserMessageMapper extends ChatBlockMapper<ChatBlockUserMessage> {
  /// Creates the mapper.
  const new();

  static final RegExp _answerMarkup = RegExp(
    r'^\*\*(Q\d+\. .+?)\*\*$|^_(\(skipped\))_$',
    multiLine: true,
    dotAll: true,
  );

  @override
  HiveTranscriptBlock? map(
    ChatBlockUserMessage block,
    ChatTranscriptScope scope,
  ) {
    final files =
        scope.attachmentsByBlock[block.id] ?? const <ChatAttachment>[];
    // User text is drawn plain, but the backend writes the answer to a restored
    // question in Markdown.
    final text = block.text.replaceAllMapped(
      _answerMarkup,
      (match) => match[1] ?? match[2]!,
    );
    final comments = block.reviewComments;
    if (text.trim().isEmpty && files.isEmpty && comments.isEmpty) return null;
    return HiveTranscriptUserMessage(
      id: block.id,
      text: text,
      badge: block.steered ? scope.l10n.chatSteeredBadge : null,
      attachments: <HiveAttachmentCard>[
        for (final comment in comments)
          HiveAttachmentCard.file(
            fileName: reviewCommentLabel(comment),
            onPressed: scope.onOpenReviewComment == null
                ? null
                : () => scope.onOpenReviewComment!(comment),
          ),
        for (final file in files)
          ChatAttachmentPreview.of(file.mimeType).card(
            fileName: file.fileName,
            content: SentAttachmentImage(
              chatId: file.chatId,
              attachmentId: file.id,
              getAttachment: scope.getAttachment,
            ),
          ),
      ],
      meta: block.turnId != null && text.trim().isNotEmpty
          ? scope.meta(block.createdAt, text)
          : null,
    );
  }
}
