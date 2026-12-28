import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_attachment_validator.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_folder_store.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;

/// Attachment files of one message, written to the chat's folder but not yet
/// recorded in the database.
typedef StoredChatAttachments = ({
  /// Attachments with the absolute path of their file.
  List<(ChatAttachment attachment, String path)> files,

  /// Attachments with their backend-only stored filename.
  List<(ChatAttachment attachment, String storedFileName)> rows,

  /// Deletes the files again, for when the message was not saved.
  Future<void> Function() discard,
});

/// Stores the attachments of messages that are sent now or queued.
final class ChatAttachmentStorage {
  /// Creates a storage over [_chats] and [_folders].
  new({
    required this._chats,
    required this._folders,
    required this._generateId,
    required this._now,
  });

  final ChatRepository _chats;
  final ChatFolderStore _folders;
  final String Function() _generateId;
  final DateTime Function() _now;

  /// Writes [prepared] to the attachments folder of chat [chatId]. On failure
  /// no file is left behind.
  Future<Result<StoredChatAttachments>> store(
    String chatId,
    List<PreparedChatAttachment> prepared,
  ) async {
    final stamp = _now();
    final attDir = _folders.attachmentsDir(chatId);
    final attDirExistedBefore = Directory(attDir).existsSync();
    final rows = <(ChatAttachment, String)>[];
    var blockTotalBytes = 0;

    Future<void> discard() async {
      if (rows.isEmpty && prepared.isEmpty) return;
      await _folders.deleteAttachmentFilesBestEffort(chatId, [
        for (final (_, storedName) in rows) storedName,
      ]);
      if (!attDirExistedBefore) {
        await _folders.deleteEmptyAttachmentsDirBestEffort(chatId);
      }
    }

    for (var i = 0; i < prepared.length; i++) {
      final item = prepared[i];
      final attId = _generateId();
      switch (item) {
        case DecodedChatAttachment():
          if (blockTotalBytes + item.bytes.length >
              ChatAttachmentLimits.maxTotalBytes) {
            await discard();
            return const FailureResult(
              ValidationFailure(
                'Images, PDF and text attachments exceed 25 MiB in total.',
              ),
            );
          }
          final storedName = '$attId.${item.extension}';
          final written = await _folders.writeAttachments(chatId, [
            (storedName, item.bytes),
          ]);
          if (written case FailureResult<void>(:final failure)) {
            await discard();
            return FailureResult(failure);
          }
          rows.add((
            ChatAttachment(
              id: attId,
              chatId: chatId,
              fileName: item.fileName,
              mimeType: item.mimeType,
              sizeBytes: item.bytes.length,
              kind: item.kind,
              createdAt: stamp,
            ),
            storedName,
          ));
          blockTotalBytes += item.bytes.length;
        case DiskChatAttachment():
          final copied = await _folders.copyAttachment(
            chatId,
            sourcePath: item.path,
            attachmentId: attId,
            fileName: item.fileName,
            blockBytesSoFar: blockTotalBytes,
            index: i + 1,
          );
          if (copied case FailureResult<CopiedChatAttachment>(:final failure)) {
            await discard();
            return FailureResult(failure);
          }
          final info = copied.valueOrNull!;
          rows.add((
            ChatAttachment(
              id: attId,
              chatId: chatId,
              fileName: item.fileName,
              mimeType: info.mimeType,
              sizeBytes: info.sizeBytes,
              kind: info.kind,
              createdAt: stamp,
            ),
            info.storedFileName,
          ));
          if (info.kind != ChatAttachmentKind.file) {
            blockTotalBytes += info.sizeBytes;
          }
      }
    }
    return Success((
      files: [
        for (final (att, storedName) in rows) (att, p.join(attDir, storedName)),
      ],
      rows: rows,
      discard: discard,
    ));
  }

  /// The saved attachments [ids] of chat [chatId] with the absolute path of
  /// their files.
  Future<Result<List<(ChatAttachment attachment, String path)>>> find(
    String chatId,
    Iterable<String> ids,
  ) async {
    final wanted = ids.toSet();
    if (wanted.isEmpty) return const Success([]);
    final files = await _chats.listAttachmentFiles(chatId);
    final attDir = _folders.attachmentsDir(chatId);
    return files.map(
      (items) => [
        for (final (att, storedName) in items)
          if (wanted.contains(att.id)) (att, p.join(attDir, storedName)),
      ],
    );
  }
}
