/// ACP message types the client uses. Parsing is tolerant: fields that are
/// missing or of the wrong type make a `fromJson` return null, and an update
/// that cannot be read becomes [AcpUnknownUpdate].
library;

/// Result of `initialize`.
final class AcpInitializeResult {
  /// Creates a parsed `initialize` result.
  const new({
    required this.protocolVersion,
    required this.agentCapabilities,
    required this.raw,
  });

  /// Parses an `initialize` result. Returns null when `protocolVersion` is
  /// missing.
  static AcpInitializeResult? fromJson(Map<String, Object?> json) {
    final version = json['protocolVersion'];
    if (version is! num) return null;
    final capabilities = json['agentCapabilities'];
    return AcpInitializeResult(
      protocolVersion: version.toInt(),
      agentCapabilities: capabilities is Map<String, Object?>
          ? capabilities
          : const {},
      raw: json,
    );
  }

  /// The protocol version the agent speaks.
  final int protocolVersion;

  /// The agent's advertised capabilities, as sent.
  final Map<String, Object?> agentCapabilities;

  /// The whole result object, as sent.
  final Map<String, Object?> raw;
}

/// A stdio MCP server passed to `session/new`.
final class AcpStdioMcpServer {
  /// Creates a stdio MCP server entry.
  const new({
    required this.name,
    required this.command,
    this.args = const [],
    this.env = const {},
  });

  /// Name the agent shows for the server.
  final String name;

  /// Executable to launch.
  final String command;

  /// Arguments for [command].
  final List<String> args;

  /// Environment variables for the server process.
  final Map<String, String> env;

  /// The wire form: `env` becomes a list of `{name, value}`.
  Map<String, Object?> toJson() => {
    'name': name,
    'command': command,
    'args': args,
    'env': [
      for (final entry in env.entries)
        {'name': entry.key, 'value': entry.value},
    ],
  };
}

/// One allowed value of a [AcpConfigOption].
final class AcpConfigValue {
  /// Creates a value.
  const new({required this.value, required this.name});

  /// The id sent back with `session/set_config_option`.
  final String value;

  /// The label the agent shows.
  final String name;
}

/// A session setting the agent offers (model, mode, reasoning level...).
///
/// Grouped options from the agent are flattened into [values].
final class AcpConfigOption {
  /// Creates a config option.
  const new({
    required this.id,
    required this.name,
    required this.values,
    required this.raw,
    this.category,
    this.currentValue,
  });

  /// The categories this client recognises. Others parse as null.
  static const Set<String> knownCategories = {
    'mode',
    'model',
    'thought_level',
    '_custom',
  };

  /// Parses the `configOptions` list. Returns `[]` for null or a non-list,
  /// and skips malformed entries.
  static List<AcpConfigOption> listFromJson(Object? json) {
    if (json is! List<Object?>) return const [];
    return [for (final item in json) ?_optionFromJson(item)];
  }

  static AcpConfigOption? _optionFromJson(Object? item) {
    if (item is! Map<String, Object?>) return null;
    final id = item['id'];
    final name = item['name'];
    if (id is! String || name is! String) return null;
    final category = item['category'];
    final currentValue = item['currentValue'];
    return AcpConfigOption(
      id: id,
      name: name,
      category: category is String && knownCategories.contains(category)
          ? category
          : null,
      currentValue: currentValue is String ? currentValue : null,
      values: _valuesFromJson(item['options']),
      raw: item,
    );
  }

  static List<AcpConfigValue> _valuesFromJson(Object? options) {
    if (options is! List<Object?>) return const [];
    final values = <AcpConfigValue>[];
    for (final item in options) {
      if (item is! Map<String, Object?>) continue;
      if (item['options'] is List<Object?>) {
        // A group: its values are the options inside it.
        values.addAll(_valuesFromJson(item['options']));
        continue;
      }
      final value = item['value'];
      if (value is! String) continue;
      final name = item['name'];
      values.add(
        AcpConfigValue(value: value, name: name is String ? name : value),
      );
    }
    return values;
  }

  /// The config id, sent back with `session/set_config_option`.
  final String id;

  /// The label the agent shows.
  final String name;

  /// The category, or null when missing or not one this client knows.
  final String? category;

  /// The value the agent currently uses.
  final String? currentValue;

  /// The allowed values, groups flattened.
  final List<AcpConfigValue> values;

  /// The option object, as sent.
  final Map<String, Object?> raw;
}

/// Result of `session/new`.
final class AcpNewSessionResult {
  /// Creates a parsed `session/new` result.
  const new({
    required this.sessionId,
    required this.configOptions,
    required this.raw,
  });

