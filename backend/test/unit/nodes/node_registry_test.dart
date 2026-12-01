import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/nodes/os_shell_provider.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_adapter_detector.dart';
import 'package:agentic_hive_backend/src/domain/nodes/child_run_port.dart';
import 'package:agentic_hive_backend/src/domain/nodes/command_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/fan_out_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/harness_mode_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/headless_harness_nodes.dart';
import 'package:agentic_hive_backend/src/domain/nodes/human_approval_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_execution_context.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_registry.dart';
import 'package:agentic_hive_backend/src/domain/nodes/terminal_harness_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/validator_nodes.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

final class _Detector implements HarnessAdapterDetector {
  const new(this.harnessId);

  @override
  final HarnessId harnessId;

  @override
  String get executableName => 'adapter';

  @override
  String get minimumVersion => '1.0.0';

  @override
  Future<HarnessAdapterDetection> detect() async =>
      const HarnessAdapterDetection(status: HarnessAdapterStatus.notInstalled);
}

final class _NoopProcessRunner implements NodeProcessRunner {
  const new();

  @override
  Future<Result<ProcessExecutionResult>> run(
    ProcessInvocation invocation, {
    NodeOutputCallback? onOutput,
  }) async => const Success(ProcessExecutionResult(exitCode: 0));
}

final class _FakeProcessLauncher implements DuplexProcessLauncher {
  const new();

  @override
  Future<Result<DuplexProcess>> start(ProcessInvocation invocation) async =>
      const FailureResult(NodeExecutionFailure('unused'));
}

final class _FakePtyRunner implements PtyRunner {
  const new();

  @override
  Future<Result<ProcessExecutionResult>> run(
    PtyInvocation invocation, {
    NodeOutputCallback? onOutput,
  }) async => const Success(ProcessExecutionResult(exitCode: 0));
}

final class _FakeResultContract implements ResultContract {
  const new();

  @override
  Future<Result<ResultContractSession>> openSession(
    NodeExecutionContext context,
  ) async => const FailureResult(NodeExecutionFailure('unused'));

  @override
  String instructionsFor(NodeExecutionContext context) => '';

  @override
  Future<Result<ResultContractReport?>> readReport(
    NodeExecutionContext context,
  ) async => const Success(null);
}

final class _FakeHumanApprovalPort implements HumanApprovalPort {
  const new();

  @override
  Future<Result<HumanApprovalResponse>> requestApproval(
    HumanApprovalRequest request,
  ) async => const FailureResult(NodeExecutionFailure('unused'));
}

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

