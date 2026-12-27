import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/acp_harness_profile.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_repository.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_trace.dart';
import 'package:agentic_hive_backend/src/domain/nodes/acp_harness_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/acp_transcript.dart';
import 'package:agentic_hive_backend/src/domain/nodes/codex_model_list.dart';
import 'package:agentic_hive_backend/src/domain/nodes/harness_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/domain/nodes/transcript_interpreter.dart';
import 'package:agentic_hive_backend/src/version.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';

/// OpenAI Codex headless harness (`codex exec`).
final class CodexNode extends HeadlessHarnessNode {
  /// Creates a Codex harness node.
  const new({
    required super.processRunner,
    required super.resultContract,
    required super.agentPromptResolver,
    this.modelListLauncher,
  });

  /// Launcher for `codex app-server` when listing models natively.
  final DuplexProcessLauncher? modelListLauncher;

  static const Duration _modelListTimeout = Duration(seconds: 15);
  // shortcut: cap pagination at 50 pages to prevent endless loops; raise if
  // Codex ever exceeds 50 pages of models.
  static const int _maxModelListPages = 50;
  static final Logger _catalogLog = Logger('model_catalog');

  static final RegExp _authPattern = RegExp(
    r'\b(not authenticated|login required|authentication error|unauthorized|'
    r'invalid api key|http\s*401|status(?:\s+code)?[:\s]+401|'
    r'error[:\s]+401|401\s+unauthorized)\b',
    caseSensitive: false,
  );

  static final RegExp _rateLimitPattern = RegExp(
    r'(?:"status(?:_code)?"\s*:\s*429|'
    r'\b(?:rate limit|rate_limit_exceeded|usage[_ ]limit(?:_reached)?|'
    'quota exceeded|insufficient_quota|too[_ ]many[_ ]requests|'
    r'over[_ ]capacity|http\s*429|status(?:\s+code)?[:\s]+429|'
    r'error[:\s]+429|429\s+too\s+many\s+requests)\b)',
    caseSensitive: false,
  );

  @override
  String get typeId => NodeTypeId.codex;

  @override
  Future<ModelCatalogResponse> readModelCatalog({
    required String workingDirectory,
    ModelCatalogTrace? trace,
    Duration timeout = _modelListTimeout,
  }) async {
    final launcher = modelListLauncher;
    if (launcher == null) {
      return await super.readModelCatalog(
        workingDirectory: workingDirectory,
        trace: trace,
      );
    }

    trace?.source = ModelCatalogSource.native;
    trace?.executable = 'codex';
    final spawnWatch = Stopwatch()..start();
    final started = await launcher.start(
      ProcessInvocation(
        executable: 'codex',
        arguments: const ['app-server'],
        workingDirectory: workingDirectory,
        runId: 'model-catalog',
        nodeId: typeId,
      ),
    );
    trace?.phasesMs['spawnMs'] = spawnWatch.elapsedMilliseconds;
    if (started case FailureResult<DuplexProcess>(:final failure)) {
      return _nativeListingFailed('failed to start: ${failure.message}');
    }

    final process = (started as Success<DuplexProcess>).value;
    unawaited(process.stderr.drain<void>().catchError((_) {}));
    final lines = StreamIterator(
      const Utf8Decoder(allowMalformed: true)
          .bind(process.stdout)
          .transform(const LineSplitter()),
    );

    try {
      return await _listModels(process, lines, trace).timeout(timeout);
    } on TimeoutException {
      return _nativeListingFailed('timeout after ${timeout.inSeconds} s');
    } finally {
      await lines.cancel();
      try {
        await process.stdin.close();
      } on Object {
        // Stdin may already be closed if the child exited early.
      }
      final killResult = await process.killTree();
      if (killResult case FailureResult(:final failure)) {
        _catalogLog.warning(
          'nodeType=$typeId kill_tree_failed reason=${failure.message}',
        );
      }
    }
  }

