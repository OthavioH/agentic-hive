import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_attachment_validator.dart';
import 'package:agentic_hive_backend/src/util/canonical_folder.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

/// File extensions treated as image candidates when referenced by a tool call.
const Set<String> supportedToolImageExtensions = <String>{
  'png',
  'jpg',
  'jpeg',
  'gif',
  'webp',
};

/// Canonical stored extensions for inline tool-result images (matching
/// [sniffImageType]).
const List<String> _storedToolImageExtensions = <String>[
  'png',
  'jpg',
  'gif',
  'webp',
];

const int _readChunkSize = 64 * 1024;
final RegExp _windowsLeadingSlashDrive = RegExp(r'^/[A-Za-z]:[/\\]');
final RegExp _uriScheme = RegExp('^[A-Za-z][A-Za-z0-9+.-]+:');
final RegExp _safeImageId = RegExp(r'^[A-Za-z0-9_-]{1,128}$');
final RegExp _whitespace = RegExp(r'\s+');

/// Validated bytes and sniffed format of an inline tool-result image.
typedef DecodedToolImage = ({
  Uint8List bytes,
  String mimeType,
  String extension,
  String sha256,
});

/// Bytes and sniffed MIME type of a tool-call image ready to serve over HTTP.
typedef ServedToolImage = ({Uint8List bytes, String mimeType});

/// Whether [imageId] is safe to use as a filename stem under `tool_images/`.
bool isSafeToolImageId(String imageId) => _safeImageId.hasMatch(imageId);

/// Whether [rawPath] ends with one of [supportedToolImageExtensions].
bool hasToolImageExtension(String rawPath, p.Context pathContext) {
  final ext = pathContext.extension(rawPath).toLowerCase();
  if (ext.length < 2) return false;
  return supportedToolImageExtensions.contains(ext.substring(1));
}

