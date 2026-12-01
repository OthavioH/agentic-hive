import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/nodes/acp_session_gate.dart';
import 'package:agentic_hive_backend/src/domain/nodes/cancel_signal.dart';
import 'package:agentic_hive_backend/src/domain/nodes/command_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/headless_harness_nodes.dart';
import 'package:agentic_hive_backend/src/domain/nodes/human_approval_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_execution_context.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_outcome.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_registry.dart';
import 'package:agentic_hive_backend/src/domain/nodes/validator_nodes.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

final class _FakeAgentPromptResolver implements AgentPromptResolver {
  const new();

  @override
  Future<Result<String>> resolvePrompt(
    String agentId, {
    String? workspaceRoot,
  }) async => FailureResult(NotFoundFailure('Agent "$agentId" not found.'));

  @override
  Future<Result<ResolvedAgent>> resolveAgent(
    String agentId, {
    String? workspaceRoot,
  }) async => FailureResult(NotFoundFailure('Agent "$agentId" not found.'));
}

final class _FakeProcessRunner implements NodeProcessRunner {
  new(this.onRun);

  final ProcessExecutionResult Function(ProcessInvocation invocation) onRun;
  ProcessInvocation? lastInvocation;

  @override
  Future<Result<ProcessExecutionResult>> run(
    ProcessInvocation invocation, {
    NodeOutputCallback? onOutput,
  }) async {
    lastInvocation = invocation;
    return Success(onRun(invocation));
  }
}

/// Records the context a delegating node passes on.
final class _ContextNode extends Node {
  new(this.seen);

  final List<NodeExecutionContext> seen;

  @override
  String get typeId => NodeTypeId.claudeCode;

  @override
  NodeDescriptor get descriptor => NodeDescriptors.claudeCode;

  @override
  Future<Result<NodeOutcome>> execute(NodeExecutionContext context) async {
    seen.add(context);
    return const Success(NodeOutcome(outputLabel: NodeOutput.approved));
  }
}

final class _RecordingDuplexLauncher implements DuplexProcessLauncher {
  final List<ProcessInvocation> invocations = <ProcessInvocation>[];

  @override
  Future<Result<DuplexProcess>> start(ProcessInvocation invocation) async {
    invocations.add(invocation);
    return const FailureResult(NodeExecutionFailure('unused'));
  }
}

final class _FakeHumanApprovalPort implements HumanApprovalPort {
  new(this.response);

  HumanApprovalResponse response;
  HumanApprovalRequest? lastRequest;

  @override
  Future<Result<HumanApprovalResponse>> requestApproval(
    HumanApprovalRequest request,
  ) async {
    lastRequest = request;
    return Success(response);
  }
}

final class _FakeResultContract implements ResultContract {
  new(this.report);

  ResultContractReport report;

  @override
  Future<Result<ResultContractSession>> openSession(
    NodeExecutionContext context,
  ) async => Success(_FakeResultContractSession(context, this));

  @override
  String instructionsFor(NodeExecutionContext context) => 'Report result.';

  @override
  Future<Result<ResultContractReport?>> readReport(
    NodeExecutionContext context,
  ) async => Success(report);
}

final class _FakeResultContractSession implements ResultContractSession {
  new(this._context, this._contract);

  final NodeExecutionContext _context;
  final _FakeResultContract _contract;

  @override
  String get runId => _context.runId;

  @override
  String get nodeId => _context.nodeId;

  @override
  int get attempt => _context.attempt;

  @override
  String get instructions => _contract.instructionsFor(_context);

  @override
  String? get mcpConfigPath => null;

  @override
  String get command => 'hive-mcp';

  @override
  List<String> get arguments => const <String>[];

  @override
  Map<String, String> get env => const <String, String>{};

  @override
  String? get resultFilePath => null;

  @override
  Future<ResultContractReport>? get onMcpReportAccepted => null;

