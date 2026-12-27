/// Most characters of one tool call's output stored with a chat.
///
/// It holds the longest output Claude Code returns by default (30,000
/// characters) whole, and keeps a chat with a hundred long outputs near 3 MB,
/// since a chat is read and sent to the app whole.
const int toolOutputMaxChars = 32000;

/// Gathers the output of one tool call in memory, as its pieces arrive.
final class ToolOutput {
  final StringBuffer _text = StringBuffer();
  bool _cut = false;

  /// Whether nothing was added.
  bool get isEmpty => _text.isEmpty;

  /// Adds [data] after what came before.
  void append(String data) {
    _text.write(data);
    // A long-running command keeps only what can still be stored, with room for
    // the escape sequences that [stored] removes.
    if (_text.length > toolOutputMaxChars * 8) {
      final text = _text.toString();
      _cut = true;
      _text
        ..clear()
        ..write(text.substring(text.length - toolOutputMaxChars * 4));
    }
  }

  /// Replaces what came before with [data].
  void replace(String data) {
    _text.clear();
    _cut = false;
    append(data);
  }

  /// The plain text to store: the end of the output, where errors and test
  /// results are, when it is over [toolOutputMaxChars].
  ({String text, bool truncated}) stored() {
    final plain = plainTerminalText(_text.toString());
    if (!_cut && plain.length <= toolOutputMaxChars) {
      return (text: plain, truncated: false);
    }
    final start = plain.length <= toolOutputMaxChars
        ? 0
        : plain.length - toolOutputMaxChars;
    // Starting on a whole line also drops a cut escape sequence.
    final lineEnd = plain.indexOf('\n', start);
    if (lineEnd != -1 &&
        lineEnd - start < toolOutputMaxChars ~/ 10 &&
        lineEnd < plain.length - 1) {
      return (text: plain.substring(lineEnd + 1), truncated: true);
    }
    final splitsCharacter =
        start < plain.length && plain.codeUnitAt(start) & 0xFC00 == 0xDC00;
    return (
      text: plain.substring(splitsCharacter ? start + 1 : start),
      truncated: true,
    );
  }
}

/// CSI, OSC and other string sequences, then two-character escapes.
final RegExp _escapeSequence = RegExp(
  r'\x1b\[[0-?]*[ -/]*[@-~]'
  r'|\x1b[\]PX^_][^\x07\x1b\n]*(?:\x07|\x1b\\)?'
  r'|\x1b[ -/]*[0-~]?',
);
final RegExp _controlCharacter = RegExp(
  r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f]',
);
final RegExp _overwritten = RegExp(r'^[^\n]*\r(?=[^\n])', multiLine: true);

/// [text] as a terminal would leave it on screen, without escape sequences:
/// a line redrawn after a carriage return keeps only its last version.
String plainTerminalText(String text) => text
    .replaceAll(_escapeSequence, '')
    .replaceAll('\r\n', '\n')
    .replaceAll(_overwritten, '')
    .replaceAll('\r', '')
    .replaceAll(_controlCharacter, '');