  /// Parses a `session/new` result. Returns null when `sessionId` is missing.
  static AcpNewSessionResult? fromJson(Map<String, Object?> json) {
    final sessionId = json['sessionId'];
    if (sessionId is! String) return null;
    return AcpNewSessionResult(
      sessionId: sessionId,
      configOptions: AcpConfigOption.listFromJson(json['configOptions']),
      raw: json,
    );
  }

  /// The id to use in later calls.
  final String sessionId;

  /// The config options the agent offers, groups flattened.
  final List<AcpConfigOption> configOptions;

  /// The whole result object, as sent.
  final Map<String, Object?> raw;
}

/// Token counts from a `session/prompt` result.
final class AcpTokenUsage {
  /// Creates token counts.
  const new({
    required this.totalTokens,
    required this.inputTokens,
    required this.outputTokens,
    this.thoughtTokens,
    this.cachedReadTokens,
    this.cachedWriteTokens,
  });

  /// Parses a usage object. Returns null when a required count is missing.
  static AcpTokenUsage? fromJson(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final total = _int(json['totalTokens']);
    final input = _int(json['inputTokens']);
    final output = _int(json['outputTokens']);
    if (total == null || input == null || output == null) return null;
    return AcpTokenUsage(
      totalTokens: total,
      inputTokens: input,
      outputTokens: output,
      thoughtTokens: _int(json['thoughtTokens']),
      cachedReadTokens: _int(json['cachedReadTokens']),
      cachedWriteTokens: _int(json['cachedWriteTokens']),
    );
  }

  /// Total tokens in the turn.
  final int totalTokens;

  /// Input tokens in the turn.
  final int inputTokens;

  /// Output tokens in the turn.
  final int outputTokens;

  /// Reasoning tokens, when the agent reports them.
  final int? thoughtTokens;

  /// Cache-read tokens, when the agent reports them.
  final int? cachedReadTokens;

  /// Cache-write tokens, when the agent reports them.
  final int? cachedWriteTokens;
}

/// Result of `session/prompt`.
final class AcpPromptResult {
  /// Creates a parsed `session/prompt` result.
  const new({required this.stopReason, required this.raw, this.usage});

  /// Parses a `session/prompt` result. Returns null when `stopReason` is
  /// missing. A missing or malformed `usage` gives a null [usage].
  static AcpPromptResult? fromJson(Map<String, Object?> json) {
    final stopReason = json['stopReason'];
    if (stopReason is! String) return null;
    return AcpPromptResult(
      stopReason: stopReason,
      usage: AcpTokenUsage.fromJson(json['usage']),
      raw: json,
    );
  }

  /// Why the turn ended, for example `end_turn` or `cancelled`.
  final String stopReason;

  /// Token counts, when the agent reports them.
  final AcpTokenUsage? usage;

  /// The whole result object, as sent.
  final Map<String, Object?> raw;
}

/// A `session/update` notification from the agent, typed by its kind.
sealed class AcpSessionUpdate {
  const new _({required this.sessionId, required this.raw});

  /// Reads a `session/update` notification's params. Never throws: an update
  /// that cannot be read becomes [AcpUnknownUpdate].
  static AcpSessionUpdate fromParams(Map<String, Object?> params) {
    final sessionId = params['sessionId'];
    final id = sessionId is String ? sessionId : '';
    final update = params['update'];
    if (update is! Map<String, Object?>) {
      return AcpUnknownUpdate._(sessionId: id, raw: params, kind: null);
    }
    final kindValue = update['sessionUpdate'];
    final kind = kindValue is String ? kindValue : null;
    try {
      final parsed = switch (kind) {
        'agent_message_chunk' => AcpMessageChunk._(
          sessionId: id,
          raw: update,
          text: _chunkText(update),
        ),
        'agent_thought_chunk' => AcpThoughtChunk._(
          sessionId: id,
          raw: update,
          text: _chunkText(update),
        ),
        'tool_call' => _toolCall(id, update, isInitial: true),
        'tool_call_update' => _toolCall(id, update, isInitial: false),
        'plan' => AcpPlanUpdate._(
          sessionId: id,
          raw: update,
          entries: _planEntries(update['entries']),
        ),
        'usage_update' => AcpUsageUpdate._(
          sessionId: id,
          raw: update,
          used: _requireInt(update, 'used'),
          size: _requireInt(update, 'size'),
        ),
        'available_commands_update' => AcpAvailableCommandsUpdate._(
          sessionId: id,
          raw: update,
          commands: _commands(update['availableCommands']),
        ),
        _ => null,
      };
      if (parsed != null) return parsed;
    } on FormatException {
      // A known kind with fields this client cannot read falls through.
    }
    return AcpUnknownUpdate._(sessionId: id, raw: update, kind: kind);
  }

