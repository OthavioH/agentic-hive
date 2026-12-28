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
    this.pendingForms = const <String, ChatEventFormRequested>{},
    this.answeringIds = const <String>{},
    this.stoppingShellIds = const <String>{},
    this.selectedSubagentId,
    this.availableCommands,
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

  /// Pending forms keyed by `formId`, shown in place of the composer.
  final Map<String, ChatEventFormRequested> pendingForms;

  /// Request/question/form IDs whose answer call is currently in flight.
  final Set<String> answeringIds;

  /// Background shell IDs whose stop call is currently in flight.
  final Set<String> stoppingShellIds;

  /// Currently open subagent ID in the right-hand session panel, or `null`.
  final String? selectedSubagentId;

  /// Latest slash commands announced over WebSocket, or `null` before any
  /// live update arrives.
  final List<ChatAvailableCommand>? availableCommands;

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

  /// Background shells currently running in this chat.
  List<ChatBackgroundShell> get runningBackgroundShells => [
    for (final shell in detail.backgroundShells)
      if (shell.status.isRunning) shell,
  ];

  /// Returns a copy with updated fields.
  ActiveChatState copyWith({
    ChatDetail? detail,
    Map<String, ChatEventPermissionRequested>? pendingPermissions,
    Map<String, ChatEventQuestionRequested>? pendingQuestions,
    Map<String, ChatEventFormRequested>? pendingForms,
    Set<String>? answeringIds,
    Set<String>? stoppingShellIds,
    String? Function()? selectedSubagentId,
    List<ChatAvailableCommand>? Function()? availableCommands,
    bool? isSending,
    bool? isStopping,
    Failure? Function()? sendError,
  }) => ActiveChatState(
    detail: detail ?? this.detail,
    pendingPermissions: pendingPermissions ?? this.pendingPermissions,
    pendingQuestions: pendingQuestions ?? this.pendingQuestions,
    pendingForms: pendingForms ?? this.pendingForms,
    answeringIds: answeringIds ?? this.answeringIds,
    stoppingShellIds: stoppingShellIds ?? this.stoppingShellIds,
    selectedSubagentId: selectedSubagentId != null
        ? selectedSubagentId()
        : this.selectedSubagentId,
    availableCommands: availableCommands != null
        ? availableCommands()
        : this.availableCommands,
    isSending: isSending ?? this.isSending,
    isStopping: isStopping ?? this.isStopping,
    sendError: sendError != null ? sendError() : this.sendError,
  );
}

/// Manages one open chat: initial load, presence, live WS timeline, and
/// user actions.
@riverpod
class ActiveChatController extends _$ActiveChatController {
  /// The latest send or queue call, so queued messages keep their order.
  Future<bool> _lastMessage = Future<bool>.value(true);

  @override
  Future<ActiveChatState> build(String chatId) async {
    final watchEvents = ref.watch(watchChatEventsProvider);
    final watchSubagentEvents = ref.watch(watchSubagentEventsProvider);
    final setPresence = ref.watch(setChatPresenceProvider);
    final getChat = ref.watch(getChatProvider);

    final sub = watchEvents().listen(_onEvent);
    final subagentSub = watchSubagentEvents().listen(_onSubagentEvent);
    unawaited(setPresence(chatId, viewed: true));
    ref.onDispose(() {
      unawaited(sub.cancel());
      unawaited(subagentSub.cancel());
      unawaited(setPresence(chatId, viewed: false));
    });

    final result = await getChat(chatId);
    return switch (result) {
      Success<ChatDetail>(:final value) => _stateFromDetail(value),
      FailureResult<ChatDetail>(:final failure) => throw StateError(
        failure.message,
      ),
    };
  }

