import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_attachment_validator.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;

/// Detected classification for one chat attachment file.
typedef DetectedChatAttachmentType = ({
  String mimeType,
  String extension,
  ChatAttachmentKind kind,
});

/// A validated attachment ready to be persisted: either inline decoded bytes or
/// a validated local source file path waiting to be stream-copied.
sealed class PreparedChatAttachment {
  const new({required this.fileName});

  /// Display file name from the request (never used unsanitized for storage
  /// paths).
  final String fileName;
}

/// One validated inline chat attachment: decoded bytes plus the detected type.
final class DecodedChatAttachment extends PreparedChatAttachment {
  /// Creates a decoded chat attachment.
  const new({
    required super.fileName,
    required this.mimeType,
    required this.extension,
    required this.kind,
    required this.bytes,
  });

  /// Validated MIME type.
  final String mimeType;

  /// Canonical file extension matching the detected content.
  final String extension;

  /// Attachment kind (`image` or `document`).
  final ChatAttachmentKind kind;

  /// Decoded file bytes.
  final Uint8List bytes;
}

/// One pre-validated disk-path chat attachment waiting to be copied and
/// content-classified from a single open file handle.
final class DiskChatAttachment extends PreparedChatAttachment {
  /// Creates a disk-path chat attachment.
  const new({required super.fileName, required this.path});

  /// Validated absolute path to a regular non-symlink file on disk.
  final String path;
}

/// Incremental UTF-8 validator using bounded memory regardless of file size.
final class StreamingUtf8Validator {
  final ByteConversionSink _sink = const Utf8Decoder().startChunkedConversion(
    _DiscardStringSink(),
  );
  bool _valid = true;

  /// Whether all chunks fed so far are valid UTF-8.
  bool get isValid => _valid;

  /// Feeds [chunk] into the validator. Stops decoding after the first error or
  /// NUL byte (so sparse/binary files with `0x00` are never misclassified as
  /// plain text).
  void add(List<int> chunk) {
    if (!_valid || chunk.isEmpty) return;
    if (chunk.contains(0)) {
      _valid = false;
      return;
    }
    try {
      _sink.add(chunk);
    } on FormatException {
      _valid = false;
    }
  }

  /// Finalizes validation (catching truncated trailing multi-byte sequences)
  /// and returns whether the full byte stream is valid UTF-8.
  bool finish() {
    if (!_valid) return false;
    try {
      _sink.close();
    } on FormatException {
      _valid = false;
    }
    return _valid;
  }
}

final class _DiscardStringSink implements Sink<String> {
  @override
  void add(String data) {}

  @override
  void close() {}
}

/// Checks that [request] has text, attachments, or review comments, and
/// prepares the attachments with [prepareChatAttachments].
Result<List<PreparedChatAttachment>> prepareChatMessage(
  SendChatMessageRequest request,
) =>
    request.text.trim().isEmpty &&
        request.attachments.isEmpty &&
        request.reviewCommentIds.isEmpty
    ? const FailureResult(
        ValidationFailure(
          'A message needs text, an attachment, or a review comment.',
        ),
      )
    : prepareChatAttachments(request.attachments);