  /// The session the update belongs to.
  final String sessionId;

  /// The update object, as sent.
  final Map<String, Object?> raw;

  static String _chunkText(Map<String, Object?> update) {
    final content = update['content'];
    if (content is Map<String, Object?> && content['type'] == 'text') {
      final text = content['text'];
      if (text is String) return text;
    }
    return '';
  }

  static AcpToolCallUpdate _toolCall(
    String sessionId,
    Map<String, Object?> update, {
    required bool isInitial,
  }) => AcpToolCallUpdate._(
    sessionId: sessionId,
    raw: update,
    isInitial: isInitial,
    toolCallId: _requireString(update, 'toolCallId'),
    title: _optionalString(update, 'title'),
    kind: _optionalString(update, 'kind'),
    status: _optionalString(update, 'status'),
  );

  static List<AcpPlanEntry> _planEntries(Object? entries) {
    if (entries is! List<Object?>) throw const FormatException('entries');
    return [for (final entry in entries) _planEntry(_asMap(entry))];
  }

  static AcpPlanEntry _planEntry(Map<String, Object?> entry) => AcpPlanEntry(
    content: _requireString(entry, 'content'),
    priority: _optionalString(entry, 'priority'),
    status: _optionalString(entry, 'status'),
  );

  static List<AcpAvailableCommand> _commands(Object? commands) {
    if (commands is! List<Object?>) throw const FormatException('commands');
    return [for (final command in commands) _command(_asMap(command))];
  }

  static AcpAvailableCommand _command(Map<String, Object?> command) =>
      AcpAvailableCommand(
        name: _requireString(command, 'name'),
        description: _optionalString(command, 'description') ?? '',
      );
}

/// `agent_message_chunk`: a piece of the agent's reply. [text] is empty when
/// the content is not text.
final class AcpMessageChunk extends AcpSessionUpdate {
  const new _({
    required super.sessionId,
    required super.raw,
    required this.text,
  }) : super._();

  /// The text of this chunk.
  final String text;
}

/// `agent_thought_chunk`: a piece of the agent's reasoning. [text] is empty
/// when the content is not text.
final class AcpThoughtChunk extends AcpSessionUpdate {
  const new _({
    required super.sessionId,
    required super.raw,
    required this.text,
  }) : super._();

  /// The text of this chunk.
  final String text;
}

/// `tool_call` (the first report) or `tool_call_update` (a later one).
final class AcpToolCallUpdate extends AcpSessionUpdate {
  const new _({
    required super.sessionId,
    required super.raw,
    required this.isInitial,
    required this.toolCallId,
    this.title,
    this.kind,
    this.status,
  }) : super._();

  /// True for `tool_call`, false for `tool_call_update`.
  final bool isInitial;

  /// Id that ties the updates of one tool call together.
  final String toolCallId;

  /// Human-readable title, when sent.
  final String? title;

  /// Tool category, when sent.
  final String? kind;

  /// Tool status, when sent.
  final String? status;
}

/// `plan`: the agent's current plan, replaced as a whole.
final class AcpPlanUpdate extends AcpSessionUpdate {
  const new _({
    required super.sessionId,
    required super.raw,
    required this.entries,
  }) : super._();

  /// The plan steps.
  final List<AcpPlanEntry> entries;
}

/// One step of an [AcpPlanUpdate].
final class AcpPlanEntry {
  /// Creates a plan step.
  const new({required this.content, this.priority, this.status});

  /// What the step does.
  final String content;

  /// Priority, when sent.
  final String? priority;

  /// Status, when sent.
  final String? status;
}

/// `usage_update`: how full the context window is. It is not a token total.
final class AcpUsageUpdate extends AcpSessionUpdate {
  const new _({
    required super.sessionId,
    required super.raw,
    required this.used,
    required this.size,
  }) : super._();

  /// Context tokens in use.
  final int used;

  /// Context window size in tokens.
  final int size;
}

/// `available_commands_update`: the slash commands the agent offers.
final class AcpAvailableCommandsUpdate extends AcpSessionUpdate {
  const new _({
    required super.sessionId,
    required super.raw,
    required this.commands,
  }) : super._();

  /// The commands on offer.
  final List<AcpAvailableCommand> commands;
}

/// One slash command offered by the agent.
final class AcpAvailableCommand {
  /// Creates a command.
  const new({required this.name, required this.description});

  /// Command name, without the slash.
  final String name;