  ActiveChatState _stateFromDetail(
    ChatDetail detail, {
    ActiveChatState? previous,
  }) {
    final permissions = <String, ChatEventPermissionRequested>{};
    final questions = <String, ChatEventQuestionRequested>{};
    final forms = <String, ChatEventFormRequested>{};
    for (final req in detail.pendingRequests) {
      switch (req) {
        case ChatEventPermissionRequested(:final requestId):
          permissions[requestId] = req;
        case ChatEventQuestionRequested(:final questionId):
          questions[questionId] = req;
        case ChatEventFormRequested(:final formId):
          forms[formId] = req;
        default:
          break;
      }
    }
    return (previous ?? ActiveChatState(detail: detail)).copyWith(
      detail: detail,
      pendingPermissions: permissions,
      pendingQuestions: questions,
      pendingForms: forms,
      isSending: false,
      isStopping: false,
    );
  }

  /// Opens [subagentId] in the chat's right-hand session panel.
  void openSubagent(String subagentId) {
    final current = state.asData?.value;
    if (current == null) return;
    state = AsyncData<ActiveChatState>(
      current.copyWith(selectedSubagentId: () => subagentId),
    );
  }

  /// Closes any open subagent session panel.
  void closeSubagent() {
    final current = state.asData?.value;
    if (current == null || current.selectedSubagentId == null) return;
    state = AsyncData<ActiveChatState>(
      current.copyWith(selectedSubagentId: () => null),
    );
  }

  void _onSubagentEvent(SubagentEventPayload event) {
    if (event is! SubagentEventUpserted) return;
    final subagent = event.subagent;
    if (subagent.chatId != chatId) return;
    final current = state.asData?.value;
    if (current == null) return;
    final next = List<Subagent>.of(current.detail.subagents);
    final idx = next.indexWhere((s) => s.id == subagent.id);
    if (idx >= 0) {
      next[idx] = subagent;
    } else {
      next.add(subagent);
    }
    state = AsyncData<ActiveChatState>(
      current.copyWith(detail: current.detail.copyWith(subagents: next)),
    );
  }

  /// Answers a pending permission request [requestId] with [optionId].
  Future<void> answerPermission(String requestId, String optionId) async {
    final current = state.asData?.value;
    if (current == null || current.answeringIds.contains(requestId)) return;

    state = AsyncData<ActiveChatState>(
      current.copyWith(
        answeringIds: <String>{...current.answeringIds, requestId},
        sendError: () => null,
      ),
    );

    final result = await ref.read(answerChatPermissionProvider)(
      chatId,
      requestId,
      optionId,
    );
    if (!ref.mounted) return;

    final latest = state.asData?.value;
    if (latest == null) return;
    final nextAnswering = Set<String>.of(latest.answeringIds)
      ..remove(requestId);

    switch (result) {
      case Success<void>():
        final nextPermissions = Map<String, ChatEventPermissionRequested>.of(
          latest.pendingPermissions,
        )..remove(requestId);
        state = AsyncData<ActiveChatState>(
          latest.copyWith(
            answeringIds: nextAnswering,
            pendingPermissions: nextPermissions,
          ),
        );
      case FailureResult<void>(:final failure):
        state = AsyncData<ActiveChatState>(
          latest.copyWith(
            answeringIds: nextAnswering,
            sendError: () => failure,
          ),
        );
    }
  }

  /// Answers a pending question [questionId] with [answers].
  Future<void> answerQuestion(String questionId, List<String> answers) async {
    final current = state.asData?.value;
    if (current == null || current.answeringIds.contains(questionId)) return;

    state = AsyncData<ActiveChatState>(
      current.copyWith(
        answeringIds: <String>{...current.answeringIds, questionId},
        sendError: () => null,
      ),
    );

    final result = await ref.read(answerChatQuestionProvider)(
      chatId,
      questionId,
      answers,
    );
    if (!ref.mounted) return;

    final latest = state.asData?.value;
    if (latest == null) return;
    final nextAnswering = Set<String>.of(latest.answeringIds)
      ..remove(questionId);

    switch (result) {
      case Success<void>():
        final nextQuestions = Map<String, ChatEventQuestionRequested>.of(
          latest.pendingQuestions,
        )..remove(questionId);
        state = AsyncData<ActiveChatState>(
          latest.copyWith(
            answeringIds: nextAnswering,
            pendingQuestions: nextQuestions,
          ),
        );
      case FailureResult<void>(:final failure):
        state = AsyncData<ActiveChatState>(
          latest.copyWith(
            answeringIds: nextAnswering,
            sendError: () => failure,
          ),
        );
    }
  }

