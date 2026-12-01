import 'package:acp_client/acp_client.dart';
import 'package:path/path.dart' as p;

/// Answers a `session/request_permission` request of a headless attempt
/// (ADR 0034). A denied tool is always rejected; with [fullPermissions] off,
/// only Hive tools, writes into [resultsDir] and [allowedTools] are allowed.
///
/// `allow_always` is chosen only with [fullPermissions] on and no
/// `allow_once` option.
// shortcut: tool identification unverified
// (docs/research/acp-harness-findings.md), revisit after the #339 capture.
// shortcut: everything else is rejected, #347 replaces that with a pause.
Map<String, Object?> answerPermission(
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
  final allow =
      !listed(deniedTools, [title, kind, segment]) &&
      (fullPermissions ||
          (!isCommand &&
              (_isHiveTool(title) ||
                  _writesOnlyInto(request.toolCall, resultsDir))) ||
          listed(allowedTools, [
            title,
            kind,
            if (!isCommand && isToolName) segment,
          ]));

  final wanted = allow
      ? <String>['allow_once', if (fullPermissions) 'allow_always']
      : const <String>['reject_once', 'reject_always'];
  for (final optionKind in wanted) {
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