final class _FakeChildRunPort implements ChildRunPort {
  const new();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('NodeRegistry', () {
    late NodeRegistry registry;

    setUp(() {
      registry = NodeRegistry.withDefaults(
        processRunner: const _NoopProcessRunner(),
        acpProcessLauncher: const _FakeProcessLauncher(),
        ptyRunner: const _FakePtyRunner(),
        defaultShellProvider: const PosixShellProvider(),
        resultContract: const _FakeResultContract(),
        approvalPort: const _FakeHumanApprovalPort(),
        agentPromptResolver: const _FakeAgentPromptResolver(),
        childRuns: () => const _FakeChildRunPort(),
      );
    });

    test('wraps Claude Code and Codex in a mode node with detectors', () {
      final withAdapters = NodeRegistry.withDefaults(
        processRunner: const _NoopProcessRunner(),
        acpProcessLauncher: const _FakeProcessLauncher(),
        ptyRunner: const _FakePtyRunner(),
        defaultShellProvider: const PosixShellProvider(),
        resultContract: const _FakeResultContract(),
        approvalPort: const _FakeHumanApprovalPort(),
        agentPromptResolver: const _FakeAgentPromptResolver(),
        childRuns: () => const _FakeChildRunPort(),
        adapterDetectors: const [
          _Detector(HarnessId.claudeCode),
          _Detector(HarnessId.codex),
        ],
      );

      expect(
        withAdapters.create(NodeTypeId.claudeCode).valueOrNull,
        isA<HarnessModeNode>()
            .having((n) => n.acp, 'acp', isA<ClaudeCodeAcpNode>())
            .having((n) => n.headless, 'headless', isA<ClaudeCodeNode>()),
      );
      expect(
        withAdapters.create(NodeTypeId.codex).valueOrNull,
        isA<HarnessModeNode>()
            .having((n) => n.acp, 'acp', isA<CodexAcpNode>())
            .having((n) => n.headless, 'headless', isA<CodexNode>()),
      );
    });

    test('registers all 11 canonical node types', () {
      expect(registry.descriptors, hasLength(11));
      for (final descriptor in NodeDescriptors.all) {
        expect(registry.contains(descriptor.typeId), isTrue);
        expect(registry.descriptorFor(descriptor.typeId), same(descriptor));
        expect(registry.create(descriptor.typeId).isSuccess, isTrue);
      }

      expect(
        registry.create(NodeTypeId.claudeCode).valueOrNull,
        isA<ClaudeCodeNode>(),
      );
      expect(registry.create(NodeTypeId.fanOut).valueOrNull, isA<FanOutNode>());
      expect(registry.create(NodeTypeId.codex).valueOrNull, isA<CodexNode>());
      expect(
        registry.create(NodeTypeId.geminiCli).valueOrNull,
        isA<GeminiCliNode>(),
      );
      expect(
        registry.create(NodeTypeId.antigravity).valueOrNull,
        isA<AntigravityNode>(),
      );
      expect(
        registry.create(NodeTypeId.terminal).valueOrNull,
        isA<TerminalHarnessNode>(),
      );
      expect(
        registry.create(NodeTypeId.command).valueOrNull,
        isA<CommandNode>(),
      );
      expect(
        registry.create(NodeTypeId.testsValidator).valueOrNull,
        isA<TestsValidatorNode>(),
      );
      expect(
        registry.create(NodeTypeId.checklistValidator).valueOrNull,
        isA<ChecklistValidatorNode>(),
      );
      expect(
        registry.create(NodeTypeId.reviewValidator).valueOrNull,
        isA<ReviewValidatorNode>(),
      );
      expect(
        registry.create(NodeTypeId.humanApproval).valueOrNull,
        isA<HumanApprovalNode>(),
      );
    });

    test('guards against duplicate registration', () {
      expect(
        () => registry.register(
          NodeDescriptors.command,
          () => const CommandNode(processRunner: _NoopProcessRunner()),
        ),
        throwsStateError,
      );
    });

    test('returns NotFoundFailure and null on unknown type', () {
      final result = registry.create('unknown.node');
      expect(result.failureOrNull, isA<NotFoundFailure>());
      expect(registry.createOrNull('unknown.node'), isNull);
      expect(registry.descriptorFor('unknown.node'), isNull);
    });

    test('shares one sessionGate across AntigravityNode instances, '
        'isolated per registry', () {
      final first =
          registry.create(NodeTypeId.antigravity).valueOrNull!
              as AntigravityNode;
      final second =
          registry.create(NodeTypeId.antigravity).valueOrNull!
              as AntigravityNode;
      expect(identical(first.sessionGate, second.sessionGate), isTrue);

      final otherRegistry = NodeRegistry.withDefaults(
        processRunner: const _NoopProcessRunner(),
        acpProcessLauncher: const _FakeProcessLauncher(),
        ptyRunner: const _FakePtyRunner(),
        defaultShellProvider: const PosixShellProvider(),
        resultContract: const _FakeResultContract(),
        approvalPort: const _FakeHumanApprovalPort(),
        agentPromptResolver: const _FakeAgentPromptResolver(),
        childRuns: _FakeChildRunPort.new,
      );
      final fromOther =
          otherRegistry.create(NodeTypeId.antigravity).valueOrNull!
              as AntigravityNode;
      expect(identical(first.sessionGate, fromOther.sessionGate), isFalse);
    });
  });
}
