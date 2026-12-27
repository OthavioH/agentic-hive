/// CSI, 8-bit CSI, OSC (7-bit and 8-bit) and other string sequences, then
/// two-character escapes.
final RegExp _escapeSequence = RegExp(
  r'\x1b\[[0-?]*[ -/]*[@-~]'
  r'|\x9b[0-?]*[ -/]*[@-~]'
  r'|\x1b[\]PX^_][^\x07\x1b\x9c\n]*(?:\x07|\x1b\\|\x9c)?'
  r'|\x9d[^\x07\x1b\x9c\n]*(?:\x07|\x1b\\|\x9c)?'
  r'|\x1b[ -/]*[0-~]?',
);
final RegExp _controlCharacter = RegExp(
  r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f]',
);
final RegExp _overwritten = RegExp(r'^[^\n]*\r(?=[^\n])', multiLine: true);

/// Returns [text] as a terminal would leave it on screen, without escape
/// sequences or control characters.
///
/// A line redrawn after a carriage return keeps only its last version.
String plainTerminalText(String text) => text
    .replaceAll(_escapeSequence, '')
    .replaceAll('\r\n', '\n')
    .replaceAll(_overwritten, '')
    .replaceAll('\r', '')
    .replaceAll(_controlCharacter, '');
