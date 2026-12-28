import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_mcp_manager.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/domain/runs/process_tree_killer.dart';
import 'package:agentic_hive_backend/src/logging/log_event.dart';
import 'package:agentic_hive_backend/src/util/ids.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';

/// Default maximum time a browser-based MCP server sign-in attempt may wait
/// before being terminated.
const defaultMcpSignInTimeout = Duration(minutes: 5);

/// Maximum number of bytes retained solely in-memory while scanning CLI output
/// for static, non-secret failure hints.
///
/// The buffer is never logged, persisted, emitted, or echoed to clients.
const int _maxOutputHintBytes = 4096;

/// Manages asynchronous browser-based MCP server sign-in subprocesses
/// (ADR 0009, ADR 0012, ADR 0047).
abstract interface class HarnessMcpSignInService {
  /// Broadcast stream of sign-in state transitions.
  Stream<McpSignInState> get updates;

  /// Returns active and latest completed sign-in states for [harnessId].
  List<McpSignInState> listStates(HarnessId harnessId);

  /// Launches the harness CLI's browser sign-in flow for [serverName].
  ///
  /// When [chatId] is provided, the working directory is resolved from that
  /// chat's target folder on the backend (never from an arbitrary client path).
  Future<Result<McpSignInState>> startSignIn(
    HarnessId harnessId,
    String serverName, {
    String? chatId,
  });

  /// Requests cancellation of the active sign-in for [harnessId]/[serverName].
  ///
  /// Returns [McpSignInStatus.cancelled] only after confirming that the
  /// subprocess tree has exited; otherwise returns
  /// [McpSignInStatus.cancelUncertain] (ADR 0009, ADR 0012).
  Future<Result<McpSignInState>> cancelSignIn(
    HarnessId harnessId,
    String serverName,
  );

  /// Cancels any active sign-in subprocesses and closes [updates].
  Future<void> dispose();
}

/// Default in-memory [HarnessMcpSignInService].
///
/// Raw CLI `stdout`, `stderr`, OAuth authorization URLs, codes, and tokens are
/// never logged, stored, or returned to clients.
final class DefaultHarnessMcpSignInService implements HarnessMcpSignInService {
  /// Creates a [DefaultHarnessMcpSignInService].
  new({
    required this._mcpManagers,
    required this._processLauncher,
    required this._resolveExecutable,
    this._processTreeKiller,
    this._resolveChatFolder,
    this._onSignInSucceeded,
    this._signInTimeout = defaultMcpSignInTimeout,
    this._defaultWorkingDirectory,
    String Function()? generateId,
    DateTime Function()? now,
  }) : _generateId = generateId ?? randomId,
       _now = now ?? _utcNow;

  static DateTime _utcNow() => DateTime.now().toUtc();

  static final Logger _log = Logger('harnesses.mcp_sign_in');

  final HarnessMcpManagerRegistry _mcpManagers;
  final DuplexProcessLauncher _processLauncher;
  final Future<String?> Function(HarnessId id) _resolveExecutable;
  final ProcessTreeKiller? _processTreeKiller;
  final Future<Result<String>> Function(String chatId)? _resolveChatFolder;
  final Future<void> Function(HarnessId id)? _onSignInSucceeded;
  final Duration _signInTimeout;
  final String? _defaultWorkingDirectory;
  final String Function() _generateId;
  final DateTime Function() _now;

  final Map<(HarnessId, String), _SignInSession> _sessions =
      <(HarnessId, String), _SignInSession>{};
  final StreamController<McpSignInState> _updates =
      StreamController<McpSignInState>.broadcast();
  bool _disposed = false;

  @override
  Stream<McpSignInState> get updates => _updates.stream;

  @override
  List<McpSignInState> listStates(HarnessId harnessId) => <McpSignInState>[
    for (final entry in _sessions.entries)
      if (entry.key.$1 == harnessId) entry.value.state,
  ];