/// Validates a mixed batch of inline and disk-path chat attachments before any
/// directory is created or file is copied (ADR 0039, ADR 0050).
///
/// Inline payloads are fully decoded and checked against block limits here.
/// Disk-path payloads are checked for path safety, leaf-symlink exclusion,
/// regular-file type, and the 100 MiB ceiling; their exact content type and
/// 10 MiB / 25 MiB block limits are enforced again while stream-copying from a
/// single open handle.
Result<List<PreparedChatAttachment>> prepareChatAttachments(
  List<ChatAttachmentPayload> payloads, {
  p.Context? pathContext,
}) {
  if (payloads.isEmpty) {
    return const Success([]);
  }
  if (payloads.length > ChatAttachmentLimits.maxCount) {
    return const FailureResult(
      ValidationFailure(
        'At most ${ChatAttachmentLimits.maxCount} attachments are allowed '
        'per message.',
      ),
    );
  }

  final ctx = pathContext ?? p.context;
  final prepared = <PreparedChatAttachment>[];
  var blockTotalBytes = 0;

  for (var i = 0; i < payloads.length; i++) {
    final index = i + 1;
    final payload = payloads[i];

    if (payload.fileName.contains('\x00')) {
      return FailureResult(
        ValidationFailure('Attachment $index file name is invalid.'),
      );
    }

    final hasData = payload.data != null;
    final hasPath = payload.path != null;
    if (hasData == hasPath) {
      return FailureResult(
        ValidationFailure(
          hasData
              ? 'Attachment $index must provide either data or path, not both.'
              : 'Attachment $index must provide either data or path.',
        ),
      );
    }

    if (hasPath) {
      final pathResult = validateChatAttachmentPath(
        payload.path!,
        index: index,
        pathContext: ctx,
      );
      if (pathResult case FailureResult<String>(:final failure)) {
        return FailureResult(failure);
      }
      final validPath = pathResult.valueOrNull!;
      final displayName = payload.fileName.trim().isEmpty
          ? ctx.basename(validPath)
          : payload.fileName;
      prepared.add(DiskChatAttachment(fileName: displayName, path: validPath));
      continue;
    }

    final decoded = _decodeInlineAttachment(
      payload,
      index: index,
      blockBytesSoFar: blockTotalBytes,
    );
    if (decoded case FailureResult<DecodedChatAttachment>(:final failure)) {
      return FailureResult(failure);
    }
    final item = decoded.valueOrNull!;
    blockTotalBytes += item.bytes.length;
    prepared.add(item);
  }

  return Success(prepared);
}

/// Validates and decodes inline-only chat message attachments (ADR 0039).
///
/// Pure function: performs all checks before any I/O. Returns `Success([])`
/// when [payloads] is empty.
Result<List<DecodedChatAttachment>> decodeChatAttachments(
  List<ChatAttachmentPayload> payloads,
) {
  final result = prepareChatAttachments(payloads);
  if (result case FailureResult<List<PreparedChatAttachment>>(:final failure)) {
    return FailureResult(failure);
  }
  final items = result.valueOrNull!;
  final decoded = <DecodedChatAttachment>[];
  for (var i = 0; i < items.length; i++) {
    final item = items[i];
    if (item is! DecodedChatAttachment) {
      return FailureResult(
        ValidationFailure('Attachment ${i + 1} must be sent inline.'),
      );
    }
    decoded.add(item);
  }
  return Success(decoded);
}

