import 'dart:async';

import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_active_turn.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_elicitation_parser.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_question_requests.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_timeline.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Pending ACP form request awaiting user submission or dismissal.
typedef _PendingForm = ({
  ChatEventFormRequested event,
  ParsedChatForm parsed,
  Completer<Map<String, Object?>> reply,
});

/// Pending ACP native question request awaiting user answers.
typedef _PendingNativeQuestion = ({
  ChatEventQuestionRequested event,
  ParsedNativeQuestions parsed,
  Completer<Map<String, Object?>> reply,
});

/// Handles ACP `elicitation/create` requests in chats: both MCP/harness forms
/// and native harness questions (ADR 0048).
///
/// Waits without any hive-imposed timeout until the user submits, dismisses,
/// stops the turn, or closes the session.
final class ChatFormRequests {
  /// Creates a form request coordinator writing to [_timeline].
  new(this._timeline);

  final ChatTimeline _timeline;

  final Map<String, Map<String, _PendingForm>> _forms =
      <String, Map<String, _PendingForm>>{};
  final Map<String, Map<String, _PendingNativeQuestion>> _nativeQuestions =
      <String, Map<String, _PendingNativeQuestion>>{};

  /// Pending form and native question events currently open for [chatId].
  List<ChatEventPayload> pendingFor(String chatId) => <ChatEventPayload>[
    if (_forms[chatId] case final forms?)
      for (final entry in forms.values) entry.event,
    if (_nativeQuestions[chatId] case final questions?)
      for (final entry in questions.values) entry.event,
  ];

  /// Whether [questionId] is a pending native ACP question in [chatId].
  bool hasNativeQuestion(String chatId, String questionId) =>
      _nativeQuestions[chatId]?.containsKey(questionId) ?? false;

  /// Handles an incoming ACP `elicitation/create` [request] for [chatId].
  Future<Map<String, Object?>> handle(
    String chatId,
    ChatActiveTurn? activeTurn,
    AcpQuestionRequest request,
  ) {
    final parsed = parseChatElicitation(request);
    if (parsed is ParsedUnsupportedElicitation) {
      return Future<Map<String, Object?>>.value(AcpQuestionRequest.declined());
    }
    final isAsync = switch (parsed) {
      ParsedChatForm(:final isAsync) => isAsync,
      ParsedNativeQuestions(:final isAsync) => isAsync,
      ParsedUnsupportedElicitation() => false,
    };
    if (!isAsync && (activeTurn == null || activeTurn.stopRequested)) {
      return Future<Map<String, Object?>>.value(AcpQuestionRequest.cancelled());
    }
    final turnId = activeTurn?.turn.id ?? '';

    switch (parsed) {
      case ParsedChatForm():
        final formId = _timeline.generateId();
        final event = ChatEventFormRequested(
          chatId: chatId,
          turnId: turnId,
          formId: formId,
          message: parsed.message,
          description: parsed.description,
          fields: parsed.fields,
        );
        final completer = Completer<Map<String, Object?>>();
        (_forms[chatId] ??= <String, _PendingForm>{})[formId] = (
          event: event,
          parsed: parsed,
          reply: completer,
        );
        _timeline.emit(event);
        return completer.future;

      case ParsedNativeQuestions():
        final questionId = _timeline.generateId();
        final event = ChatEventQuestionRequested(
          chatId: chatId,
          turnId: turnId,
          questionId: questionId,
          questions: parsed.questions,
        );
        final completer = Completer<Map<String, Object?>>();
        (_nativeQuestions[chatId] ??=
            <String, _PendingNativeQuestion>{})[questionId] = (
          event: event,
          parsed: parsed,
          reply: completer,
        );
        _timeline.emit(event);
        return completer.future;

      case ParsedUnsupportedElicitation():
        return Future<Map<String, Object?>>.value(
          AcpQuestionRequest.declined(),
        );
    }
  }

  /// Submits or dismisses a pending form [formId] in [chatId].
  Future<Result<void>> answerForm(
    String chatId,
    ChatActiveTurn? activeTurn,
    String formId,
    AnswerChatFormRequest request,
  ) async {
    final pending = _forms[chatId]?[formId];
    if (pending == null) {
      return FailureResult(NotFoundFailure('Form "$formId" is not pending.'));
    }

    if (request.action == ChatFormAction.dismissed) {
      _removeForm(chatId, formId);
      if (!pending.reply.isCompleted) {
        pending.reply.complete(AcpQuestionRequest.declined());
      }
      _timeline.emit(
        ChatEventPayload.formResolved(chatId: chatId, formId: formId),
      );
      await _recordResponse(
        chatId: chatId,
        activeTurn: activeTurn,
        turnId: pending.event.turnId,
        message: pending.parsed.message,
        action: ChatFormAction.dismissed,
        entries: const <ChatFormAnswerEntry>[],
      );
      return const Success<void>(null);
    }

    final encoded = pending.parsed.validateAndEncode(request.values);
    if (encoded case FailureResult<
      ({Map<String, Object?> content, List<ChatFormAnswerEntry> record})
    >(
      :final failure,
    )) {
      return FailureResult(failure);
    }
    final result = encoded.valueOrNull!;

    _removeForm(chatId, formId);
    if (!pending.reply.isCompleted) {
      pending.reply.complete(AcpQuestionRequest.accepted(result.content));
    }
    _timeline.emit(
      ChatEventPayload.formResolved(chatId: chatId, formId: formId),
    );
    await _recordResponse(
      chatId: chatId,
      activeTurn: activeTurn,
      turnId: pending.event.turnId,
      message: pending.parsed.message,
      action: ChatFormAction.submitted,
      entries: result.record,
    );
    return const Success<void>(null);
  }

