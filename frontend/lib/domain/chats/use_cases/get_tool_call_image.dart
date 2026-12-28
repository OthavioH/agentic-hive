import 'dart:typed_data';

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';

/// Fetches the bytes of an image belonging to a chat tool call.
final class GetToolCallImage {
  /// Creates a [GetToolCallImage] use case backed by [_repository].
  const new(this._repository);

  final ChatRepository _repository;

  /// Executes the use case.
  Future<Result<Uint8List>> call(
    String chatId,
    String blockId,
    String imageId,
  ) => _repository.getToolCallImage(chatId, blockId, imageId);
}
