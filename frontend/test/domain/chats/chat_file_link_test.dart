import 'package:agentic_hive_frontend/domain/chats/chat_file_link.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('resolveChatFileLink (POSIX root)', () {
    const root = '/home/user/repo';

    test('resolves relative file links with optional line numbers', () {
      expect(
        resolveChatFileLink('lib/main.dart', chatFolderPath: root),
        isA<ChatFileLink>()
            .having((l) => l.relativePath, 'relativePath', 'lib/main.dart')
            .having((l) => l.line, 'line', isNull),
      );
      expect(
        resolveChatFileLink('./lib/main.dart#L42', chatFolderPath: root),
        isA<ChatFileLink>()
            .having((l) => l.relativePath, 'relativePath', 'lib/main.dart')
            .having((l) => l.line, 'line', 42),
      );
      expect(
        resolveChatFileLink('lib/main.dart#L10-L20', chatFolderPath: root),
        isA<ChatFileLink>()
            .having((l) => l.relativePath, 'relativePath', 'lib/main.dart')
            .having((l) => l.line, 'line', 10),
      );
      expect(
        resolveChatFileLink('lib/main.dart:15:3', chatFolderPath: root),
        isA<ChatFileLink>()
            .having((l) => l.relativePath, 'relativePath', 'lib/main.dart')
            .having((l) => l.line, 'line', 15),
      );
    });

    test('resolves file:// URIs inside the chat folder', () {
      expect(
        resolveChatFileLink(
          'file:///home/user/repo/lib/my%20file.dart#L7',
          chatFolderPath: root,
        ),
        isA<ChatFileLink>()
            .having((l) => l.relativePath, 'relativePath', 'lib/my file.dart')
            .having((l) => l.line, 'line', 7),
      );
    });

    test('flags links outside the chat folder as OutsideChatFolderLink', () {
      for (final href in <String>[
        '../secret.txt',
        'lib/../../secret.txt',
        '/etc/passwd',
        'file:///etc/passwd',
        'file:///home/user/other/file.dart',
      ]) {
        expect(
          resolveChatFileLink(href, chatFolderPath: root),
          isA<OutsideChatFolderLink>(),
          reason: href,
        );
      }
    });

    test('ignores external URLs, mailto, and anchors', () {
      for (final href in <String>[
        '',
        '#section',
        'https://example.com/docs',
        'http://localhost:8080',
        'mailto:dev@example.com',
      ]) {
        expect(
          resolveChatFileLink(href, chatFolderPath: root),
          isA<ExternalOrIgnoredLink>(),
          reason: href,
        );
      }
    });
  });

  group('resolveChatFileLink (Windows root)', () {
    const root = r'C:\Users\dev\repo';

    test('resolves Windows file:// URIs and backslash paths', () {
      expect(
        resolveChatFileLink(
          'file:///C:/Users/dev/repo/lib/app.dart#L12',
          chatFolderPath: root,
        ),
        isA<ChatFileLink>()
            .having((l) => l.relativePath, 'relativePath', 'lib/app.dart')
            .having((l) => l.line, 'line', 12),
      );
      expect(
        resolveChatFileLink(
          r'C:\Users\dev\repo\lib\app.dart:9',
          chatFolderPath: root,
        ),
        isA<ChatFileLink>()
            .having((l) => l.relativePath, 'relativePath', 'lib/app.dart')
            .having((l) => l.line, 'line', 9),
      );
      expect(
        resolveChatFileLink(
          'file:///C:/Users/dev/other/secret.txt',
          chatFolderPath: root,
        ),
        isA<OutsideChatFolderLink>(),
      );
    });
  });
}