  @override
  Future<Result<ResultContractReport>> resolveOutcome({
    required int exitCode,
    bool timedOut = false,
  }) async => Success(_contract.report);

  @override
  Future<void> dispose() async {}
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('hive_nodes_test_');
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  NodeExecutionContext ctx(JsonMap config) => NodeExecutionContext(
    runId: 'run-1',
    nodeId: 'node-1',
    targetFolder: tempDir.path,
    config: config,
  );

  group('CommandNode', () {
    test(
      'returns onSuccess for exit 0 and forwards env/workingDir/timeout',
      () async {
        final runner = _FakeProcessRunner(
          (_) => const ProcessExecutionResult(exitCode: 0, stdout: 'ok'),
        );
        final node = CommandNode(processRunner: runner);

        final result = await node.execute(
          ctx(const {
            'command': 'dart',
            'args': ['--version'],
            'workingDirectory': 'sub',
            'timeoutSeconds': 15,
            'env': {'FOO': 'bar'},
          }),
        );

        expect(result.isSuccess, isTrue);
        expect(result.valueOrNull!.outputLabel, NodeOutput.onSuccess);
        expect(
          runner.lastInvocation!.workingDirectory,
          p.join(tempDir.resolveSymbolicLinksSync(), 'sub'),
        );
        expect(runner.lastInvocation!.environment, {'FOO': 'bar'});
        expect(runner.lastInvocation!.timeout, const Duration(seconds: 15));
      },
    );

    test('returns onFailure on non-zero exit code or timeout', () async {
      final runner = _FakeProcessRunner(
        (_) => const ProcessExecutionResult(exitCode: 2, stderr: 'boom'),
      );
      final node = CommandNode(processRunner: runner);

      final nonZero = await node.execute(ctx(const {'command': 'false'}));
      expect(nonZero.valueOrNull!.outputLabel, NodeOutput.onFailure);

      final timedOutRunner = _FakeProcessRunner(
        (_) => const ProcessExecutionResult(exitCode: -1, timedOut: true),
      );
      final timedOut = await CommandNode(processRunner: timedOutRunner)
          .execute(ctx(const {'command': 'sleep', 'timeoutSeconds': 1}));
      expect(timedOut.valueOrNull!.outputLabel, NodeOutput.onFailure);
      expect(timedOut.valueOrNull!.data['timedOut'], isTrue);
    });

    test(
      'keeps stdout/stderr intact up to 16384 chars and tail-truncates above',
      () async {
        final exact = 'x' * 16384;
        final exactNode = CommandNode(
          processRunner: _FakeProcessRunner(
            (_) => ProcessExecutionResult(
              exitCode: 0,
              stdout: exact,
              stderr: exact,
            ),
          ),
        );
        final exactResult = await exactNode.execute(
          ctx(const {'command': 'c'}),
        );
        expect(exactResult.valueOrNull!.data['stdout'], exact);
        expect(exactResult.valueOrNull!.data['stderr'], exact);

        final over = 'HEAD_${'a' * 16400}_TAIL';
        final overNode = CommandNode(
          processRunner: _FakeProcessRunner(
            (_) =>
                ProcessExecutionResult(exitCode: 1, stdout: over, stderr: over),
          ),
        );
        final overResult = await overNode.execute(ctx(const {'command': 'c'}));
        for (final key in ['stdout', 'stderr']) {
          final value = overResult.valueOrNull!.data[key]! as String;
          expect(value, contains('truncated'));
          expect(value, contains('run logs'));
          expect(value, endsWith('_TAIL'));
          expect(value, isNot(contains('HEAD_')));
        }
      },
    );
  });