  Future<ModelCatalogResponse> _listModels(
    DuplexProcess process,
    StreamIterator<String> lines,
    ModelCatalogTrace? trace,
  ) async {
    final initWatch = Stopwatch()..start();
    _sendJsonRpc(process, {
      'id': 0,
      'method': 'initialize',
      'params': {
        'clientInfo': {
          'name': 'agentic_hive',
          'title': 'Agentic Hive',
          'version': backendVersion,
        },
      },
    });
    final initResult = await _awaitJsonRpcResponse(lines, 0);
    trace?.phasesMs['initializeMs'] = initWatch.elapsedMilliseconds;
    if (initResult case FailureResult(:final failure)) {
      return _nativeListingFailed(failure.message);
    }

    _sendJsonRpc(process, const {'method': 'initialized'});

    final listWatch = Stopwatch()..start();
    var requestId = 1;
    String? cursor;
    final seenCursors = <String>{};
    final seenIds = <String>{};
    final models = <CatalogModel>[];
    String? defaultModelId;

    for (var pageIndex = 0; pageIndex < _maxModelListPages; pageIndex++) {
      _sendJsonRpc(process, {
        'id': requestId,
        'method': 'model/list',
        'params': {'cursor': ?cursor},
      });
      final pageResult = await _awaitJsonRpcResponse(lines, requestId++);
      if (pageResult case FailureResult(:final failure)) {
        trace?.phasesMs['listMs'] = listWatch.elapsedMilliseconds;
        return _nativeListingFailed(failure.message);
      }

      final parsed = parseCodexModelListPage(
        (pageResult as Success<Map<String, Object?>>).value,
      );
      if (parsed case FailureResult(:final failure)) {
        trace?.phasesMs['listMs'] = listWatch.elapsedMilliseconds;
        return _nativeListingFailed(failure.message);
      }

      final page = (parsed as Success<CodexModelListPage>).value;
      for (final model in page.models) {
        if (seenIds.add(model.id)) {
          models.add(model);
        }
      }
      defaultModelId ??= page.defaultModelId;

      final next = page.nextCursor;
      if (next == null || !seenCursors.add(next)) break;
      cursor = next;
    }

    trace?.phasesMs['listMs'] = listWatch.elapsedMilliseconds;
    if (models.isEmpty) {
      return _nativeListingFailed('no models');
    }

    return ModelCatalogResponse.available(
      catalog: ModelCatalog(
        nodeType: NodeTypeId.codex,
        defaultModelId: defaultModelId,
        models: models,
      ),
    );
  }

  void _sendJsonRpc(DuplexProcess process, Map<String, Object?> message) {
    process.stdin.add(utf8.encode('${jsonEncode(message)}\n'));
  }

  Future<Result<Map<String, Object?>>> _awaitJsonRpcResponse(
    StreamIterator<String> lines,
    int id,
  ) async {
    while (await lines.moveNext()) {
      final line = lines.current;
      if (line.trim().isEmpty) continue;

      final Object? decoded;
      try {
        decoded = jsonDecode(line);
      } on FormatException {
        continue;
      }

      if (decoded is! Map<String, Object?> || decoded['id'] != id) {
        continue;
      }

      if (decoded case {
        'error': {'code': final int code, 'message': final String message},
      }) {
        return FailureResult(
          NodeExecutionFailure('JSON-RPC error $code: $message'),
        );
      }
      if (decoded case {'result': final Map<String, Object?> result}) {
        return Success(result);
      }
      return const FailureResult(NodeExecutionFailure('malformed response'));
    }

    return const FailureResult(
      NodeExecutionFailure('app-server exited before responding'),
    );
  }

  ModelCatalogResponse _nativeListingFailed(String reason) {
    _catalogLog.info('nodeType=codex native_listing_failed reason=$reason');
    return ModelCatalogResponse.unavailable(
      nodeType: typeId,
      reason: ModelCatalogUnavailableReason.probeFailed,
      message: 'Codex could not list its models. Refresh to try again.',
    );
  }

