import 'dart:async';

import 'package:agentic_hive_frontend/core/di/use_case_providers.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/presentation/workspace/controllers/workspace_registry_controller.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'chat_list_controller.g.dart';

/// Immutable state for the side-rail Chats list.
@immutable
final class ChatListState {
  /// Creates a [ChatListState].
  const new({
    required this.items,
    this.workspaceId,
    this.stoppingIds = const <String>{},
  });

  /// Ordered list of chats matching [workspaceId].
  final List<Chat> items;

  /// Active rail workspace scope (`null` = Global, all chats).
  final String? workspaceId;

  /// Chat ids currently being deleted (stopping active turn before removal).
  final Set<String> stoppingIds;

  /// Returns a copy with updated fields.
  ChatListState copyWith({
    List<Chat>? items,
    String? Function()? workspaceId,
    Set<String>? stoppingIds,
  }) => ChatListState(
    items: items ?? this.items,
    workspaceId: workspaceId != null ? workspaceId() : this.workspaceId,
    stoppingIds: stoppingIds ?? this.stoppingIds,
  );
}

/// Manages the Chats list in the side rail and live status updates.
@riverpod
class ChatListController extends _$ChatListController {
  @override
  Future<ChatListState> build() async {
    final watchEvents = ref.watch(watchChatEventsProvider);
    final sub = watchEvents().listen(_onChatEvent);
    ref.onDispose(() => unawaited(sub.cancel()));

    String? workspaceId;
    try {
      workspaceId = await ref.watch(
        workspaceRegistryControllerProvider.selectAsync(
          (s) => s.currentWorkspaceId,
        ),
      );
    } on Object {
      workspaceId = null;
    }

    final listChats = ref.watch(listChatsProvider);
    final result = await listChats(workspaceId: workspaceId);
    return switch (result) {
      Success<List<Chat>>(:final value) => ChatListState(
        items: value,
        workspaceId: workspaceId,
      ),
      FailureResult<List<Chat>>(:final failure) => throw StateError(
        failure.message,
      ),
    };
  }

  /// Reloads chats using the active workspace scope.
  Future<void> refresh() async {
    final listChats = ref.read(listChatsProvider);
    final workspaceId = state.asData?.value.workspaceId;
    final currentStopping = state.asData?.value.stoppingIds ?? const <String>{};
    final result = await listChats(workspaceId: workspaceId);
    if (!ref.mounted) return;
    switch (result) {
      case Success<List<Chat>>(:final value):
        state = AsyncData<ChatListState>(
          ChatListState(
            items: value,
            workspaceId: workspaceId,
            stoppingIds: currentStopping,
          ),
        );
      case FailureResult<List<Chat>>(:final failure):
        state = AsyncError<ChatListState>(failure, StackTrace.current);
    }
  }

  /// Renames [id] to [title] and updates the local list on success.
  Future<Result<Chat>> rename(String id, String title) async {
    final result = await ref.read(renameChatProvider)(id, title);
    if (!ref.mounted) return result;
    if (result case Success<Chat>(:final value)) {
      upsert(value);
    }
    return result;
  }

  /// Deletes [id], marking it as stopping while the request is in flight.
  Future<Result<void>> delete(String id) async {
    final current = state.asData?.value;
    if (current != null) {
      state = AsyncData<ChatListState>(
        current.copyWith(stoppingIds: <String>{...current.stoppingIds, id}),
      );
    }

    final result = await ref.read(deleteChatProvider)(id);
    if (!ref.mounted) return result;

    final latest = state.asData?.value;
    if (latest != null) {
      final nextStopping = Set<String>.of(latest.stoppingIds)..remove(id);
      if (result is Success<void>) {
        state = AsyncData<ChatListState>(
          latest.copyWith(
            items: <Chat>[
              for (final chat in latest.items)
                if (chat.id != id) chat,
            ],
            stoppingIds: nextStopping,
          ),
        );
      } else {
        state = AsyncData<ChatListState>(
          latest.copyWith(stoppingIds: nextStopping),
        );
      }
    }
    return result;
  }

  /// Inserts or replaces [chat] in the local list when it matches the active
  /// workspace scope.
  void upsert(Chat chat) {
    final current = state.asData?.value;
    if (current == null) return;
    if (current.workspaceId != null &&
        chat.workspaceId != current.workspaceId) {
      return;
    }
    final nextItems = <Chat>[
      chat,
      for (final existing in current.items)
        if (existing.id != chat.id) existing,
    ];
    state = AsyncData<ChatListState>(current.copyWith(items: nextItems));
  }

  void _onChatEvent(ChatEventPayload event) {
    final current = state.asData?.value;
    if (current == null) return;

    final nextStatus = switch (event) {
      ChatEventTurnStarted(:final turn) ||
      ChatEventTurnFinished(:final turn) => turn.status,
      ChatEventPermissionRequested() ||
      ChatEventQuestionRequested() ||
      ChatEventFormRequested() => ChatTurnStatus.waiting,
      ChatEventMarkdownDelta() ||
      ChatEventThinkingDelta() ||
      ChatEventBlockUpserted() ||
      ChatEventPermissionResolved() ||
      ChatEventQuestionResolved() ||
      ChatEventFormResolved() ||
      ChatEventContextUsageUpdated() ||
      ChatEventAvailableCommandsUpdated() ||
      ChatEventQueueUpdated() ||
      ChatEventReviewCommentsUpdated() ||
      ChatEventSteeringSupportChanged() ||
      ChatEventReviewChanged() ||
      ChatEventBackgroundShellUpserted() ||
      ChatEventBackgroundShellOutputDelta() => null,
    };

    if (nextStatus == null) return;
    final index = current.items.indexWhere((c) => c.id == event.chatId);
    if (index < 0) return;

    final updated = List<Chat>.of(current.items);
    updated[index] = updated[index].copyWith(latestTurnStatus: nextStatus);
    state = AsyncData<ChatListState>(current.copyWith(items: updated));
  }
}