/// Normalizes a tool-reported path or `file://` URI relative to [rootDir].
///
/// Returns `null` for blank paths, non-file URIs, null bytes, or Windows device
/// paths.
String? normalizeToolFilePath(
  String rawPath, {
  required String rootDir,
  required p.Context pathContext,
}) {
  final trimmed = rawPath.trim();
  if (trimmed.isEmpty ||
      trimmed.contains('\x00') ||
      trimmed.startsWith(r'\\.\')) {
    return null;
  }

  var candidate = trimmed;
  if (_uriScheme.hasMatch(candidate)) {
    final uri = Uri.tryParse(candidate);
    if (uri == null || uri.scheme != 'file') return null;
    try {
      candidate = uri.toFilePath(windows: pathContext.style == p.Style.windows);
    } on Object {
      return null;
    }
  }

  if (pathContext.style == p.Style.windows &&
      _windowsLeadingSlashDrive.hasMatch(candidate)) {
    candidate = candidate.substring(1);
  }
  if (candidate.isEmpty ||
      candidate.contains('\x00') ||
      candidate.startsWith(r'\\.\')) {
    return null;
  }

  return pathContext.isAbsolute(candidate)
      ? candidate
      : pathContext.join(rootDir, candidate);
}

/// Whether [rawPath] is syntactically inside [rootDir], and — when the entry
/// already exists on disk — its real symlink-resolved path is also strictly
/// inside the canonical [rootDir].
///
/// Missing regular paths inside [rootDir] return `true` so deleted images fall
/// back cleanly to their file name; broken or escaping symlinks return `false`.
bool isToolImagePathInRoot(
  String rawPath, {
  required String rootDir,
  required p.Context pathContext,
}) {
  final normalized = normalizeToolFilePath(
    rawPath,
    rootDir: rootDir,
    pathContext: pathContext,
  );
  if (normalized == null) return false;

  final syntacticRoot = pathContext.canonicalize(rootDir);
  final syntacticTarget = pathContext.canonicalize(normalized);
  if (!pathContext.isWithin(syntacticRoot, syntacticTarget)) {
    return false;
  }

  final entityType = FileSystemEntity.typeSync(normalized, followLinks: false);
  if (entityType == FileSystemEntityType.notFound) return true;
  if (entityType != FileSystemEntityType.file &&
      entityType != FileSystemEntityType.link) {
    return false;
  }

  try {
    final canonicalRoot = canonicalFolder(rootDir, pathContext);
    final resolved = File(normalized).resolveSymbolicLinksSync();
    return pathContext.isWithin(
      canonicalRoot,
      pathContext.canonicalize(resolved),
    );
  } on FileSystemException {
    return false;
  }
}

/// Decodes and validates an inline base64 tool-result image.
///
/// Enforces [ChatAttachmentLimits.maxBytesEach] (10 MiB) and magic-byte image
/// sniffing ([sniffImageType]), ignoring any untrusted declared MIME type.
DecodedToolImage? decodeInlineToolImage(String rawBase64) {
  // Reject wildly oversized inputs before allocating decoded buffers.
  const maxEncoded = (ChatAttachmentLimits.maxBytesEach + 2) ~/ 3 * 4 + 4096;
  if (rawBase64.isEmpty || rawBase64.length > maxEncoded) return null;
  final compact = rawBase64.replaceAll(_whitespace, '');
  if (compact.isEmpty) return null;

  final Uint8List bytes;
  try {
    bytes = base64.decode(compact);
  } on FormatException {
    return null;
  }
  if (bytes.isEmpty || bytes.length > ChatAttachmentLimits.maxBytesEach) {
    return null;
  }

  final detected = sniffImageType(bytes);
  if (detected == null) return null;

  return (
    bytes: bytes,
    mimeType: detected.mimeType,
    extension: detected.extension,
    sha256: sha256.convert(bytes).toString(),
  );
}

/// Safely reads and validates a tool-call image file constrained inside
/// [allowedRoot].
///
/// Rejects paths outside [allowedRoot] (including symlink escapes),
/// non-regular files, files exceeding [ChatAttachmentLimits.maxBytesEach], and
/// files whose leading bytes fail [sniffImageType]. Failure messages never
/// reveal host paths.
Future<Result<ServedToolImage>> readValidatedToolImageFile(
  String rawPath, {
  required String allowedRoot,
  required p.Context pathContext,
}) async {
  final normalized = normalizeToolFilePath(
    rawPath,
    rootDir: allowedRoot,
    pathContext: pathContext,
  );
  if (normalized == null) {
    return const FailureResult(NotFoundFailure('Tool image not found.'));
  }

  final canonicalRoot = canonicalFolder(allowedRoot, pathContext);
  final String resolved;
  try {
    resolved = File(normalized).resolveSymbolicLinksSync();
  } on FileSystemException {
    return const FailureResult(NotFoundFailure('Tool image not found.'));
  }

  if (FileSystemEntity.typeSync(resolved, followLinks: false) !=
      FileSystemEntityType.file) {
    return const FailureResult(NotFoundFailure('Tool image not found.'));
  }
  if (!pathContext.isWithin(
    canonicalRoot,
    pathContext.canonicalize(resolved),
  )) {
    return const FailureResult(NotFoundFailure('Tool image not found.'));
  }

  final RandomAccessFile file;
  try {
    file = await File(resolved).open();
  } on FileSystemException {
    return const FailureResult(NotFoundFailure('Tool image not found.'));
  }

  try {
    final length = await file.length();
    if (length == 0) {
      return const FailureResult(NotFoundFailure('Tool image not found.'));
    }
    if (length > ChatAttachmentLimits.maxBytesEach) {
      return const FailureResult(
        ValidationFailure('Tool image exceeds the 10 MiB limit.'),
      );
    }

    final builder = BytesBuilder(copy: false);
    final buffer = Uint8List(_readChunkSize);
    while (true) {
      final read = await file.readInto(buffer);
      if (read == 0) break;
      if (builder.length + read > ChatAttachmentLimits.maxBytesEach) {
        return const FailureResult(
          ValidationFailure('Tool image exceeds the 10 MiB limit.'),
        );
      }
      builder.add(Uint8List.sublistView(buffer, 0, read));
    }

    final bytes = builder.takeBytes();
    if (bytes.isEmpty) {
      return const FailureResult(NotFoundFailure('Tool image not found.'));
    }
    final detected = sniffImageType(bytes);
    if (detected == null) {
      return const FailureResult(
        ValidationFailure('Tool image is not a supported image.'),
      );
    }
    return Success((bytes: bytes, mimeType: detected.mimeType));
  } on FileSystemException {
    return const FailureResult(NotFoundFailure('Tool image not found.'));
  } finally {
    try {
      await file.close();
    } on Object {
      // Best-effort close.
    }
  }
}

/// Reads a stored inline tool-result image by [imageId] inside [toolImagesDir].
Future<Result<ServedToolImage>> readStoredInlineToolImage(
  String toolImagesDir,
  String imageId, {
  required p.Context pathContext,
}) async {
  if (!isSafeToolImageId(imageId)) {
    return const FailureResult(NotFoundFailure('Tool image not found.'));
  }
  for (final ext in _storedToolImageExtensions) {
    final candidate = pathContext.join(toolImagesDir, '$imageId.$ext');
    final type = FileSystemEntity.typeSync(candidate, followLinks: false);
    if (type == FileSystemEntityType.notFound) continue;
    return await readValidatedToolImageFile(
      candidate,
      allowedRoot: toolImagesDir,
      pathContext: pathContext,
    );
  }
  return const FailureResult(NotFoundFailure('Tool image not found.'));
}
