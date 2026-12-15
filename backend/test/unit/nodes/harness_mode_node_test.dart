import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_adapter_detector.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_trace.dart';
import 'package:agentic_hive_backend/src/domain/nodes/cancel_signal.dart';
import 'package:agentic_hive_backend/src/domain/nodes/codex_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/gemini_cli_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/harness_mode_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_execution_context.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_outcome.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/domain/nodes/transcript_interpreter.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

import '../../support/fake_acp_support.dart';

final class _FakeDetector implements HarnessAdapterDetector {
  new(this.harnessId, this.executableName, this.next);

  @override
  final HarnessId harnessId;

  @override
  final String executableName;

  HarnessAdapterDetection next;
  Future<void> Function()? onDetect;

  @override
  String get minimumVersion => '0.113.0';

  @override
  Future<HarnessAdapterDetection> detect() async {
    await onDetect?.call();
    return next;
  }
}

final class _FakeNode extends Node {
  new(this.typeId, this.result);

  @override
  final String typeId;

  final Result<NodeOutcome> result;
  final TranscriptInterpreter interpreter =
      const PlainTextTranscriptInterpreter();
  int calls = 0;
  int catalogCalls = 0;
  int effortsCalls = 0;
  ModelCatalogResponse? catalogResponse;
  ModelEffortsResponse? effortsResponse;

  @override
  TranscriptInterpreter createTranscriptInterpreter() => interpreter;

  @override
  Future<ModelCatalogResponse> readModelCatalog({
    required String workingDirectory,
    ModelCatalogTrace? trace,
  }) async {
    catalogCalls++;
    return catalogResponse ??
        ModelCatalogResponse.unavailable(
          nodeType: typeId,
          reason: ModelCatalogUnavailableReason.adapterMissing,
        );
  }

  @override
  Future<ModelEffortsResponse> readModelEfforts({
    required String modelId,
    required String workingDirectory,
    ModelCatalogTrace? trace,
  }) async {
    effortsCalls++;
    return effortsResponse ??
        ModelEffortsResponse.unavailable(
          nodeType: typeId,
          modelId: modelId,
          reason: ModelCatalogUnavailableReason.adapterMissing,
        );
  }

  @override
  Future<Result<NodeOutcome>> execute(NodeExecutionContext context) async {
    calls++;
    return result;
  }
}

const Success<NodeOutcome> _success = Success(
  NodeOutcome(outputLabel: NodeOutput.onSuccess),
);