  @override
  Future<Result<McpSignInState>> startSignIn(
    HarnessId harnessId,
    String serverName, {
    String? chatId,
  }) async {
    if (_disposed) {
      return const FailureResult(
        ConflictFailure('MCP sign-in service is shutting down.'),
      );
    }

    final validName = validateMcpServerName(serverName);
    if (validName case FailureResult<String>(:final failure)) {
      return FailureResult(failure);
    }
    final cleanName = validName.valueOrNull!;

    final manager = _mcpManagers[harnessId];
    if (manager == null) {
      return FailureResult(
        ConflictFailure(
          'MCP server sign-in is not supported for ${harnessId.displayName}.',
        ),
      );
    }
    final args = manager.signInArguments(cleanName);
    if (!manager.supportsSignIn || args == null) {
      return FailureResult(
        ConflictFailure(
          manager.signInInstructions ??
              'MCP server sign-in is not supported for '
                  '${harnessId.displayName}.',
        ),
      );
    }

    final key = (harnessId, cleanName);
    final existing = _sessions[key];
    if (existing != null && existing.state.status.isActive) {
      return FailureResult(
        ConflictFailure(
          'Sign-in is already in progress for "$cleanName" in '
          '${harnessId.displayName}.',
        ),
      );
    }

    final executablePath = await _resolveExecutable(harnessId);
    if (executablePath == null) {
      return FailureResult(
        ConflictFailure('${harnessId.displayName} CLI is not installed.'),
      );
    }

    var workingDirectory = _defaultWorkingDirectory ?? Directory.current.path;
    final trimmedChatId = chatId?.trim();
    if (trimmedChatId != null && trimmedChatId.isNotEmpty) {
      final resolver = _resolveChatFolder;
      if (resolver == null) {
        return const FailureResult(
          ValidationFailure('Chat working directory lookup is unavailable.'),
        );
      }
      final folder = await resolver(trimmedChatId);
      if (folder case FailureResult<String>(:final failure)) {
        return FailureResult(failure);
      }
      workingDirectory = folder.valueOrNull!;
    }

    // Re-check after awaits to prevent double-spawning concurrent browsers.
    if (_disposed) {
      return const FailureResult(
        ConflictFailure('MCP sign-in service is shutting down.'),
      );
    }
    final concurrent = _sessions[key];
    if (concurrent != null && concurrent.state.status.isActive) {
      return FailureResult(
        ConflictFailure(
          'Sign-in is already in progress for "$cleanName" in '
          '${harnessId.displayName}.',
        ),
      );
    }

    final sessionId = _generateId();
    final trackingRunId = 'mcp-sign-in-$sessionId';
    final started = await _processLauncher.start(
      ProcessInvocation(
        executable: executablePath,
        arguments: args,
        workingDirectory: workingDirectory,
        runId: trackingRunId,
        nodeId: harnessId.wireName,
      ),
    );
    if (started case FailureResult<DuplexProcess>(:final failure)) {
      _log.warning(
        LogEvent(
          'harness.mcp.sign_in.launch_failed',
          fields: <String, Object?>{
            'harnessId': harnessId.wireName,
            'server': cleanName,
            'sessionId': sessionId,
          },
        ),
      );
      return FailureResult(
        HarnessMcpInstallFailure(
          sanitizeMcpReason(
                'Failed to start ${harnessId.displayName} CLI for MCP '
                'sign-in: ${failure.message}',
              ) ??
              'Failed to start ${harnessId.displayName} CLI for MCP sign-in.',
        ),
      );
    }

    final process = started.valueOrNull!;
    // Close stdin immediately so fallback paste-URL prompts cannot hang.
    unawaited(process.stdin.close().catchError((Object _) {}));

    final initialState = McpSignInState(
      sessionId: sessionId,
      harnessId: harnessId,
      serverName: cleanName,
      status: McpSignInStatus.inProgress,
      startedAt: _now(),
    );
    final session = _SignInSession(
      state: initialState,
      trackingRunId: trackingRunId,
      process: process,
    );
    _sessions[key] = session;

    // Drain stdout and stderr so pipes never fill; keep only a bounded tail in
    // memory for static hint classification and never log or return it.
    session
      ..stdoutSub = process.stdout.listen(
        session.appendOutput,
        onError: (Object _) {},
      )
      ..stderrSub = process.stderr.listen(
        session.appendOutput,
        onError: (Object _) {},
      )
      ..timeoutTimer = Timer(
        _signInTimeout,
        () => unawaited(_handleTimeout(session)),
      );

    _log.info(
      LogEvent(
        'harness.mcp.sign_in.started',
        fields: <String, Object?>{
          'harnessId': harnessId.wireName,
          'server': cleanName,
          'sessionId': sessionId,
        },
      ),
    );
    _emit(initialState);

    unawaited(_watchExit(session));
    return Success(initialState);
  }

