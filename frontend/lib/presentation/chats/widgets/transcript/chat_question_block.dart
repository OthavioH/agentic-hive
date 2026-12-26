import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_question_card.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';

/// Builds the card of the pending [question].
HiveTranscriptSlot chatQuestionBlock(
  ChatEventQuestionRequested question, {
  required bool busy,
  required void Function(String questionId, List<String> answers)? onAnswer,
}) {
  return HiveTranscriptSlot(
    id: 'slot_question_${question.questionId}',
    child: ChatQuestionCard(
      event: question,
      busy: busy,
      onSubmit: onAnswer == null
          ? null
          : (answers) => onAnswer(question.questionId, answers),
    ),
  );
}
