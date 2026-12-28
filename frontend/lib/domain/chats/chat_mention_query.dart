import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Active `@mention` token around the composer cursor.
typedef ChatMentionQuery = ({String query, int start, int end});

final RegExp _whitespace = RegExp(r'\s');

/// Extracts an active `@query` token ending at [cursorOffset], or returns
/// `null` when the cursor is not editing an `@` mention.
///
/// The `@` must appear at the start of the text or immediately after
/// whitespace so email addresses like `user@example.com` do not open the menu.
ChatMentionQuery? extractMentionQuery(String text, int cursorOffset) {
  if (cursorOffset < 1 || cursorOffset > text.length) return null;
  var index = cursorOffset - 1;
  while (index >= 0) {
    final ch = text[index];
    if (_whitespace.hasMatch(ch)) return null;
    if (ch == '@') {
      if (index > 0 && !_whitespace.hasMatch(text[index - 1])) {
        return null;
      }
      return (
        query: text.substring(index + 1, cursorOffset),
        start: index,
        end: cursorOffset,
      );
    }
    index--;
  }
  return null;
}

/// Removes [token] from [text] and collapses any double space created at the
/// splice point, returning the updated text and collapsed cursor offset.
({String text, int cursorOffset}) removeMentionToken(
  String text,
  ChatMentionQuery token,
) {
  final before = text.substring(0, token.start);
  final after = text.substring(token.end);
  if (before.endsWith(' ') && after.startsWith(' ')) {
    final combined = '$before${after.substring(1)}';
    return (text: combined, cursorOffset: before.length);
  }
  return (text: '$before$after', cursorOffset: before.length);
}

/// Formats [mentions] as paths together with [text] so every mentioned file,
/// folder, or attachment reaches the agent as a path.
String composeMessageWithMentions(
  String text,
  List<ChatMentionCandidate> mentions,
) {
  if (mentions.isEmpty) return text;
  final paths = mentions.map((m) => m.path).join('\n');
  final trimmed = text.trim();
  if (trimmed.isEmpty) return paths;
  return '$paths\n\n$trimmed';
}
