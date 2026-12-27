import 'package:acp_client/src/acp_types.dart';

/// What harness adapters report about a tool call beyond the fields
/// [AcpToolCallUpdate] types, read from the shapes measured in
/// `docs/research/acp-harness-findings.md`.
///
/// Every field is optional: null when the update does not carry it or it
/// cannot be read.
extension AcpToolCallFields on AcpToolCallUpdate {
  /// The harness's own name of the tool, such as `Bash` or `read_file`.
  String? get toolName => switch (raw) {
    {'name': final String name} => name,
    {'_meta': {'claudeCode': {'toolName': final String name}}} => name,
    _ => null,
  };

  /// The MCP server and tool being called, when this is an MCP call.
  ({String server, String tool})? get mcpTool {
    if (raw case {
      '_meta': {'is_mcp_tool_call': true},
      'rawInput': {'server': final String server, 'tool': final String tool},
    }) {
      return (server: server, tool: tool);
    }
    if (raw case {
      'name': 'call_mcp_tool',
      'rawInput': {
        'ServerName': final String server,
        'ToolName': final String tool,
      },
    }) {
      return (server: server, tool: tool);
    }
    final match = _claudeMcpName.firstMatch(toolName ?? '');
    return match == null ? null : (server: match[1]!, tool: match[2]!);
  }

  /// The arguments of the call, without the server and tool names that some
  /// harnesses wrap MCP arguments in. Null when empty: Claude Code sends `{}`
  /// first and fills it later.
  Map<String, Object?>? get toolArguments {
    final arguments = switch (raw) {
      {
        '_meta': {'is_mcp_tool_call': true},
        'rawInput': final Map<String, Object?> call,
      } =>
        call['arguments'],
      {'name': 'call_mcp_tool', 'rawInput': final Map<String, Object?> call} =>
        call['Arguments'],
      _ => raw['rawInput'],
    };
    return arguments is Map<String, Object?> && arguments.isNotEmpty
        ? arguments
        : null;
  }

  /// The `toolCallId` of the subagent call that made this one.
  String? get parentToolCallId => switch (raw) {
    {'_meta': {'claudeCode': {'parentToolUseId': final String id}}} => id,
    _ => null,
  };

  /// The exit code of a finished command.
  int? get exitCode => switch (raw) {
    {'_meta': {'terminal_exit': {'exit_code': final int code}}} => code,
    {'rawOutput': {'exit_code': final int code}} => code,
    // Claude Code only writes it at the start of a failed command's text.
    {'status': 'failed', 'rawOutput': final String text} => int.tryParse(
      _claudeExitCode.firstMatch(text)?[1] ?? '',
    ),
    _ => null,
  };

  /// A piece of live command output to add to what came before.
  String? get terminalOutputDelta => switch (raw) {
    {'_meta': {'terminal_output_delta': {'data': final String data}}} => data,
    _ => null,
  };

  /// The whole command output, which replaces what came before.
  String? get terminalOutput => switch (raw) {
    {'_meta': {'terminal_output': {'data': final String data}}} => data,
    _ => null,
  };

  /// The result as text, with a `[mime type]` mark where an image or other
  /// media was.
  String? get resultText =>
      _rawOutputText(raw['rawOutput']) ?? _blocksText(raw['content']);
}

final RegExp _claudeMcpName = RegExp(
  '^mcp__(.+?)__(.+)'
  r'$',
);
final RegExp _claudeExitCode = RegExp(r'^Exit code (\d+)(?:\n|$)');
final RegExp _fence = RegExp(r'^(`{3,})[^\n`]*\n([\s\S]*?)\n?\1$');

String? _rawOutputText(Object? output) => switch (output) {
  final String text => text,
  final List<Object?> blocks => _blocksText(blocks),
  {'output': final String text} => text,
  {'error': {'message': final String message}} => message,
  {'result': {'content': final List<Object?> blocks}} => _blocksText(blocks),
  _ => null,
};

/// The text of a list of content blocks, bare or wrapped as ACP tool call
/// content. Null when it has none to show.
String? _blocksText(Object? blocks) {
  if (blocks is! List<Object?>) return null;
  final parts = [
    for (final block in blocks)
      ?switch (block) {
        {'type': 'content', 'content': final Object? inner} => _unfenced(
          _blockText(inner),
        ),
        _ => _blockText(block),
      },
  ];
  return parts.isEmpty ? null : parts.join('\n');
}

/// Claude Code wraps a tool's text in a Markdown fence.
String? _unfenced(String? text) =>
    text == null ? null : _fence.firstMatch(text.trimRight())?[2] ?? text;

String? _blockText(Object? block) => switch (block) {
  {'type': 'text', 'text': final String text} => text,
  {'type': 'image' || 'audio', 'mimeType': final String mime} => '[$mime]',
  {'type': 'image', 'source': {'media_type': final String mime}} => '[$mime]',
  {'type': final String type && ('image' || 'audio')} => '[$type]',
  {'type': 'resource_link', 'uri': final String uri} => uri,
  {'type': 'resource', 'resource': {'text': final String text}} => text,
  {'type': 'resource', 'resource': {'uri': final String uri}} => uri,
  _ => null,
};
