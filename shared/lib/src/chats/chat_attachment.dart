import 'package:agentic_hive_shared/src/json_fields.dart';
import 'package:agentic_hive_shared/src/runs/run_attachment.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'chat_attachment.freezed.dart';
part 'chat_attachment.g.dart';

/// Classification of a chat attachment.
enum ChatAttachmentKind {
  /// An image file delivered as an ACP image block when supported.
  @JsonValue('image')
  image,

  /// A PDF or UTF-8 text document delivered as an embedded resource block when
  /// supported.
  @JsonValue('document')
  document,

  /// Any other file type, always delivered as a path in the chat's attachments
  /// folder (ADR 0050).
  @JsonValue('file')
  file,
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

/// A chat attachment as sent in a send-message request (ADR 0039, ADR 0050).
///
/// Files chosen from disk send [path] so the backend validates and copies them
/// without base64 overhead. Clipboard images send [mimeType] and base64 [data]
/// inline. [fileName] is display only; the backend stores the file under a
/// generated name.
@freezed
sealed class ChatAttachmentPayload with _$ChatAttachmentPayload {
  /// Creates a chat attachment payload.
  const factory({
    required String fileName,
    String? mimeType,
    String? data, // base64 for inline clipboard images
    String? path, // absolute local path for disk files
  }) = _ChatAttachmentPayload;

  /// Decodes a chat attachment payload; throws a [FormatException] on a bad
  /// shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$ChatAttachmentPayloadFromJson);
}

/// Limits and type classification helpers for chat attachments, enforced by
/// both app and backend (ADR 0039, ADR 0050).
abstract final class ChatAttachmentLimits {
  /// Maximum number of attachments per chat message.
  static const int maxCount = RunAttachmentLimits.maxCount;

  /// Maximum decoded size in bytes for a single image, PDF, or text attachment
  /// (10 MiB).
  static const int maxBytesEach = RunAttachmentLimits.maxBytesEach;

  /// Maximum decoded size in bytes across all image, PDF, and text attachments
  /// in a message (25 MiB).
  static const int maxTotalBytes = RunAttachmentLimits.maxTotalBytes;

  /// Maximum size in bytes for any other file attachment (100 MiB). These
  /// files do not count toward [maxTotalBytes].
  static const int maxOtherFileBytesEach = 100 * 1024 * 1024;

  /// Image MIME types delivered as ACP image blocks when supported.
  static const Set<String> imageMimeTypes =
      RunAttachmentLimits.allowedMimeTypes;

  /// PDF MIME type delivered as an embedded resource block when supported.
  static const pdfMimeType = 'application/pdf';

  /// Plain-text MIME type delivered as an embedded resource block when
  /// supported.
  static const textMimeType = 'text/plain';

  /// Fallback MIME type for non-block files with an unknown or block extension.
  static const octetStreamMimeType = 'application/octet-stream';

  /// MIME types delivered as ACP content blocks and subject to [maxBytesEach]
  /// and [maxTotalBytes].
  static const Set<String> blockMimeTypes = {
    'image/png',
    'image/jpeg',
    'image/webp',
    'image/gif',
    pdfMimeType,
    textMimeType,
  };

  static final RegExp _trailingExtension = RegExp(r'\.([A-Za-z0-9]{1,16})$');

  static const Map<String, String> _otherMimeByExtension = <String, String>{
    'mp4': 'video/mp4',
    'm4v': 'video/mp4',
    'mov': 'video/quicktime',
    'webm': 'video/webm',
    'mkv': 'video/x-matroska',
    'avi': 'video/x-msvideo',
    'wmv': 'video/x-ms-wmv',
    'flv': 'video/x-flv',
    'mp3': 'audio/mpeg',
    'wav': 'audio/wav',
    'ogg': 'audio/ogg',
    'flac': 'audio/flac',
    'm4a': 'audio/mp4',
    'zip': 'application/zip',
    'tar': 'application/x-tar',
    'gz': 'application/gzip',
    'tgz': 'application/gzip',
    '7z': 'application/x-7z-compressed',
    'rar': 'application/vnd.rar',
    'bz2': 'application/x-bzip2',
    'xz': 'application/x-xz',
    'doc': 'application/msword',
    'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'xls': 'application/vnd.ms-excel',
    'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'ppt': 'application/vnd.ms-powerpoint',
    'pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'odt': 'application/vnd.oasis.opendocument.text',
    'ods': 'application/vnd.oasis.opendocument.spreadsheet',
    'odp': 'application/vnd.oasis.opendocument.presentation',
    'sqlite': 'application/vnd.sqlite3',
    'db': 'application/vnd.sqlite3',
    'wasm': 'application/wasm',
    'apk': 'application/vnd.android.package-archive',
    'dmg': 'application/x-apple-diskimage',
    'iso': 'application/x-iso9660-image',
    'exe': 'application/vnd.microsoft.portable-executable',
  };

  /// Returns a non-block MIME type inferred from [fileName]'s extension, or
  /// [octetStreamMimeType] when unknown or colliding with an image/PDF/text
  /// extension.
  static String mimeTypeForOtherFile(String fileName) {
    final ext = _trailingExtension.firstMatch(fileName)?.group(1);
    if (ext == null) return octetStreamMimeType;
    return _otherMimeByExtension[ext.toLowerCase()] ?? octetStreamMimeType;
  }
}
