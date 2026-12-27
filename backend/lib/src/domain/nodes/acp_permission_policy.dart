import 'dart:convert';

import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;

/// Answers a `session/request_permission` request of a headless attempt
/// (ADR 0034). A denied tool is always rejected. With [fullPermissions] off,
/// Hive tools, writes into [resultsDir] and [allowedTools] are allowed, and
/// `null` means a human must decide.
///
/// `allow_always` is chosen only with [fullPermissions] on and no
/// `allow_once` option.
// shortcut: tool identification unverified
// (docs/research/acp-harness-findings.md), revisit after the #339 capture.
Map<String, Object?>? answerPermission(
  AcpPermissionRequest request, {
  required bool fullPermissions,
  required List<String> allowedTools,
  required List<String> deniedTools,
  String? resultsDir,
}) {
  final title = request.toolCall['title'];
  final kind = request.toolCall['kind'];
  final segment = title is String ? title.split('__').last : null;
  bool listed(List<String> tools, List<Object?> names) => tools.any(
    (tool) => names.whereType<String>().any(
      (name) => name.toLowerCase() == tool.toLowerCase(),
    ),
  );
  // A command's title is the command line, so it proves nothing.
  final isCommand = kind == 'execute';
  final isToolName = title is String && _toolName.hasMatch(title);

  // Denying matches the last segment of any title; allowing needs a tool name.
  if (listed(deniedTools, [title, kind, segment])) {
    return rejectPermission(request);
  }
  final allow =
      fullPermissions ||
      _isHiveCall(request.toolCall) ||
      (!isCommand &&
          (_isHiveTool(title) ||
              _writesOnlyInto(request.toolCall, resultsDir))) ||
      listed(allowedTools, [
        title,
        kind,
        if (!isCommand && isToolName) segment,
      ]);
  if (!allow) return null;
  return _select(request, ['allow_once', if (fullPermissions) 'allow_always']);
}

/// The reply that refuses [request]: `reject_once`, else `reject_always`,
/// else `cancelled`.
Map<String, Object?> rejectPermission(AcpPermissionRequest request) =>
    _select(request, const <String>['reject_once', 'reject_always']);

/// What a permission request pause shows for [request] (ADR 0034).
PermissionRequest toPermissionRequest(
  AcpPermissionRequest request, {
  required HarnessId harness,
}) {
  final toolCall = request.toolCall;
  String? text(String key) {
    final value = toolCall[key];
    return value is String && value.trim().isNotEmpty ? value : null;
  }

  final details = <String, Object?>{
    for (final key in const <String>['rawInput', 'content', 'locations'])
      if (toolCall[key] != null) key: toolCall[key],
  };
  return PermissionRequest(
    harness: harness,
    toolTitle: text('title') ?? text('kind') ?? 'Unknown tool',
    toolKind: text('kind') ?? 'other',
    details: details.isEmpty
        ? null
        : const JsonEncoder.withIndent('  ').convert(details),
    options: <PermissionOption>[
      for (final option in request.options)
        PermissionOption(
          id: option.optionId,
          label: option.name,
          kind: option.kind,
        ),
    ],
  );
}

Map<String, Object?> _select(AcpPermissionRequest request, List<String> kinds) {
  for (final optionKind in kinds) {
    for (final option in request.options) {
      if (option.kind == optionKind) {
        return AcpPermissionRequest.selected(option.optionId);
      }
    }
  }
  return AcpPermissionRequest.cancelled();
}

/// A tool name has no spaces or shell separators; free text does.
final RegExp _toolName = RegExp(r'^[\w.:/-]+$');

/// The whole title, so another server's or a file's `ask_human` does not pass.
final RegExp _hiveTool = RegExp(
  r'^(mcp__hive__\w+|(hive[./:])?(report_result|ask_human))$',
);

/// Name of the hive MCP server in an Antigravity session (ADR 0049).
const String antigravityHiveServer = 'hive_session';

/// Whether the harness itself names a hive tool, whatever the title says.
bool _isHiveCall(Map<String, Object?> toolCall) => switch (toolCall) {
  {'name': final String name} when name.startsWith('mcp__hive__') => true,
  {
    'name': 'call_mcp_tool',
    'rawInput': {'ServerName': antigravityHiveServer},
  } =>
    true,
  _ => false,
};

bool _isHiveTool(Object? title) => title is String && _hiveTool.hasMatch(title);

bool _writesOnlyInto(Map<String, Object?> toolCall, String? folder) {
  final locations = toolCall['locations'];
  if (folder == null || locations is! List<Object?> || locations.isEmpty) {
    return false;
  }
  return locations.every((location) {
    final path = location is Map<String, Object?> ? location['path'] : null;
    return path is String &&
        p.isAbsolute(path) &&
        (p.equals(folder, path) || p.isWithin(folder, path));
  });
}