  @override
  List<String> buildPermissionArgs({
    required bool fullPermissions,
    String? resultsDir,
    String? attachmentsDir,
    List<String> allowedTools = const <String>[],
    List<String> deniedTools = const <String>[],
    String? runId,
  }) {
    final resolved = HarnessNode.resolveToolLists(
      allowedTools: allowedTools,
      deniedTools: deniedTools,
    );
    if (resolved.allowed.isNotEmpty) {
      logPolicyGapOnce(
        runId: runId,
        gapKey: 'allowed_tools',
        message:
            'Codex CLI (`codex exec`) has no per-tool allow flag; ignoring '
            'agent allowed_tools: ${resolved.allowed.join(', ')} (ADR 0021).',
      );
    }
    if (resolved.denied.isNotEmpty) {
      logPolicyGapOnce(
        runId: runId,
        gapKey: 'denied_tools',
        message:
            'Codex CLI (`codex exec`) has no per-tool deny flag; ignoring '
            'agent denied_tools: ${resolved.denied.join(', ')} (ADR 0021).',
      );
    }

    return <String>[
      if (fullPermissions)
        '--dangerously-bypass-approvals-and-sandbox'
      else ...<String>['--sandbox', 'workspace-write'],
      if (resultsDir != null && resultsDir.isNotEmpty) ...<String>[
        '--add-dir',
        resultsDir,
      ],
      if (attachmentsDir != null && attachmentsDir.isNotEmpty) ...<String>[
        '--add-dir',
        attachmentsDir,
      ],
    ];
  }

  /// One year: Codex has no "never" (ADR 0049).
  static const int _toolTimeoutSeconds = 365 * 24 * 60 * 60;

  /// In its "code mode" Codex polls a slow tool and gives up, so the hive
  /// tools must be direct ones.
  static const String _hiveNamespace = 'mcp__hive';
  static const String _directToolsKey =
      'features.code_mode.direct_only_tool_namespaces';

  @override
  List<String> buildHiveMcpArgs(String command, List<String> arguments) =>
      <String>[
        for (final setting in <String>[
          // A complete entry, because the user may not have one.
          'mcp_servers.hive.command=${_tomlString(command)}',
          'mcp_servers.hive.args=[${arguments.map(_tomlString).join(',')}]',
          'mcp_servers.hive.enabled=true',
          'mcp_servers.hive.tool_timeout_sec=$_toolTimeoutSeconds',
          "$_directToolsKey=['$_hiveNamespace']",
        ]) ...<String>['-c', setting],
      ];

  /// A literal TOML string where possible: double quotes and backslashes are
  /// fragile through the Windows `.cmd` shim.
  static String _tomlString(String value) =>
      value.contains("'") ? jsonEncode(value) : "'$value'";

  @override
  List<String> buildModelArgs(String model) => <String>['--model', model];

  @override
  List<String> buildEffortArgs(String effort) => <String>[
    '-c',
    'model_reasoning_effort=$effort',
  ];

  @override
  ProcessInvocation buildInvocation({
    required HarnessNodeConfig config,
    required String workingDirectory,
    required String prompt,
    String? mcpConfigPath,
    Map<String, String> environment = const <String, String>{},
    bool fullPermissions = false,
    String? resultsDir,
    String? attachmentsDir,
    List<String> allowedTools = const <String>[],
    List<String> deniedTools = const <String>[],
    String? runId,
  }) => ProcessInvocation(
    executable: 'codex',
    arguments: <String>[
      'exec',
      '--json',
      ...buildPermissionArgs(
        fullPermissions: fullPermissions,
        resultsDir: resultsDir,
        attachmentsDir: attachmentsDir,
        allowedTools: allowedTools,
        deniedTools: deniedTools,
        runId: runId,
      ),
      ...buildModelAndEffortArgs(config),
      ...config.extraArgs,
    ],
    workingDirectory: workingDirectory,
    environment: environment,
    stdinContent: prompt,
    timeout: config.timeoutSeconds != null
        ? Duration(seconds: config.timeoutSeconds!)
        : null,
  );

  @override
  TranscriptInterpreter createTranscriptInterpreter() =>
      _CodexTranscriptInterpreter();

