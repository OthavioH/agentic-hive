import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/nodes/dart_duplex_process_launcher.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_execution_context.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:path/path.dart' as p;

/// Runs the scripted fake ACP agent instead of the real harness executable.
///
/// The real [DartDuplexProcessLauncher] spawns it, so the tree kill is real.
final class RedirectingDuplexLauncher implements DuplexProcessLauncher {
  new(this.scenarioPath);

  final String scenarioPath;

  /// Every invocation the node asked for, before redirection.
  final List<ProcessInvocation> invocations = <ProcessInvocation>[];

  @override
  Future<Result<DuplexProcess>> start(ProcessInvocation invocation) {
    invocations.add(invocation);
    return const DartDuplexProcessLauncher().start(
      ProcessInvocation(
        executable: Platform.resolvedExecutable,
        arguments: <String>[
          p.absolute('test', 'support', 'fake_acp_agent.dart'),
          scenarioPath,
          ...invocation.arguments,
        ],
        workingDirectory: invocation.workingDirectory,
        environment: invocation.environment,
        runId: invocation.runId,
        nodeId: invocation.nodeId,
      ),
    );
  }
}

/// Writes [scenario] into [folder] and returns its path.
String writeScenario(Directory folder, Map<String, Object?> scenario) {
  final file = File(p.join(folder.path, 'scenario.json'))
    ..writeAsStringSync(jsonEncode(scenario));
  return file.path;
}

/// [ResultContract] that reads the `report.json` the fake agent writes into the
/// run's target folder.
final class FileResultContract implements ResultContract {
  const new();

  @override
  Future<Result<ResultContractSession>> openSession(
    NodeExecutionContext context,
  ) async => Success(_FileSession(this, context));

  @override
  String instructionsFor(NodeExecutionContext context) =>
      'Call report_result when finished.';

  @override
  Future<Result<ResultContractReport?>> readReport(
    NodeExecutionContext context,
  ) async {
    if (!File(p.join(context.targetFolder, 'report.json')).existsSync()) {
      return const Success(null);
    }
    return const Success(
      ResultContractReport(status: ResultContractStatus.success),
    );
  }
}

final class _FileSession implements ResultContractSession {
  new(this._contract, this._context);

  final FileResultContract _contract;
  final NodeExecutionContext _context;

  @override
  String get runId => _context.runId;

  @override
  String get nodeId => _context.nodeId;

  @override
  int get attempt => _context.attempt;

  @override
  String get instructions => _contract.instructionsFor(_context);

  @override
  String? get mcpConfigPath => switch (_context.resultJsonPath) {
    final path? => p.join(p.dirname(p.dirname(path)), 'mcp', 'hive.json'),
    null => null,
  };

  @override
  String get command => 'hive-mcp';

  @override
  List<String> get arguments => const <String>['--run-id', 'r'];

  @override
  Map<String, String> get env => <String, String>{'HIVE_TEST_RUN_ID': runId};

  @override
  String? get resultFilePath => _context.resultJsonPath;

  @override
  Future<ResultContractReport>? get onMcpReportAccepted => null;

  @override
  Future<Result<ResultContractReport>> resolveOutcome({
    required int exitCode,
    bool timedOut = false,
  }) async {
    if (exitCode != 0 || timedOut) {
      return FailureResult(
        NodeExecutionFailure(
          'Process exited with non-zero code $exitCode.',
          exitCode: exitCode,
        ),
      );
    }
    final report = (await _contract.readReport(_context)).valueOrNull;
    if (report == null) {
      return const FailureResult(
        NodeExecutionFailure('Exited 0 without submitting a report.'),
      );
    }
    return Success(report);
  }

  @override
  Future<void> dispose() async {}
}

/// Resolves every agent id to a prompt with the given tool lists.
final class ToolAgentResolver implements AgentPromptResolver {
  const new({this.allowed = const <String>[], this.denied = const <String>[]});

  final List<String> allowed;
  final List<String> denied;

  @override
  Future<Result<String>> resolvePrompt(
    String agentId, {
    String? workspaceRoot,
  }) async => const Success('Agent prompt.');

  @override
  Future<Result<ResolvedAgent>> resolveAgent(
    String agentId, {
    String? workspaceRoot,
  }) async => Success(
    ResolvedAgent(
      prompt: 'Agent prompt.',
      allowedTools: allowed,
      deniedTools: denied,
    ),
  );
}

/// Whether the OS still runs a process with [pid].
bool isProcessAlive(int pid) {
  if (Platform.isWindows) {
    final result = Process.runSync('tasklist', <String>[
      '/FI',
      'PID eq $pid',
      '/NH',
    ]);
    return (result.stdout as String).contains('$pid');
  }
  // A killed child stays a zombie until its parent reaps it; count it as dead.
  final result = Process.runSync('ps', <String>['-o', 'stat=', '-p', '$pid']);
  final stat = (result.stdout as String).trim();
  return result.exitCode == 0 && stat.isNotEmpty && !stat.startsWith('Z');
}

/// Deletes [folder], retrying while Windows still holds the working directory
/// of a process that was just killed.
Future<void> deleteFolder(Directory folder) async {
  for (var i = 0; folder.existsSync(); i++) {
    try {
      folder.deleteSync(recursive: true);
    } on FileSystemException {
      if (i == 50) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }
}