  group('TestsValidatorNode', () {
    test('emits onSuccess on exit 0 and onFailure on non-zero', () async {
      final passNode = TestsValidatorNode(
        processRunner: _FakeProcessRunner(
          (_) =>
              const ProcessExecutionResult(exitCode: 0, stdout: 'All passed'),
        ),
      );
      final pass = await passNode.execute(ctx(const {'command': 'dart test'}));
      expect(pass.valueOrNull!.outputLabel, NodeOutput.onSuccess);

      final failNode = TestsValidatorNode(
        processRunner: _FakeProcessRunner(
          (_) => const ProcessExecutionResult(exitCode: 1, stderr: '1 failed'),
        ),
      );
      final fail = await failNode.execute(ctx(const {'command': 'dart test'}));
      expect(fail.valueOrNull!.outputLabel, NodeOutput.onFailure);
      expect(fail.valueOrNull!.data['exitCode'], 1);
    });

    test('tail-truncates oversized stdout and stderr independently', () async {
      final over = 'START_${'z' * 17000}_END_SUMMARY';
      final node = TestsValidatorNode(
        processRunner: _FakeProcessRunner(
          (_) => ProcessExecutionResult(
            exitCode: 1,
            stdout: over,
            stderr: 'short err',
          ),
        ),
      );
      final result = await node.execute(ctx(const {'command': 'dart test'}));
      final stdout = result.valueOrNull!.data['stdout']! as String;
      expect(stdout, contains('truncated'));
      expect(stdout, endsWith('_END_SUMMARY'));
      expect(stdout, isNot(contains('START_')));
      expect(result.valueOrNull!.data['stderr'], 'short err');
    });
  });

  group('ChecklistValidatorNode', () {
    test(
      'passes when fileExists, commandSucceeds, and outputMatchesRegex pass',
      () async {
        await File(p.join(tempDir.path, 'README.md')).writeAsString('# Hello');

        final runner = _FakeProcessRunner((inv) {
          if (inv.executable == 'dart' && inv.arguments.contains('analyze')) {
            return const ProcessExecutionResult(
              exitCode: 0,
              stdout: 'No issues',
            );
          }
          return const ProcessExecutionResult(
            exitCode: 0,
            stdout: 'Version 1.2.3',
          );
        });

        final node = ChecklistValidatorNode(processRunner: runner);
        final result = await node.execute(
          ctx(const {
            'rules': [
              {
                'label': 'Has README',
                'kind': 'fileExists',
                'path': 'README.md',
              },
              {
                'label': 'Analyzer clean',
                'kind': 'commandSucceeds',
                'command': 'dart analyze',
              },
              {
                'label': 'Semver output',
                'kind': 'outputMatchesRegex',
                'command': 'tool --version',
                'pattern': r'Version \d+\.\d+\.\d+',
              },
            ],
          }),
        );

        expect(result.isSuccess, isTrue);
        expect(result.valueOrNull!.outputLabel, NodeOutput.onSuccess);
        expect(result.valueOrNull!.data['failedRules'], isEmpty);
      },
    );

    test('emits onFailure listing all failed rules', () async {
      final runner = _FakeProcessRunner((inv) {
        if (inv.executable == 'failing') {
          return const ProcessExecutionResult(exitCode: 1);
        }
        return const ProcessExecutionResult(exitCode: 0, stdout: 'nope');
      });

      final node = ChecklistValidatorNode(processRunner: runner);
      final result = await node.execute(
        ctx(const {
          'rules': [
            {
              'label': 'Missing file',
              'kind': 'fileExists',
              'path': 'missing.txt',
            },
            {
              'label': 'Failing cmd',
              'kind': 'commandSucceeds',
              'command': 'failing',
            },
            {
              'label': 'Regex mismatch',
              'kind': 'outputMatchesRegex',
              'command': 'echo',
              'pattern': 'expected-token',
            },
          ],
        }),
      );

      expect(result.isSuccess, isTrue);
      expect(result.valueOrNull!.outputLabel, NodeOutput.onFailure);
      final failed = result.valueOrNull!.data['failedRules']! as List;
      expect(failed, hasLength(3));
    });

    test('fileExists recognizes directories and applies default timeout and '
        'quote-aware command tokenization', () async {
      await Directory(p.join(tempDir.path, 'lib')).create();

      final runner = _FakeProcessRunner(
        (_) => const ProcessExecutionResult(exitCode: 0, stdout: 'matched'),
      );
      final node = ChecklistValidatorNode(processRunner: runner);
      final result = await node.execute(
        ctx(const {
          'rules': [
            {'label': 'Has lib dir', 'kind': 'fileExists', 'path': 'lib'},
            {
              'label': 'Quoted args',
              'kind': 'commandSucceeds',
              'command': 'grep "a b" \'c d\' file.txt',
            },
          ],
        }),
      );

      expect(result.isSuccess, isTrue);
      expect(result.valueOrNull!.outputLabel, NodeOutput.onSuccess);
      expect(runner.lastInvocation!.executable, 'grep');
      expect(runner.lastInvocation!.arguments, ['a b', 'c d', 'file.txt']);
      expect(
        runner.lastInvocation!.timeout,
        ChecklistValidatorNode.defaultCommandTimeout,
      );
    });

    test('records timeout as failed rule', () async {
      final runner = _FakeProcessRunner(
        (_) => const ProcessExecutionResult(exitCode: -1, timedOut: true),
      );
      final node = ChecklistValidatorNode(
        processRunner: runner,
        commandTimeout: const Duration(seconds: 5),
      );
      final result = await node.execute(
        ctx(const {
          'rules': [
            {
              'label': 'Slow command',
              'kind': 'commandSucceeds',
              'command': 'slow_cmd',
            },
          ],
        }),
      );

      expect(result.isSuccess, isTrue);
      expect(result.valueOrNull!.outputLabel, NodeOutput.onFailure);
      expect(runner.lastInvocation!.timeout, const Duration(seconds: 5));
      final failed = result.valueOrNull!.data['failedRules']! as List;
      expect(failed, hasLength(1));
      expect((failed.first as Map)['reason'], 'Command timed out.');
    });
  });

