import 'dart:typed_data';

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';

/// Fetches the bytes of a file sent in a chat.
final class GetChatAttachment {
  /// Creates a [GetChatAttachment] use case backed by [_repository].
  const new(this._repository);

  final ChatRepository _repository;

  /// Executes the use case.
  Future<Result<Uint8List>> call(String chatId, String attachmentId) =>
      _repository.getAttachment(chatId, attachmentId);
}
