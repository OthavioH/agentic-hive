import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/acp_harness_profile.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_repository.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_trace.dart';
import 'package:agentic_hive_backend/src/domain/nodes/acp_log_filter.dart';
import 'package:agentic_hive_backend/src/domain/nodes/acp_permission_policy.dart';
import 'package:agentic_hive_backend/src/domain/nodes/harness_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_execution_context.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/version.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

/// Note appended to the first prompt of ACP sessions instructing the agent to
/// use `ask_human` on the `hive` MCP server instead of native question tools.
const String acpAskHumanNote =
    '## Questions\n'
    'Do not use native question tools; to ask the human, call `ask_human` on '
    'the `hive` MCP server. Send every question of a round in one call as '
    '`questions: [{question, suggestions?}]` (1 to 10 questions, up to 10 '
    'suggested answers each); `question`/`options` still works for a single '
    'question.';

/// How one ACP session ended: a typed `failure`, or the process result the
/// `HarnessNode` template understands, with an optional `note` for its stderr.
typedef _Turn = ({Failure? failure, int exitCode, bool timedOut, String? note});

/// The agent refused the configured Model.
final class AcpModelRejected implements Exception {
  /// Creates a model-rejected exception with [message].
  const new(this.message);

  /// Explanation of why the model was rejected.
  final String message;
}

/// The node timeout of one attempt. Time spent waiting for a human to answer a
/// permission request does not count (ADR 0034).
final class _Deadline {
  new(this._total) {
    _resume();
  }

  final Duration? _total;
  final Stopwatch _spent = Stopwatch();
  final Completer<void> _expired = Completer<void>();
  Timer? _timer;
  int _holds = 0;
  bool _cancelled = false;

  /// Completes once the time is used up; never without a total.
  Future<void> get expired => _expired.future;

  /// Stops the clock until the matching [release].
  void hold() {
    if (_holds++ > 0) return;
    _spent.stop();
    _timer?.cancel();
  }

  void release() {
    if (--_holds == 0) _resume();
  }

  /// Stops the clock for good.
  void cancel() {
    _cancelled = true;
    _timer?.cancel();
  }

  void _resume() {
    final total = _total;
    if (total == null || _cancelled || _expired.isCompleted) return;
    _spent.start();
    _timer = Timer(total - _spent.elapsed, _expired.complete);
  }
}

