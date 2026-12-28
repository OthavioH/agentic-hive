import 'dart:convert';
import 'dart:typed_data';

import 'package:agentic_hive_frontend/domain/runs/run_attachment_drafts.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// A validated file attachment staged for a chat message (ADR 0050).
///
/// Files chosen from disk keep [path] and send it to the backend without base64
/// encoding. Inline clipboard images have [path] `null` and send [bytes] as
/// base64.
final class ChatAttachmentDraft {
  /// Creates a [ChatAttachmentDraft].
  const new({
    required this.fileName,
    required this.mimeType,
    this.bytes,
    this.path,
    int? sizeBytes,
  }) : _explicitSizeBytes = sizeBytes,
       assert(bytes != null || path != null, 'Draft needs bytes or a path.');

  /// Display name of the attachment.
  final String fileName;

  /// Sniffed MIME type for images, PDF, and text, or extension-inferred MIME
  /// type for other files.
  final String mimeType;

  /// Raw file bytes (always present for inline clipboard images, optionally
  /// retained for local image thumbnail previews).
  final Uint8List? bytes;

  /// Absolute path on disk when the file came from disk.
  final String? path;

  final int? _explicitSizeBytes;

  /// Size of the file in bytes.
  int get sizeBytes => _explicitSizeBytes ?? bytes?.length ?? 0;

  /// Converts this draft to a [ChatAttachmentPayload]: disk path when [path] is
  /// present, or inline base64 `data` for clipboard images.
  ChatAttachmentPayload toPayload() {
    if (path case final diskPath?) {
      return ChatAttachmentPayload(fileName: fileName, path: diskPath);
    }
    return ChatAttachmentPayload(
      fileName: fileName,
      mimeType: mimeType,
      data: base64Encode(bytes!),
    );
  }
}

/// Reason a file was not attached to a chat message.
enum ChatAttachmentRejection {
  /// An image, PDF, or text file exceeded [ChatAttachmentLimits.maxBytesEach]
  /// (10 MiB).
  tooLarge,

  /// Another file type exceeded [ChatAttachmentLimits.maxOtherFileBytesEach]
  /// (100 MiB).
  otherTooLarge,

  /// A file could not be read from disk (or an inline candidate was empty).
  unreadable,

  /// Adding the file would exceed [ChatAttachmentLimits.maxCount] (10) or
  /// [ChatAttachmentLimits.maxTotalBytes] (25 MiB for images, PDF, and text).
  limits,

  /// The image or files on the clipboard could not be read.
  clipboard,
}

/// Sniffs a block MIME type (image, PDF, or strict UTF-8 text) from [bytes],
/// or returns `null` if empty or not one of those types.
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
/// [ChatAttachmentLimits] (ADR 0050), returning accepted drafts and per-file
/// rejections.
///
/// The backend performs authoritative validation (including content sniffing
/// and block size enforcement on disk files > 10 MiB) when the message is sent.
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
  var blockTotalBytes = current
      .where((d) => ChatAttachmentLimits.blockMimeTypes.contains(d.mimeType))
      .fold<int>(0, (sum, d) => sum + d.sizeBytes);

  for (final candidate in candidates) {
    final bytes = candidate.bytes;
    final path = candidate.path;

    if (bytes == null && path == null) {
      rejected.add((candidate.fileName, ChatAttachmentRejection.unreadable));
      continue;
    }

    if (bytes != null) {
      final blockMime = sniffChatAttachmentMimeType(bytes);
      if (blockMime != null) {
        if (candidate.sizeBytes > ChatAttachmentLimits.maxBytesEach ||
            bytes.length > ChatAttachmentLimits.maxBytesEach) {
          rejected.add((candidate.fileName, ChatAttachmentRejection.tooLarge));
          continue;
        }
        if (totalCount + 1 > ChatAttachmentLimits.maxCount ||
            blockTotalBytes + bytes.length >
                ChatAttachmentLimits.maxTotalBytes) {
          rejected.add((candidate.fileName, ChatAttachmentRejection.limits));
          continue;
        }
        final keepBytes =
            path == null ||
            ChatAttachmentLimits.imageMimeTypes.contains(blockMime);
        accepted.add(
          ChatAttachmentDraft(
            fileName: candidate.fileName,
            mimeType: blockMime,
            bytes: keepBytes ? bytes : null,
            path: path,
            sizeBytes: bytes.length,
          ),
        );
        totalCount += 1;
        blockTotalBytes += bytes.length;
        continue;
      }

      if (path == null && bytes.isEmpty) {
        rejected.add((candidate.fileName, ChatAttachmentRejection.unreadable));
        continue;
      }
    }

    if (candidate.sizeBytes > ChatAttachmentLimits.maxOtherFileBytesEach) {
      rejected.add((candidate.fileName, ChatAttachmentRejection.otherTooLarge));
      continue;
    }
    if (totalCount + 1 > ChatAttachmentLimits.maxCount) {
      rejected.add((candidate.fileName, ChatAttachmentRejection.limits));
      continue;
    }

    accepted.add(
      ChatAttachmentDraft(
        fileName: candidate.fileName,
        mimeType: ChatAttachmentLimits.mimeTypeForOtherFile(candidate.fileName),
        bytes: path == null ? bytes : null,
        path: path,
        sizeBytes: candidate.sizeBytes,
      ),
    );
    totalCount += 1;
  }

  return (accepted: accepted, rejected: rejected);
}
