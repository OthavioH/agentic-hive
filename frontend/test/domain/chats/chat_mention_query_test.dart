import 'package:agentic_hive_frontend/domain/chats/chat_mention_query.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('extractMentionQuery', () {
    test('extracts @ at start of text', () {
      expect(extractMentionQuery('@', 1), (query: '', start: 0, end: 1));
      expect(extractMentionQuery('@lib/main', 9), (
        query: 'lib/main',
        start: 0,
        end: 9,
      ));
    });

    test('extracts @ after whitespace and mid-sentence', () {
      expect(extractMentionQuery('Check @main please', 11), (
        query: 'main',
        start: 6,
        end: 11,
      ));
      expect(extractMentionQuery('line1\n@src', 10), (
        query: 'src',
        start: 6,
        end: 10,
      ));
    });

    test('ignores email addresses and tokens after whitespace', () {
      expect(extractMentionQuery('email user@example.com', 22), isNull);
      expect(extractMentionQuery('Check @main please', 18), isNull);
      expect(extractMentionQuery('', 0), isNull);
    });
  });

  group('removeMentionToken', () {
    test('removes token and collapses double space', () {
      const token = (query: 'main', start: 6, end: 11);
      final result = removeMentionToken('Check @main please', token);
      expect(result.text, 'Check please');
      expect(result.cursorOffset, 6);
    });

    test('removes leading token cleanly', () {
      const token = (query: 'app', start: 0, end: 4);
      final result = removeMentionToken('@app', token);
      expect(result.text, '');
      expect(result.cursorOffset, 0);
    });
  });

  group('composeMessageWithMentions', () {
    test('returns text unchanged when mentions are empty', () {
      expect(composeMessageWithMentions('hello', const []), 'hello');
    });

    test('prepends mention paths before message text', () {
      const mentions = <ChatMentionCandidate>[
        ChatMentionCandidate(
          path: 'lib/main.dart',
          label: 'main.dart',
          kind: ChatMentionKind.file,
        ),
        ChatMentionCandidate(
          path: 'lib/src/',
          label: 'src/',
          kind: ChatMentionKind.folder,
        ),
      ];
      expect(
        composeMessageWithMentions('Explain these', mentions),
        'lib/main.dart\nlib/src/\n\nExplain these',
      );
      expect(
        composeMessageWithMentions('   ', mentions),
        'lib/main.dart\nlib/src/',
      );
    });
  });
}
