import 'dart:convert';

import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/acp_harness_profile.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_repository.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_trace.dart';
import 'package:agentic_hive_backend/src/domain/nodes/acp_harness_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/acp_transcript.dart';
import 'package:agentic_hive_backend/src/domain/nodes/claude_model_list.dart';
import 'package:agentic_hive_backend/src/domain/nodes/harness_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/domain/nodes/transcript_interpreter.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';

/// Callback receiving passive usage windows parsed from headless CLI output.
typedef PassiveUsageObserver = void Function(List<UsageLimitWindow> windows);

/// Claude Code headless harness (`claude -p`).
final class ClaudeCodeNode extends HeadlessHarnessNode {
  /// Creates a Claude Code harness node.
  const new({
    required super.processRunner,
    required super.resultContract,
    required super.agentPromptResolver,
    this.usageObserver,
  });

  /// Optional observer notified when a `rate_limit_event` carries usage data.
  final PassiveUsageObserver? usageObserver;

  static final RegExp _authPattern = RegExp(
    r'\b(not logged in|please login|authentication failed|invalid api key|'
    r'unauthorized|http\s*401|status(?:\s+code)?[:\s]+401|'
    r'error[:\s]+401|401\s+unauthorized)\b',
    caseSensitive: false,
  );

  static final RegExp _rateLimitPattern = RegExp(
    r'(?:"error"\s*:\s*"rate_limit"|'
    r'"api_error_status"\s*:\s*429|'
    r'"status(?:_code)?"\s*:\s*429|'
    r'\b(?:rate limit|rate_limit_error|usage[_ ]limit(?:_reached)?|'
    'overloaded_error|too many requests|quota exceeded|credit balance|'
    'hit your [^\n"]{0,40}\\blimit|http\\s*429|'
    r'status(?:\s+code)?[:\s]+429|error[:\s]+429|'
    r'429\s+too\s+many\s+requests)\b)',
    caseSensitive: false,
  );

  /// Keeps an unanswered `ask_human` open (ADR 0049). These apply to every MCP
  /// server of the process.
  static const Map<String, String> _noMcpToolLimit = <String, String>{
    // Default: 30 minutes without a response.
    'CLAUDE_CODE_MCP_TOOL_IDLE_TIMEOUT': '0',
    // Default: about 28 hours in total. There is no "never", and a Node timer
    // overflows just above 2147483647 ms, so this is about 23 days.
    'MCP_TOOL_TIMEOUT': '2000000000',
    // Only matters to a user who sets CLAUDE_AUTO_BACKGROUND_TASKS.
    'CLAUDE_CODE_MCP_AUTO_BACKGROUND_MS': '0',
  };

  static const List<String> _hiveMcpTools = <String>[
    'mcp__hive__report_result',
    'mcp__hive__ask_human',
  ];

  static final Logger _catalogLog = Logger('model_catalog');

  static const Duration _listModelsTimeout = Duration(seconds: 15);

  @override
  String get typeId => NodeTypeId.claudeCode;

