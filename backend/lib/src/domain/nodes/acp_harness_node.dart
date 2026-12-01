import 'dart:async';
import 'dart:convert';

import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/nodes/acp_log_filter.dart';
import 'package:agentic_hive_backend/src/domain/nodes/acp_permission_policy.dart';
import 'package:agentic_hive_backend/src/domain/nodes/harness_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_execution_context.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/version.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

const String _askHumanNote =
    '## Questions\n'
    'Do not use native question tools; to ask the human, call `ask_human` on '
    'the `hive` MCP server.';

/// How one ACP session ended: a typed `failure`, or the process result the
/// `HarnessNode` template understands, with an optional `note` for its stderr.
typedef _Turn = ({Failure? failure, int exitCode, bool timedOut, String? note});

/// Template Method base for harnesses driven over the Agent Client Protocol
/// (ADR 0033).
///
/// One attempt is one process and one session. The prompt travels in
/// `session/prompt`, and the attempt ends only after the process tree is
/// confirmed dead. A turn that ends with a prompt response counts as exit code
/// 0, so success still comes from the result contract (ADR 0003).
abstract base class AcpHarnessNode extends HarnessNode {
  /// Creates an ACP harness node.
  const new({
    required this.processLauncher,
    required super.resultContract,
    required super.agentPromptResolver,
  });

  static const int _maxStderrLength = 1024 * 1024;
  static const Duration _drainTimeout = Duration(seconds: 2);
  static const int _authRequiredCode = -32000;

  /// Starts the agent process of each attempt.
  final DuplexProcessLauncher processLauncher;

  /// Executable that speaks ACP over stdin and stdout.
  String get executable;

  /// Arguments that start [executable] in ACP mode.
  List<String> buildLaunchArguments({
    String? resultsDir,
    String? attachmentsDir,
  });

  /// Values of the `mode` config option that skip permission requests.
  Set<String> get bypassModeIds;

  /// Matches messages that mean the user must sign in.
  RegExp get authPattern;

  /// Matches messages that mean a rate limit or an exhausted quota.
  RegExp get rateLimitPattern;

  /// Reports settings in [config] this harness cannot apply.
  void reportUnsupportedConfig(HarnessNodeConfig config, String runId) {}

  @override
  HarnessOutputAnalysis parseOutput(ProcessExecutionResult result) =>
      analyzeCliOutput(
        result,
        authPattern: authPattern,
        rateLimitPattern: rateLimitPattern,
        rateLimitOnCleanExit: true,
      );

  @override
  Future<Result<ProcessExecutionResult>> runHarness(
    NodeExecutionContext context, {
    required String workingDirectory,
    required String prompt,
    String? mcpConfigPath,
    String? resultFilePath,
    String? mcpCommand,
    List<String> mcpArguments = const <String>[],
    Future<ResultContractReport>? onMcpReportAccepted,
    Map<String, String> environment = const <String, String>{},
    List<String> allowedTools = const <String>[],
    List<String> deniedTools = const <String>[],
  }) async {
    final config = HarnessNodeConfig.fromJson(context.config);
    reportUnsupportedConfig(config, context.runId);
    final directories = accessDirectories(context, resultFilePath);
    final started = await processLauncher.start(
      ProcessInvocation(
        executable: executable,
        arguments: <String>[
          ...buildLaunchArguments(
            resultsDir: directories.resultsDir,
            attachmentsDir: directories.attachmentsDir,
          ),
          ...config.extraArgs,
        ],
        workingDirectory: workingDirectory,
        environment: environment,
        runId: context.runId,
        nodeId: context.nodeId,
      ),
    );
    if (started case FailureResult<DuplexProcess>(:final failure)) {
      return FailureResult(failure);
    }
    final process = started.valueOrNull!;
    final tools = HarnessNode.resolveToolLists(
      allowedTools: allowedTools,
      deniedTools: deniedTools,
    );

    final client = AcpClient(
      input: process.stdout,
      output: process.stdin,
      onAgentRequest: (request) => switch (request) {
        AcpPermissionRequest() => answerPermission(
          request,
          fullPermissions: context.fullPermissions,
          allowedTools: tools.allowed,
          deniedTools: tools.denied,
          resultsDir: directories.resultsDir,
        ),
        AcpQuestionRequest() => AcpQuestionRequest.declined(),
        AcpOtherRequest() => throw AcpRpcError.methodNotFound(request.method),
      },
    );
    // Subscribed before the first request: broadcast streams drop early lines.
    final logFilter = AcpLogFilter();
    final linesLogged = client.rawLines.forEach((raw) {
      final line = logFilter.filter(raw);
      if (line != null) context.onOutput?.call('stdout', line);
    });
    final stderr = StringBuffer();
    final stderrDone = Completer<void>();
    final stderrLines = const Utf8Decoder(allowMalformed: true)
        .bind(process.stderr)
        .transform(const LineSplitter())
        .listen(
          (line) {
            context.onOutput?.call('stderr', line);
            if (stderr.length + line.length < _maxStderrLength) {
              stderr.writeln(line);
            }
          },
          onError: (Object _) {},
          onDone: stderrDone.complete,
        );

    try {
      final timeoutSeconds = config.timeoutSeconds;
      final turn = await _driveSession(
        context,
        client: client,
        process: process,
        workingDirectory: workingDirectory,
        prompt: '$prompt\n\n$_askHumanNote',
        mcpServers: <AcpStdioMcpServer>[
          if (mcpCommand != null)
            AcpStdioMcpServer(
              name: 'hive',
              command: mcpCommand,
              args: mcpArguments,
              env: environment,
            ),
        ],
        timeout: timeoutSeconds != null
            ? Duration(seconds: timeoutSeconds)
            : null,
      );

      // Never by closing stdin: only the confirmed tree kill ends an attempt.
      final killed = await process.killTree();
      if (killed case FailureResult<void>(:final failure)) {
        return FailureResult(failure);
      }
      await stderrDone.future.timeout(_drainTimeout, onTimeout: () {});

      final note = turn.note;
      if (note != null) context.onOutput?.call('stderr', note);
      final failure = turn.failure;
      if (failure != null) return FailureResult(failure);
      return Success(
        ProcessExecutionResult(
          exitCode: turn.exitCode,
          stderr: '$stderr${note ?? ''}',
          timedOut: turn.timedOut,
        ),
      );
    } finally {
      // A no-op unless something above threw.
      await process.killTree();
      await client.close();
      await linesLogged;
      await stderrLines.cancel();
    }
  }

  Future<_Turn> _driveSession(
    NodeExecutionContext context, {
    required AcpClient client,
    required DuplexProcess process,
    required String workingDirectory,
    required String prompt,
    required List<AcpStdioMcpServer> mcpServers,
    required Duration? timeout,
  }) async {
    Future<void> converse() async {
      await client.initialize(
        clientName: 'agentic-hive',
        clientVersion: backendVersion,
      );
      final session = await client.newSession(
        cwd: workingDirectory,
        mcpServers: mcpServers,
      );
      if (context.fullPermissions) {
        await _selectBypassMode(client, session);
      }
      await client.prompt(sessionId: session.sessionId, text: prompt);
    }

    // A child of the agent can hold stdout open after the agent exits, so the
    // exit also ends the connection, once the buffered output was read.
    unawaited(
      process.exitCode.then((_) async {
        await client.done.timeout(_drainTimeout, onTimeout: () {});
        await client.close();
      }),
    );

    try {
      final conversation = converse();
      await (timeout == null ? conversation : conversation.timeout(timeout));
      return (failure: null, exitCode: 0, timedOut: false, note: null);
    } on TimeoutException {
      return (failure: null, exitCode: -1, timedOut: true, note: null);
    } on AcpConnectionClosed {
      final code = await process.exitCode.timeout(
        _drainTimeout,
        onTimeout: () => 1,
      );
      return (
        failure: null,
        exitCode: code == 0 ? 1 : code,
        timedOut: false,
        note: 'ACP agent exited before the prompt response.',
      );
    } on AcpRpcError catch (error) {
      return await _mapError(context, error);
    }
  }

  Future<void> _selectBypassMode(
    AcpClient client,
    AcpNewSessionResult session,
  ) async {
    for (final option in session.configOptions) {
      if (option.category != 'mode') continue;
      for (final value in option.values) {
        if (!bypassModeIds.contains(value.value)) continue;
        await client.setConfigOption(
          sessionId: session.sessionId,
          configId: option.id,
          value: value.value,
        );
        return;
      }
    }
  }

  Future<_Turn> _mapError(
    NodeExecutionContext context,
    AcpRpcError error,
  ) async {
    final text =
        'ACP error ${error.code}: ${error.message} ${jsonEncode(error.data)}';
    Failure? failure;
    var exitCode = 1;
    if (error.code == _authRequiredCode || authPattern.hasMatch(text)) {
      failure = HarnessAuthenticationFailure(text, harnessType: typeId);
    } else if (rateLimitPattern.hasMatch(text)) {
      // An accepted report wins over a rate limit: the turn counts as ended.
      if ((await resultContract.readReport(context)).valueOrNull != null) {
        exitCode = 0;
      } else {
        failure = HarnessRateLimitFailure(text, harnessType: typeId);
      }
    }
    return (failure: failure, exitCode: exitCode, timedOut: false, note: text);
  }
}
