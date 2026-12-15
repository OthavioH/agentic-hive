/// Derives a chat's display title from its first user message.
///
/// Trims leading and trailing whitespace, collapses internal whitespace runs
/// (including newlines) to a single space, keeps at most 60 Unicode runes, and
/// trims any trailing whitespace. Returns `''` when [text] has no visible
/// characters.
String chatTitleFromMessage(String text) {
  final collapsed = text.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (collapsed.isEmpty) return '';
  final runes = collapsed.runes;
  if (runes.length <= 60) return collapsed;
  return String.fromCharCodes(runes.take(60)).trimRight();
}
