import 'package:agentic_hive_frontend/core/di/use_case_providers.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/active_chat_controller.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'chat_commands_controller.g.dart';

/// Loads available slash commands for an active chat (`chatId != null`) or a
/// new-chat draft (`chatId == null`).
///
/// For active chats, live `availableCommandsUpdated` WebSocket updates override
/// the initial HTTP fetch immediately.
@riverpod
Future<List<ChatAvailableCommand>> chatCommands(
  Ref ref, {
  String? chatId,
  HarnessId? harnessId,
  String? workspaceId,
}) async {
  if (chatId != null) {
    final live = ref.watch(
      activeChatControllerProvider(chatId)
          .select((async) => async.asData?.value.availableCommands),
    );
    if (live != null) return live;
    final result = await ref.watch(getChatCommandsProvider)(chatId);
    return switch (result) {
      Success<List<ChatAvailableCommand>>(:final value) => value,
      FailureResult<List<ChatAvailableCommand>>() =>
        const <ChatAvailableCommand>[],
    };
  }
  if (harnessId == null) return const <ChatAvailableCommand>[];
  final result = await ref.watch(getHarnessCommandsProvider)(
    harnessId,
    workspaceId: workspaceId,
  );
  return switch (result) {
    Success<List<ChatAvailableCommand>>(:final value) => value,
    FailureResult<List<ChatAvailableCommand>>() =>
      const <ChatAvailableCommand>[],
  };
}
