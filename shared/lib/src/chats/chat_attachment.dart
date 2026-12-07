import 'package:agentic_hive_shared/src/json_fields.dart';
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
