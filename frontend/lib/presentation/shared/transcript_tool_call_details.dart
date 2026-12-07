import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';

const List<String> _pathKeys = <String>[
  'file_path',
  'path',
  'notebook_path',
  'filePath',
];

/// Formats an old/new text pair into line-prefixed `-` / `+` diff text.
String formatChatDiff(String? oldText, String newText) {
  final buffer = StringBuffer();
  if (oldText != null) {
    for (final line in oldText.split('\n')) {
      buffer.writeln('- $line');
    }
  }
  final newLines = newText.split('\n');
  for (var i = 0; i < newLines.length; i++) {
    buffer.write('+ ${newLines[i]}');
    if (i < newLines.length - 1) {
      buffer.writeln();
    }
  }
  return buffer.toString().trimRight();
}

/// Extracts file paths and Edit-style diffs from a tool call's [input] map.
({List<String> paths, List<HiveTranscriptDiff> diffs}) toolCallDetailsFromInput(
  JsonMap input,
) {
  final paths = <String>[];
  for (final key in _pathKeys) {
    final value = input[key];
    if (value is String && value.isNotEmpty && !paths.contains(value)) {
      paths.add(value);
    }
  }

  final diffs = <HiveTranscriptDiff>[];
  final oldString = input['old_string'];
  final newString = input['new_string'];
  if (oldString is String && newString is String) {
    diffs.add(
      HiveTranscriptDiff(
        path: paths.isNotEmpty ? paths.first : '',
        diff: formatChatDiff(oldString, newString),
      ),
    );
  }

  return (paths: paths, diffs: diffs);
}
