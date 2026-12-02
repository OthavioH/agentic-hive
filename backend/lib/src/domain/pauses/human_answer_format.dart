import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Formats ordered [questions] and [answers] into one Markdown string for the
/// waiting agent; blank answers become `_(skipped)_`.
String formatHumanAnswer({
  required List<Question> questions,
  required List<String> answers,
}) => [
  for (var i = 0; i < questions.length; i++)
    () {
      final answer = answers[i].trim();
      final body = answer.isEmpty ? '_(skipped)_' : answer;
      return '**Q${i + 1}. ${questions[i].question}**\n$body';
    }(),
].join('\n\n');
