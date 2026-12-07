import 'dart:convert';
import 'dart:typed_data';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_attachment_validator.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// One validated chat attachment: decoded bytes plus the detected type.
final class DecodedChatAttachment {
  /// Creates a decoded chat attachment.
  const new({
    required this.fileName,
    required this.mimeType,
    required this.extension,
    required this.kind,
    required this.bytes,
  });

  /// Display file name from the request (never used for storage paths).
  final String fileName;

  /// Validated MIME type.
  final String mimeType;

  /// Canonical file extension matching the detected content.
  final String extension;

  /// Attachment kind (`image` or `document`).
  final ChatAttachmentKind kind;

  /// Decoded file bytes.
  final Uint8List bytes;
}

/// Validates and decodes chat message attachments (ADR 0039).
///
/// Pure function: performs all checks before any I/O. Returns `Success([])`
/// when [payloads] is empty.
Result<List<DecodedChatAttachment>> decodeChatAttachments(
  List<ChatAttachmentPayload> payloads,
) {
  if (payloads.isEmpty) {
    return const Success([]);
  }
  if (payloads.length > ChatAttachmentLimits.maxCount) {
    return const FailureResult(
      ValidationFailure(
        'At most ${ChatAttachmentLimits.maxCount} attachments are allowed.',
      ),
    );
  }

  final decoded = <DecodedChatAttachment>[];
  var totalBytes = 0;

  for (var i = 0; i < payloads.length; i++) {
    final index = i + 1;
    final payload = payloads[i];

    if (!ChatAttachmentLimits.allowedMimeTypes.contains(payload.mimeType)) {
      return FailureResult(
        ValidationFailure('Attachment $index has an unsupported type.'),
      );
    }

    final Uint8List bytes;
    try {
      bytes = base64.decode(payload.data);
    } on FormatException {
      return FailureResult(
        ValidationFailure('Attachment $index is not valid base64.'),
      );
    }
    if (bytes.isEmpty) {
      return FailureResult(
        ValidationFailure('Attachment $index is not valid base64.'),
      );
    }

    if (bytes.length > ChatAttachmentLimits.maxBytesEach) {
      return FailureResult(
        ValidationFailure('Attachment $index exceeds 10 MiB.'),
      );
    }

    final detected = _detectChatAttachmentType(bytes);
    if (detected == null) {
      return FailureResult(
        ValidationFailure('Attachment $index has an unsupported type.'),
      );
    }
    if (detected.mimeType != payload.mimeType) {
      return FailureResult(
        ValidationFailure(
          'Attachment $index does not match its declared type.',
        ),
      );
    }

    totalBytes += bytes.length;
    if (totalBytes > ChatAttachmentLimits.maxTotalBytes) {
      return const FailureResult(
        ValidationFailure('Attachments exceed 25 MiB in total.'),
      );
    }

    decoded.add(
      DecodedChatAttachment(
        fileName: payload.fileName,
        mimeType: payload.mimeType,
        extension: detected.extension,
        kind: detected.kind,
        bytes: bytes,
      ),
    );
  }

  return Success(decoded);
}

({String mimeType, String extension, ChatAttachmentKind kind})?
_detectChatAttachmentType(Uint8List bytes) {
  final image = sniffImageType(bytes);
  if (image != null) {
    return (
      mimeType: image.mimeType,
      extension: image.extension,
      kind: ChatAttachmentKind.image,
    );
  }
  if (_hasPdfSignature(bytes)) {
    return (
      mimeType: ChatAttachmentLimits.pdfMimeType,
      extension: 'pdf',
      kind: ChatAttachmentKind.document,
    );
  }
  try {
    utf8.decode(bytes);
    return (
      mimeType: ChatAttachmentLimits.textMimeType,
      extension: 'txt',
      kind: ChatAttachmentKind.document,
    );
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