  @override
  Future<Result<McpSignInState>> cancelSignIn(
    HarnessId harnessId,
    String serverName,
  ) async {
    final validName = validateMcpServerName(serverName);
    if (validName case FailureResult<String>(:final failure)) {
      return FailureResult(failure);
    }
    final cleanName = validName.valueOrNull!;
    final session = _sessions[(harnessId, cleanName)];
    if (session == null) {
      return FailureResult(
        NotFoundFailure(
          'No MCP sign-in session found for "$cleanName" in '
          '${harnessId.displayName}.',
        ),
      );
    }
    if (session.state.status.isTerminal) {
      return Success(session.state);
    }
    return Success(await _terminateSession(session, timedOut: false));
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    final active = <Future<McpSignInState>>[
      for (final session in _sessions.values)
        if (session.state.status.isActive)
          _terminateSession(session, timedOut: false),
    ];
    if (active.isNotEmpty) {
      await Future.wait(active);
    }
    await _updates.close();
  }

  Future<void> _watchExit(_SignInSession session) async {
    int exitCode;
    try {
      exitCode = await session.process.exitCode;
    } on Object {
      exitCode = -1;
    }
    session
      ..processExited = true
      ..cancelTimer();
    await _drainAndClearOutput(session);

    // If cancellation or timeout owns the transition, let _terminateSession
    // emit cancelled / failed / cancelUncertain once tree exit is confirmed.
    if (session.terminationRequested || session.state.status.isTerminal) {
      return;
    }

    final isSuccess = exitCode == 0;
    final message = isSuccess
        ? null
        : _classifyFailureMessage(
            harnessId: session.state.harnessId,
            serverName: session.state.serverName,
            exitCode: exitCode,
            hintText: session.takeAndClearHintText(),
          );
    session.clearOutput();

    final finalState = session.state.copyWith(
      status: isSuccess ? McpSignInStatus.succeeded : McpSignInStatus.failed,
      finishedAt: _now(),
      message: message,
    );
    session.state = finalState;
    _log.info(
      LogEvent(
        'harness.mcp.sign_in.finished',
        fields: <String, Object?>{
          'harnessId': finalState.harnessId.wireName,
          'server': finalState.serverName,
          'sessionId': finalState.sessionId,
          'status': finalState.status.name,
          'exitCode': exitCode,
        },
      ),
    );
    _emit(finalState);

    if (isSuccess) {
      await _onSignInSucceeded?.call(finalState.harnessId);
    }
  }

  Future<void> _handleTimeout(_SignInSession session) async {
    if (session.state.status.isTerminal || session.terminationRequested) return;
    await _terminateSession(session, timedOut: true);
  }

  Future<McpSignInState> _terminateSession(
    _SignInSession session, {
    required bool timedOut,
  }) {
    final existing = session.terminationFuture;
    if (existing != null) return existing;

    final future = _runTermination(session, timedOut: timedOut);
    session.terminationFuture = future;
    return future;
  }

  Future<McpSignInState> _runTermination(
    _SignInSession session, {
    required bool timedOut,
  }) async {
    session
      ..terminationRequested = true
      ..cancelTimer();

    if (!session.state.status.isTerminal) {
      final cancelling = session.state.copyWith(
        status: McpSignInStatus.cancelling,
        message: timedOut ? 'Sign-in timed out. Stopping process...' : null,
      );
      session.state = cancelling;
      _emit(cancelling);
    }

    final killer = _processTreeKiller;
    final Result<void> killResult;
    if (killer != null) {
      killResult = await killer.killTree(
        runId: session.trackingRunId,
        nodeId: session.state.harnessId.wireName,
      );
    } else {
      killResult = await session.process.killTree();
    }

    await _cancelSubscriptions(session);
    session.clearOutput();

    if (session.state.status.isTerminal) {
      return session.state;
    }

    final McpSignInStatus nextStatus;
    final String? message;
    switch (killResult) {
      case Success<void>():
        if (timedOut) {
          nextStatus = McpSignInStatus.failed;
          message = 'Sign-in timed out before completing in the browser.';
        } else {
          nextStatus = McpSignInStatus.cancelled;
          message = null;
        }
      case FailureResult<void>():
        nextStatus = McpSignInStatus.cancelUncertain;
        message = timedOut
            ? 'Sign-in timed out and could not confirm that the process '
                  'stopped.'
            : 'Could not confirm that the sign-in process stopped.';
    }

    final finalState = session.state.copyWith(
      status: nextStatus,
      finishedAt: _now(),
      message: message,
    );
    session.state = finalState;
    _log.info(
      LogEvent(
        'harness.mcp.sign_in.finished',
        fields: <String, Object?>{
          'harnessId': finalState.harnessId.wireName,
          'server': finalState.serverName,
          'sessionId': finalState.sessionId,
          'status': finalState.status.name,
          'timedOut': timedOut,
        },
      ),
    );
    _emit(finalState);
    return finalState;
  }

