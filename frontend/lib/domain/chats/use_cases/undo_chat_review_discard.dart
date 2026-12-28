import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Restores what a single-file discard saved.
final class UndoChatReviewDiscard {
  /// Creates an [UndoChatReviewDiscard] use case backed by [_repository].
  const new(this._repository);

  final ChatRepository _repository;

  /// Undoes the discard [undoId] of chat [chatId].
  Future<Result<ChatReviewUndoResult>> call(
    String chatId, {
    required String undoId,
  }) => _repository.undoReviewDiscard(chatId, undoId: undoId);
}