  @override
  HarnessOutputAnalysis parseOutput(ProcessExecutionResult result) =>
      analyzeCliOutput(
        result,
        authPattern: _authPattern,
        rateLimitPattern: _rateLimitPattern,
        rateLimitOnCleanExit: true,
      );
}

/// Codex harness, driven over ACP through `codex-acp` (ADR 0033).
final class CodexAcpNode extends AcpHarnessNode {
  /// Creates a Codex ACP harness node.
  const new({
    required super.processLauncher,
    required super.resultContract,
    required super.agentPromptResolver,
    super.onSessionCatalog,
  });

  @override
  String get typeId => NodeTypeId.codex;

  @override
  HarnessId get harnessId => HarnessId.codex;

  @override
  String get executable => 'codex-acp';

  @override
  List<String> buildLaunchArguments({
    String? resultsDir,
    String? attachmentsDir,
  }) => const <String>[];

  // Not in `session/new`: Codex skips that entry when the user's own config
  // has a `hive` server, and it cannot carry a timeout.
  @override
  Future<HiveMcpLaunch> prepareHiveMcp(
    AcpStdioMcpServer server, {
    required String configDir,
  }) async => (
    arguments: const <String>[],
    environment: <String, String>{
      'CODEX_CONFIG': mergeCodexConfig(
        Platform.environment['CODEX_CONFIG'],
        server,
      ),
    },
    sessionServers: const <AcpStdioMcpServer>[],
  );

  /// Adds the hive [server] to [inherited], a `CODEX_CONFIG` the user already
  /// set. One that is not a JSON object is returned unchanged, so `codex-acp`
  /// reports it.
  static String mergeCodexConfig(String? inherited, AcpStdioMcpServer server) {
    var config = const <String, Object?>{};
    if (inherited != null && inherited.isNotEmpty) {
      final Object? decoded;
      try {
        decoded = jsonDecode(inherited);
      } on FormatException {
        return inherited;
      }
      if (decoded is! Map<String, Object?>) return inherited;
      config = decoded;
    }
    Map<String, Object?> table(Object? value) =>
        value is Map<String, Object?> ? value : const <String, Object?>{};
    final features = table(config['features']);
    final codeMode = table(features['code_mode']);
    final direct = codeMode['direct_only_tool_namespaces'];
    return jsonEncode(<String, Object?>{
      ...config,
      'mcp_servers': <String, Object?>{
        ...table(config['mcp_servers']),
        server.name: <String, Object?>{
          'command': server.command,
          'args': server.args,
          'env': server.env,
          'enabled': true,
          'tool_timeout_sec': CodexNode._toolTimeoutSeconds,
        },
      },
      'features': <String, Object?>{
        ...features,
        'code_mode': <String, Object?>{
          ...codeMode,
          'direct_only_tool_namespaces': <Object?>[
            if (direct is List<Object?>) ...direct,
            CodexNode._hiveNamespace,
          ],
        },
      },
    });
  }

  // The adapter has no `--add-dir` flag.
  @override
  List<String> buildAdditionalDirectories({
    String? resultsDir,
    String? attachmentsDir,
  }) => <String>[
    if (resultsDir != null && resultsDir.isNotEmpty) resultsDir,
    if (attachmentsDir != null && attachmentsDir.isNotEmpty) attachmentsDir,
  ];

  // shortcut: unverified mode ids, update from the #339 findings.
  @override
  Set<String> get bypassModeIds => const <String>{'agent-full-access'};

  @override
  RegExp get authPattern => CodexNode._authPattern;

  @override
  RegExp get rateLimitPattern => CodexNode._rateLimitPattern;

  // shortcut: unverified category, update from the #339 findings.
  @override
  String get reasoningLevelCategory => 'thought_level';

  @override
  TranscriptInterpreter createTranscriptInterpreter() =>
      _CodexTranscriptInterpreter();
}

final class _CodexTranscriptInterpreter extends JsonLineTranscriptInterpreter {
  final AcpTranscript _acp = AcpTranscript();
  final Map<String, ({String id, int firstOffset})> _items = {};

