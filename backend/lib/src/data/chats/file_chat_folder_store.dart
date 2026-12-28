import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_attachment_validator.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_folder_store.dart';
import 'package:agentic_hive_backend/src/logging/log_event.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

/// Filesystem [ChatFolderStore] rooted at [_chatsDir].
final class FileChatFolderStore implements ChatFolderStore {
  /// Creates a folder store under [_chatsDir].
  new({required this._chatsDir, p.Context? pathContext})
    : _path = pathContext ?? p.context;

  static const int _copyChunkSize = 64 * 1024;
  static const int _headerSniffBytes = 12;

  final String _chatsDir;
  final p.Context _path;

  @override
  String scratchDir(String chatId) => _path.join(_chatsDir, chatId, 'scratch');

  @override
  Future<Result<String>> createScratch(String chatId) =>
      _createDir(scratchDir(chatId), 'scratch', chatId);

  @override
  String attachmentsDir(String chatId) =>
      _path.join(_chatsDir, chatId, 'attachments');

  @override
  Future<Result<String>> createAttachmentsDir(String chatId) =>
      _createDir(attachmentsDir(chatId), 'attachments', chatId);

  @override
  String mcpDir(String chatId) => _path.join(_chatsDir, chatId, 'mcp');

  @override
  String toolImagesDir(String chatId) =>
      _path.join(_chatsDir, chatId, 'tool_images');

  @override
  String reviewUndoDir(String chatId) =>
      _path.join(_chatsDir, chatId, 'review_undo');

