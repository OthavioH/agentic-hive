import 'package:agentic_hive_frontend/presentation/shared/transcript_tool_call_details.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('formatChatDiff', () {
    test('prefixes old lines with - and new lines with +', () {
      expect(
        formatChatDiff('line1\nline2', 'line1\nline2b'),
        '- line1\n- line2\n+ line1\n+ line2b',
      );
    });

    test('handles null oldText by emitting only + lines', () {
      expect(formatChatDiff(null, 'a\nb'), '+ a\n+ b');
    });
  });

  group('toolCallDetailsFromInput', () {
    test('returns empty paths and diffs for empty input', () {
      final details = toolCallDetailsFromInput(const <String, Object?>{});
      expect(details.paths, isEmpty);
      expect(details.diffs, isEmpty);
    });

    test('extracts paths from supported keys and ignores non-strings', () {
      final details = toolCallDetailsFromInput(<String, Object?>{
        'file_path': '/a/b.dart',
        'path': '/c/d.dart',
        'notebook_path': 123,
        'filePath': '/e/f.dart',
      });

      expect(details.paths, <String>['/a/b.dart', '/c/d.dart', '/e/f.dart']);
      expect(details.diffs, isEmpty);
    });

    test('extracts Edit diff when old_string and new_string are strings', () {
      final details = toolCallDetailsFromInput(<String, Object?>{
        'file_path': 'lib/main.dart',
        'old_string': 'old()',
        'new_string': 'new()',
      });

      expect(details.paths, <String>['lib/main.dart']);
      expect(details.diffs, hasLength(1));
      expect(details.diffs.single.path, 'lib/main.dart');
      expect(details.diffs.single.diff, '- old()\n+ new()');
    });
  });
}
