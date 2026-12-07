import 'dart:async';

import 'package:agentic_hive_frontend/core/di/use_case_providers.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_attachment_drafts.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_timeline.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_list_controller.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'active_chat_controller.g.dart';

/// Immutable state for an active chat screen.
@immutable
final class ActiveChatState {
  /// Creates an [ActiveChatState].
  const new({
    required this.detail,
    this.pendingPermissions = const <String, ChatEventPermissionRequested>{},
    this.pendingQuestions = const <String, ChatEventQuestionRequested>{},
    this.isSending = false,
    this.isStopping = false,
    this.sendError,
  });

  /// Full chat metadata, turns, blocks, and attachments.
  final ChatDetail detail;

  /// Pending permission requests keyed by `requestId`.
  final Map<String, ChatEventPermissionRequested> pendingPermissions;

  /// Pending human questions keyed by `questionId`.
  final Map<String, ChatEventQuestionRequested> pendingQuestions;

  /// Whether a send or retry call is currently in flight.
  final bool isSending;

  /// Whether a stop call is currently in flight.
  final bool isStopping;

  /// Latest send/retry/settings failure, if any.
  final Failure? sendError;

  /// Last turn that is currently active, or `null` when idle.
  ChatTurn? get activeTurn {
    for (var i = detail.turns.length - 1; i >= 0; i--) {
      final turn = detail.turns[i];
      if (turn.status.isActive) return turn;
    }
    return null;
  }

  /// Whether harness/model/effort/agent selectors are locked.
  bool get selectorsLocked => activeTurn != null || isSending;

  /// Whether the chat is read-only because its folder is missing.
  bool get readOnly => detail.chat.folderMissing;

  /// Returns a copy with updated fields.
  ActiveChatState copyWith({
    ChatDetail? detail,
    Map<String, ChatEventPermissionRequested>? pendingPermissions,
    Map<String, ChatEventQuestionRequested>? pendingQuestions,
    bool? isSending,
    bool? isStopping,
    Failure? Function()? sendError,
  }) => ActiveChatState(
    detail: detail ?? this.detail,
    pendingPermissions: pendingPermissions ?? this.pendingPermissions,
    pendingQuestions: pendingQuestions ?? this.pendingQuestions,
    isSending: isSending ?? this.isSending,
    isStopping: isStopping ?? this.isStopping,
    sendError: sendError != null ? sendError() : this.sendError,
  );
}

/// Manages one open chat: initial load, presence, live WS timeline, and
/// user actions.
@riverpod
class ActiveChatController extends _$ActiveChatController {
  @override
  Future<ActiveChatState> build(String chatId) async {
    final watchEvents = ref.watch(watchChatEventsProvider);
    final setPresence = ref.watch(setChatPresenceProvider);
    final getChat = ref.watch(getChatProvider);

    final sub = watchEvents().listen(_onEvent);
    unawaited(setPresence(chatId, viewed: true));
    ref.onDispose(() {
      unawaited(sub.cancel());
      unawaited(setPresence(chatId, viewed: false));
    });

    final result = await getChat(chatId);
    return switch (result) {
      Success<ChatDetail>(:final value) => ActiveChatState(detail: value),
      FailureResult<ChatDetail>(:final failure) => throw StateError(
        failure.message,
      ),
    };
  }

  /// Sends [text] and optional [attachments] to the chat. Ignores empty input.
  Future<void> send(
    String text, {
    List<ChatAttachmentDraft> attachments = const [],
  }) async {
    if (text.trim().isEmpty && attachments.isEmpty) return;
    final current = state.asData?.value;
    if (current == null || current.isSending || current.readOnly) return;

    state = AsyncData<ActiveChatState>(
      current.copyWith(isSending: true, sendError: () => null),
    );

    final result = await ref.read(sendChatMessageProvider)(
      chatId,
      text,
      attachments: [for (final d in attachments) d.toPayload()],
    );
    if (!ref.mounted) return;

    final latest = state.asData?.value;
    if (latest == null) return;

    switch (result) {
      case Success<ChatTurn>(:final value):
        final nextDetail = applyChatEvent(
          latest.detail,
          ChatEventPayload.turnStarted(chatId: chatId, turn: value),
        );
        state = AsyncData<ActiveChatState>(
          latest.copyWith(detail: nextDetail, isSending: false),
        );
      case FailureResult<ChatTurn>(:final failure):
        if (_isFolderMissingFailure(failure)) {
          await _refetchDetail();
          return;
        }
        state = AsyncData<ActiveChatState>(
          latest.copyWith(isSending: false, sendError: () => failure),
        );
    }
  }

  /// Requests stopping the active turn.
  Future<void> stop() async {
    final current = state.asData?.value;
    if (current == null || current.isStopping) return;

    state = AsyncData<ActiveChatState>(current.copyWith(isStopping: true));
    final result = await ref.read(stopChatTurnProvider)(chatId);
    if (!ref.mounted) return;

    final latest = state.asData?.value;
    if (latest == null) return;

    switch (result) {
      case Success<ChatTurn>(:final value):
        final nextDetail = applyChatEvent(
          latest.detail,
          ChatEventPayload.turnFinished(chatId: chatId, turn: value),
        );
        state = AsyncData<ActiveChatState>(
          latest.copyWith(detail: nextDetail, isStopping: false),
        );
      case FailureResult<ChatTurn>(:final failure):
        state = AsyncData<ActiveChatState>(
          latest.copyWith(isStopping: false, sendError: () => failure),
        );
    }
  }