  group('resolveWorkspacePath', () {
    test('rejects absolute, traversal, and symlink escape paths', () async {
      final outsideDir = await Directory.systemTemp.createTemp('hive_outside_');
      addTearDown(() {
        if (outsideDir.existsSync()) {
          outsideDir.deleteSync(recursive: true);
        }
      });

      final node = CommandNode(
        processRunner: _FakeProcessRunner(
          (_) => const ProcessExecutionResult(exitCode: 0),
        ),
      );

      expect(
        node.resolveWorkspacePath(tempDir.path, '../outside').failureOrNull,
        isA<ValidationFailure>(),
      );
      expect(
        node.resolveWorkspacePath(tempDir.path, r'C:\Windows').failureOrNull,
        isA<ValidationFailure>(),
      );

      final linkPath = p.join(tempDir.path, 'escape_link');
      try {
        Link(linkPath).createSync(outsideDir.path);
      } on FileSystemException {
        // Windows without Developer Mode / admin privileges may disallow
        // creating symlinks; skip symlink assertion in that environment.
        return;
      }

      final escaped = node.resolveWorkspacePath(
        tempDir.path,
        p.join('escape_link', 'secret.txt'),
      );
      expect(escaped.failureOrNull, isA<ValidationFailure>());
    });
  });

  group('ReviewValidatorNode', () {
    test('delegates to registered headless harness and maps approved/changesRequested', () async {
      final processRunner = _FakeProcessRunner(
        (_) => const ProcessExecutionResult(exitCode: 0),
      );
      final contract = _FakeResultContract(
        const ResultContractReport(status: ResultContractStatus.approved),
      );
      final registry = NodeRegistry()
        ..register(
          NodeDescriptors.claudeCode,
          () => ClaudeCodeNode(
            processRunner: processRunner,
            resultContract: contract,
            agentPromptResolver: const _FakeAgentPromptResolver(),
          ),
        );

      final reviewNode = ReviewValidatorNode(resolveNode: registry.create);
      final approved = await reviewNode.execute(
        ctx(const {
          'harnessType': NodeTypeId.claudeCode,
          'reviewCriteria': 'Check tests and types.',
        }),
      );
      expect(approved.isSuccess, isTrue);
      expect(approved.valueOrNull!.outputLabel, NodeOutput.approved);

      contract.report = const ResultContractReport(
        status: ResultContractStatus.changesRequested,
        summary: 'Missing edge case test',
      );
      final changes = await reviewNode.execute(
        ctx(const {
          'harnessType': NodeTypeId.claudeCode,
          'reviewCriteria': 'Check tests and types.',
        }),
      );
      expect(changes.isSuccess, isTrue);
      expect(changes.valueOrNull!.outputLabel, NodeOutput.changesRequested);
    });

    test('omits Run attachments when delegating to a harness', () async {
      final processRunner = _FakeProcessRunner(
        (_) => const ProcessExecutionResult(exitCode: 0),
      );
      final contract = _FakeResultContract(
        const ResultContractReport(status: ResultContractStatus.approved),
      );
      final registry = NodeRegistry()
        ..register(
          NodeDescriptors.claudeCode,
          () => ClaudeCodeNode(
            processRunner: processRunner,
            resultContract: contract,
            agentPromptResolver: const _FakeAgentPromptResolver(),
          ),
        );

      final reviewNode = ReviewValidatorNode(resolveNode: registry.create);
      final result = await reviewNode.execute(
        const NodeExecutionContext(
          runId: 'run-1',
          nodeId: 'review-1',
          targetFolder: '/tmp/workspace',
          config: {
            'harnessType': NodeTypeId.claudeCode,
            'reviewCriteria': 'Check tests.',
          },
          runAttachments: [
            RunAttachmentFile(
              path: '/runs/r1/attachments/1.png',
              fileName: 'shot.png',
            ),
          ],
        ),
      );

      expect(result.isSuccess, isTrue);
      expect(
        processRunner.lastInvocation!.stdinContent,
        isNot(contains('## Run attachments')),
      );
    });

    test('forwards requestPermission to the delegated harness', () async {
      final seen = <NodeExecutionContext>[];
      final registry = NodeRegistry()
        ..register(NodeDescriptors.claudeCode, () => _ContextNode(seen));
      Future<Result<String>> ask(PermissionRequest request) async =>
          const Success('y');

      await ReviewValidatorNode(resolveNode: registry.create).execute(
        NodeExecutionContext(
          runId: 'run-1',
          nodeId: 'review-1',
          targetFolder: tempDir.path,
          config: const {
            'harnessType': NodeTypeId.claudeCode,
            'reviewCriteria': 'Check tests.',
          },
          requestPermission: ask,
        ),
      );

      expect(seen.single.requestPermission, ask);
    });

    test('forwards cancelSignal to queued Antigravity session', () async {
      final gate = AcpSessionGate();
      final release = (await gate.acquire())!;
      final launcher = _RecordingDuplexLauncher();
      final contract = _FakeResultContract(
        const ResultContractReport(status: ResultContractStatus.approved),
      );
      final registry = NodeRegistry()
        ..register(
          NodeDescriptors.antigravity,
          () => AntigravityNode(
            sessionGate: gate,
            processLauncher: launcher,
            resultContract: contract,
            agentPromptResolver: const _FakeAgentPromptResolver(),
          ),
        );

      final signal = CancelSignal();
      final output = <(String, String)>[];
      final reviewNode = ReviewValidatorNode(resolveNode: registry.create);
      final future = reviewNode.execute(
        NodeExecutionContext(
          runId: 'run-1',
          nodeId: 'review-1',
          targetFolder: '/tmp/workspace',
          config: const {
            'harnessType': NodeTypeId.antigravity,
            'reviewCriteria': 'Check tests.',
          },
          cancelSignal: signal,
          onOutput: (stream, line) => output.add((stream, line)),
        ),
      );
      await pumpEventQueue();
      expect(
        output,
        contains((
          'stderr',
          'Waiting for Antigravity: another session is active.',
        )),
      );

      await signal.request();
      final result = await future.timeout(const Duration(seconds: 1));
      expect(result.failureOrNull?.message, contains('cancelled before'));
      expect(launcher.invocations, isEmpty);

      release();
      var acquiredImmediately = false;
      final next = gate.acquire().then((r) {
        acquiredImmediately = true;
        return r;
      });
      await pumpEventQueue();
      expect(acquiredImmediately, isTrue);
      (await next)!();
    });
  });

