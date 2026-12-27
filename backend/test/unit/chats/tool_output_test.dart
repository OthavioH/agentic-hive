import 'package:agentic_hive_backend/src/domain/chats/tool_output.dart';
import 'package:test/test.dart';

void main() {
  group('plainTerminalText', () {
    test('removes colors, cursor moves, titles and control characters', () {
      expect(
        plainTerminalText(
          '\x1b[?25l\x1b[2J\x1b[m\x1b[H\x1b[31mred\x1b[0m\r\n'
          '\x1b]0;C:\\ps.exe\x07\x1b]8;;x\x1b\\link\x1b(B\x07\ttab\x00\x1b[',
        ),
        'red\nlink\ttab',
      );
    });

    test('keeps the last version of a redrawn line', () {
      expect(plainTerminalText('10%\r50%\r100%\r\ndone\r'), '100%\ndone');
    });

    test('an unterminated title does not swallow the next lines', () {
      expect(plainTerminalText('\x1b]0;title\nkept'), '\nkept');
    });
  });

  group('ToolOutput', () {
    test('keeps output at the limit whole', () {
      final text = 'x' * toolOutputMaxChars;
      final stored = (ToolOutput()..append(text)).stored();
      expect(stored, (text: text, truncated: false));
    });

    test('one endless line keeps its end without splitting a character', () {
      final stored = (ToolOutput()..append('${'😀' * toolOutputMaxChars}x'))
          .stored();
      expect(stored.truncated, isTrue);
      expect(stored.text.length, toolOutputMaxChars - 1);
      expect(stored.text.runes.first, '😀'.runes.single);
    });

    test('bounds a command that never stops printing', () {
      final output = ToolOutput();
      for (var i = 0; i < 100000; i++) {
        output.append('line $i\n');
      }
      final stored = output.stored();
      expect(stored.truncated, isTrue);
      expect(stored.text, startsWith('line '));
      expect(stored.text, endsWith('line 99999\n'));
    });

    test('a replacement clears an earlier cut', () {
      final output = ToolOutput()
        ..append('y' * toolOutputMaxChars * 9)
        ..replace('short');
      expect(output.stored(), (text: 'short', truncated: false));
    });
  });
}