  /// Retries the latest failed turn.
  Future<void> retry() async {
    final current = state.asData?.value;
    if (current == null || current.isSending || current.readOnly) return;

    state = AsyncData<ActiveChatState>(
      current.copyWith(isSending: true, sendError: () => null),
    );

    final result = await ref.read(retryChatTurnProvider)(chatId);
    if (!ref.mounted) return;

    final latest = state.asData?.value;
    if (latest == null) return;

    switch (result) {
      case Success<ChatTurn>(:final value):
        final nextDetail = applyChatEvent(
          latest.detail,
          ChatEventPayload.turnStarted(chatId: chatId, turn: value),
        );
        state = AsyncData<ActiveChatState>(
          latest.copyWith(detail: nextDetail, isSending: false),
        );
      case FailureResult<ChatTurn>(:final failure):
        if (_isFolderMissingFailure(failure)) {
          await _refetchDetail();
          return;
        }
        state = AsyncData<ActiveChatState>(
          latest.copyWith(isSending: false, sendError: () => failure),
        );
    }
  }

  /// Renames this chat and updates both active state and the rail list.
  Future<Result<Chat>> rename(String title) async {
    final result = await ref.read(renameChatProvider)(chatId, title);
    if (!ref.mounted) return result;
    if (result case Success<Chat>(:final value)) {
      final current = state.asData?.value;
      if (current != null) {
        state = AsyncData<ActiveChatState>(
          current.copyWith(detail: current.detail.copyWith(chat: value)),
        );
      }
      ref.read(chatListControllerProvider.notifier).upsert(value);
    }
    return result;
  }

  /// Updates harness, model, effort, agent, or fullPermissions settings.
  Future<Result<Chat>> updateSettings(UpdateChatSettingsRequest request) async {
    final result = await ref.read(updateChatSettingsProvider)(chatId, request);
    if (!ref.mounted) return result;
    final current = state.asData?.value;
    switch (result) {
      case Success<Chat>(:final value):
        if (current != null) {
          state = AsyncData<ActiveChatState>(
            current.copyWith(
              detail: current.detail.copyWith(chat: value),
              sendError: () => null,
            ),
          );
        }
        ref.read(chatListControllerProvider.notifier).upsert(value);
      case FailureResult<Chat>(:final failure):
        if (current != null) {
          state = AsyncData<ActiveChatState>(
            current.copyWith(sendError: () => failure),
          );
        }
    }
    return result;
  }

  Future<void> _refetchDetail() async {
    final result = await ref.read(getChatProvider)(chatId);
    if (!ref.mounted) return;
    switch (result) {
      case Success<ChatDetail>(:final value):
        final current = state.asData?.value;
        state = AsyncData<ActiveChatState>(
          (current ?? ActiveChatState(detail: value)).copyWith(
            detail: value,
            isSending: false,
            isStopping: false,
          ),
        );
      case FailureResult<ChatDetail>(:final failure):
        state = AsyncError<ActiveChatState>(failure, StackTrace.current);
    }
  }

  void _onEvent(ChatEventPayload event) {
    if (event.chatId != chatId) return;
    final current = state.asData?.value;
    if (current == null) return;

    switch (event) {
      case ChatEventMarkdownDelta() || ChatEventThinkingDelta():
        final nextDetail = applyChatEvent(current.detail, event);
        if (identical(nextDetail, current.detail)) {
          ref.invalidateSelf();
          return;
        }
        state = AsyncData<ActiveChatState>(
          current.copyWith(detail: nextDetail),
        );
      case ChatEventBlockUpserted():
        state = AsyncData<ActiveChatState>(
          current.copyWith(detail: applyChatEvent(current.detail, event)),
        );
      case ChatEventTurnStarted():
        state = AsyncData<ActiveChatState>(
          current.copyWith(detail: applyChatEvent(current.detail, event)),
        );
      case ChatEventTurnFinished():
        state = AsyncData<ActiveChatState>(
          current.copyWith(
            detail: applyChatEvent(current.detail, event),
            isStopping: false,
            pendingPermissions: const <String, ChatEventPermissionRequested>{},
            pendingQuestions: const <String, ChatEventQuestionRequested>{},
          ),
        );
      case ChatEventPermissionRequested(:final requestId):
        state = AsyncData<ActiveChatState>(
          current.copyWith(
            pendingPermissions: <String, ChatEventPermissionRequested>{
              ...current.pendingPermissions,
              requestId: event,
            },
          ),
        );
      case ChatEventPermissionResolved(:final requestId):
        final next = Map<String, ChatEventPermissionRequested>.of(
          current.pendingPermissions,
        )..remove(requestId);
        state = AsyncData<ActiveChatState>(
          current.copyWith(pendingPermissions: next),
        );
      case ChatEventQuestionRequested(:final questionId):
        state = AsyncData<ActiveChatState>(
          current.copyWith(
            pendingQuestions: <String, ChatEventQuestionRequested>{
              ...current.pendingQuestions,
              questionId: event,
            },
          ),
        );
      case ChatEventQuestionResolved(:final questionId):
        final next = Map<String, ChatEventQuestionRequested>.of(
          current.pendingQuestions,
        )..remove(questionId);
        state = AsyncData<ActiveChatState>(
          current.copyWith(pendingQuestions: next),
        );
    }
  }

  static bool _isFolderMissingFailure(Failure failure) =>
      failure is BackendFailure &&
      (failure.code == ApiErrorCode.chatFolderMissing ||
          failure.statusCode == 409);
}
