import 'package:agentic_hive_shared/agentic_hive_shared.dart'
    show plainTerminalText;

export 'package:agentic_hive_shared/agentic_hive_shared.dart'
    show plainTerminalText;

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
