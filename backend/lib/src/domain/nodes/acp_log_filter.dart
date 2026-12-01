import 'dart:convert';

import 'package:acp_client/acp_client.dart';

/// Chooses which ACP lines of one attempt go into the node log.
final class AcpLogFilter {
  static const Set<String> _droppedUpdates = <String>{
    'available_commands_update',
    'user_message_chunk',
    'usage_update',
  };

  Object? _promptId;

  /// The text to store for [raw], or null when the line must not be stored.
  ///
  /// Outgoing lines are never stored: they hold the prompt and the MCP
  /// environment. Of the responses only the prompt one is kept, because the
  /// others can carry the account tier. `_meta` keys are removed.
  String? filter(AcpRawLine raw) {
    final Object? message;
    try {
      message = jsonDecode(raw.line);
    } on FormatException {
      return null;
    }
    if (message is! Map<String, Object?>) return null;
    final method = message['method'];
    if (raw.direction == AcpLineDirection.outgoing) {
      if (method == 'session/prompt') _promptId = message['id'];
      return null;
    }

    final bool keep;
    if (method == null) {
      keep = _promptId != null && message['id'] == _promptId;
    } else if (method == 'session/update') {
      final params = message['params'];
      final update = params is Map<String, Object?> ? params['update'] : null;
      keep =
          update is! Map<String, Object?> ||
          !_droppedUpdates.contains(update['sessionUpdate']);
    } else {
      // Agent requests have an id; other notifications are not stored.
      keep = message['id'] != null;
    }
    return keep ? jsonEncode(_withoutMeta(message)) : null;
  }

  static Object? _withoutMeta(Object? value) => switch (value) {
    final Map<String, Object?> map => <String, Object?>{
      for (final entry in map.entries)
        if (entry.key != '_meta') entry.key: _withoutMeta(entry.value),
    },
    final List<Object?> list => [for (final item in list) _withoutMeta(item)],
    _ => value,
  };
}