  @override
  Future<ModelCatalogResponse> readModelCatalog({
    required String workingDirectory,
    ModelCatalogTrace? trace,
  }) async {
    trace?.source = ModelCatalogSource.native;
    trace?.executable = 'claude';
    final watch = Stopwatch()..start();
    final result = await processRunner.run(
      ProcessInvocation(
        executable: 'claude',
        arguments: const <String>[
          '-p',
          '--input-format',
          'stream-json',
          '--output-format',
          'stream-json',
          '--verbose',
          '--strict-mcp-config',
          '--settings',
          '{"disableAllHooks":true}',
        ],
        workingDirectory: workingDirectory,
        stdinContent: claudeListModelsRequestLine(),
        timeout: _listModelsTimeout,
      ),
    );
    trace?.phasesMs['listMs'] = watch.elapsedMilliseconds;

    final String failureReason;
    switch (result) {
      case FailureResult<ProcessExecutionResult>(:final failure):
        failureReason = 'failed to start: ${failure.message}';
      case Success<ProcessExecutionResult>(:final value):
        if (value.timedOut) {
          failureReason = 'timeout after 15 s';
        } else if (value.exitCode != 0) {
          failureReason = 'exit code ${value.exitCode}';
        } else {
          switch (parseClaudeModelList(value.stdout)) {
            case Success<ModelCatalog>(:final value):
              return ModelCatalogResponse.available(catalog: value);
            case FailureResult<ModelCatalog>(:final failure):
              failureReason = failure.message;
          }
        }
    }

    _catalogLog.info(
      'nodeType=claude_code native_listing_failed reason=$failureReason',
    );
    return ModelCatalogResponse.unavailable(
      nodeType: typeId,
      reason: ModelCatalogUnavailableReason.probeFailed,
      message: 'Claude Code could not list its models. Refresh to try again.',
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
    final allowed = <String>[
      ..._hiveMcpTools,
      for (final tool in resolved.allowed)
        if (!_hiveMcpTools.contains(tool)) tool,
    ];

    return <String>[
      if (fullPermissions)
        '--dangerously-skip-permissions'
      else ...<String>['--permission-mode', 'acceptEdits'],
      if (resultsDir != null && resultsDir.isNotEmpty) ...<String>[
        '--add-dir',
        resultsDir,
      ],
      if (attachmentsDir != null && attachmentsDir.isNotEmpty) ...<String>[
        '--add-dir',
        attachmentsDir,
      ],
      '--allowedTools',
      allowed.join(','),
      if (resolved.denied.isNotEmpty) ...<String>[
        '--disallowedTools',
        resolved.denied.join(','),
      ],
    ];
  }

  @override
  List<String> buildModelArgs(String model) => <String>['--model', model];

  @override
  List<String> buildEffortArgs(String effort) => <String>['--effort', effort];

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
    executable: 'claude',
    arguments: <String>[
      '-p',
      '--output-format',
      'stream-json',
      if (!config.extraArgs.contains('--verbose')) '--verbose',
      if (mcpConfigPath != null) ...<String>['--mcp-config', mcpConfigPath],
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
    environment: <String, String>{...environment, ..._noMcpToolLimit},
    stdinContent: prompt,
    timeout: config.timeoutSeconds != null
        ? Duration(seconds: config.timeoutSeconds!)
        : null,
  );

  @override
  HarnessOutputAnalysis parseOutput(ProcessExecutionResult result) =>
      analyzeCliOutput(
        result,
        authPattern: _authPattern,
        rateLimitPattern: _rateLimitPattern,
        rateLimitOnCleanExit: true,
      );

  @override
  void observeOutput(String stream, String line) {
    if (stream != 'stdout' || usageObserver == null) return;
    final windows = parseRateLimitEvent(line);
    if (windows.isEmpty) return;
    try {
      usageObserver!(windows);
    } on Object {
      // Passive usage telemetry must never fail or interrupt a harness run.
    }
  }

  @override
  TranscriptInterpreter createTranscriptInterpreter() =>
      _ClaudeCodeTranscriptInterpreter();

  /// Parses a headless `rate_limit_event` stdout line into [UsageLimitWindow]s.
  ///
  /// Returns an empty list for any non-matching, malformed, or unrecognized
  /// line; never throws.
  static List<UsageLimitWindow> parseRateLimitEvent(String line) {
    if (!line.contains('rate_limit_event')) return const [];
    final Object? decoded;
    try {
      decoded = jsonDecode(line);
    } on FormatException {
      return const [];
    }
    if (decoded case {
      'type': 'rate_limit_event',
      'rate_limit_info': {'unifiedWindows': final Map<String, Object?> windows},
    }) {
      const mapping = <(String, String, int)>[
        ('five_hour', 'current-session', 300),
        ('seven_day', 'current-week-all-models', 10080),
      ];
      final result = <UsageLimitWindow>[];
      for (final (key, id, minutes) in mapping) {
        if (windows[key]
            case final Map<String, Object?> raw && {'utilization': final num u}
            when u.isFinite) {
          result.add(
            UsageLimitWindow(
              id: id,
              durationMinutes: minutes,
              usedFraction: u.toDouble(),
              resetsAt: _unixSecondsToUtc(raw['resetsAt']),
            ),
          );
        }
      }
      return result;
    }
    return const [];
  }

  static const int _maxEpochMillis = 8640000000000000;

  static DateTime? _unixSecondsToUtc(Object? v) {
    if (v is! num) return null;
    final ms = v * 1000;
    if (!ms.isFinite || ms.abs() > _maxEpochMillis) return null;
    return DateTime.fromMillisecondsSinceEpoch(ms.round(), isUtc: true);
  }
}

/// Claude Code harness, driven over ACP through `claude-agent-acp` (ADR 0033).
final class ClaudeCodeAcpNode extends AcpHarnessNode {
  /// Creates a Claude Code ACP harness node.
  const new({
    required super.processLauncher,
    required super.resultContract,
    required super.agentPromptResolver,
    super.onSessionCatalog,
  });

