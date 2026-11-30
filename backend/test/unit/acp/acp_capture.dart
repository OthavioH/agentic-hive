import 'dart:convert';

import 'package:acp_client/acp_client.dart';
import 'package:path/path.dart' as p;

/// Harnesses that have a committed ACP fixture under `test/fixtures/acp/`.
const acpFixtureHarnesses = {'antigravity', 'claude_code', 'codex'};

/// Path of the committed fixture for [harness], relative to `backend/`.
String acpFixturePath(String harness) =>
    p.join('test', 'fixtures', 'acp', '$harness.jsonl');

/// Encodes one wire line as a fixture line: `{"direction":..,"message":..}`.
String encodeAcpCaptureLine(AcpRawLine raw) => jsonEncode({
  'direction': raw.direction.name,
  'message': jsonDecode(raw.line),
});

/// Applies the capture filters to one fixture line.
///
/// Returns null when the line must be dropped: a malformed line, or a
/// `session/update` that carries command lists or an echoed prompt. Otherwise
/// returns the line with the prompt text, `_meta` keys and MCP env values
/// removed and [replacements] applied to every string.
String? sanitizeAcpCaptureLine(
  String fixtureLine, {
  required Map<String, String> replacements,
}) {
  final Object? entry;
  try {
    entry = jsonDecode(fixtureLine);
  } on FormatException {
    return null;
  }
  final direction = _asMap(entry)?['direction'];
  final message = _asMap(_asMap(entry)?['message']);
  if (message == null || (direction != 'incoming' && direction != 'outgoing')) {
    return null;
  }

  final method = message['method'];
  final params = _asMap(message['params']);
  if (method == 'session/update') {
    final kind = _asMap(params?['update'])?['sessionUpdate'];
    if (kind == 'available_commands_update' || kind == 'user_message_chunk') {
      return null;
    }
  }
  if (method == 'session/prompt' && direction == 'outgoing') {
    for (final item in _asList(params?['prompt'])) {
      final block = _asMap(item);
      if (block != null && block.containsKey('text')) {
        block['text'] = '<prompt>';
      }
    }
  }
  if (method == 'session/new') {
    for (final server in _asList(params?['mcpServers'])) {
      for (final variable in _asList(_asMap(server)?['env'])) {
        final pair = _asMap(variable);
        if (pair != null && pair.containsKey('value')) {
          pair['value'] = '<redacted>';
        }
      }
    }
  }

  final clean = _clean(message, replacements);
  return jsonEncode({'direction': direction, 'message': clean});
}

Map<String, Object?>? _asMap(Object? value) =>
    value is Map<String, Object?> ? value : null;

List<Object?> _asList(Object? value) =>
    value is List<Object?> ? value : const [];

/// Copies [value] without `_meta` keys and with [replacements] applied to
/// every string. Longer keys go first so a full path wins over its prefix.
Object? _clean(Object? value, Map<String, String> replacements) {
  if (value is Map<String, Object?>) {
    return {
      for (final entry in value.entries)
        if (entry.key != '_meta') entry.key: _clean(entry.value, replacements),
    };
  }
  if (value is List<Object?>) {
    return [for (final item in value) _clean(item, replacements)];
  }
  if (value is String) {
    var text = value;
    final keys = replacements.keys.where((key) => key.isNotEmpty).toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final key in keys) {
      text = text.replaceAll(key, replacements[key]!);
    }
    return text;
  }
  return value;
}
