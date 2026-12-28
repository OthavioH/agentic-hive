/// ACP message types the client uses. Parsing is tolerant: fields that are
/// missing or of the wrong type make a `fromJson` return null, and an update
/// that cannot be read becomes [AcpUnknownUpdate].
library;

final RegExp _leadingSlashDrive = RegExp(r'^/[A-Za-z]:[/\\]');

/// Turns a file URI style Windows path (`/C:/x`) into `C:/x`. Other paths are
/// returned unchanged. Harnesses send the first form; stored chats may hold it.
String normalizeAcpPath(String path) =>
    _leadingSlashDrive.hasMatch(path) ? path.substring(1) : path;

/// Capabilities advertised by the agent in `initialize`.
final class AcpAgentCapabilities {
  /// Creates agent capabilities.
  const new({
    this.loadSession = false,
    this.resumeSession = false,
    this.promptImage = false,
    this.promptEmbeddedContext = false,
    this.steering = false,
    this.asyncTasks = false,
  });

  /// Parses `agentCapabilities` and optional top-level `initialize` `_meta`.
  /// Never throws; invalid values default to false.
  factory fromJson(Map<String, Object?> json, {Object? rootMeta}) {
    final sessionCaps = json['sessionCapabilities'];
    final promptCaps = json['promptCapabilities'];
    return AcpAgentCapabilities(
      loadSession: json['loadSession'] == true,
      resumeSession: sessionCaps is Map && sessionCaps['resume'] is Map,
      promptImage: promptCaps is Map && promptCaps['image'] == true,
      promptEmbeddedContext:
          promptCaps is Map && promptCaps['embeddedContext'] == true,
      steering:
          _steeringSupported(json['_meta']) || _steeringSupported(rootMeta),
      asyncTasks:
          _hasAirCapability(rootMeta, 'asyncTasks') ||
          _hasAirCapability(json['_meta'], 'asyncTasks'),
    );
  }

  static bool _hasAirCapability(Object? meta, String name) {
    if (meta case {
      'jetbrains': {'air': {'capabilities': final List<Object?> caps}},
    }) {
      return caps.contains(name);
    }
    return false;
  }

  static bool _steeringSupported(Object? meta) {
    if (meta is! Map<Object?, Object?>) return false;
    final steering = meta['steering'];
    return steering is Map<Object?, Object?> && steering['supported'] == true;
  }

  /// Whether `session/load` is supported.
  final bool loadSession;

  /// Whether `session/resume` is supported.
  final bool resumeSession;

  /// Whether `session/prompt` accepts image blocks.
  final bool promptImage;

  /// Whether `session/prompt` accepts embedded resource blocks.
  final bool promptEmbeddedContext;

  /// Whether `_session/steering` is advertised.
  final bool steering;

  /// Whether the adapter advertises JetBrains Air `asyncTasks` (background
  /// shells).
  final bool asyncTasks;
}

/// Result of `initialize`.
final class AcpInitializeResult {
  /// Creates a parsed `initialize` result.
  const new({
    required this.protocolVersion,
    required this.agentCapabilities,
    required this.capabilities,
    required this.raw,
  });

  /// Parses an `initialize` result. Returns null when `protocolVersion` is
  /// missing.
  static AcpInitializeResult? fromJson(Map<String, Object?> json) {
    final version = json['protocolVersion'];
    if (version is! num) return null;
    final rawCaps = json['agentCapabilities'];
    final agentCapabilities = rawCaps is Map<String, Object?>
        ? rawCaps
        : const <String, Object?>{};
    return AcpInitializeResult(
      protocolVersion: version.toInt(),
      agentCapabilities: agentCapabilities,
      capabilities: AcpAgentCapabilities.fromJson(
        agentCapabilities,
        rootMeta: json['_meta'],
      ),
      raw: json,
    );
  }

  /// The protocol version the agent speaks.
  final int protocolVersion;

  /// The agent's advertised capabilities, as sent.
  final Map<String, Object?> agentCapabilities;