  /// Submits [values] for pending form [formId], or dismisses it when
  /// [dismiss] is true.
  Future<void> answerForm(
    String formId, {
    Map<String, Object?> values = const <String, Object?>{},
    bool dismiss = false,
  }) async {
    final current = state.asData?.value;
    if (current == null || current.answeringIds.contains(formId)) return;

    state = AsyncData<ActiveChatState>(
      current.copyWith(
        answeringIds: <String>{...current.answeringIds, formId},
        sendError: () => null,
      ),
    );

    final result = await ref.read(answerChatFormProvider)(
      chatId,
      formId,
      AnswerChatFormRequest(
        action: dismiss ? ChatFormAction.dismissed : ChatFormAction.submitted,
        values: dismiss ? const <String, Object?>{} : values,
      ),
    );
    if (!ref.mounted) return;

    final latest = state.asData?.value;
    if (latest == null) return;
    final nextAnswering = Set<String>.of(latest.answeringIds)..remove(formId);
    state = AsyncData<ActiveChatState>(switch (result) {
      Success<void>() => latest.copyWith(
        answeringIds: nextAnswering,
        pendingForms: Map<String, ChatEventFormRequested>.of(
          latest.pendingForms,
        )..remove(formId),
      ),
      FailureResult<void>(:final failure) => latest.copyWith(
        answeringIds: nextAnswering,
        sendError: () => failure,
      ),
    });
  }

  /// Sends [text] and optional [attachments] to the chat. Ignores empty input.
  /// Returns whether the backend took the message.
  Future<bool> send(
    String text, {
    List<ChatAttachmentDraft> attachments = const [],
  }) {
    final sending = _send(text, attachments);
    _lastMessage = sending;
    return sending;
  }