  /// What the command does. Empty when the agent sends none.
  final String description;
}

/// Any update this client does not type, including a known kind whose fields
/// could not be read.
final class AcpUnknownUpdate extends AcpSessionUpdate {
  const new _({
    required super.sessionId,
    required super.raw,
    required this.kind,
  }) : super._();

  /// The `sessionUpdate` value, or null when there is none.
  final String? kind;
}

/// A request from the agent to the client. Every one gets exactly one answer.
sealed class AcpAgentRequest {
  const new _({required this.method, required this.params});

  /// Reads an agent request. A malformed permission or question becomes
  /// [AcpOtherRequest], so the handler can still answer it.
  static AcpAgentRequest fromJsonRpc(
    String method,
    Map<String, Object?> params,
  ) {
    try {
      switch (method) {
        case 'session/request_permission':
          return _permission(method, params);
        case 'elicitation/create':
          return AcpQuestionRequest._(
            method: method,
            params: params,
            sessionId: _optionalString(params, 'sessionId'),
            message: _requireString(params, 'message'),
          );
      }
    } on FormatException {
      // Fall through to the generic request below.
    }
    return AcpOtherRequest._(method: method, params: params);
  }

  static AcpPermissionRequest _permission(
    String method,
    Map<String, Object?> params,
  ) {
    final toolCall = params['toolCall'];
    final options = params['options'];
    if (toolCall is! Map<String, Object?> || options is! List<Object?>) {
      throw const FormatException('permission');
    }
    return AcpPermissionRequest._(
      method: method,
      params: params,
      sessionId: _requireString(params, 'sessionId'),
      toolCall: toolCall,
      toolTitle: _optionalString(toolCall, 'title'),
      options: [
        for (final option in options) _permissionOption(_asMap(option)),
      ],
    );
  }

  static AcpPermissionOption _permissionOption(Map<String, Object?> option) =>
      AcpPermissionOption(
        optionId: _requireString(option, 'optionId'),
        name: _requireString(option, 'name'),
        kind: _requireString(option, 'kind'),
      );

  /// The JSON-RPC method name.
  final String method;

  /// The request params, as sent.
  final Map<String, Object?> params;
}

/// `session/request_permission`: the agent asks to run a tool.
final class AcpPermissionRequest extends AcpAgentRequest {
  const new _({
    required super.method,
    required super.params,
    required this.sessionId,
    required this.toolCall,
    required this.options,
    this.toolTitle,
  }) : super._();

  /// Answer that picks the option with [optionId].
  static Map<String, Object?> selected(String optionId) => {
    'outcome': {'outcome': 'selected', 'optionId': optionId},
  };

  /// Answer that cancels the permission prompt.
  static Map<String, Object?> cancelled() => {
    'outcome': {'outcome': 'cancelled'},
  };

  /// The session the request belongs to.
  final String sessionId;

  /// The tool call the agent wants to run, as sent.
  final Map<String, Object?> toolCall;

  /// The tool call's title, when sent.
  final String? toolTitle;

  /// The choices the user has.
  final List<AcpPermissionOption> options;
}

/// One choice in a permission request.
final class AcpPermissionOption {
  /// Creates a choice.
  const new({required this.optionId, required this.name, required this.kind});

  /// Id to send back with [AcpPermissionRequest.selected].
  final String optionId;

  /// Label the user sees.
  final String name;

  /// `allow_once`, `allow_always`, `reject_once` or `reject_always`.
  final String kind;
}

/// `elicitation/create`: the agent asks the user a question.
final class AcpQuestionRequest extends AcpAgentRequest {
  const new _({
    required super.method,
    required super.params,
    required this.message,
    this.sessionId,
  }) : super._();

  /// Answer that declines the question.
  static Map<String, Object?> declined() => {'action': 'decline'};

  /// The session the question belongs to, when sent.
  final String? sessionId;

  /// The question text.
  final String message;
}

/// Any other agent request. The handler must still answer it.
final class AcpOtherRequest extends AcpAgentRequest {
  const new _({required super.method, required super.params}) : super._();
}

int? _int(Object? value) => value is num ? value.toInt() : null;

Map<String, Object?> _asMap(Object? value) {
  if (value is! Map<String, Object?>) throw const FormatException('map');
  return value;
}

int _requireInt(Map<String, Object?> json, String key) {
  final value = _int(json[key]);
  if (value == null) throw FormatException(key);
  return value;
}

String _requireString(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! String) throw FormatException(key);
  return value;
}

String? _optionalString(Map<String, Object?> json, String key) {
  final value = json[key];
  return value is String ? value : null;
}
