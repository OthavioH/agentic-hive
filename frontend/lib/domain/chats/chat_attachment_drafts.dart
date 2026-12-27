import 'dart:convert';
import 'dart:typed_data';

import 'package:agentic_hive_frontend/domain/runs/run_attachment_drafts.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// A validated file attachment staged for a chat message.
final class ChatAttachmentDraft {
  /// Creates a [ChatAttachmentDraft].
  const new({
    required this.fileName,
    required this.mimeType,
    required this.bytes,
  });

  /// Display name of the attachment.
  final String fileName;

  /// Sniffed MIME type (one of [ChatAttachmentLimits.allowedMimeTypes]).
  final String mimeType;

  /// Raw file bytes.
  final Uint8List bytes;

  /// Size of [bytes] in bytes.
  int get sizeBytes => bytes.length;

  /// Converts this draft to a [ChatAttachmentPayload] with base64-encoded data.
  ChatAttachmentPayload toPayload() => ChatAttachmentPayload(
    fileName: fileName,
    mimeType: mimeType,
    data: base64Encode(bytes),
  );
}

/// Reason a file was not attached to a chat message.
enum ChatAttachmentRejection {
  /// The file's bytes did not match an allowed image, PDF, or UTF-8 text type.
  unsupported,

  /// A single file exceeded [ChatAttachmentLimits.maxBytesEach] or could not be
  /// read.
  tooLarge,

  /// Adding the file would exceed [ChatAttachmentLimits.maxCount] or
  /// [ChatAttachmentLimits.maxTotalBytes].
  limits,

  /// The image or files on the clipboard could not be read.
  clipboard,
}

/// Sniffs the MIME type from [bytes], or returns `null` if unsupported or
/// empty.
String? sniffChatAttachmentMimeType(Uint8List bytes) {
  if (bytes.isEmpty) return null;
  final imageMime = sniffImageMimeType(bytes);
  if (imageMime != null) return imageMime;
  if (_hasPdfSignature(bytes)) return ChatAttachmentLimits.pdfMimeType;
  try {
    utf8.decode(bytes);
    return ChatAttachmentLimits.textMimeType;
  } on FormatException {
    return null;
  }
}

bool _hasPdfSignature(Uint8List bytes) {
  const sig = [0x25, 0x50, 0x44, 0x46, 0x2D]; // %PDF-
  if (bytes.length < sig.length) return false;
  for (var i = 0; i < sig.length; i++) {
    if (bytes[i] != sig[i]) return false;
  }
  return true;
}

/// Validates [candidates] in order against [current] drafts and
/// [ChatAttachmentLimits], returning accepted drafts and per-file rejections.
({
  List<ChatAttachmentDraft> accepted,
  List<(String fileName, ChatAttachmentRejection reason)> rejected,
})
addChatAttachments(
  List<ChatAttachmentDraft> current,
  List<RunAttachmentCandidate> candidates,
) {
  final accepted = <ChatAttachmentDraft>[];
  final rejected = <(String, ChatAttachmentRejection)>[];

  var totalCount = current.length;
  var totalBytes = current.fold<int>(0, (sum, d) => sum + d.sizeBytes);

  for (final candidate in candidates) {
    final bytes = candidate.bytes;
    if (bytes == null ||
        candidate.sizeBytes > ChatAttachmentLimits.maxBytesEach ||
        bytes.length > ChatAttachmentLimits.maxBytesEach) {
      rejected.add((candidate.fileName, ChatAttachmentRejection.tooLarge));
      continue;
    }

    final mime = sniffChatAttachmentMimeType(bytes);
    if (mime == null || !ChatAttachmentLimits.allowedMimeTypes.contains(mime)) {
      rejected.add((candidate.fileName, ChatAttachmentRejection.unsupported));
      continue;
    }

    if (totalCount + 1 > ChatAttachmentLimits.maxCount ||
        totalBytes + bytes.length > ChatAttachmentLimits.maxTotalBytes) {
      rejected.add((candidate.fileName, ChatAttachmentRejection.limits));
      continue;
    }

    accepted.add(
      ChatAttachmentDraft(
        fileName: candidate.fileName,
        mimeType: mime,
        bytes: bytes,
      ),
    );
    totalCount += 1;
    totalBytes += bytes.length;
  }

  return (accepted: accepted, rejected: rejected);
}
