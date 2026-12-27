import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

void main() {
  group('plainTerminalText', () {
    test('removes colors, cursor moves, titles and control characters', () {
      expect(
        plainTerminalText(
          '\x1b[?25l\x1b[2J\x1b[m\x1b[H\x1b[31mred\x1b[0m\r\n'
          '\x1b[38;5;196m256\x1b[38;2;255;0;0mrgb\x1b[0m\r\n'
          '\x1b]0;C:\\ps.exe\x07\x1b]8;;x\x1b\\link\x1b(B\x07\ttab\x00\x1b[',
        ),
        'red\n256rgb\nlink\ttab',
      );
    });

    test('removes 8-bit C1 CSI and OSC sequences', () {
      expect(
        plainTerminalText(
          '\x9b31mfailed\x9b0m\n'
          '\x9d0;window title\x9c\x1b]0;7bit title\x9cplain',
        ),
        'failed\nplain',
      );
    });

    test('keeps the last version of a redrawn line', () {
      expect(plainTerminalText('10%\r50%\r100%\r\ndone\r'), '100%\ndone');
    });

    test('an unterminated title does not swallow the next lines', () {
      expect(plainTerminalText('\x1b]0;title\nkept'), '\nkept');
    });
  });
}