  @override
  Future<Result<String>> writeToolImage(
    String chatId, {
    required String imageId,
    required String extension,
    required Uint8List bytes,
  }) async {
    final storedFileName = '$imageId.$extension';
    if (!_isSafeStoredName(imageId) || !_isSafeStoredName(storedFileName)) {
      return const FailureResult(
        ValidationFailure('Invalid tool image filename.'),
      );
    }
    final dirPath = toolImagesDir(chatId);
    try {
      await Directory(dirPath).create(recursive: true);
      final filePath = _path.join(dirPath, storedFileName);
      await File(filePath).writeAsBytes(bytes, flush: true);
      return Success(filePath);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure(
          'Failed to write tool image for chat "$chatId".',
          cause: error,
        ),
      );
    }
  }

  Future<Result<String>> _createDir(
    String path,
    String kind,
    String chatId,
  ) async {
    try {
      final dir = Directory(path);
      await dir.create(recursive: true);
      return Success(dir.path);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure(
          'Failed to create $kind folder for chat "$chatId".',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void>> writeAttachments(
    String chatId,
    List<(String storedFileName, Uint8List bytes)> files,
  ) async {
    if (files.isEmpty) return const Success<void>(null);
    final dirPath = attachmentsDir(chatId);
    final written = <String>[];
    try {
      await Directory(dirPath).create(recursive: true);
      for (final (storedFileName, bytes) in files) {
        if (!_isSafeStoredName(storedFileName)) {
          throw FileSystemException(
            'Invalid stored attachment filename.',
            storedFileName,
          );
        }
        final filePath = _path.join(dirPath, storedFileName);
        await File(filePath).writeAsBytes(bytes, flush: true);
        written.add(storedFileName);
      }
      return const Success<void>(null);
    } on Object catch (error) {
      await deleteAttachmentFilesBestEffort(chatId, written);
      return FailureResult(
        PersistenceFailure(
          'Failed to write attachments for chat "$chatId".',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<CopiedChatAttachment>> copyAttachment(
    String chatId, {
    required String sourcePath,
    required String attachmentId,
    required String fileName,
    required int blockBytesSoFar,
    required int index,
  }) async {
    // Re-check leaf right before opening to shrink the symlink-swap window.
    final pathCheck = validateChatAttachmentPath(
      sourcePath,
      index: index,
      pathContext: _path,
    );
    if (pathCheck case FailureResult<String>(:final failure)) {
      return FailureResult(failure);
    }

    final RandomAccessFile source;
    try {
      source = await File(sourcePath).open();
    } on FileSystemException {
      return FailureResult(
        ValidationFailure('Attachment $index could not be read.'),
      );
    }

    final dirPath = attachmentsDir(chatId);
    final tempName = '$attachmentId.part';
    final tempFile = File(_path.join(dirPath, tempName));
    RandomAccessFile? dest;
    var tempCreated = false;
    var renamed = false;

    try {
      final int initialLength;
      try {
        initialLength = await source.length();
      } on FileSystemException {
        return FailureResult(
          ValidationFailure('Attachment $index could not be read.'),
        );
      }
      if (initialLength > ChatAttachmentLimits.maxOtherFileBytesEach) {
        return FailureResult(
          ValidationFailure('Attachment $index exceeds the 100 MiB limit.'),
        );
      }

      await Directory(dirPath).create(recursive: true);
      dest = await tempFile.open(mode: FileMode.write);
      tempCreated = true;

      final header = BytesBuilder(copy: false);
      final utf8Validator = StreamingUtf8Validator();
      final buffer = Uint8List(_copyChunkSize);
      var bytesRead = 0;
      var checkedHeaderOverBlockLimit = false;

      while (true) {
        final int n;
        try {
          n = await source.readInto(buffer);
        } on FileSystemException {
          return FailureResult(
            ValidationFailure('Attachment $index could not be read.'),
          );
        }
        if (n == 0) break;

        bytesRead += n;
        if (bytesRead > ChatAttachmentLimits.maxOtherFileBytesEach) {
          return FailureResult(
            ValidationFailure('Attachment $index exceeds the 100 MiB limit.'),
          );
        }

        final chunk = Uint8List.sublistView(buffer, 0, n);
        if (header.length < _headerSniffBytes) {
          final take = math.min(_headerSniffBytes - header.length, n);
          header.add(Uint8List.sublistView(buffer, 0, take));
        }

        if (!checkedHeaderOverBlockLimit &&
            bytesRead > ChatAttachmentLimits.maxBytesEach) {
          checkedHeaderOverBlockLimit = true;
          final headerType = sniffHeaderBlockType(header.toBytes());
          if (headerType != null) {
            return FailureResult(
              ValidationFailure(
                'Attachment $index exceeds the 10 MiB limit for images, PDF '
                'and text files.',
              ),
            );
          }
        }

        utf8Validator.add(chunk);
        await dest.writeFrom(chunk);
      }

      await dest.flush();
      await dest.close();
      dest = null;

      final detected = classifyDiskChatAttachment(
        header: header.takeBytes(),
        sizeBytes: bytesRead,
        isValidUtf8: utf8Validator.finish(),
        fileName: fileName,
      );

      if (detected.kind != ChatAttachmentKind.file) {
        if (bytesRead > ChatAttachmentLimits.maxBytesEach) {
          return FailureResult(
            ValidationFailure(
              'Attachment $index exceeds the 10 MiB limit for images, PDF '
              'and text files.',
            ),
          );
        }
        if (blockBytesSoFar + bytesRead > ChatAttachmentLimits.maxTotalBytes) {
          return const FailureResult(
            ValidationFailure(
              'Images, PDF and text attachments exceed 25 MiB in total.',
            ),
          );
        }
      }

      final storedName = '$attachmentId.${detected.extension}';
      if (!_isSafeStoredName(storedName)) {
        throw FileSystemException(
          'Invalid stored attachment filename.',
          storedName,
        );
      }
      await tempFile.rename(_path.join(dirPath, storedName));
      renamed = true;

      return Success((
        storedFileName: storedName,
        mimeType: detected.mimeType,
        sizeBytes: bytesRead,
        kind: detected.kind,
      ));
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure(
          'Failed to copy attachment for chat "$chatId".',
          cause: error,
        ),
      );
    } finally {
      if (dest != null) {
        try {
          await dest.close();
        } on Object {
          // Best-effort cleanup of temp handle.
        }
      }
      try {
        await source.close();
      } on Object {
        // Best-effort cleanup of source handle.
      }
      if (tempCreated && !renamed) {
        await deleteAttachmentFilesBestEffort(chatId, [tempName]);
      }
    }
  }

  bool _isSafeStoredName(String name) =>
      name.isNotEmpty &&
      name != '.' &&
      name != '..' &&
      !name.contains('\x00') &&
      _path.basename(name) == name;

  @override
  Future<void> deleteAttachmentFilesBestEffort(
    String chatId,
    List<String> storedFileNames,
  ) async {
    if (storedFileNames.isEmpty) return;
    final dirPath = attachmentsDir(chatId);
    for (final storedFileName in storedFileNames) {
      try {
        if (!_isSafeStoredName(storedFileName)) continue;
        final file = File(_path.join(dirPath, storedFileName));
        if (file.existsSync()) {
          await file.delete();
        }
      } on Object catch (error) {
        Logger('chats').warning(
          LogEvent(
            'chats.attachment_delete_failed',
            fields: {
              'chatId': chatId,
              'file': storedFileName,
              'error': '$error',
            },
          ),
        );
      }
    }
  }

  @override
  Future<void> deleteEmptyAttachmentsDirBestEffort(String chatId) async {
    try {
      final dir = Directory(attachmentsDir(chatId));
      if (dir.existsSync() && dir.listSync(followLinks: false).isEmpty) {
        await dir.delete();
      }
    } on Object catch (error) {
      Logger('chats').warning(
        LogEvent(
          'chats.attachment_dir_delete_failed',
          fields: {'chatId': chatId, 'error': '$error'},
        ),
      );
    }
  }

  @override
  Future<Result<List<String>>> listChatIds() async {
    try {
      final root = Directory(_chatsDir);
      if (!root.existsSync()) {
        return const Success<List<String>>([]);
      }
      final ids = <String>[];
      await for (final entity in root.list(followLinks: false)) {
        if (entity is Directory) {
          ids.add(_path.basename(entity.path));
        }
      }
      return Success(ids);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure('Failed to list chat directories.', cause: error),
      );
    }
  }

  @override
  Future<Result<void>> deleteChat(String chatId) async {
    try {
      final dir = Directory(_path.join(_chatsDir, chatId));
      for (var i = 0; dir.existsSync(); i++) {
        try {
          dir.deleteSync(recursive: true);
        } on FileSystemException {
          if (i >= 10) rethrow;
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      }
      return const Success<void>(null);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure(
          'Failed to delete folder for chat "$chatId".',
          cause: error,
        ),
      );
    }
  }
}
