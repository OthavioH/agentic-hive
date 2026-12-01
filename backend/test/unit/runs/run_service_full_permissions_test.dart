import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/workspace/git_client.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_backend/src/domain/nodes/child_run_port.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_service.dart';
import 'package:agentic_hive_backend/src/domain/settings/execution_settings_service.dart';
import 'package:agentic_hive_backend/src/domain/workflows/workflow_repository.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_capabilities_service.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_repository.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_service.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

import '../engine/support/engine_harness.dart';

final class _FakeProcessRunner implements ProcessRunner {
  const new();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeWorkspaceRepository implements WorkspaceRepository {
  @override
  Future<Result<Workspace>> getById(String id) async => Success(
    Workspace(
      id: id,
      name: 'Workspace',
      rootPath: '.',
      isGit: false,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _SingleWorkflowRepository implements WorkflowRepository {
  new(this.workflow);

  final Workflow workflow;

  @override
  Future<Result<Workflow>> getById(String id) async => Success(workflow);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _MutableSettings implements ExecutionSettingsService {
  bool fullPermissions = false;
  int reads = 0;

  @override
  Future<Result<EffectiveExecutionSettings>> effectiveFor(
    String workspaceId,
  ) async {
    reads++;
    return Success(
      EffectiveExecutionSettings(
        defaultIsolationMode: WorkspaceIsolationMode.direct,
        ignorePatterns: const <String>[],
        defaultShell: 'sh',
        fullPermissions: fullPermissions,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late EngineHarness harness;
  late _MutableSettings settings;
  late Workflow workflow;
  late RunService service;

  setUp(() {
    harness = EngineHarness();
    settings = _MutableSettings();
    workflow = buildWorkflow(nodeIds: ['a'], edges: const []);
    service = RunService(
      runs: harness.runs,
      checkpoints: harness.checkpoints,
      events: harness.events,
      workspaces: WorkspaceService(
        workspaces: _FakeWorkspaceRepository(),
        capabilities: const WorkspaceCapabilitiesService(
          GitClient(_FakeProcessRunner()),
        ),
      ),
      workflows: _SingleWorkflowRepository(workflow),
      engine: harness.engine,
      executionSettings: settings,
    );
  });

  tearDown(() async {
    await service.waitForActiveExecutions();
  });

  Future<Run> start() async => (await service.startRun(
    const StartRunRequest(workflowId: 'wf-1', workspaceId: 'ws-1'),
  )).valueOrNull!;

  test('a run copies the setting at start, keeps it after a change and gives '
      'it to its nodes', () async {
    settings.fullPermissions = true;

    final run = await start();
    settings.fullPermissions = false;
    await service.waitForActiveExecutions();

    expect(run.fullPermissions, isTrue);
    expect(harness.runs.runs[run.id]!.fullPermissions, isTrue);
    expect(harness.script.executions.single.fullPermissions, isTrue);
  });

  test('a run started with the setting off stays off', () async {
    final run = await start();
    await service.waitForActiveExecutions();

    expect(run.fullPermissions, isFalse);
    expect(harness.script.executions.single.fullPermissions, isFalse);
  });

  test('resume uses the stored value, not the current setting', () async {
    await harness.runs.create(
      Run(
        id: 'interrupted',
        workflowId: 'wf-1',
        workflowName: 'Flow',
        workflowDefinition: workflow,
        workspaceRoot: '.',
        workspaceId: 'ws-1',
        status: RunStatus.interrupted,
        startedAt: DateTime.utc(2026),
        fullPermissions: true,
      ),
    );

    expect((await service.resumeRun('interrupted')).isSuccess, isTrue);
    await service.waitForActiveExecutions();

    expect(harness.script.executions.single.fullPermissions, isTrue);
    expect(settings.reads, 0);
  });

  test('a child run follows its parent, not the current setting', () async {
    final child = (await service.startChildRun(
      ChildRunRequest(
        parentRunId: 'parent-1',
        parentNodeId: 'fan-1',
        index: 0,
        name: 'Item 1',
        workflow: workflow,
        workspaceId: 'ws-1',
        placement: ChildRunPlacement.lentFolder,
        fullPermissions: true,
      ),
    )).valueOrNull!;
    await service.waitForActiveExecutions();

    expect(child.fullPermissions, isTrue);
    expect(harness.script.executions.single.fullPermissions, isTrue);
  });
}