  /// Typed capabilities parsed from [agentCapabilities].
  final AcpAgentCapabilities capabilities;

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

/// Result of `session/new`, `session/resume` or `session/load`.
final class AcpNewSessionResult {
  /// Creates a parsed session result.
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
///
/// Each field is null when the agent does not report it.
final class AcpTokenUsage {
  /// Creates token counts.
  const new({
    this.totalTokens,
    this.inputTokens,
    this.outputTokens,
    this.thoughtTokens,
    this.cachedReadTokens,
    this.cachedWriteTokens,
  });

  /// Parses a usage object. Returns null when [json] is not a map or carries no
  /// known token counts.
  static AcpTokenUsage? fromJson(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final total = _int(json['totalTokens']);
    final input = _int(json['inputTokens']);
    final output = _int(json['outputTokens']);
    final thought = _int(json['thoughtTokens']);
    final cachedRead = _int(json['cachedReadTokens']);
    final cachedWrite = _int(json['cachedWriteTokens']);
    if (total == null &&
        input == null &&
        output == null &&
        thought == null &&
        cachedRead == null &&
        cachedWrite == null) {
      return null;
    }
    return AcpTokenUsage(
      totalTokens: total,
      inputTokens: input,
      outputTokens: output,
      thoughtTokens: thought,
      cachedReadTokens: cachedRead,
      cachedWriteTokens: cachedWrite,
    );
  }

  /// Total tokens in the turn, when the agent reports them.
  final int? totalTokens;

  /// Input tokens in the turn, when the agent reports them.
  final int? inputTokens;

  /// Output tokens in the turn, when the agent reports them.
  final int? outputTokens;

  /// Reasoning tokens, when the agent reports them.
  final int? thoughtTokens;

  /// Cache-read tokens, when the agent reports them.
  final int? cachedReadTokens;

  /// Cache-write tokens, when the agent reports them.
  final int? cachedWriteTokens;
}

/// A content block sent in a `session/prompt` request.
sealed class AcpContentBlock {
  /// Creates a content block.
  const new();

  /// Encodes this block as ACP JSON.
  Map<String, Object?> toJson();
}

/// A plain-text prompt block.
final class AcpTextBlock extends AcpContentBlock {
  /// Creates a text block.
  const new(this.text);

  /// The text content.
  final String text;

  @override
  Map<String, Object?> toJson() => {'type': 'text', 'text': text};
}

/// A base64-encoded image prompt block.
final class AcpImageBlock extends AcpContentBlock {
  /// Creates an image block.
  const new({required this.data, required this.mimeType, this.uri});

  /// Base64-encoded image bytes.
  final String data;

  /// MIME type of the image.
  final String mimeType;

  /// Optional source URI.
  final String? uri;

  @override
  Map<String, Object?> toJson() => {
    'type': 'image',
    'data': data,
    'mimeType': mimeType,
    if (uri != null) 'uri': uri,
  };
}

/// An embedded text resource prompt block.
final class AcpTextResourceBlock extends AcpContentBlock {
  /// Creates a text resource block.
  const new({required this.uri, required this.text, this.mimeType});

  /// Resource URI.
  final String uri;

  /// Text contents of the resource.
  final String text;

  /// Optional MIME type.
  final String? mimeType;

  @override
  Map<String, Object?> toJson() => {
    'type': 'resource',
    'resource': {
      'uri': uri,
      'text': text,
      if (mimeType != null) 'mimeType': mimeType,
    },
  };
}

/// A base64-encoded binary resource prompt block.
final class AcpBlobResourceBlock extends AcpContentBlock {
  /// Creates a binary resource block.
  const new({required this.uri, required this.blob, this.mimeType});

  /// Resource URI.
  final String uri;

  /// Base64-encoded resource bytes.
  final String blob;

  /// Optional MIME type.
  final String? mimeType;

  @override
  Map<String, Object?> toJson() => {
    'type': 'resource',
    'resource': {
      'uri': uri,
      'blob': blob,
      if (mimeType != null) 'mimeType': mimeType,
    },
  };
}

/// Outcome of `_session/steering`.
enum AcpSteeringOutcome {
  /// The message joined the running turn.
  injected,

  /// No turn was running, so the client must send `session/prompt` instead.
  promptRequired,

  /// The adapter started a new turn directly.
  startedNewTurn,

  /// An outcome value this client does not recognise.
  unknown,
}

/// Result of `_session/steering`.
final class AcpSteeringResult {
  /// Creates a parsed `_session/steering` result.
  const new({required this.outcome, required this.raw, this.reason});