  Future<void> _drainAndClearOutput(_SignInSession session) =>
      session.cancelOutput();

  Future<void> _cancelSubscriptions(_SignInSession session) =>
      _drainAndClearOutput(session);

  void _emit(McpSignInState state) {
    if (!_updates.isClosed) {
      _updates.add(state);
    }
  }

  /// Maps CLI failure output solely to static, credential-free messages.
  static String _classifyFailureMessage({
    required HarnessId harnessId,
    required String serverName,
    required int exitCode,
    required String hintText,
  }) {
    final lower = hintText.toLowerCase();
    if (lower.contains('not found') ||
        lower.contains('unknown server') ||
        lower.contains('no mcp server')) {
      return 'MCP server "$serverName" was not found in '
          '${harnessId.displayName}.';
    }
    if (lower.contains('does not support oauth') ||
        lower.contains('oauth is not supported') ||
        lower.contains('not support oauth') ||
        lower.contains('does not use oauth')) {
      return 'This server does not support browser sign-in.';
    }
    if (lower.contains('access_denied') ||
        lower.contains('denied') ||
        lower.contains('canceled') ||
        lower.contains('cancelled')) {
      return 'Sign-in was denied or cancelled in the browser.';
    }
    if (lower.contains('timed out') || lower.contains('timeout')) {
      return 'Sign-in timed out before completing in the browser.';
    }
    return '${harnessId.displayName} MCP sign-in failed (exit $exitCode).';
  }
}

final class _SignInSession {
  new({
    required this.state,
    required this.trackingRunId,
    required this.process,
  });

  McpSignInState state;
  final String trackingRunId;
  final DuplexProcess process;
  StreamSubscription<List<int>>? stdoutSub;
  StreamSubscription<List<int>>? stderrSub;
  Timer? timeoutTimer;
  Future<McpSignInState>? terminationFuture;
  bool terminationRequested = false;
  bool processExited = false;
  final List<int> _hintTail = <int>[];

  void appendOutput(List<int> chunk) {
    if (chunk.isEmpty) return;
    if (chunk.length >= _maxOutputHintBytes) {
      _hintTail
        ..clear()
        ..addAll(chunk.sublist(chunk.length - _maxOutputHintBytes));
      return;
    }
    final overflow = _hintTail.length + chunk.length - _maxOutputHintBytes;
    if (overflow > 0) {
      _hintTail.removeRange(0, overflow);
    }
    _hintTail.addAll(chunk);
  }

  String takeAndClearHintText() {
    if (_hintTail.isEmpty) return '';
    final decoded = utf8.decode(_hintTail, allowMalformed: true);
    _hintTail.clear();
    return decoded;
  }

  void clearOutput() => _hintTail.clear();

  void cancelTimer() {
    timeoutTimer?.cancel();
    timeoutTimer = null;
  }

  Future<void> cancelOutput() async {
    try {
      await stdoutSub?.cancel().timeout(const Duration(milliseconds: 250));
    } on Object {
      // Ignore drain cancellation errors after process exit.
    }
    stdoutSub = null;
    try {
      await stderrSub?.cancel().timeout(const Duration(milliseconds: 250));
    } on Object {
      // Ignore drain cancellation errors after process exit.
    }
    stderrSub = null;
  }
}