  Future<bool> _send(String text, List<ChatAttachmentDraft> attachments) async {
    final current = state.asData?.value;
    if (current == null || current.isSending || current.readOnly) return false;
    if (text.trim().isEmpty &&
        attachments.isEmpty &&
        current.detail.reviewComments.isEmpty) {
      return false;
    }

    state = AsyncData<ActiveChatState>(
      current.copyWith(isSending: true, sendError: () => null),
    );

    final result = await ref.read(sendChatMessageProvider)(
      chatId,
      text,
      attachments: [for (final d in attachments) d.toPayload()],
      reviewCommentIds: _reviewCommentIds,
    );
    if (!ref.mounted) return result.isSuccess;

    final latest = state.asData?.value;
    if (latest == null) return result.isSuccess;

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
          return false;
        }
        state = AsyncData<ActiveChatState>(
          latest.copyWith(isSending: false, sendError: () => failure),
        );
    }
    return result.isSuccess;
  }

  /// Steers the running turn with [text] and [attachments]. Returns whether
  /// the backend accepted the message (either steered or queued as fallback).
  Future<bool> steer(
    String text, {
    List<ChatAttachmentDraft> attachments = const [],
  }) {
    final steering = _steerAfter(_lastMessage, text, attachments);
    _lastMessage = steering;
    return steering;
  }

  Future<bool> _steerAfter(
    Future<bool> previous,
    String text,
    List<ChatAttachmentDraft> attachments,
  ) async {
    await previous;
    if (!ref.mounted) return false;
    return await _steerRequest(
      () => ref.read(steerChatMessageProvider)(
        chatId,
        text,
        attachments: [for (final d in attachments) d.toPayload()],
        reviewCommentIds: _reviewCommentIds,
      ),
    );
  }

  /// Every unsent review comment goes with the next message.
  List<String> get _reviewCommentIds => <String>[
    for (final comment in [...?state.asData?.value.detail.reviewComments])
      comment.id,
  ];

  /// Removes unsent review comment [commentId]; the backend broadcasts the
  /// remaining ones.
  Future<void> removeReviewComment(String commentId) async {
    final result = await ref.read(deleteChatReviewCommentProvider)(
      chatId,
      commentId,
    );
    final latest = state.asData?.value;
    if (!ref.mounted || latest == null) return;
    state = AsyncData<ActiveChatState>(
      latest.copyWith(sendError: () => result.failureOrNull),
    );
  }

  /// Turns queued message [messageId] into a steer of the running turn.
  Future<bool> steerQueuedMessage(String messageId) => _steerRequest(
    () => ref.read(steerQueuedMessageProvider)(chatId, messageId),
  );

  Future<bool> _steerRequest(
    Future<Result<ChatSteerResult>> Function() request,
  ) async {
    final result = await request();
    if (!ref.mounted) return result.isSuccess;
    final failure = result.failureOrNull;
    if (failure is NotFoundFailure ||
        (failure != null && _isFolderMissingFailure(failure))) {
      await _refetchDetail();
      return false;
    }
    final latest = state.asData?.value;
    if (latest != null) {
      state = AsyncData<ActiveChatState>(
        latest.copyWith(sendError: () => failure),
      );
    }
    return result.isSuccess;
  }

  /// Queues [text] and [attachments] behind the messages sent or queued
  /// before. Returns whether the backend took the message.
  Future<bool> queueMessage(
    String text, {
    List<ChatAttachmentDraft> attachments = const [],
  }) {
    final queueing = _queueAfter(_lastMessage, text, attachments);
    _lastMessage = queueing;
    return queueing;
  }

  Future<bool> _queueAfter(
    Future<bool> previous,
    String text,
    List<ChatAttachmentDraft> attachments,
  ) async {
    await previous;
    if (!ref.mounted) return false;
    return await _changeQueue(
      () => ref.read(queueChatMessageProvider)(
        chatId,
        text,
        attachments: [for (final d in attachments) d.toPayload()],
        reviewCommentIds: _reviewCommentIds,
      ),
    );
  }

  /// Replaces the text of queued message [messageId].
  Future<bool> editQueuedMessage(String messageId, String text) => _changeQueue(
    () => ref.read(editQueuedMessageProvider)(chatId, messageId, text),
  );

  /// Removes queued message [messageId].
  Future<bool> removeQueuedMessage(String messageId) => _changeQueue(
    () => ref.read(removeQueuedMessageProvider)(chatId, messageId),
  );

  /// Moves queued message [messageId] by [delta] places.
  Future<bool> moveQueuedMessage(String messageId, int delta) async {
    final ids = <String>[
      ...?state.asData?.value.detail.queue.messages.map((m) => m.id),
    ];
    final from = ids.indexOf(messageId);
    final to = from + delta;
    if (from < 0 || to < 0 || to >= ids.length) return false;
    ids
      ..removeAt(from)
      ..insert(to, messageId);
    return await _changeQueue(
      () => ref.read(reorderChatQueueProvider)(chatId, ids),
    );
  }

  /// Resumes the paused queue.
  Future<bool> resumeQueue() =>
      _changeQueue(() => ref.read(resumeChatQueueProvider)(chatId));

  /// Runs [change]. The new queue arrives as an event, which keeps its order
  /// with the changes of the backend and of other clients.
  Future<bool> _changeQueue(Future<Result<ChatQueue>> Function() change) async {
    final result = await change();
    if (!ref.mounted) return result.isSuccess;
    final failure = result.failureOrNull;
    if (failure is NotFoundFailure ||
        (failure != null && _isFolderMissingFailure(failure))) {
      // The message was sent or the queue changed meanwhile: show what is left.
      await _refetchDetail();
      return false;
    }
    final latest = state.asData?.value;
    if (latest != null) {
      state = AsyncData<ActiveChatState>(
        latest.copyWith(sendError: () => failure),
      );
    }
    return result.isSuccess;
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

  /// Requests stopping background shell [shellId].
  Future<void> stopBackgroundShell(String shellId) async {
    final current = state.asData?.value;
    if (current == null || current.stoppingShellIds.contains(shellId)) return;

    state = AsyncData<ActiveChatState>(
      current.copyWith(
        stoppingShellIds: <String>{...current.stoppingShellIds, shellId},
        sendError: () => null,
      ),
    );

    final result = await ref.read(stopChatBackgroundShellProvider)(
      chatId,
      shellId,
    );
    if (!ref.mounted) return;

    final latest = state.asData?.value;
    if (latest == null) return;
    final nextStopping = Set<String>.of(latest.stoppingShellIds)
      ..remove(shellId);

    switch (result) {
      case Success<ChatBackgroundShell>(:final value):
        final nextDetail = applyChatEvent(
          latest.detail,
          ChatEventPayload.backgroundShellUpserted(
            chatId: chatId,
            shell: value,
          ),
        );
        state = AsyncData<ActiveChatState>(
          latest.copyWith(detail: nextDetail, stoppingShellIds: nextStopping),
        );
      case FailureResult<ChatBackgroundShell>(:final failure):
        state = AsyncData<ActiveChatState>(
          latest.copyWith(
            stoppingShellIds: nextStopping,
            sendError: () => failure,
          ),
        );
    }
  }

  /// Retries the latest failed turn.
  Future<void> retry() async {
    final current = state.asData?.value;
    if (current == null || current.isSending || current.readOnly) return;
    final turn = current.detail.turns.lastOrNull;
    if (turn?.status != ChatTurnStatus.failed) return;

    state = AsyncData<ActiveChatState>(
      current.copyWith(isSending: true, sendError: () => null),
    );

    final result = await ref.read(retryChatTurnProvider)(chatId, turn!.id);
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
        state = AsyncData<ActiveChatState>(
          _stateFromDetail(value, previous: state.asData?.value),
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
            answeringIds: const <String>{},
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
      case ChatEventFormRequested(:final formId):
        state = AsyncData<ActiveChatState>(
          current.copyWith(
            pendingForms: <String, ChatEventFormRequested>{
              ...current.pendingForms,
              formId: event,
            },
          ),
        );
      case ChatEventFormResolved(:final formId):
        state = AsyncData<ActiveChatState>(
          current.copyWith(
            pendingForms: Map<String, ChatEventFormRequested>.of(
              current.pendingForms,
            )..remove(formId),
          ),
        );
      case ChatEventContextUsageUpdated() ||
          ChatEventQueueUpdated() ||
          ChatEventReviewCommentsUpdated() ||
          ChatEventSteeringSupportChanged():
        state = AsyncData<ActiveChatState>(
          current.copyWith(detail: applyChatEvent(current.detail, event)),
        );
      case ChatEventBackgroundShellUpserted() ||
          ChatEventBackgroundShellOutputDelta():
        state = AsyncData<ActiveChatState>(
          current.copyWith(detail: applyChatEvent(current.detail, event)),
        );
      case ChatEventAvailableCommandsUpdated(:final commands):
        state = AsyncData<ActiveChatState>(
          current.copyWith(availableCommands: () => commands),
        );
      case ChatEventReviewChanged():
        break;
    }
  }

  /// Drops the announced slash commands, so that they are read again.
  void forgetCommands() {
    final current = state.value;
    if (current == null) return;
    state = AsyncData<ActiveChatState>(
      current.copyWith(availableCommands: () => null),
    );
  }

  static bool _isFolderMissingFailure(Failure failure) =>
      failure is BackendFailure &&
      (failure.code == ApiErrorCode.chatFolderMissing ||
          failure.statusCode == 409);
}