void main() {
  final setups = [
    (
      id: HarnessId.claudeCode,
      type: NodeTypeId.claudeCode,
      exe: 'claude-agent-acp',
    ),
    (id: HarnessId.codex, type: NodeTypeId.codex, exe: 'codex-acp'),
  ];

  for (final setup in setups) {
    group('HarnessModeNode (${setup.exe})', () {
      late _FakeDetector detector;
      late _FakeNode acp;
      late _FakeNode headless;
      late HarnessModeNode node;
      late List<String> log;

      setUp(() {
        detector = _FakeDetector(
          setup.id,
          setup.exe,
          const HarnessAdapterDetection(
            status: HarnessAdapterStatus.acpInUse,
            version: '0.113.0',
          ),
        );
        acp = _FakeNode(setup.type, _success);
        headless = _FakeNode(setup.type, _success);
        node = HarnessModeNode(
          acp: acp,
          headless: headless,
          adapterDetector: detector,
        );
        log = [];
      });

      Future<Result<NodeOutcome>> run() => node.execute(
        NodeExecutionContext(
          runId: 'r',
          nodeId: 'n',
          targetFolder: '.',
          onOutput: (stream, line) => log.add('$stream: $line'),
        ),
      );

      test('runs ACP when the adapter is usable', () async {
        await run();

        expect(acp.calls, 1);
        expect(headless.calls, 0);
        expect(log, ['stderr: Harness mode: ACP (${setup.exe} 0.113.0)']);
      });

      test('runs headless when the adapter is not installed', () async {
        detector.next = const HarnessAdapterDetection(
          status: HarnessAdapterStatus.notInstalled,
        );

        await run();

        expect(acp.calls, 0);
        expect(headless.calls, 1);
        expect(log, [
          'stderr: Harness mode: headless (${setup.exe} not installed)',
        ]);
      });

      for (final version in ['0.1.0', null]) {
        test('runs headless when the adapter is outdated ($version)', () async {
          detector.next = HarnessAdapterDetection(
            status: HarnessAdapterStatus.outdated,
            version: version,
          );

          await run();

          expect(acp.calls, 0);
          expect(headless.calls, 1);
          final line =
              'stderr: Harness mode: headless (${setup.exe} outdated; '
              'needs 0.113.0 or later)';
          expect(log, [line]);
        });
      }

      test('never falls back to headless after an ACP failure', () async {
        for (final failure in <Failure>[
          const NodeExecutionFailure('boom'),
          HarnessRateLimitFailure('limit', harnessType: setup.type),
        ]) {
          final failing = _FakeNode(setup.type, FailureResult(failure));
          final failingNode = HarnessModeNode(
            acp: failing,
            headless: headless,
            adapterDetector: detector,
          );

          final result = await failingNode.execute(
            const NodeExecutionContext(
              runId: 'r',
              nodeId: 'n',
              targetFolder: '.',
            ),
          );

          expect(result.failureOrNull, same(failure));
        }
        expect(headless.calls, 0);
      });

      test('detects again on every attempt', () async {
        await run();
        detector.next = const HarnessAdapterDetection(
          status: HarnessAdapterStatus.notInstalled,
        );
        await run();

        expect(acp.calls, 1);
        expect(headless.calls, 1);
      });

      test('takes typeId and transcript interpreter from headless', () {
        expect(node.typeId, setup.type);
        expect(node.createTranscriptInterpreter(), same(headless.interpreter));
      });

      test(
        'stops without running either delegate when cancelled during detect',
        () async {
          for (final detection in const <HarnessAdapterDetection>[
            HarnessAdapterDetection(
              status: HarnessAdapterStatus.acpInUse,
              version: '0.113.0',
            ),
            HarnessAdapterDetection(status: HarnessAdapterStatus.notInstalled),
          ]) {
            final cancel = CancelSignal();
            detector
              ..next = detection
              ..onDetect = cancel.request;

            final result = await node.execute(
              NodeExecutionContext(
                runId: 'r',
                nodeId: 'n',
                targetFolder: '.',
                cancelSignal: cancel,
                onOutput: (stream, line) => log.add('$stream: $line'),
              ),
            );

            expect(
              result.failureOrNull,
              isA<NodeExecutionFailure>().having(
                (f) => f.message,
                'message',
                'The run was cancelled before the harness started.',
              ),
            );
          }

          expect(acp.calls, 0);
          expect(headless.calls, 0);
          expect(log, isEmpty);
        },
      );

      test('readModelCatalog returns adapterMissing without calling acp when '
          'adapter is notInstalled or outdated', () async {
        final harnessName = setup.id.displayName;
        final expectedMessages = {
          HarnessAdapterStatus.notInstalled:
              '$harnessName lists its models only when the ${setup.exe} '
              'add-on is installed. Install it, then refresh. Until then, '
              'type the model and effort.',
          HarnessAdapterStatus.outdated:
              'The ${setup.exe} add-on for $harnessName is too old (needs '
              '${detector.minimumVersion} or newer). Update it, then refresh. '
              'Until then, type the model and effort.',
        };
        for (final entry in expectedMessages.entries) {
          detector.next = HarnessAdapterDetection(status: entry.key);

          final response = await node.readModelCatalog(workingDirectory: '.');

          expect(
            response,
            ModelCatalogResponse.unavailable(
              nodeType: setup.type,
              reason: ModelCatalogUnavailableReason.adapterMissing,
              message: entry.value,
            ),
          );
        }
        expect(acp.catalogCalls, 0);
      });

      test(
        'readModelCatalog delegates to acp when adapter is acpInUse',
        () async {
          final expected = ModelCatalogResponse.available(
            catalog: ModelCatalog(
              nodeType: setup.type,
              defaultModelId: 'm1',
              models: const [CatalogModel(id: 'm1', label: 'M1')],
            ),
          );
          acp.catalogResponse = expected;

          final response = await node.readModelCatalog(workingDirectory: '.');

          expect(response, expected);
          expect(acp.catalogCalls, 1);
        },
      );

      test(
        'readModelCatalog returns native catalog without detecting adapter or '
        'calling acp',
        () async {
          var detectCalls = 0;
          detector
            ..next = const HarnessAdapterDetection(
              status: HarnessAdapterStatus.notInstalled,
            )
            ..onDetect = () async => detectCalls++;
          final expected = ModelCatalogResponse.available(
            catalog: ModelCatalog(
              nodeType: setup.type,
              defaultModelId: 'm1',
              models: const [CatalogModel(id: 'm1', label: 'M1')],
            ),
          );
          headless.catalogResponse = expected;

          final response = await node.readModelCatalog(workingDirectory: '.');

          expect(response, expected);
          expect(headless.catalogCalls, 1);
          expect(acp.catalogCalls, 0);
          expect(detectCalls, 0);
        },
      );

      test('readModelCatalog falls back to acp when native listing is '
          'unavailable and adapter is acpInUse', () async {
        final expected = ModelCatalogResponse.available(
          catalog: ModelCatalog(
            nodeType: setup.type,
            defaultModelId: 'm1',
            models: const [CatalogModel(id: 'm1', label: 'M1')],
          ),
        );
        acp.catalogResponse = expected;

        final response = await node.readModelCatalog(workingDirectory: '.');

        expect(response, expected);
        expect(headless.catalogCalls, 1);
        expect(acp.catalogCalls, 1);
      });

      test('readModelEfforts returns adapterMissing without calling acp when '
          'adapter is notInstalled or outdated', () async {
        final harnessName = setup.id.displayName;
        final expectedMessages = {
          HarnessAdapterStatus.notInstalled:
              '$harnessName lists its models only when the ${setup.exe} '
              'add-on is installed. Install it, then refresh. Until then, '
              'type the model and effort.',
          HarnessAdapterStatus.outdated:
              'The ${setup.exe} add-on for $harnessName is too old (needs '
              '${detector.minimumVersion} or newer). Update it, then refresh. '
              'Until then, type the model and effort.',
        };
        for (final entry in expectedMessages.entries) {
          detector.next = HarnessAdapterDetection(status: entry.key);

          final response = await node.readModelEfforts(
            modelId: 'opus',
            workingDirectory: '.',
          );

          expect(
            response,
            ModelEffortsResponse.unavailable(
              nodeType: setup.type,
              modelId: 'opus',
              reason: ModelCatalogUnavailableReason.adapterMissing,
              message: entry.value,
            ),
          );
        }
        expect(acp.effortsCalls, 0);
      });

      test(
        'readModelEfforts delegates to acp when adapter is acpInUse',
        () async {
          final expected = ModelEffortsResponse.available(
            nodeType: setup.type,
            modelId: 'opus',
            levels: const [EffortLevel(id: 'high', label: 'High')],
          );
          acp.effortsResponse = expected;

          final response = await node.readModelEfforts(
            modelId: 'opus',
            workingDirectory: '.',
          );

          expect(response, expected);
          expect(acp.effortsCalls, 1);
        },
      );

      test('uses catalogAdapterDetector for catalog and efforts while execute '
          'still uses adapterDetector', () async {
        final catalogDetector = _FakeDetector(
          setup.id,
          setup.exe,
          const HarnessAdapterDetection(
            status: HarnessAdapterStatus.acpInUse,
            version: '0.113.0',
          ),
        );
        detector.next = const HarnessAdapterDetection(
          status: HarnessAdapterStatus.notInstalled,
        );
        final splitNode = HarnessModeNode(
          acp: acp,
          headless: headless,
          adapterDetector: detector,
          catalogAdapterDetector: catalogDetector,
        );
        acp
          ..catalogResponse = ModelCatalogResponse.available(
            catalog: ModelCatalog(nodeType: setup.type, models: const []),
          )
          ..effortsResponse = ModelEffortsResponse.available(
            nodeType: setup.type,
            modelId: 'opus',
          );

        expect(
          await splitNode.readModelCatalog(workingDirectory: '.'),
          isA<ModelCatalogAvailable>(),
        );
        expect(
          await splitNode.readModelEfforts(
            modelId: 'opus',
            workingDirectory: '.',
          ),
          isA<ModelEffortsAvailable>(),
        );
        expect(acp.catalogCalls, 1);
        expect(acp.effortsCalls, 1);

        await splitNode.execute(
          const NodeExecutionContext(
            runId: 'r',
            nodeId: 'n',
            targetFolder: '.',
          ),
        );
        expect(acp.calls, 0);
        expect(headless.calls, 1);
      });
    });
  }

  test('GeminiCliNode and headless Codex return adapterMissing', () async {
    const runner = _UnusedRunner();
    const contract = FileResultContract();
    const resolver = ToolAgentResolver();

    for (final node in <Node>[
      const GeminiCliNode(
        processRunner: runner,
        resultContract: contract,
        agentPromptResolver: resolver,
      ),
      const CodexNode(
        processRunner: runner,
        resultContract: contract,
        agentPromptResolver: resolver,
      ),
    ]) {
      final response = await node.readModelCatalog(workingDirectory: '.');
      expect(
        response,
        ModelCatalogResponse.unavailable(
          nodeType: node.typeId,
          reason: ModelCatalogUnavailableReason.adapterMissing,
          message:
              'This harness does not share a list of models. Type the model '
              'name yourself.',
        ),
      );

      final efforts = await node.readModelEfforts(
        modelId: 'm1',
        workingDirectory: '.',
      );
      expect(
        efforts,
        ModelEffortsResponse.unavailable(
          nodeType: node.typeId,
          modelId: 'm1',
          reason: ModelCatalogUnavailableReason.adapterMissing,
          message:
              'This harness does not share a list of models. Type the model '
              'name yourself.',
        ),
      );
    }
  });
}

final class _UnusedRunner implements NodeProcessRunner {
  const new();

  @override
  Future<Result<ProcessExecutionResult>> run(
    ProcessInvocation invocation, {
    NodeOutputCallback? onOutput,
  }) => throw UnimplementedError();
}