/// Validates a client-supplied disk attachment path before opening it.
///
/// Rejects blank paths, null bytes, Windows device namespace paths, relative
/// paths, `..` traversal segments, leaf symbolic links, directories, special
/// files, missing files, and files over
/// [ChatAttachmentLimits.maxOtherFileBytesEach].
Result<String> validateChatAttachmentPath(
  String rawPath, {
  required int index,
  p.Context? pathContext,
}) {
  final ctx = pathContext ?? p.context;
  if (rawPath.trim().isEmpty) {
    return FailureResult(
      ValidationFailure('Attachment $index path must not be blank.'),
    );
  }
  if (rawPath.contains('\x00') || rawPath.startsWith(r'\\.\')) {
    return FailureResult(
      ValidationFailure('Attachment $index path is invalid.'),
    );
  }
  if (!ctx.isAbsolute(rawPath)) {
    return FailureResult(
      ValidationFailure('Attachment $index path must be absolute.'),
    );
  }
  if (ctx.split(rawPath).contains('..')) {
    return FailureResult(
      ValidationFailure('Attachment $index path must not contain "..".'),
    );
  }

  final entityType = FileSystemEntity.typeSync(rawPath, followLinks: false);
  switch (entityType) {
    case FileSystemEntityType.file:
      break;
    case FileSystemEntityType.notFound:
      return FailureResult(
        ValidationFailure('Attachment $index was not found.'),
      );
    case FileSystemEntityType.link:
      return FailureResult(
        ValidationFailure('Attachment $index cannot be a symbolic link.'),
      );
    case FileSystemEntityType.directory:
      return FailureResult(
        ValidationFailure('Attachment $index must be a file, not a folder.'),
      );
    case FileSystemEntityType.pipe:
    case FileSystemEntityType.unixDomainSock:
      return FailureResult(
        ValidationFailure('Attachment $index must be a regular file.'),
      );
  }

  try {
    final size = File(rawPath).lengthSync();
    if (size > ChatAttachmentLimits.maxOtherFileBytesEach) {
      return FailureResult(
        ValidationFailure('Attachment $index exceeds the 100 MiB limit.'),
      );
    }
  } on FileSystemException {
    return FailureResult(
      ValidationFailure('Attachment $index could not be read.'),
    );
  }

  return Success(rawPath);
}

/// Returns the block attachment type (image or PDF) matching the leading bytes
/// of [header], or `null` when it is not an image or PDF.
DetectedChatAttachmentType? sniffHeaderBlockType(Uint8List header) {
  final image = sniffImageType(header);
  if (image != null) {
    return (
      mimeType: image.mimeType,
      extension: image.extension,
      kind: ChatAttachmentKind.image,
    );
  }
  if (hasPdfSignature(header)) {
    return (
      mimeType: ChatAttachmentLimits.pdfMimeType,
      extension: 'pdf',
      kind: ChatAttachmentKind.document,
    );
  }
  return null;
}

/// Classifies a copied disk attachment using its leading bytes, byte count,
/// streaming UTF-8 validity, and display [fileName].
DetectedChatAttachmentType classifyDiskChatAttachment({
  required Uint8List header,
  required int sizeBytes,
  required bool isValidUtf8,
  required String fileName,
}) {
  final headerType = sniffHeaderBlockType(header);
  if (headerType != null) return headerType;
  if (sizeBytes > 0 && isValidUtf8) {
    return (
      mimeType: ChatAttachmentLimits.textMimeType,
      extension: 'txt',
      kind: ChatAttachmentKind.document,
    );
  }
  return (
    mimeType: ChatAttachmentLimits.mimeTypeForOtherFile(fileName),
    extension: extensionForOtherFile(fileName),
    kind: ChatAttachmentKind.file,
  );
}

/// Returns a sanitized lowercase extension for a non-block attachment file,
/// defaulting to `'bin'` when missing, unsafe, or colliding with an
/// image/PDF/text extension.
String extensionForOtherFile(String fileName) {
  const blockExtensions = <String>{
    'png',
    'jpg',
    'jpeg',
    'webp',
    'gif',
    'pdf',
    'txt',
  };
  final match = RegExp(r'\.([A-Za-z0-9]{1,16})$').firstMatch(fileName);
  final ext = match?.group(1)?.toLowerCase();
  if (ext == null || blockExtensions.contains(ext)) {
    return 'bin';
  }
  return ext;
}

/// Whether [bytes] begin with the `%PDF-` signature.
bool hasPdfSignature(Uint8List bytes) {
  const sig = [0x25, 0x50, 0x44, 0x46, 0x2D]; // %PDF-
  if (bytes.length < sig.length) return false;
  for (var i = 0; i < sig.length; i++) {
    if (bytes[i] != sig[i]) return false;
  }
  return true;
}

Result<DecodedChatAttachment> _decodeInlineAttachment(
  ChatAttachmentPayload payload, {
  required int index,
  required int blockBytesSoFar,
}) {
  final mimeType = payload.mimeType;
  if (mimeType == null ||
      !ChatAttachmentLimits.blockMimeTypes.contains(mimeType)) {
    return FailureResult(
      ValidationFailure(
        'Attachment $index has an unsupported inline type. '
        'Send other file types by path.',
      ),
    );
  }

  final Uint8List bytes;
  try {
    bytes = base64.decode(payload.data!);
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
      ValidationFailure(
        'Attachment $index exceeds the 10 MiB limit for images, PDF and text '
        'files.',
      ),
    );
  }

  final detected = _detectInlineType(bytes);
  if (detected == null) {
    return FailureResult(
      ValidationFailure(
        'Attachment $index has an unsupported inline type. '
        'Send other file types by path.',
      ),
    );
  }
  if (detected.mimeType != mimeType) {
    return FailureResult(
      ValidationFailure('Attachment $index does not match its declared type.'),
    );
  }

  if (blockBytesSoFar + bytes.length > ChatAttachmentLimits.maxTotalBytes) {
    return const FailureResult(
      ValidationFailure(
        'Images, PDF and text attachments exceed 25 MiB in total.',
      ),
    );
  }

  return Success(
    DecodedChatAttachment(
      fileName: payload.fileName,
      mimeType: mimeType,
      extension: detected.extension,
      kind: detected.kind,
      bytes: bytes,
    ),
  );
}

DetectedChatAttachmentType? _detectInlineType(Uint8List bytes) {
  final headerType = sniffHeaderBlockType(bytes);
  if (headerType != null) return headerType;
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
