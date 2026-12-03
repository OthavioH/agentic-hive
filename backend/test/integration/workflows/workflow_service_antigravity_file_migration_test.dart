import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/workflows/file_workspace_workflow_repository.dart';
import 'package:agentic_hive_backend/src/domain/nodes/acp_session_gate.dart';
import 'package:agentic_hive_backend/src/domain/nodes/antigravity_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_registry.dart';
import 'package:agentic_hive_backend/src/domain/workflows/workflow_normalizer.dart';
import 'package:agentic_hive_backend/src/domain/workflows/workflow_repository.dart';
import 'package:agentic_hive_backend/src/domain/workflows/workflow_service.dart';
import 'package:agentic_hive_backend/src/domain/workflows/workflow_validator.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

final class _FakeProcessLauncher implements DuplexProcessLauncher {
  const new();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeResultContract implements ResultContract {
  const new();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeAgentPromptResolver implements AgentPromptResolver {
  const new();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _EmptyGlobalWorkflowRepository implements WorkflowRepository {
  @override
  Future<Result<List<Workflow>>> listAll() async => const Success(<Workflow>[]);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _SingleWorkspaceRepository implements WorkspaceRepository {
  new(this.workspace);

  final Workspace workspace;

  @override
  Future<Result<Workspace>> getById(String id) async => Success(workspace);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory root;
  late FileWorkspaceWorkflowRepository fileRepo;
  late WorkflowService service;
  const scope = WorkspaceScope('ws-1');

  setUp(() {
    root = Directory.systemTemp.createTempSync('hive_agy_file_mig_');
    fileRepo = FileWorkspaceWorkflowRepository();
    final registry = NodeRegistry()
      ..register(
        NodeDescriptors.antigravity,
        () => AntigravityNode(
          sessionGate: AcpSessionGate(),
          processLauncher: const _FakeProcessLauncher(),
          resultContract: const _FakeResultContract(),
          agentPromptResolver: const _FakeAgentPromptResolver(),
        ),
      );
    final now = DateTime.utc(2026, 12, 2, 12);
    service = WorkflowService(
      repository: _EmptyGlobalWorkflowRepository(),
      validator: WorkflowValidator(nodeRegistry: registry),
      workspaceWorkflows: fileRepo,
      workspaces: _SingleWorkspaceRepository(
        Workspace(
          id: 'ws-1',
          name: 'Workspace',
          rootPath: root.path,
          isGit: false,
          createdAt: now,
          updatedAt: now,
        ),
      ),
      normalizer: WorkflowNormalizer(registry),
    );
  });

  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  test(
    'read migrates in memory without touching file; update persists',
    () async {
      final now = DateTime.utc(2026, 12, 2, 12);
      final stored = Workflow(
        id: 'agy-wf',
        name: 'Agy Flow',
        nodes: const [
          WorkflowNode(
            id: 'n1',
            type: NodeTypeId.antigravity,
            label: 'Agy',
            position: WorkflowPosition(x: 0, y: 0),
            config: {'model': 'gemini-4-neon-medium'},
          ),
        ],
        edges: const [],
        entryNodeId: 'n1',
        createdAt: now,
        updatedAt: now,
      );
      await fileRepo.create(root.path, stored);

      final file = File(
        p.join(root.path, '.agentic-hive', 'workflows', 'agy-wf.json'),
      );
      final bytesBefore = file.readAsBytesSync();
      final mtimeBefore = file.lastModifiedSync();

      final getResp = (await service.getWorkflow(
        'agy-wf',
        scope: scope,
      )).valueOrNull!;
      final listResp = (await service.listWorkflows(scope: scope)).valueOrNull!;

      expect(file.readAsBytesSync(), bytesBefore);
      expect(file.lastModifiedSync(), mtimeBefore);
      expect(getResp.workflow.nodes.single.config, {
        'model': 'gemini-4-neon',
        'effort': 'medium',
      });
      expect(listResp.workflows.single.revision, getResp.revision);

      final updated = await service.updateWorkflow(
        'agy-wf',
        UpdateWorkflowRequest(
          name: getResp.workflow.name,
          nodes: getResp.workflow.nodes,
          edges: getResp.workflow.edges,
          entryNodeId: getResp.workflow.entryNodeId,
          revision: getResp.revision,
        ),
        scope: scope,
      );
      expect(updated, isA<Success<WorkflowResponse>>());

      final decoded =
          jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
      final nodes = decoded['nodes']! as List<Object?>;
      final nodeMap = nodes.single! as Map<String, Object?>;
      final nodeConfig = nodeMap['config']! as Map<String, Object?>;
      expect(nodeConfig, {'model': 'gemini-4-neon', 'effort': 'medium'});
    },
  );
}