  @override
  List<TranscriptEntry>? interpretEvent(JsonMap event, RunLogEntry entry) {
    // Logs stored before ACP hold exec JSON events.
    if (event['jsonrpc'] == '2.0') return _acp.interpret(event, entry);
    final type = event['type'] as String?;
    if (type == 'thread.started') {
      _items.clear();
      return const [];
    }
    return switch (type) {
      'turn.started' => const [],
      'turn.completed' => _interpretTurnCompleted(event, entry),
      'turn.failed' => _interpretTurnFailed(event, entry),
      'error' => [
        TranscriptEntry.error(
          id: transcriptEntryId(entry),
          firstOffset: entry.offset,
          lastOffset: entry.offset,
          message: event['message'] as String? ?? '',
        ),
      ],
      'item.started' ||
      'item.updated' ||
      'item.completed' => _interpretItemEvent(type!, event, entry),
      _ => null,
    };
  }

  List<TranscriptEntry> _interpretTurnCompleted(
    JsonMap event,
    RunLogEntry entry,
  ) {
    final usage = event['usage'] as JsonMap?;
    return [
      TranscriptEntry.finalResult(
        id: transcriptEntryId(entry),
        firstOffset: entry.offset,
        lastOffset: entry.offset,
        status: 'success',
        inputTokens: (usage?['input_tokens'] as num?)?.toInt(),
        outputTokens: (usage?['output_tokens'] as num?)?.toInt(),
      ),
    ];
  }

  List<TranscriptEntry> _interpretTurnFailed(JsonMap event, RunLogEntry entry) {
    final error = event['error'] as JsonMap?;
    return [
      TranscriptEntry.error(
        id: transcriptEntryId(entry),
        firstOffset: entry.offset,
        lastOffset: entry.offset,
        message: error?['message'] as String? ?? '',
      ),
      TranscriptEntry.finalResult(
        id: transcriptEntryId(entry, 1),
        firstOffset: entry.offset,
        lastOffset: entry.offset,
        status: 'error',
      ),
    ];
  }

  List<TranscriptEntry>? _interpretItemEvent(
    String eventType,
    JsonMap event,
    RunLogEntry entry,
  ) {
    final item = event['item'];
    if (item is! JsonMap) {
      return null;
    }
    final itemId = item['id'];
    if (itemId is! String) {
      return null;
    }

    return switch (item['type']) {
      'agent_message' || 'reasoning' => _interpretTextItem(
        itemId,
        entry,
        item['text'] is String ? item['text']! as String : null,
        item['type']! as String,
      ),
      'todo_list' => _interpretTextItem(
        itemId,
        entry,
        _formatTodoList(item),
        'todo_list',
      ),
      'error' => _interpretTextItem(
        itemId,
        entry,
        item['message'] is String ? item['message']! as String : null,
        'error',
      ),
      'command_execution' ||
      'mcp_tool_call' ||
      'file_change' ||
      'web_search' => _interpretToolItem(eventType, itemId, item, entry),
      _ => null,
    };
  }

  List<TranscriptEntry>? _interpretTextItem(
    String itemId,
    RunLogEntry entry,
    String? text,
    String type,
  ) {
    if (text == null) {
      return null;
    }
    final existing = _items[itemId];
    if (existing == null && text.isEmpty) {
      return const [];
    }
    final id = existing?.id ?? transcriptEntryId(entry);
    final firstOffset = existing?.firstOffset ?? entry.offset;
    _items[itemId] ??= (id: id, firstOffset: firstOffset);
    return [
      switch (type) {
        'reasoning' => TranscriptEntry.thinking(
          id: id,
          firstOffset: firstOffset,
          lastOffset: entry.offset,
          text: text,
        ),
        'error' => TranscriptEntry.error(
          id: id,
          firstOffset: firstOffset,
          lastOffset: entry.offset,
          message: text,
        ),
        _ => TranscriptEntry.agentMessage(
          id: id,
          firstOffset: firstOffset,
          lastOffset: entry.offset,
          text: text,
        ),
      },
    ];
  }