  group('HumanApprovalNode', () {
    test('maps approved and rejected decisions with feedback', () async {
      final port = _FakeHumanApprovalPort(
        const HumanApprovalResponse(
          decision: HumanApprovalDecision.approved,
          feedback: 'Looks good',
        ),
      );
      final node = HumanApprovalNode(approvalPort: port);

      final approved = await node.execute(
        ctx(const {
          'title': 'Approve release',
          'instructions': 'Verify changelog.',
        }),
      );
      expect(approved.valueOrNull!.outputLabel, NodeOutput.approved);
      expect(approved.valueOrNull!.data['feedback'], 'Looks good');

      port.response = const HumanApprovalResponse(
        decision: HumanApprovalDecision.rejected,
        feedback: 'Needs fixes',
      );
      final rejected = await node.execute(
        ctx(const {'instructions': 'Verify changelog.'}),
      );
      expect(rejected.valueOrNull!.outputLabel, NodeOutput.rejected);
      expect(rejected.valueOrNull!.data['feedback'], 'Needs fixes');
    });

    test('reads proposal from nodeOutputs and forwards to port', () async {
      final port = _FakeHumanApprovalPort(
        const HumanApprovalResponse(
          decision: HumanApprovalDecision.approved,
          proposal: [1, 2],
          edited: true,
        ),
      );
      final node = HumanApprovalNode(approvalPort: port);

      final result = await node.execute(
        const NodeExecutionContext(
          runId: 'run-1',
          nodeId: 'n1',
          targetFolder: '/tmp/ws',
          config: {
            'instructions': 'Review.',
            'proposalNodeId': 'planner',
            'proposalPath': 'issues',
            'proposalSchema': '{"type":"array"}',
          },
          inputs: {
            'nodeOutputs': {
              'planner': {
                'data': {
                  'issues': [1],
                },
              },
            },
          },
        ),
      );
      expect(port.lastRequest?.proposalNodeId, 'planner');
      expect(port.lastRequest?.proposal, [1]);
      expect(port.lastRequest?.proposalSchema, '{"type":"array"}');
      expect(result.valueOrNull!.data['proposal'], [1, 2]);
      expect(result.valueOrNull!.data['edited'], isTrue);
    });

    test(
      'fails with ValidationFailure when proposal source or field missing',
      () async {
        final port = _FakeHumanApprovalPort(
          const HumanApprovalResponse(decision: HumanApprovalDecision.approved),
        );
        final node = HumanApprovalNode(approvalPort: port);

        final noSource = await node.execute(
          ctx(const {
            'instructions': 'Review.',
            'proposalNodeId': 'planner',
            'proposalPath': 'issues',
          }),
        );
        expect(noSource.failureOrNull, isA<ValidationFailure>());
        expect(noSource.failureOrNull!.message, contains('planner'));

        final nullField = await node.execute(
          const NodeExecutionContext(
            runId: 'run-1',
            nodeId: 'n1',
            targetFolder: '/tmp/ws',
            config: {
              'instructions': 'Review.',
              'proposalNodeId': 'planner',
              'proposalPath': 'issues',
            },
            inputs: {
              'nodeOutputs': {
                'planner': {
                  'data': {'issues': null},
                },
              },
            },
          ),
        );
        expect(nullField.failureOrNull, isA<ValidationFailure>());
        expect(nullField.failureOrNull!.message, contains('issues'));
      },
    );
  });
}
