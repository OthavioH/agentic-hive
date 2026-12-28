import 'dart:async';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_active_turn.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_timeline.dart';
import 'package:agentic_hive_backend/src/domain/pauses/human_answer_format.dart';
import 'package:agentic_hive_backend/src/logging/log_event.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';

/// The question of [detail] that a backend restart left unanswered, if any.
///
/// Questions asked in parallel are merged into one, because a single answer
/// starts the next turn.
ChatEventQuestionRequested? restoredChatQuestion(ChatDetail detail) {
  if (detail.turns.lastOrNull?.status != ChatTurnStatus.interrupted) {
    return null;
  }
  final pending = detail.pendingRequests
      .whereType<ChatEventQuestionRequested>()
      .toList();
  if (pending.isEmpty) return null;
  return pending.first.copyWith(
    questions: [for (final request in pending) ...request.questions],
  );
}

/// Checks that [answers] match [questions] and are not all blank.
Result<void> validateChatAnswers(
  List<Question> questions,
  List<String> answers,
) {
  if (answers.length != questions.length) {
    return FailureResult(
      ValidationFailure(
        'Expected ${questions.length} answer(s) (got ${answers.length}).',
      ),
    );
  }
  if (!answers.any((a) => a.trim().isNotEmpty)) {
    return const FailureResult(
      ValidationFailure('At least one answer must be non-blank.'),
    );
  }
  return const Success<void>(null);
}

/// Asks the human questions during a turn and delivers the answers.
final class ChatQuestionRequests {
  /// Creates the question requests of a chat session.
  const new(this._timeline);

  static final Logger _log = Logger('chats');

  final ChatTimeline _timeline;

  /// Asks [questions] inside [turn] and blocks until answered or the turn
  /// ends.
  Future<Result<String>> ask(
    String chatId,
    ChatActiveTurn? turn,
    List<Question> questions,
  ) async {
    if (turn == null || turn.stopRequested) {
      return const FailureResult(
        ConflictFailure('No turn is running in this chat.'),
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
    final saved = await _timeline.chats.savePendingQuestion(event);
    if (saved case FailureResult<void>(:final failure)) {
      // It can still be answered while this process lives.
      _log.warning(
        LogEvent(
          'chat.question.save_failed',
          fields: {'chatId': chatId, 'error': failure.message},
        ),
      );
    }
    return await completer.future;
  }

  /// Answers a pending [questionId] with [answers].
  Future<Result<void>> answer(
    String chatId,
    ChatActiveTurn? turn,
    String questionId,
    List<String> answers,
  ) async {
    final pending = turn?.questions[questionId];
    if (pending == null) {
      return FailureResult(
        NotFoundFailure('Question "$questionId" is not pending.'),
      );
    }
    final valid = validateChatAnswers(pending.questions, answers);
    if (valid.isFailure) return valid;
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
    await _timeline.chats.deletePendingQuestions(
      chatId,
      questionId: questionId,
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
