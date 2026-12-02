import 'package:agentic_hive_backend/src/domain/pauses/human_answer_format.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

void main() {
  group('formatHumanAnswer', () {
    test('formats a single question and trims the answer', () {
      final result = formatHumanAnswer(
        questions: const [Question(question: 'Which DB?')],
        answers: const ['  Postgres  '],
      );
      expect(result, '**Q1. Which DB?**\nPostgres');
    });

    test('formats multiple questions with skipped and trimmed answers', () {
      final result = formatHumanAnswer(
        questions: const [
          Question(question: 'A?'),
          Question(question: 'B?'),
          Question(question: 'C?'),
        ],
        answers: const ['x', '  ', ' y '],
      );
      expect(
        result,
        '**Q1. A?**\nx\n\n**Q2. B?**\n_(skipped)_\n\n**Q3. C?**\ny',
      );
    });
  });
}
