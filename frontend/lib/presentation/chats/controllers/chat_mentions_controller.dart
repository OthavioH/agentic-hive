import 'package:agentic_hive_frontend/core/di/use_case_providers.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'chat_mentions_controller.g.dart';

/// Searches `@` mention candidates for an active chat (`chatId != null`) or a
/// new-chat draft (`chatId == null`).
@riverpod
Future<ChatMentionsResponse> chatMentions(
  Ref ref, {
  required String query,
  String? chatId,
  String? workspaceId,
  String? worktreeId,
}) async {
  if (chatId != null) {
    final result = await ref.watch(searchChatMentionsProvider)(
      chatId,
      query: query,
    );
    return switch (result) {
      Success<ChatMentionsResponse>(:final value) => value,
      FailureResult<ChatMentionsResponse>() => const ChatMentionsResponse(
        items: <ChatMentionCandidate>[],
      ),
    };
  }
  if (workspaceId == null) {
    return const ChatMentionsResponse(items: <ChatMentionCandidate>[]);
  }
  final result = await ref.watch(searchWorkspaceMentionsProvider)(
    workspaceId: workspaceId,
    worktreeId: worktreeId,
    query: query,
  );
  return switch (result) {
    Success<ChatMentionsResponse>(:final value) => value,
    FailureResult<ChatMentionsResponse>() => const ChatMentionsResponse(
      items: <ChatMentionCandidate>[],
    ),
  };
}