  /// Answers a pending native ACP question [questionId] in [chatId].
  Future<Result<void>> answerNativeQuestion(
    String chatId,
    ChatActiveTurn? activeTurn,
    String questionId,
    List<String> answers,
  ) async {
    final pending = _nativeQuestions[chatId]?[questionId];
    if (pending == null) {
      return FailureResult(
        NotFoundFailure('Question "$questionId" is not pending.'),
      );
    }
    final valid = validateChatAnswers(pending.parsed.questions, answers);
    if (valid.isFailure) return valid;

    final encoded = pending.parsed.encodeAnswers(answers);
    _removeNativeQuestion(chatId, questionId);
    if (!pending.reply.isCompleted) {
      pending.reply.complete(AcpQuestionRequest.accepted(encoded.content));
    }
    _timeline.emit(
      ChatEventPayload.questionResolved(chatId: chatId, questionId: questionId),
    );
    await _recordResponse(
      chatId: chatId,
      activeTurn: activeTurn,
      turnId: pending.event.turnId,
      message: pending.parsed.message,
      action: ChatFormAction.submitted,
      entries: encoded.record,
    );
    return const Success<void>(null);
  }

  /// Cancels blocking pending forms and native questions when [activeTurn]
  /// ends. Async requests (such as Codex's) stay open while the live session
  /// remains alive.
  void cancelForTurn(String chatId, ChatActiveTurn activeTurn) {
    final forms = _forms[chatId];
    if (forms != null) {
      final toCancel = [
        for (final entry in forms.entries)
          if (!entry.value.parsed.isAsync) entry,
      ];
      for (final entry in toCancel) {
        _removeForm(chatId, entry.key);
        if (!entry.value.reply.isCompleted) {
          entry.value.reply.complete(AcpQuestionRequest.cancelled());
        }
        _timeline.emit(
          ChatEventPayload.formResolved(chatId: chatId, formId: entry.key),
        );
      }
    }

    final questions = _nativeQuestions[chatId];
    if (questions != null) {
      final toCancel = [
        for (final entry in questions.entries)
          if (!entry.value.parsed.isAsync) entry,
      ];
      for (final entry in toCancel) {
        _removeNativeQuestion(chatId, entry.key);
        if (!entry.value.reply.isCompleted) {
          entry.value.reply.complete(AcpQuestionRequest.cancelled());
        }
        _timeline.emit(
          ChatEventPayload.questionResolved(
            chatId: chatId,
            questionId: entry.key,
          ),
        );
      }
    }
  }

  /// Cancels every pending form and native question for [chatId], including
  /// async ones, when its live session ends.
  void cancelAll(String chatId) {
    final forms = _forms.remove(chatId);
    if (forms != null) {
      for (final entry in forms.entries) {
        if (!entry.value.reply.isCompleted) {
          entry.value.reply.complete(AcpQuestionRequest.cancelled());
        }
        _timeline.emit(
          ChatEventPayload.formResolved(chatId: chatId, formId: entry.key),
        );
      }
    }

    final questions = _nativeQuestions.remove(chatId);
    if (questions != null) {
      for (final entry in questions.entries) {
        if (!entry.value.reply.isCompleted) {
          entry.value.reply.complete(AcpQuestionRequest.cancelled());
        }
        _timeline.emit(
          ChatEventPayload.questionResolved(
            chatId: chatId,
            questionId: entry.key,
          ),
        );
      }
    }
  }

  void _removeForm(String chatId, String formId) {
    final map = _forms[chatId];
    if (map == null) return;
    map.remove(formId);
    if (map.isEmpty) _forms.remove(chatId);
  }

  void _removeNativeQuestion(String chatId, String questionId) {
    final map = _nativeQuestions[chatId];
    if (map == null) return;
    map.remove(questionId);
    if (map.isEmpty) _nativeQuestions.remove(chatId);
  }

  Future<void> _recordResponse({
    required String chatId,
    required ChatActiveTurn? activeTurn,
    required String turnId,
    required String message,
    required ChatFormAction action,
    required List<ChatFormAnswerEntry> entries,
  }) async {
    Future<void> save(int sequence, String? effectiveTurnId) async {
      final block = ChatBlock.formResponse(
        id: _timeline.generateId(),
        sequence: sequence,
        createdAt: _timeline.now(),
        message: message,
        action: action,
        entries: entries,
        turnId: effectiveTurnId,
      );
      await _timeline.saveBlock(chatId, block);
    }

    if (activeTurn != null) {
      await activeTurn.enqueue(
        () => save(activeTurn.nextBlockSeq(), activeTurn.turn.id),
      );
      return;
    }

    // Async elicitation answered after the turn finished: append to the chat
    // timeline using the next sequence number.
    final detailResult = await _timeline.chats.getDetail(chatId);
    final blocks = detailResult.valueOrNull?.blocks ?? const <ChatBlock>[];
    final seq = blocks.isEmpty
        ? 1
        : blocks.map((b) => b.sequence).reduce((a, b) => a > b ? a : b) + 1;
    await save(seq, turnId.isNotEmpty ? turnId : null);
  }
}
