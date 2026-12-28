import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_repository.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_review_service.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Looks up the unsent review comments [ids] of chat [chatId], in the order of
/// [ids]. Fails with [ValidationFailure] when one is not (or no longer) unsent.
Future<Result<List<ChatReviewComment>>> resolveReviewComments(
  ChatRepository chats,
  String chatId,
  List<String> ids,
) async {
  if (ids.isEmpty) return const Success(<ChatReviewComment>[]);
  final listed = await chats.listReviewComments(chatId);
  if (listed case FailureResult<List<ChatReviewComment>>(:final failure)) {
    return FailureResult(failure);
  }
  final byId = {for (final c in listed.valueOrNull!) c.id: c};
  final resolved = <ChatReviewComment>[];
  for (final id in ids.toSet()) {
    final comment = byId[id];
    if (comment == null) {
      return FailureResult(
        ValidationFailure('Review comment "$id" is not an unsent comment.'),
      );
    }
    resolved.add(comment);
  }
  return Success(resolved);
}

/// Checks a [CreateChatReviewCommentRequest]; returns a message when invalid.
String? validateReviewCommentRequest(CreateChatReviewCommentRequest request) {
  if (request.body.trim().isEmpty) return 'A review comment needs text.';
  final pathProblem = validateReviewRelativePath(request.path);
  if (pathProblem != null) {
    return pathProblem.replaceAll('Query parameter ', '');
  }
  final start = request.startLine;
  final end = request.endLine;
  if (start == null && end != null) {
    return 'An end line needs a start line.';
  }
  if (start != null && start < 1) return 'Lines start at 1.';
  if (start != null && end != null && end < start) {
    return 'The end line must not be before the start line.';
  }
  return null;
}