  /// Parses a `_session/steering` result. Returns null when `outcome` is
  /// missing.
  static AcpSteeringResult? fromJson(Map<String, Object?> json) {
    final rawOutcome = json['outcome'];
    if (rawOutcome is! String) return null;
    final outcome = switch (rawOutcome) {
      'injected' => AcpSteeringOutcome.injected,
      'promptRequired' => AcpSteeringOutcome.promptRequired,
      'startedNewTurn' => AcpSteeringOutcome.startedNewTurn,
      _ => AcpSteeringOutcome.unknown,
    };
    return AcpSteeringResult(
      outcome: outcome,
      reason: _optionalString(json, 'reason'),
      raw: json,
    );
  }

  /// What the adapter did with the steered message.
  final AcpSteeringOutcome outcome;

  /// Optional reason, for example `noRunningTurn`.
  final String? reason;

  /// The whole result object, as sent.
  final Map<String, Object?> raw;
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
          size: _optionalInt(update, 'size'),
        ),
        'available_commands_update' => AcpAvailableCommandsUpdate._(
          sessionId: id,
          raw: update,
          commands: _commands(update['availableCommands']),
        ),
        'async_task_spawned' => AcpAsyncTaskSpawned._(
          sessionId: id,
          raw: update,
          asyncTaskId: _requireString(update, 'asyncTaskId'),
          name: _optionalString(update, 'name') ?? '',
          taskType: _optionalString(update, 'taskType'),
          description: _optionalString(update, 'description'),
          canStop: update['canStop'] == true,
          toolCallId: _optionalString(update, 'toolCallId'),
        ),
        'async_task_progress' => AcpAsyncTaskProgress._(
          sessionId: id,
          raw: update,
          asyncTaskId: _requireString(update, 'asyncTaskId'),
          outputFilePath: _optionalString(update, 'outputFilePath'),
        ),
        'async_task_state_update' => AcpAsyncTaskStateUpdate._(
          sessionId: id,
          raw: update,
          asyncTaskId: _requireString(update, 'asyncTaskId'),
          state: _requireString(update, 'state'),
        ),
        'compaction_update' => AcpCompactionUpdate._(
          sessionId: id,
          raw: update,
          compactionId: _requireString(update, 'compactionId'),
          status: _requireString(update, 'status'),
          summary: _blocksText(update['summary']),
          error: _optionalString(update, 'error'),
        ),
        'compaction_summary_chunk' => AcpCompactionSummaryChunk._(
          sessionId: id,
          raw: update,
          compactionId: _requireString(update, 'compactionId'),
          text: _chunkText(update),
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

  static String _chunkText(Map<String, Object?> update) =>
      _contentBlockText(update['content']) ?? '';

  static String? _contentBlockText(Object? content) {
    if (content is Map<String, Object?> && content['type'] == 'text') {
      final text = content['text'];
      if (text is String) return text;
    }
    return null;
  }

  static String? _blocksText(Object? blocks) {
    if (blocks is! List<Object?>) return null;
    final text = [for (final block in blocks) ?_contentBlockText(block)]
        .join('\n')
        .trim();
    return text.isEmpty ? null : text;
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
    content: _toolCallContent(update['content']),
    locations: _locations(update['locations']),
  );

  static List<AcpToolCallContent>? _toolCallContent(Object? json) {
    if (json is! List<Object?>) return null;
    final items = <AcpToolCallContent>[];
    for (final item in json) {
      if (item is! Map<String, Object?>) continue;
      switch (item['type']) {
        case 'content':
          items.add(
            AcpToolCallContentBlock._(
              raw: item,
              text: _contentBlockText(item['content']),
            ),
          );
        case 'diff':
          final path = item['path'];
          final newText = item['newText'];
          if (path is! String || newText is! String) continue;
          final oldText = item['oldText'];
          items.add(
            AcpToolCallDiff._(
              raw: item,
              path: normalizeAcpPath(path),
              oldText: oldText is String ? oldText : null,
              newText: newText,
            ),
          );
        case 'terminal':
          final terminalId = item['terminalId'];
          if (terminalId is! String) continue;
          items.add(AcpToolCallTerminal._(raw: item, terminalId: terminalId));
        default:
          items.add(AcpToolCallUnknownContent._(raw: item));
      }
    }
    return items;
  }

  static List<AcpToolCallLocation>? _locations(Object? json) {
    if (json is! List<Object?>) return null;
    final items = <AcpToolCallLocation>[];
    for (final item in json) {
      if (item is! Map<String, Object?>) continue;
      final path = item['path'];
      if (path is! String) continue;
      items.add(
        AcpToolCallLocation(
          path: normalizeAcpPath(path),
          line: _int(item['line']),
        ),
      );
    }
    return items;
  }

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

  static AcpAvailableCommand _command(Map<String, Object?> command) {
    final input = command['input'];
    final inputHint = input is Map<String, Object?>
        ? _optionalString(input, 'hint')
        : null;
    final meta = command['_meta'];
    final jetbrains = meta is Map<String, Object?> ? meta['jetbrains'] : null;
    final air = jetbrains is Map<String, Object?> ? jetbrains['air'] : null;
    final airMap = air is Map<String, Object?> ? air : null;
    return AcpAvailableCommand(
      name: _requireString(command, 'name'),
      description: _optionalString(command, 'description') ?? '',
      inputHint: inputHint,
      kind: airMap == null ? null : _optionalString(airMap, 'kind'),
      skillPath: airMap == null ? null : _optionalString(airMap, 'skillPath'),
    );
  }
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

/// One content item inside an [AcpToolCallUpdate].
sealed class AcpToolCallContent {
  const new _({required this.raw});

  /// The content item, as sent.
  final Map<String, Object?> raw;
}

/// `content`: a wrapped content block; [text] is set when it is plain text.
final class AcpToolCallContentBlock extends AcpToolCallContent {
  const new _({required super.raw, this.text}) : super._();

  /// The text of the inner block, or null if not text.
  final String? text;
}

/// `diff`: a file diff produced by a tool call.
final class AcpToolCallDiff extends AcpToolCallContent {
  const new _({
    required super.raw,
    required this.path,
    required this.newText,
    this.oldText,
  }) : super._();

  /// File path.
  final String path;

  /// Previous file content, or null for a new file.
  final String? oldText;

  /// Updated file content.
  final String newText;
}

/// `terminal`: a terminal output reference from a tool call.
final class AcpToolCallTerminal extends AcpToolCallContent {
  const new _({required super.raw, required this.terminalId}) : super._();

  /// Id of the terminal.
  final String terminalId;
}

/// Any tool-call content type this client does not type.
final class AcpToolCallUnknownContent extends AcpToolCallContent {
  const new _({required super.raw}) : super._();
}

/// A file location touched by an [AcpToolCallUpdate].
final class AcpToolCallLocation {
  /// Creates a file location.
  const new({required this.path, this.line});

  /// File path.
  final String path;

  /// Optional 1-based line number.
  final int? line;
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
    this.content,
    this.locations,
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

  /// Content items; null leaves the previous list unchanged, `[]` replaces it.
  final List<AcpToolCallContent>? content;

  /// File locations; null leaves the previous list unchanged, `[]` replaces it.
  final List<AcpToolCallLocation>? locations;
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

  /// Context window size in tokens, when the agent reports it.
  final int? size;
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
  const new({
    required this.name,
    required this.description,
    this.inputHint,
    this.kind,
    this.skillPath,
  });

  /// Command name, without the slash.
  final String name;

  /// What the command does. Empty when the agent sends none.
  final String description;

  /// Optional argument hint from `input.hint`.
  final String? inputHint;

  /// Optional classification from `_meta.jetbrains.air.kind` (e.g. `skill`).
  final String? kind;

  /// Optional skill file path from `_meta.jetbrains.air.skillPath`.
  final String? skillPath;
}

/// `async_task_spawned`: an asynchronous task (such as a background shell) was
/// started by the adapter.
final class AcpAsyncTaskSpawned extends AcpSessionUpdate {
  const new _({
    required super.sessionId,
    required super.raw,
    required this.asyncTaskId,
    required this.name,
    required this.canStop,
    this.taskType,
    this.description,
    this.toolCallId,
  }) : super._();

  /// Unique identifier of the async task within the session.
  final String asyncTaskId;

  /// Human-readable task name.
  final String name;

  /// Kind of task, such as `shell` or `turn`.
  final String? taskType;

  /// Optional longer description.
  final String? description;

  /// Whether the adapter accepts `_session/async_task/stop` for this task.
  final bool canStop;

  /// Associated tool call id, when the task originated from a tool call.
  final String? toolCallId;
}

/// `async_task_progress`: progress metadata for a running async task, such as
/// the file path where Claude Code writes background shell output.
final class AcpAsyncTaskProgress extends AcpSessionUpdate {
  const new _({
    required super.sessionId,
    required super.raw,
    required this.asyncTaskId,
    this.outputFilePath,
  }) : super._();

  /// Identifier of the async task.
  final String asyncTaskId;

  /// Path to the file receiving live output, when the adapter reports one.
  final String? outputFilePath;
}

/// `async_task_state_update`: lifecycle state transition for an async task.
final class AcpAsyncTaskStateUpdate extends AcpSessionUpdate {
  const new _({
    required super.sessionId,
    required super.raw,
    required this.asyncTaskId,
    required this.state,
  }) : super._();

  /// Identifier of the async task.
  final String asyncTaskId;

  /// New state, such as `completed`, `stopped`, or `failed`.
  final String state;
}

/// A report about one context compaction. Agents send these only when
/// `initialize` asked for them.
sealed class AcpCompactionReport extends AcpSessionUpdate {
  const new _({
    required super.sessionId,
    required super.raw,
    required this.compactionId,
  }) : super._();

  /// Id that ties the reports of one compaction together.
  final String compactionId;
}

/// `compaction_update`: a compaction started or ended.
final class AcpCompactionUpdate extends AcpCompactionReport {
  const new _({
    required super.sessionId,
    required super.raw,
    required super.compactionId,
    required this.status,
    this.summary,
    this.error,
  }) : super._();

  /// `in_progress`, `completed`, `failed` or `cancelled`.
  final String status;

  /// The whole summary, when sent. It replaces the streamed chunks.
  final String? summary;

  /// Why the compaction failed, when sent.
  final String? error;
}

/// `compaction_summary_chunk`: a piece of the summary being written.
final class AcpCompactionSummaryChunk extends AcpCompactionReport {
  const new _({
    required super.sessionId,
    required super.raw,
    required super.compactionId,
    required this.text,
  }) : super._();

  /// The text of this chunk.
  final String text;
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
            mode: _optionalString(params, 'mode'),
            toolCallId: _optionalString(params, 'toolCallId'),
            requestedSchema: _optionalMap(params, 'requestedSchema'),
            meta: _optionalMap(params, '_meta'),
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

/// `elicitation/create`: the agent or an MCP server asks the user for input.
final class AcpQuestionRequest extends AcpAgentRequest {
  const new _({
    required super.method,
    required super.params,
    required this.message,
    this.sessionId,
    this.mode,
    this.toolCallId,
    this.requestedSchema,
    this.meta,
  }) : super._();

  /// Answer that accepts the request with form [content].
  static Map<String, Object?> accepted(Map<String, Object?> content) => {
    'action': 'accept',
    'content': content,
  };

  /// Answer that declines the question or form.
  static Map<String, Object?> declined() => {'action': 'decline'};

  /// Answer that cancels the question or form (e.g. turn stopped).
  static Map<String, Object?> cancelled() => {'action': 'cancel'};

  /// The session the question belongs to, when sent.
  final String? sessionId;

  /// The question or form prompt text.
  final String message;

  /// Elicitation mode, such as `form` or `url`, when sent.
  final String? mode;

  /// Associated tool call id, when sent (for native harness question tools).
  final String? toolCallId;

  /// JSON Schema describing the requested form fields, when sent.
  final Map<String, Object?>? requestedSchema;

  /// Optional adapter `_meta` payload, when sent.
  final Map<String, Object?>? meta;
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

int? _optionalInt(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is num) return value.toInt();
  throw FormatException(key);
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

Map<String, Object?>? _optionalMap(Map<String, Object?> json, String key) {
  final value = json[key];
  return value is Map<String, Object?> ? value : null;
}
