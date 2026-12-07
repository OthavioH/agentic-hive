import 'package:agentic_hive_shared/src/json_fields.dart';
import 'package:agentic_hive_shared/src/runs/run_attachment.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'chat_attachment.freezed.dart';
part 'chat_attachment.g.dart';

/// Classification of a chat attachment.
enum ChatAttachmentKind {
  /// An image file.
  @JsonValue('image')
  image,

  /// A document file.
  @JsonValue('document')
  document,
}

/// Metadata for a file attached to a chat message.
@freezed
sealed class ChatAttachment with _$ChatAttachment {
  /// Creates a chat attachment.
  const factory({
    required String id,
    required String chatId,
    required String fileName,
    required String mimeType,
    required int sizeBytes,
    required ChatAttachmentKind kind,
    required DateTime createdAt,
    String? blockId,
  }) = _ChatAttachment;

  /// Decodes a chat attachment; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$ChatAttachmentFromJson);
}

/// A chat attachment as sent in a send-message request: file bytes inline as
/// base64. [fileName] is display only; the backend stores the file under a
/// generated name (ADR 0039).
@freezed
sealed class ChatAttachmentPayload with _$ChatAttachmentPayload {
  /// Creates a chat attachment payload.
  const factory({
    required String fileName,
    required String mimeType,
    required String data, // base64
  }) = _ChatAttachmentPayload;

  /// Decodes a chat attachment payload; throws a [FormatException] on a bad
  /// shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$ChatAttachmentPayloadFromJson);
}

/// Limits on chat attachments, enforced by both app and backend (ADR 0039).
abstract final class ChatAttachmentLimits {
  /// Maximum number of attachments per chat message.
  static const int maxCount = RunAttachmentLimits.maxCount;

  /// Maximum decoded size in bytes for a single attachment (10 MiB).
  static const int maxBytesEach = RunAttachmentLimits.maxBytesEach;

  /// Maximum decoded size in bytes across all attachments in a message
  /// (25 MiB).
  static const int maxTotalBytes = RunAttachmentLimits.maxTotalBytes;

  /// Allowed image MIME types for chat attachments.
  static const Set<String> imageMimeTypes =
      RunAttachmentLimits.allowedMimeTypes;

  /// Allowed PDF MIME type for chat attachments.
  static const pdfMimeType = 'application/pdf';

  /// Allowed plain-text MIME type for chat attachments.
  static const textMimeType = 'text/plain';

  /// All allowed MIME types for chat attachments.
  static const Set<String> allowedMimeTypes = {
    'image/png',
    'image/jpeg',
    'image/webp',
    'image/gif',
    pdfMimeType,
    textMimeType,
  };
}