  @override
  String get typeId => NodeTypeId.claudeCode;

  @override
  HarnessId get harnessId => HarnessId.claudeCode;

  @override
  String get executable => 'claude-agent-acp';

  @override
  List<String> buildLaunchArguments({
    String? resultsDir,
    String? attachmentsDir,
  }) => const <String>[];

  @override
  Future<HiveMcpLaunch> prepareHiveMcp(
    AcpStdioMcpServer server, {
    required String configDir,
  }) async => (
    arguments: const <String>[],
    environment: ClaudeCodeNode._noMcpToolLimit,
    sessionServers: <AcpStdioMcpServer>[server],
  );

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
  Set<String> get bypassModeIds => const <String>{'bypassPermissions'};

  @override
  RegExp get authPattern => ClaudeCodeNode._authPattern;

  @override
  RegExp get rateLimitPattern => ClaudeCodeNode._rateLimitPattern;

  // shortcut: unverified category, update from the #339 findings.
  @override
  String get reasoningLevelCategory => 'thought_level';

  @override
  String? modelFromUsageUpdate(AcpUsageUpdate update) {
    final meta = update.raw['_meta'];
    if (meta is! Map<String, Object?>) return null;
    final model = meta['_claude/model'];
    if (model is! String) return null;
    final trimmed = model.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  @override
  TranscriptInterpreter createTranscriptInterpreter() =>
      _ClaudeCodeTranscriptInterpreter();
}

final class _ClaudeCodeTranscriptInterpreter
    extends JsonLineTranscriptInterpreter {
  final AcpTranscript _acp = AcpTranscript();
  static const Set<String> _hiddenSystemSubtypes = <String>{
    'init',
    'thinking_tokens',
    'hook_started',
    'hook_progress',
    'hook_response',
    'task_started',
    'task_updated',
    'task_progress',
    'task_notification',
    'background_tasks_changed',
  };

  @override
  List<TranscriptEntry>? interpretEvent(JsonMap event, RunLogEntry entry) {
    // Logs stored before ACP hold stream-json events.
    if (event['jsonrpc'] == '2.0') return _acp.interpret(event, entry);
    return switch (event['type']) {
      'system' =>
        _hiddenSystemSubtypes.contains(event['subtype']) ? const [] : null,
      'rate_limit_event' || 'tool_progress' => const [],
      'assistant' => _interpretAssistant(event, entry),
      'user' => _interpretUser(event, entry),
      'result' => _interpretResult(event, entry),
      _ => null,
    };
  }

  List<TranscriptEntry>? _interpretAssistant(JsonMap event, RunLogEntry entry) {
    final content = _messageContent(event);
    if (content == null) {
      return null;
    }

    final isApiError = event['error'] != null;
    final entries = <TranscriptEntry>[];
    for (var i = 0; i < content.length; i++) {
      final block = content[i];
      final id = transcriptEntryId(entry, i);
      if (block is! JsonMap) {
        entries.add(_plainBlock(id, entry, block));
        continue;
      }

      switch (block['type']) {
        case 'text':
          final text = block['text'];
          if (text is! String) {
            entries.add(_plainBlock(id, entry, block));
          } else if (text.isNotEmpty) {
            entries.add(
              isApiError
                  ? TranscriptEntry.error(
                      id: id,
                      firstOffset: entry.offset,
                      lastOffset: entry.offset,
                      message: text,
                    )
                  : TranscriptEntry.agentMessage(
                      id: id,
                      firstOffset: entry.offset,
                      lastOffset: entry.offset,
                      text: text,
                    ),
            );
          }
        case 'thinking':
          final thinking = block['thinking'];
          if (thinking is! String) {
            entries.add(_plainBlock(id, entry, block));
          } else if (thinking.trim().isNotEmpty) {
            entries.add(
              TranscriptEntry.thinking(
                id: id,
                firstOffset: entry.offset,
                lastOffset: entry.offset,
                text: thinking,
              ),
            );
          }
        case 'redacted_thinking':
          break;
        case 'tool_use':
          final name = block['name'];
          if (name is! String) {
            entries.add(_plainBlock(id, entry, block));
            break;
          }
          final input = block['input'];
          entries.add(
            TranscriptEntry.toolCall(
              id: id,
              firstOffset: entry.offset,
              lastOffset: entry.offset,
              name: name,
              input: input is JsonMap ? input : const <String, Object?>{},
              callId: block['id'] as String?,
            ),
          );
        default:
          entries.add(_plainBlock(id, entry, block));
      }
    }
    return entries;
  }

  List<TranscriptEntry>? _interpretUser(JsonMap event, RunLogEntry entry) {
    final content = _messageContent(event);
    if (content == null) {
      return null;
    }

    final entries = <TranscriptEntry>[];
    for (var i = 0; i < content.length; i++) {
      final block = content[i];
      final id = transcriptEntryId(entry, i);
      if (block is! JsonMap) {
        entries.add(_plainBlock(id, entry, block));
        continue;
      }

      switch (block['type']) {
        case 'tool_result':
          entries.add(
            TranscriptEntry.toolResult(
              id: id,
              firstOffset: entry.offset,
              lastOffset: entry.offset,
              output: _toolResultOutput(block['content']),
              callId: block['tool_use_id'] as String?,
              isError: block['is_error'] == true,
            ),
          );
        case 'text':
          final text = block['text'];
          entries.add(
            text is String
                ? TranscriptEntry.plainText(
                    id: id,
                    firstOffset: entry.offset,
                    lastOffset: entry.offset,
                    stream: RunOutputStream.stdout,
                    text: text,
                  )
                : _plainBlock(id, entry, block),
          );
        default:
          entries.add(_plainBlock(id, entry, block));
      }
    }
    return entries;
  }

  List<TranscriptEntry> _interpretResult(JsonMap event, RunLogEntry entry) {
    final rawUsage = event['usage'];
    final usage = rawUsage is JsonMap ? rawUsage : null;
    final costUsd = event['total_cost_usd'];
    final rawDurationMs = event['duration_ms'];
    final rawOutputTokens = usage?['output_tokens'];
    final entries = <TranscriptEntry>[
      TranscriptEntry.finalResult(
        id: transcriptEntryId(entry),
        firstOffset: entry.offset,
        lastOffset: entry.offset,
        status: event['subtype'] as String?,
        durationMs: rawDurationMs is int ? rawDurationMs : null,
        costUsd: costUsd is num ? costUsd.toDouble() : null,
        inputTokens: _sumInputTokens(usage),
        outputTokens: rawOutputTokens is int ? rawOutputTokens : null,
      ),
    ];

    if (event['is_error'] == true) {
      var errorIndex = 1;
      final errors = event['errors'];
      if (errors is List<Object?>) {
        for (final message in errors) {
          if (message is String && message.isNotEmpty) {
            entries.add(
              TranscriptEntry.error(
                id: transcriptEntryId(entry, errorIndex++),
                firstOffset: entry.offset,
                lastOffset: entry.offset,
                message: message,
              ),
            );
          }
        }
      }
      if (errorIndex == 1) {
        final resultText = event['result'];
        if (resultText is String && resultText.isNotEmpty) {
          entries.add(
            TranscriptEntry.error(
              id: transcriptEntryId(entry, 1),
              firstOffset: entry.offset,
              lastOffset: entry.offset,
              message: resultText,
            ),
          );
        }
      }
    }

    return entries;
  }

  static List<Object?>? _messageContent(JsonMap event) {
    final message = event['message'];
    if (message is! JsonMap) {
      return null;
    }
    final content = message['content'];
    return content is List<Object?> ? content : null;
  }

  static TranscriptEntry _plainBlock(
    String id,
    RunLogEntry entry,
    Object? block,
  ) => TranscriptEntry.plainText(
    id: id,
    firstOffset: entry.offset,
    lastOffset: entry.offset,
    stream: RunOutputStream.stdout,
    text: jsonEncode(block),
  );

  static String _toolResultOutput(Object? content) {
    if (content is String) {
      return content;
    }
    if (content is List<Object?>) {
      final parts = <String>[];
      for (final part in content) {
        if (part is JsonMap && part['type'] == 'text') {
          final text = part['text'];
          if (text is String) {
            parts.add(text);
          }
        }
      }
      if (parts.isNotEmpty) {
        return parts.join('\n');
      }
    }
    return content == null ? '' : jsonEncode(content);
  }

  static int? _sumInputTokens(JsonMap? usage) {
    if (usage == null) {
      return null;
    }
    const keys = <String>[
      'input_tokens',
      'cache_creation_input_tokens',
      'cache_read_input_tokens',
    ];
    var sum = 0;
    var hasAny = false;
    for (final key in keys) {
      final value = usage[key];
      if (value is int) {
        sum += value;
        hasAny = true;
      }
    }
    return hasAny ? sum : null;
  }
}
