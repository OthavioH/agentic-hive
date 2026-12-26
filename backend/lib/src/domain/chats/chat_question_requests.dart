import 'dart:async';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_active_turn.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_timeline.dart';
import 'package:agentic_hive_backend/src/domain/pauses/human_answer_format.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Asks the human questions during a turn and delivers the answers.
final class ChatQuestionRequests {
  /// Creates the question requests of a chat session.
  const new(this._timeline);

  final ChatTimeline _timeline;

  /// Asks [questions] inside [turn] and blocks until answered or the turn
  /// ends.
  Future<Result<String>> ask(
    String chatId,
    ChatActiveTurn? turn,
    List<Question> questions,
  ) {
    if (turn == null || turn.stopRequested) {
      return Future<Result<String>>.value(
        const FailureResult(
          ConflictFailure('No turn is running in this chat.'),
        ),
      );
    }
    final questionId = _timeline.generateId();
    final event = ChatEventQuestionRequested(
      chatId: chatId,
      turnId: turn.turn.id,
      questionId: questionId,
      questions: questions,
    );
    final completer = Completer<Result<String>>();
    turn.questions[questionId] = (
      event: event,
      questions: questions,
      answer: completer,
    );
    _timeline.emit(event);
    return completer.future;
  }

  /// Answers a pending [questionId] with [answers].
  Result<void> answer(
    String chatId,
    ChatActiveTurn? turn,
    String questionId,
    List<String> answers,
  ) {
    final pending = turn?.questions[questionId];
    if (pending == null) {
      return FailureResult(
        NotFoundFailure('Question "$questionId" is not pending.'),
      );
    }
    if (answers.length != pending.questions.length) {
      return FailureResult(
        ValidationFailure(
          'Expected ${pending.questions.length} answer(s) '
          '(got ${answers.length}).',
        ),
      );
    }
    if (!answers.any((a) => a.trim().isNotEmpty)) {
      return const FailureResult(
        ValidationFailure('At least one answer must be non-blank.'),
      );
    }
    turn!.questions.remove(questionId);
    if (!pending.answer.isCompleted) {
      pending.answer.complete(
        Success(
          formatHumanAnswer(questions: pending.questions, answers: answers),
        ),
      );
    }
    _timeline.emit(
      ChatEventPayload.questionResolved(chatId: chatId, questionId: questionId),
    );
    return const Success<void>(null);
  }

  /// Fails every pending question of [activeTurn].
  void cancelPending(String chatId, ChatActiveTurn activeTurn) {
    if (activeTurn.questions.isNotEmpty) {
      final entries = activeTurn.questions.entries.toList();
      activeTurn.questions.clear();
      for (final entry in entries) {
        if (!entry.value.answer.isCompleted) {
          entry.value.answer.complete(
            const FailureResult(
              ConflictFailure(
                'The chat turn ended before the question was answered.',
              ),
            ),
          );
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
}