/// Template Method base for harnesses driven over the Agent Client Protocol
/// (ADR 0033).
///
/// One attempt is one process and one session. The prompt travels in
/// `session/prompt`, and the attempt ends only after the process tree is
/// confirmed dead. A turn that ends with a prompt response counts as exit code
/// 0, so success still comes from the result contract (ADR 0003).
abstract base class AcpHarnessNode extends HarnessNode
    implements AcpHarnessProfile {
  /// Creates an ACP harness node.
  const new({
    required this.processLauncher,
    required super.resultContract,
    required super.agentPromptResolver,
    this.onSessionCatalog,
  });

  /// Called with the catalog built from a `session/new` response when a model
  /// option is present.
  final void Function(ModelCatalog catalog)? onSessionCatalog;

  static const int _maxStderrLength = 1024 * 1024;
  static const Duration _drainTimeout = Duration(seconds: 2);
  static const Duration _probeTimeout = Duration(seconds: 60);
  static const int _authRequiredCode = -32000;
  static final Logger _catalogLog = Logger('model_catalog');

  /// How long a cancelled turn may take to end before the tree kill.
  static const Duration _cancelGrace = Duration(seconds: 3);

  /// Starts the agent process of each attempt.
  @override
  final DuplexProcessLauncher processLauncher;

  /// Harness named in this node's permission request pauses.
  @override
  HarnessId get harnessId;

  /// Executable that speaks ACP over stdin and stdout.
  @override
  String get executable;

  /// Arguments that start [executable] in ACP mode.
  @override
  List<String> buildLaunchArguments({
    String? resultsDir,
    String? attachmentsDir,
  });

  @override
  String get askHumanNote => acpAskHumanNote;

  @override
  String get subagentMcpServerNote => '';

  /// Folders sent as `session/new` `additionalDirectories`; empty when the
  /// launch arguments already grant them (`--add-dir`).
  @override
  List<String> buildAdditionalDirectories({
    String? resultsDir,
    String? attachmentsDir,
  }) => const <String>[];

  /// Values of the `mode` config option that skip permission requests.
  Set<String> get bypassModeIds;

  /// Matches messages that mean the user must sign in.
  RegExp get authPattern;

  /// Matches messages that mean a rate limit or an exhausted quota.
  @override
  RegExp get rateLimitPattern;

  /// Category of the config option that sets the reasoning level (ADR 0033),
  /// one of [AcpConfigOption.knownCategories].
  String get reasoningLevelCategory;

  @override
  HarnessOutputAnalysis parseOutput(ProcessExecutionResult result) =>
      analyzeCliOutput(
        result,
        authPattern: authPattern,
        rateLimitPattern: rateLimitPattern,
        rateLimitOnCleanExit: true,
      );

  @override
  String? get modelCatalogExecutable => executable;

  @override
  String? modelFromUsageUpdate(AcpUsageUpdate update) => null;

  @override
  Future<ModelCatalogResponse> readModelCatalog({
    required String workingDirectory,
    Duration timeout = _probeTimeout,
    ModelCatalogTrace? trace,
  }) => _runProbe(
    workingDirectory: workingDirectory,
    timeout: timeout,
    trace: trace,
    action: (client) =>
        _probeCatalog(client, workingDirectory: workingDirectory, trace: trace),
    onUnavailable: (reason, message) => ModelCatalogResponse.unavailable(
      nodeType: typeId,
      reason: reason,
      message: message,
    ),
  );

  @override
  Future<ModelEffortsResponse> readModelEfforts({
    required String modelId,
    required String workingDirectory,
    Duration timeout = _probeTimeout,
    ModelCatalogTrace? trace,
  }) => _runProbe(
    workingDirectory: workingDirectory,
    timeout: timeout,
    trace: trace,
    action: (client) => _probeEfforts(
      client,
      modelId: modelId,
      workingDirectory: workingDirectory,
      trace: trace,
    ),
    onUnavailable: (reason, message) => ModelEffortsResponse.unavailable(
      nodeType: typeId,
      modelId: modelId,
      reason: reason,
      message: message,
    ),
  );

  Future<T> _runProbe<T>({
    required String workingDirectory,
    required Duration timeout,
    required ModelCatalogTrace? trace,
    required Future<T> Function(AcpClient client) action,
    required T Function(ModelCatalogUnavailableReason reason, String message)
    onUnavailable,
  }) async {
    trace?.source = ModelCatalogSource.acp;
    trace?.executable = executable;
    final spawnStopwatch = Stopwatch()..start();
    final started = await processLauncher.start(
      ProcessInvocation(
        executable: executable,
        arguments: buildLaunchArguments(),
        workingDirectory: workingDirectory,
        runId: 'model-catalog',
        nodeId: typeId,
      ),
    );
    final name = harnessId.displayName;
    if (started case FailureResult<DuplexProcess>(:final failure)) {
      _catalogLog.fine(
        'Failed to start model catalog probe for $typeId: ${failure.message}',
      );
      return onUnavailable(
        ModelCatalogUnavailableReason.probeFailed,
        'Agentic Hive could not start $name. Check that $name opens in a '
        'terminal, then refresh.',
      );
    }
    trace?.phasesMs['spawnMs'] = spawnStopwatch.elapsedMilliseconds;
    final process = started.valueOrNull!;
    final client = AcpClient(
      input: process.stdout,
      output: process.stdin,
      onAgentRequest: (request) => switch (request) {
        AcpPermissionRequest() => AcpPermissionRequest.cancelled(),
        AcpQuestionRequest() => AcpQuestionRequest.declined(),
        AcpOtherRequest() => throw AcpRpcError.methodNotFound(request.method),
      },
    );
    final stderr = StringBuffer();
    final stderrLines = const Utf8Decoder(allowMalformed: true)
        .bind(process.stderr)
        .transform(const LineSplitter())
        .listen((line) {
          if (stderr.length + line.length < _maxStderrLength) {
            stderr.writeln(line);
          }
        }, onError: (Object _) {});

    try {
      return await action(client).timeout(timeout);
    } on AcpRpcError catch (error) {
      final text = _errorText(error);
      final isAuth = _isAuthError(error, text);
      _catalogLog.fine('Model catalog probe RPC error for $typeId: $text');
      return onUnavailable(
        isAuth
            ? ModelCatalogUnavailableReason.notSignedIn
            : ModelCatalogUnavailableReason.probeFailed,
        isAuth
            ? '$name is not signed in. Sign in to $name in a terminal, then '
                  'refresh.'
            : '$name could not list its models. Refresh to try again.',
      );
    } on AcpConnectionClosed {
      final stderrText = '$stderr';
      final lastLine = _lastNonEmptyLine(stderrText);
      _catalogLog.fine(
        'Model catalog probe connection closed for $typeId'
        '${lastLine == null ? '' : ': $lastLine'}',
      );
      if (authPattern.hasMatch(stderrText)) {
        return onUnavailable(
          ModelCatalogUnavailableReason.notSignedIn,
          '$name is not signed in. Sign in to $name in a terminal, then '
          'refresh.',
        );
      }
      return onUnavailable(
        ModelCatalogUnavailableReason.probeFailed,
        '$name closed before it listed its models. Check that $name opens '
        'in a terminal, then refresh.',
      );
    } on TimeoutException {
      _catalogLog.fine(
        'Model catalog probe timed out after ${timeout.inSeconds} s for '
        '$typeId',
      );
      return onUnavailable(
        ModelCatalogUnavailableReason.probeFailed,
        '$name did not answer within ${timeout.inSeconds} seconds. '
        'Refresh to try again.',
      );
    } on Exception catch (error) {
      _catalogLog.fine('Model catalog probe failed for $typeId: $error');
      return onUnavailable(
        ModelCatalogUnavailableReason.probeFailed,
        '$name could not list its models. Refresh to try again.',
      );
    } finally {
      final killed = await process.killTree();
      if (killed case FailureResult<void>(:final failure)) {
        _catalogLog.warning(
          'Failed to kill model catalog probe tree for $typeId: '
          '${failure.message}',
        );
      }
      await client.close();
      await stderrLines.cancel();
    }
  }

  Future<ModelCatalogResponse> _probeCatalog(
    AcpClient client, {
    required String workingDirectory,
    ModelCatalogTrace? trace,
  }) async {
    final session = await _openProbeSession(
      client,
      workingDirectory: workingDirectory,
      trace: trace,
    );

    final catalog = catalogFromConfigOptions(session.configOptions);
    if (catalog == null) {
      return ModelCatalogResponse.unavailable(
        nodeType: typeId,
        reason: ModelCatalogUnavailableReason.empty,
        message:
            '${harnessId.displayName} did not report any models. Type the '
            'model and effort yourself.',
      );
    }

    return ModelCatalogResponse.available(catalog: catalog);
  }

  /// Builds a [ModelCatalog] from a `session/new` response's [options], or
  /// returns `null` when no model option is present or it has no values.
  ModelCatalog? catalogFromConfigOptions(List<AcpConfigOption> options) {
    final modelOption = options.where((o) => o.category == 'model').firstOrNull;
    if (modelOption == null || modelOption.values.isEmpty) {
      return null;
    }

    final defaultLevels = _extractEffortLevels(options);
    final defaultId = modelOption.currentValue;
    final models = [
      for (final value in modelOption.values)
        if (defaultId != null && value.value == defaultId)
          CatalogModel(
            id: value.value,
            label: value.name,
            levels: defaultLevels,
          )
        else
          CatalogModel(id: value.value, label: value.name, levelsKnown: false),
    ];

    return ModelCatalog(
      nodeType: typeId,
      defaultModelId: defaultId,
      models: models,
    );
  }

  @override
  Future<List<AcpAvailableCommand>> readAvailableCommands({
    required String workingDirectory,
    Duration timeout = const Duration(seconds: 15),
    Duration waitForCommands = const Duration(seconds: 3),
    Duration settle = const Duration(milliseconds: 100),
  }) => _runProbe<List<AcpAvailableCommand>>(
    workingDirectory: workingDirectory,
    timeout: timeout,
    trace: null,
    action: (client) => _probeCommands(
      client,
      workingDirectory: workingDirectory,
      waitForCommands: waitForCommands,
      settle: settle,
    ),
    onUnavailable: (_, _) => const <AcpAvailableCommand>[],
  );

  @override
  void reportSessionCatalog(List<AcpConfigOption> options) {
    final catalog = catalogFromConfigOptions(options);
    if (catalog != null) onSessionCatalog?.call(catalog);
  }

  Future<ModelEffortsResponse> _probeEfforts(
    AcpClient client, {
    required String modelId,
    required String workingDirectory,
    ModelCatalogTrace? trace,
  }) async {
    final session = await _openProbeSession(
      client,
      workingDirectory: workingDirectory,
      trace: trace,
    );

    final modelOption = session.configOptions
        .where((o) => o.category == 'model')
        .firstOrNull;
    if (modelOption == null || modelOption.values.isEmpty) {
      return ModelEffortsResponse.unavailable(
        nodeType: typeId,
        modelId: modelId,
        reason: ModelCatalogUnavailableReason.empty,
        message:
            '${harnessId.displayName} did not report any models. Type the '
            'model and effort yourself.',
      );
    }

    final effortStopwatch = Stopwatch()..start();
    final updated = await client.setConfigOption(
      sessionId: session.sessionId,
      configId: modelOption.id,
      value: modelId,
    );
    trace?.phasesMs['effortMs'] = effortStopwatch.elapsedMilliseconds;

    return ModelEffortsResponse.available(
      nodeType: typeId,
      modelId: modelId,
      levels: _extractEffortLevels(updated),
    );
  }

  Future<List<AcpAvailableCommand>> _probeCommands(
    AcpClient client, {
    required String workingDirectory,
    required Duration waitForCommands,
    required Duration settle,
  }) async {
    List<AcpAvailableCommand>? latest;
    final firstUpdate = Completer<void>();
    final sub = client.updates.listen((update) {
      if (update is AcpAvailableCommandsUpdate) {
        latest = update.commands;
        if (!firstUpdate.isCompleted) firstUpdate.complete();
      }
    });
    try {
      await _openProbeSession(client, workingDirectory: workingDirectory);
      if (latest == null) {
        await firstUpdate.future.timeout(waitForCommands, onTimeout: () {});
      }
      if (latest != null && settle > Duration.zero) {
        await Future<void>.delayed(settle);
      }
      return latest ?? const <AcpAvailableCommand>[];
    } finally {
      await sub.cancel();
    }
  }

  Future<AcpNewSessionResult> _openProbeSession(
    AcpClient client, {
    required String workingDirectory,
    ModelCatalogTrace? trace,
  }) async {
    final initStopwatch = Stopwatch()..start();
    await client.initialize(
      clientName: 'agentic-hive',
      clientVersion: backendVersion,
    );
    trace?.phasesMs['initializeMs'] = initStopwatch.elapsedMilliseconds;

    final sessionStopwatch = Stopwatch()..start();
    final session = await client.newSession(cwd: workingDirectory);
    trace?.phasesMs['sessionNewMs'] = sessionStopwatch.elapsedMilliseconds;
    return session;
  }

  List<EffortLevel> _extractEffortLevels(List<AcpConfigOption> configOptions) {
    final levelOption = configOptions
        .where((o) => o.category == reasoningLevelCategory)
        .firstOrNull;
    return [
      if (levelOption != null)
        for (final level in levelOption.values)
          EffortLevel(id: level.value, label: level.name),
    ];
  }

  static String? _lastNonEmptyLine(String text) {
    final lines = const LineSplitter().convert(text);
    for (var i = lines.length - 1; i >= 0; i--) {
      final trimmed = lines[i].trim();
      if (trimmed.isNotEmpty) return trimmed;
    }
    return null;
  }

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
    if (context.cancelSignal?.isRequested ?? false) {
      return const FailureResult(
        NodeExecutionFailure(
          'The run was cancelled before the ACP session started.',
        ),
      );
    }
    final config = HarnessNodeConfig.fromJson(context.config);
    final directories = accessDirectories(context, resultFilePath);
    final HiveMcpLaunch? hiveMcp;
    try {
      hiveMcp = mcpCommand == null || mcpConfigPath == null
          ? null
          : await prepareHiveMcp(
              AcpStdioMcpServer(
                name: 'hive',
                command: mcpCommand,
                args: mcpArguments,
                env: environment,
              ),
              configDir: p.dirname(mcpConfigPath),
            );
    } on FileSystemException catch (error) {
      return FailureResult(
        NodeExecutionFailure(
          'Could not prepare the hive MCP server: ${error.message}',
          cause: error,
        ),
      );
    }
    final started = await processLauncher.start(
      ProcessInvocation(
        executable: executable,
        arguments: <String>[
          ...buildLaunchArguments(
            resultsDir: directories.resultsDir,
            attachmentsDir: directories.attachmentsDir,
          ),
          ...?hiveMcp?.arguments,
          ...config.extraArgs,
        ],
        workingDirectory: workingDirectory,
        environment: <String, String>{...environment, ...?hiveMcp?.environment},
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

    final timeoutSeconds = config.timeoutSeconds;
    final deadline = _Deadline(
      timeoutSeconds != null ? Duration(seconds: timeoutSeconds) : null,
    );
    // Completed once no choice can reach the agent any more.
    final abandoned = Completer<void>();
    void abandon() {
      if (!abandoned.isCompleted) abandoned.complete();
    }

    FutureOr<Map<String, Object?>> decide(AcpPermissionRequest request) {
      final reply = answerPermission(
        request,
        fullPermissions: context.fullPermissions,
        allowedTools: tools.allowed,
        deniedTools: tools.denied,
        resultsDir: directories.resultsDir,
      );
      if (reply != null) return reply;
      final ask = context.requestPermission;
      if (ask == null) return rejectPermission(request);
      if (abandoned.isCompleted) return AcpPermissionRequest.cancelled();
      return _askHuman(
        () => ask(toPermissionRequest(request, harness: harnessId)),
        deadline: deadline,
        abandoned: abandoned.future,
      );
    }

    final client = AcpClient(
      input: process.stdout,
      output: process.stdin,
      onAgentRequest: (request) => switch (request) {
        AcpPermissionRequest() => decide(request),
        AcpQuestionRequest() => AcpQuestionRequest.declined(),
        AcpOtherRequest() => throw AcpRpcError.methodNotFound(request.method),
      },
    );
    // Subscribed before the first request: broadcast streams drop early
    // lines.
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
    // `settled` lets the engine go on to its own kill once the turn is over.
    final stop = Completer<void>();
    final settled = Completer<void>();
    final unregister = context.cancelSignal?.onCancel(() {
      stop.complete();
      return settled.future;
    });

    try {
      final turn =
          await _driveSession(
            context,
            config: config,
            client: client,
            process: process,
            workingDirectory: workingDirectory,
            prompt: '$prompt\n\n$askHumanNote',
            mcpServers: hiveMcp?.sessionServers ?? const <AcpStdioMcpServer>[],
            additionalDirectories: buildAdditionalDirectories(
              resultsDir: directories.resultsDir,
              attachmentsDir: directories.attachmentsDir,
            ),
            deadline: deadline,
            stop: stop.future,
            onCancel: abandon,
          ).whenComplete(() {
            abandon();
            settled.complete();
          });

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
      unregister?.call();
      deadline.cancel();
      // A no-op unless something above threw.
      await process.killTree();
      await client.close();
      await linesLogged;
      await stderrLines.cancel();
    }
  }

  /// The reply carrying the human's choice, or `cancelled` when the pause or
  /// the turn ends first.
  Future<Map<String, Object?>> _askHuman(
    Future<Result<String>> Function() ask, {
    required _Deadline deadline,
    required Future<void> abandoned,
  }) async {
    deadline.hold();
    try {
      final choice = await Future.any(<Future<Result<String>?>>[
        ask(),
        abandoned.then((_) => null),
      ]);
      return choice is Success<String>
          ? AcpPermissionRequest.selected(choice.value)
          : AcpPermissionRequest.cancelled();
    } finally {
      deadline.release();
    }
  }

  /// Launches the ACP agent process, initializes the session, configures it,
  /// and runs the prompt until completion, cancellation, or error.
  Future<_Turn> _driveSession(
    NodeExecutionContext context, {
    required HarnessNodeConfig config,
    required AcpClient client,
    required DuplexProcess process,
    required String workingDirectory,
    required String prompt,
    required List<AcpStdioMcpServer> mcpServers,
    required List<String> additionalDirectories,
    required _Deadline deadline,
    required Future<void> stop,
    required void Function() onCancel,
  }) async {
    String? sessionId;
    var stopping = false;

    Future<void> converse() async {
      await client.initialize(
        clientName: 'agentic-hive',
        clientVersion: backendVersion,
      );
      final session = await client.newSession(
        cwd: workingDirectory,
        mcpServers: mcpServers,
        additionalDirectories: additionalDirectories,
      );
      sessionId = session.sessionId;
      reportSessionCatalog(session.configOptions);
      await configureSession(
        client,
        session,
        model: config.model,
        effort: config.effort,
        fullPermissions: context.fullPermissions,
        warn: (message) =>
            context.onOutput?.call('stderr', 'Warning: $message'),
      );
      if (stopping) return;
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

    final conversation = converse();

    // The caller kills the tree afterwards, whether the agent obeyed or not.
    Future<void> cancelTurn() async {
      stopping = true;
      final id = sessionId;
      if (id == null) return;
      client.cancel(id);
      // ACP: pending permission requests answer `cancelled` after the cancel.
      onCancel();
      try {
        await conversation.timeout(_cancelGrace);
      } on Exception {
        // The turn did not end cleanly; the tree kill ends it.
      }
    }

    try {
      final cancelled = await Future.any(<Future<bool>>[
        conversation.then((_) => false),
        stop.then((_) => true),
        deadline.expired.then(
          (_) => throw TimeoutException('The node timed out.'),
        ),
      ]);
      if (!cancelled) {
        return (failure: null, exitCode: 0, timedOut: false, note: null);
      }
      await cancelTurn();
      return (
        failure: const NodeExecutionFailure('ACP session cancelled.'),
        exitCode: 1,
        timedOut: false,
        note: null,
      );
    } on TimeoutException {
      await cancelTurn();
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
    } on AcpModelRejected catch (rejected) {
      return (
        failure: NodeExecutionFailure(rejected.message),
        exitCode: 1,
        timedOut: false,
        note: rejected.message,
      );
    }
  }

  /// Sets the Model, then the Effort, then bypass mode when [fullPermissions]
  /// is true, so an explicit Effort wins over a level carried by the model id.
  @override
  Future<List<AcpConfigOption>> configureSession(
    AcpClient client,
    AcpNewSessionResult session, {
    required bool fullPermissions,
    required void Function(String message) warn,
    String? model,
    String? effort,
  }) async {
    var options = session.configOptions;

    final trimmedModel = model?.trim() ?? '';
    if (trimmedModel.isNotEmpty) {
      final option = options.where((o) => o.category == 'model').firstOrNull;
      if (option == null) {
        warn(
          'Model "$trimmedModel" ignored: the harness offers no model option.',
        );
      } else {
        // Not checked against the offered values: the agent may accept aliases.
        try {
          options = await client.setConfigOption(
            sessionId: session.sessionId,
            configId: option.id,
            value: trimmedModel,
          );
        } on AcpRpcError catch (error) {
          final text = _errorText(error);
          if (_isAuthError(error, text) || rateLimitPattern.hasMatch(text)) {
            rethrow;
          }
          final offered = option.values.map((v) => v.value).join(', ');
          throw AcpModelRejected(
            'Model "$trimmedModel" was rejected by the harness: '
            '${error.message}. '
            'Offered models: ${offered.isEmpty ? 'none' : offered}.',
          );
        }
      }
    }

    final trimmedEffort = effort?.trim() ?? '';
    if (trimmedEffort.isNotEmpty) {
      // The levels depend on the model, so they come from the latest options.
      final levels = options
          .where((o) => o.category == reasoningLevelCategory)
          .firstOrNull;
      if (levels == null || levels.values.isEmpty) {
        warn(
          'Effort "$trimmedEffort" ignored: the model offers no reasoning '
          'levels.',
        );
      } else {
        final offered = <String>[for (final v in levels.values) v.value];
        if (!offered.contains(trimmedEffort)) {
          warn(
            'Effort "$trimmedEffort" is not offered '
            '(offered: ${offered.join(', ')}); Effort ignored.',
          );
        } else {
          options = await client.setConfigOption(
            sessionId: session.sessionId,
            configId: levels.id,
            value: trimmedEffort,
          );
        }
      }
    }

    if (fullPermissions) {
      await _selectBypassMode(client, session);
    }
    return options;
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

  static String _errorText(AcpRpcError error) =>
      'ACP error ${error.code}: ${error.message} ${jsonEncode(error.data)}';

  bool _isAuthError(AcpRpcError error, String text) =>
      error.code == _authRequiredCode || authPattern.hasMatch(text);

  Future<_Turn> _mapError(
    NodeExecutionContext context,
    AcpRpcError error,
  ) async {
    final text = _errorText(error);
    Failure? failure;
    var exitCode = 1;
    if (_isAuthError(error, text)) {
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
