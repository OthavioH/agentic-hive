import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

void main() {
  test(
    'ChatMentionCandidate round-trips JSON for file, folder, attachment',
    () {
      const file = ChatMentionCandidate(
        path: 'lib/main.dart',
        label: 'main.dart',
        kind: ChatMentionKind.file,
      );
      const folder = ChatMentionCandidate(
        path: 'lib/src/',
        label: 'src/',
        kind: ChatMentionKind.folder,
      );
      const attachment = ChatMentionCandidate(
        path: '/chats/c1/attachments/a1.png',
        label: 'screenshot.png',
        kind: ChatMentionKind.attachment,
      );

      expect(ChatMentionCandidate.fromJson(file.toJson()), file);
      expect(ChatMentionCandidate.fromJson(folder.toJson()), folder);
      expect(ChatMentionCandidate.fromJson(attachment.toJson()), attachment);
    },
  );

  test('ChatMentionsResponse round-trips JSON with default truncated', () {
    final decoded = ChatMentionsResponse.fromJson(const {
      'items': [
        {'path': 'README.md', 'label': 'README.md', 'kind': 'file'},
      ],
    });
    expect(decoded.truncated, isFalse);
    expect(decoded.items, hasLength(1));

    const response = ChatMentionsResponse(
      items: <ChatMentionCandidate>[
        ChatMentionCandidate(
          path: 'lib/',
          label: 'lib/',
          kind: ChatMentionKind.folder,
        ),
      ],
      truncated: true,
    );
    expect(ChatMentionsResponse.fromJson(response.toJson()), response);
  });
}