  List<TranscriptEntry> _interpretToolItem(
    String eventType,
    String itemId,
    JsonMap item,
    RunLogEntry entry,
  ) {
    if (eventType == 'item.updated') {
      return const [];
    }

    final tool = _decodeToolItem(item);
    if (eventType == 'item.started') {
      final id = transcriptEntryId(entry);
      _items[itemId] = (id: id, firstOffset: entry.offset);
      return [
        TranscriptEntry.toolCall(
          id: id,
          firstOffset: entry.offset,
          lastOffset: entry.offset,
          name: tool.name,
          input: tool.input,
          callId: itemId,
        ),
      ];
    }

    // item.completed
    final started = _items[itemId];
    return [
      TranscriptEntry.toolCall(
        id: started?.id ?? transcriptEntryId(entry),
        firstOffset: started?.firstOffset ?? entry.offset,
        lastOffset: entry.offset,
        name: tool.name,
        input: tool.input,
        callId: itemId,
      ),
      TranscriptEntry.toolResult(
        id: transcriptEntryId(entry, started == null ? 1 : 0),
        firstOffset: entry.offset,
        lastOffset: entry.offset,
        output: tool.output,
        callId: itemId,
        isError: tool.isError,
      ),
    ];
  }

  ({String name, JsonMap input, String output, bool isError}) _decodeToolItem(
    JsonMap item,
  ) {
    final status = item['status'] as String?;
    return switch (item['type']) {
      'command_execution' => (
        name: 'shell',
        input: <String, Object?>{'command': item['command']},
        output: item['aggregated_output'] as String? ?? '',
        isError:
            status == 'failed' ||
            status == 'declined' ||
            ((item['exit_code'] as num?)?.toInt() ?? 0) != 0,
      ),
      'mcp_tool_call' => _decodeMcpToolCall(item, status),
      'file_change' => (
        name: 'apply_patch',
        input: <String, Object?>{'changes': item['changes']},
        output: _formatFileChanges(item['changes']),
        isError: status == 'failed',
      ),
      'web_search' => (
        name: 'web_search',
        input: <String, Object?>{'query': item['query']},
        output: item['results'] != null ? jsonEncode(item['results']) : '',
        isError: false,
      ),
      _ => throw StateError('Unreachable tool item type: ${item['type']}'),
    };
  }

  ({String name, JsonMap input, String output, bool isError})
  _decodeMcpToolCall(JsonMap item, String? status) {
    final error = item['error'] as JsonMap?;
    final result = item['result'] as JsonMap?;
    final String output;
    if (error != null) {
      output = error['message'] as String? ?? '';
    } else if (result != null) {
      final content = result['content'];
      if (content is List<Object?>) {
        final textBlocks = [
          for (final block in content)
            if (block is JsonMap &&
                block['type'] == 'text' &&
                block['text'] is String)
              block['text']! as String,
        ];
        output = textBlocks.isNotEmpty
            ? textBlocks.join('\n')
            : jsonEncode(content);
      } else {
        output = '';
      }
    } else {
      output = '';
    }

    return (
      name: '${item['server']}.${item['tool']}',
      input: item['arguments'] is JsonMap
          ? item['arguments']! as JsonMap
          : const <String, Object?>{},
      output: output,
      isError: status == 'failed' || error != null,
    );
  }

  String? _formatTodoList(JsonMap item) {
    final items = item['items'];
    if (items is! List<Object?>) {
      return null;
    }
    final lines = <String>[];
    for (final todo in items) {
      if (todo is JsonMap) {
        final mark = todo['completed'] == true ? 'x' : ' ';
        final text = todo['text'] as String? ?? '';
        lines.add('- [$mark] $text');
      }
    }
    return lines.join('\n');
  }

  String _formatFileChanges(Object? changes) {
    if (changes is! List<Object?>) {
      return '';
    }
    return [
      for (final change in changes)
        if (change is JsonMap) '${change['kind']} ${change['path']}',
    ].join('\n');
  }
}
