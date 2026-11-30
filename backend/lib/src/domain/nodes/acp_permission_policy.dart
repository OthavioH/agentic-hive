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
  final names = <String>{
    if (title is String) ...[title, title.split('__').last],
    if (kind is String) kind,
  }.map((name) => name.toLowerCase()).toSet();
  bool listed(List<String> tools) =>
      tools.any((tool) => names.contains(tool.toLowerCase()));

  final allow =
      !listed(deniedTools) &&
      (fullPermissions ||
          // A command's title is the command line, so it proves nothing.
          (kind != 'execute' &&
              (_isHiveTool(title) ||
                  _writesOnlyInto(request.toolCall, resultsDir))) ||
          listed(allowedTools));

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

/// A tool name has no spaces or shell separators; free text that merely
/// mentions a Hive tool does.
final RegExp _toolName = RegExp(r'^[\w.:/-]+$');

bool _isHiveTool(Object? title) =>
    title is String &&
    _toolName.hasMatch(title) &&
    (title.startsWith('mcp__hive__') ||
        title.endsWith('report_result') ||
        title.endsWith('ask_human'));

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
