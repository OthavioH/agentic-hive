import 'dart:convert';

import 'package:agentic_hive_backend/src/domain/chats/tool_output.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Most characters of one tool call's input stored with a chat.
///
/// Arguments are short next to outputs; this holds a full-page subagent prompt.
const int toolInputMaxChars = 4000;

const JsonEncoder _json = JsonEncoder.withIndent('  ');

/// The input of [call] to store, one `name: value` per argument, keeping the
/// start when it is over [toolInputMaxChars].
///
/// Null when the call already shows it: as its diff, its command, its title or
/// its paths.
({String text, bool truncated})? storedToolInput(
  ChatBlockToolCall call,
  Map<String, Object?> arguments,
) {
  final isMcp = call.mcpTool != null;
  if (call.diffs.isNotEmpty) return null;
  if (!isMcp && call.kind == 'execute' && arguments.containsValue(call.title)) {
    return null;
  }
  final shown = isMcp
      ? const <String>{}
      : {
          for (final text in [call.title, ...call.paths]) _slashes(text),
        };
  final text = [
    for (final MapEntry(:key, :value) in arguments.entries)
      if (value is! String)
        '$key: ${_json.convert(value)}'
      else if (!shown.contains(_slashes(value)))
        '$key: $value',
  ].join('\n');
  if (text.isEmpty) return null;
  if (text.length <= toolInputMaxChars) {
    return (text: plainTerminalText(text), truncated: false);
  }
  final splitsCharacter = text.codeUnitAt(toolInputMaxChars) & 0xFC00 == 0xDC00;
  return (
    text: plainTerminalText(
      text.substring(0, toolInputMaxChars - (splitsCharacter ? 1 : 0)),
    ),
    truncated: true,
  );
}

/// Antigravity writes the same path with either slash.
String _slashes(String text) => text.replaceAll(r'\', '/');
