@Timeout(Duration(seconds: 60))
library;

import 'dart:io';

import 'package:agentic_hive_backend/src/data/pauses/drift_pause_repository.dart';
import 'package:agentic_hive_backend/src/data/runs/drift_checkpoint_repository.dart';
import 'package:agentic_hive_backend/src/data/runs/drift_run_repository.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

import 'support/harness.dart';

void main() {
  test('startup closes a pending permission request and fails the attempt '
      '(ADR 0034)', () async {
    final dataDir = (await createTempDir()).path;
    final workspace = (await createTempDir()).path;
    final db = AppDatabase.open(File(configFor(dataDir).databasePath));
    final at = DateTime.utc(2026, 12);
    try {
      await DriftRunRepository(db).create(
        Run(
          id: 'run-1',
          workflowName: 'Flow',
          // A command node, so no harness can ever start here.
          workflowDefinition: Workflow(
            id: 'wf-1',
            name: 'Flow',
            nodes: const [
              WorkflowNode(
                id: 'n1',
                type: NodeTypeId.command,
                label: 'Build',
                position: WorkflowPosition(x: 0, y: 0),
              ),
            ],
            edges: const [],
            entryNodeId: 'n1',
            createdAt: at,
            updatedAt: at,
          ),
          workspaceRoot: workspace,
          status: RunStatus.paused,
          startedAt: at,
        ),
      );
      // One failure short of the circuit breaker: the expiry ends the run.
      await DriftCheckpointRepository(db).append(
        id: 'cp-1',
        runId: 'run-1',
        pendingNodeIds: const ['n1'],
        attemptsByEdge: const {},
        circuitBreakerCount: 2,
        nodeOutputs: const {},
        createdAt: at,
      );
      final pauses = DriftPauseRepository(db);
      await pauses.create(
        Pause(
          id: 'p1',
          runId: 'run-1',
          nodeId: 'n1',
          kind: PauseKind.permissionRequest,
          status: PauseStatus.pending,
          workflowName: 'Flow',
          nodeLabel: 'Build',
          createdAt: at,
        ),
      );
      await pauses.close();
    } finally {
      await db.close();
    }

    final backend = await startBackend(dataDir);
    final client = openClient(backend.socketPath);

    Run? run;
    for (var i = 0; i < 100; i++) {
      run = Run.fromJson((await client.get('/api/v1/runs/run-1')).json);
      if (run.status == RunStatus.failed) break;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(run!.status, RunStatus.failed);
    expect(run.errorMessage, contains('permission request was pending'));
    final pauses = PausesListResponse.fromJson(
      (await client.get('/api/v1/pauses?status=cancelled')).json,
    );
    expect(pauses.items.map((p) => p.id), ['p1']);
  });
}
