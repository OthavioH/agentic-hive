import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/thought_mapper.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final (text, subject) in <(String, String?)>[
    ('**First**\n\nText\n\n**Second**\n\nMore', 'Second'),
    ('Text\n## Plan the `fix`\nMore', 'Plan the fix'),
    ('\n\nThe user wants a **fix**.\nThen tests.', 'The user wants a fix.'),
    ('**Unfinished head', 'Unfinished head'),
    (' \n', null),
    ('', null),
  ]) {
    test('the subject of "${text.replaceAll('\n', r'\n')}" is $subject', () {
      expect(thoughtSubject(text), subject);
    });
  }
}
