import 'dart:async';

import 'package:agentic_hive_frontend/core/backend/backend_connection.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/workflows/workflow_deletion_providers.dart';
import 'package:agentic_hive_frontend/data/workflows/workflow_providers.dart';
import 'package:agentic_hive_frontend/data/workspace/workspace_providers.dart';
import 'package:agentic_hive_frontend/domain/workflows/workflow_changes_source.dart';
import 'package:agentic_hive_frontend/domain/workflows/workflow_deletion_events.dart';
import 'package:agentic_hive_frontend/domain/workflows/workflow_deletion_update.dart';
import 'package:agentic_hive_frontend/domain/workflows/workflow_repository.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_selection_store.dart';
import 'package:agentic_hive_frontend/presentation/workflows/controllers/workflows_list_controller.dart';
import 'package:agentic_hive_frontend/presentation/workspace/controllers/workspace_registry_controller.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_backend_session.dart';
import '../workspace/fake_workspace_repository.dart';

final class _FakeDeletionEvents implements WorkflowDeletionEventsSource {
  final StreamController<WorkflowDeletionFinished> finishedController =
      StreamController<WorkflowDeletionFinished>.broadcast();

  @override
  Stream<WorkflowDeletionFinished> get finished => finishedController.stream;

  @override
  Stream<WorkflowDeletionStatus> get progress =>
      const Stream<WorkflowDeletionStatus>.empty();
}

final class _FakeWorkflowRepository implements WorkflowRepository {
  final DateTime now = DateTime.utc(2026, 11, 20, 12);
  Result<List<WorkflowSummary>>? listOverride;
  Completer<void>? listGate;
  final List<String?> listedScopes = <String?>[];
  final List<String?> deletedScopes = <String?>[];
  final List<String?> createdScopes = <String?>[];
  final List<WorkflowSummary> items = <WorkflowSummary>[];

  void seedDefaults() {
    items
      ..clear()
      ..addAll(<WorkflowSummary>[
        WorkflowSummary(
          id: 'wf-1',
          name: 'PR Review',
          description: 'Reviews pull requests',
          nodeCount: 3,
          edgeCount: 2,
          hasValidationErrors: false,
          updatedAt: now,
        ),
        WorkflowSummary(
          id: 'wf-2',
          name: 'Deploy Check',
          description: 'Runs smoke tests',
          nodeCount: 1,
          edgeCount: 0,
          hasValidationErrors: true,
          updatedAt: now,
        ),
      ]);
  }

  @override
  Future<Result<List<WorkflowSummary>>> listWorkflows({
    DefinitionScope scope = const GlobalScope(),
  }) async {
    listedScopes.add(scope.workspaceIdOrNull);
    if (listGate != null) {
      await listGate!.future;
    }
    if (listOverride != null) return listOverride!;
    return Success(List<WorkflowSummary>.from(items));
  }

  @override
  Future<Result<WorkflowResponse>> createWorkflow(
    CreateWorkflowRequest request,
  ) async {
    createdScopes.add(request.workspaceId);
    final wf = Workflow(
      id: 'wf-3',
      name: request.name,
      description: request.description,
      nodes: request.nodes,
      edges: request.edges,
      entryNodeId: request.entryNodeId,
      createdAt: now,
      updatedAt: now,
    );
    items.add(
      WorkflowSummary(
        id: wf.id,
        name: wf.name,
        description: wf.description,
        nodeCount: wf.nodes.length,
        edgeCount: wf.edges.length,
        hasValidationErrors: true,
        updatedAt: now,
      ),
    );
    return Success(
      WorkflowResponse(
        workflow: wf,
        validation: const WorkflowValidationResult(isValid: false),
      ),
    );
  }

  @override
  Future<Result<WorkflowResponse>> duplicateWorkflow(
    String id, {
    String? name,
    DefinitionScope scope = const GlobalScope(),
  }) async {
    final source = items.firstWhere((w) => w.id == id);
    final copy = WorkflowSummary(
      id: '$id-copy',
      name: name ?? '${source.name} (Copy)',
      description: source.description,
      nodeCount: source.nodeCount,
      edgeCount: source.edgeCount,
      hasValidationErrors: source.hasValidationErrors,
      updatedAt: now,
    );
    items.add(copy);
    return Success(
      WorkflowResponse(
        workflow: Workflow(
          id: copy.id,
          name: copy.name,
          nodes: const <WorkflowNode>[],
          edges: const <WorkflowEdge>[],
          createdAt: now,
          updatedAt: now,
        ),
        validation: const WorkflowValidationResult(isValid: true),
      ),
    );
  }

  @override
  Stream<WorkflowDeletionUpdate> deleteWorkflow(
    String id, {
    DefinitionScope scope = const GlobalScope(),
    String? revision,
    bool force = false,
  }) {
    deletedScopes.add(scope.workspaceIdOrNull);
    items.removeWhere((w) => w.id == id);
    return Stream.value(const WorkflowDeletionSucceeded());
  }

  @override
  Future<Result<WorkflowResponse>> getWorkflow(
    String id, {
    DefinitionScope scope = const GlobalScope(),
  }) async => const FailureResult(NotFoundFailure('unused'));

  @override
  Future<Result<WorkflowResponse>> updateWorkflow(
    String id,
    UpdateWorkflowRequest request, {
    DefinitionScope scope = const GlobalScope(),
  }) async => const FailureResult(NotFoundFailure('unused'));

  @override
  Future<Result<WorkflowValidationResult>> validateWorkflow(
    Workflow workflow,
  ) async => const Success(WorkflowValidationResult(isValid: true));
}

final class _FakeChangesSource implements WorkflowChangesSource {
  const new(this.changes);

  @override
  final Stream<WorkflowsChangedPayload> changes;
}

final class _MemorySelectionStore implements WorkspaceSelectionStore {
  @override
  Future<String?> load() async => null;

  @override
  Future<void> save(String? workspaceId) async {}
}

void main() {
  group('WorkflowsListController', () {
    test('loads workflows and filters by search query', () async {
      final repo = _FakeWorkflowRepository()..seedDefaults();
      final container = ProviderContainer.test(
        overrides: [workflowRepositoryProvider.overrideWithValue(repo)],
      );

      final initial = await container.read(
        workflowsListControllerProvider.future,
      );
      expect(initial.workflows, hasLength(2));
      expect(initial.filteredWorkflows, hasLength(2));

      container
          .read(workflowsListControllerProvider.notifier)
          .setSearchQuery('smoke');
      final filtered = container
          .read(workflowsListControllerProvider)
          .requireValue;
      expect(filtered.filteredWorkflows.map((w) => w.id), <String>['wf-2']);
    });

    test('create, duplicate, and delete update list state', () async {
      final repo = _FakeWorkflowRepository()..seedDefaults();
      final container = ProviderContainer.test(
        overrides: [workflowRepositoryProvider.overrideWithValue(repo)],
      );

      await container.read(workflowsListControllerProvider.future);
      final notifier = container.read(workflowsListControllerProvider.notifier);

      final created = await notifier.createWorkflow(name: 'Nightly');
      expect(created.isSuccess, isTrue);
      expect(
        container.read(workflowsListControllerProvider).requireValue.workflows,
        hasLength(3),
      );

      final duplicated = await notifier.duplicateWorkflow('wf-1');
      expect(duplicated.isSuccess, isTrue);
      expect(
        container.read(workflowsListControllerProvider).requireValue.workflows,
        hasLength(4),
      );

      notifier.removeWorkflow('wf-2', scope: const GlobalScope());
      expect(
        container
            .read(workflowsListControllerProvider)
            .requireValue
            .workflows
            .any((w) => w.id == 'wf-2'),
        isFalse,
      );
    });

    group('deletions ended by another client', () {
      late _FakeDeletionEvents events;
      late _FakeWorkflowRepository repo;
      late ProviderContainer container;

      setUp(() async {
        events = _FakeDeletionEvents();
        repo = _FakeWorkflowRepository()..seedDefaults();
        repo.items[0] = repo.items[0].copyWith(deleting: true);
        container = ProviderContainer.test(
          overrides: [
            workflowRepositoryProvider.overrideWithValue(repo),
            workspaceRepositoryProvider.overrideWithValue(
              FakeWorkspaceRepository(),
            ),
            workflowDeletionEventsSourceProvider.overrideWithValue(events),
          ],
        );
        await container.read(workspaceRegistryControllerProvider.future);
        // Keep the auto-disposed list alive while the events arrive.
        container.listen(workflowsListControllerProvider, (_, _) {});
        await container.read(workflowsListControllerProvider.future);
      });

      tearDown(() => events.finishedController.close());

      test('workflow.deleted clears the row whoever started it', () async {
        events.finishedController.add(
          const WorkflowDeletionFinished(
            operationId: 'op-9',
            workflowId: 'wf-1',
          ),
        );
        await pumpEventQueue();

        final ids = container
            .read(workflowsListControllerProvider)
            .requireValue
            .workflows
            .map((w) => w.id);
        expect(ids, ['wf-2']);
      });

      test('workflow.delete.failed returns the row to normal', () async {
        events.finishedController.add(
          const WorkflowDeletionFinished(
            operationId: 'op-9',
            workflowId: 'wf-1',
            failure: BackendFailure('Database is locked.'),
          ),
        );
        await pumpEventQueue();

        final workflows = container
            .read(workflowsListControllerProvider)
            .requireValue
            .workflows;
        expect(workflows.map((w) => w.id), ['wf-1', 'wf-2']);
        expect(workflows.first.deleting, isFalse);
      });
    });

    test('setDeleting marks only the workflow of that scope', () async {
      final repo = _FakeWorkflowRepository()..seedDefaults();
      repo.items.add(
        WorkflowSummary(
          id: 'wf-1',
          name: 'Scoped copy',
          scope: const WorkspaceScope('ws-1'),
          nodeCount: 0,
          edgeCount: 0,
          hasValidationErrors: false,
          updatedAt: repo.now,
        ),
      );
      final container = ProviderContainer.test(
        overrides: [workflowRepositoryProvider.overrideWithValue(repo)],
      );
      await container.read(workflowsListControllerProvider.future);

      container
          .read(workflowsListControllerProvider.notifier)
          .setDeleting(
            'wf-1',
            scope: const WorkspaceScope('ws-1'),
            deleting: true,
          );

      final workflows = container
          .read(workflowsListControllerProvider)
          .requireValue
          .workflows;
      expect(
        workflows
            .where((w) => w.deleting)
            .map((w) => w.scope.workspaceIdOrNull),
        ['ws-1'],
      );

      container
          .read(workflowsListControllerProvider.notifier)
          .setDeleting(
            'wf-1',
            scope: const WorkspaceScope('ws-1'),
            deleting: false,
          );
      expect(
        container
            .read(workflowsListControllerProvider)
            .requireValue
            .workflows
            .any((w) => w.deleting),
        isFalse,
      );
    });

    test('removeWorkflow removes only the workflow of that scope', () async {
      final repo = _FakeWorkflowRepository()..seedDefaults();
      repo.items.add(
        WorkflowSummary(
          id: 'wf-1',
          name: 'Scoped copy',
          scope: const WorkspaceScope('ws-1'),
          nodeCount: 0,
          edgeCount: 0,
          hasValidationErrors: false,
          updatedAt: repo.now,
        ),
      );
      final container = ProviderContainer.test(
        overrides: [workflowRepositoryProvider.overrideWithValue(repo)],
      );
      await container.read(workflowsListControllerProvider.future);

      container
          .read(workflowsListControllerProvider.notifier)
          .removeWorkflow('wf-1', scope: const WorkspaceScope('ws-1'));

      final ids = container
          .read(workflowsListControllerProvider)
          .requireValue
          .workflows
          .map((w) => (w.id, w.scope.workspaceIdOrNull))
          .toList();
      expect(ids, [('wf-1', null), ('wf-2', null)]);
    });

    group('workspace scope', () {
      late FakeWorkspaceRepository workspaces;
      final changes = StreamController<WorkflowsChangedPayload>.broadcast();

      setUp(() => workspaces = FakeWorkspaceRepository());
      tearDown(() async {
        // Subscriptions are cancelled by the container; keep the controller.
      });

      ProviderContainer scopedContainer(_FakeWorkflowRepository repo) =>
          ProviderContainer.test(
            overrides: [
              workflowRepositoryProvider.overrideWithValue(repo),
              workflowChangesSourceProvider.overrideWithValue(
                _FakeChangesSource(changes.stream),
              ),
              workspaceRepositoryProvider.overrideWithValue(workspaces),
              workspaceSelectionStoreProvider.overrideWithValue(
                _MemorySelectionStore(),
              ),
            ],
          );

      test('lists the current workspace plus global workflows', () async {
        workspaces.workspaces = [makeWorkspace(name: 'One')];
        final repo = _FakeWorkflowRepository()..seedDefaults();
        final container = scopedContainer(repo);
        await container.read(workspaceRegistryControllerProvider.future);

        await container.read(workflowsListControllerProvider.future);

        expect(repo.listedScopes.last, 'ws-1');
      });

      test('the Global entry lists only global workflows', () async {
        workspaces.workspaces = [makeWorkspace(name: 'One')];
        final repo = _FakeWorkflowRepository()..seedDefaults();
        final container = scopedContainer(repo);
        await container.read(workspaceRegistryControllerProvider.future);
        await container.read(workflowsListControllerProvider.future);

        await container
            .read(workspaceRegistryControllerProvider.notifier)
            .selectGlobal();
        await container.read(workflowsListControllerProvider.future);

        expect(repo.listedScopes.last, isNull);
      });

      test(
        'creates in the requested scope and removes in that scope',
        () async {
          workspaces.workspaces = [makeWorkspace(name: 'One')];
          final repo = _FakeWorkflowRepository()..seedDefaults();
          final container = scopedContainer(repo);
          await container.read(workspaceRegistryControllerProvider.future);
          await container.read(workflowsListControllerProvider.future);
          final notifier = container.read(
            workflowsListControllerProvider.notifier,
          );

          await notifier.createWorkflow(
            name: 'In repo',
            scope: const WorkspaceScope('ws-1'),
          );
          await notifier.createWorkflow(name: 'Everywhere');
          notifier.removeWorkflow('wf-1', scope: const WorkspaceScope('ws-1'));

          expect(repo.createdScopes, ['ws-1', null]);
        },
      );

      test('a live change of the current workspace reloads the list', () async {
        workspaces.workspaces = [makeWorkspace(name: 'One')];
        final repo = _FakeWorkflowRepository()..seedDefaults();
        final container = scopedContainer(repo);
        await container.read(workspaceRegistryControllerProvider.future);
        await container.read(workflowsListControllerProvider.future);
        final before = repo.listedScopes.length;

        changes.add(
          const WorkflowsChangedPayload(
            kind: WorkflowChangeKind.created,
            id: 'pulled',
            workspaceId: 'ws-1',
          ),
        );
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(repo.listedScopes.length, before + 1);

        changes.add(
          const WorkflowsChangedPayload(
            kind: WorkflowChangeKind.created,
            id: 'other',
            workspaceId: 'ws-other',
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(repo.listedScopes.length, before + 1);
      });

      test('a live change of a global workflow reloads the list', () async {
        workspaces.workspaces = [makeWorkspace(name: 'One')];
        final repo = _FakeWorkflowRepository()..seedDefaults();
        final container = scopedContainer(repo);
        await container.read(workspaceRegistryControllerProvider.future);
        await container.read(workflowsListControllerProvider.future);
        final before = repo.listedScopes.length;

        changes.add(
          const WorkflowsChangedPayload(
            kind: WorkflowChangeKind.created,
            id: 'g',
          ),
        );
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(repo.listedScopes.length, before + 1);
      });
    });

    test('surfaces load error in AsyncError', () async {
      final repo = _FakeWorkflowRepository()
        ..listOverride = const FailureResult(NetworkFailure('offline'));
      final container = ProviderContainer.test(
        retry: (_, _) => null,
        overrides: [workflowRepositoryProvider.overrideWithValue(repo)],
      )..listen(workflowsListControllerProvider, (_, _) {});

      await expectLater(
        container.read(workflowsListControllerProvider.future),
        throwsA(isA<NetworkFailure>()),
      );
    });

    group('live feed lifetime', () {
      test(
        'a workflow change several frames after open reloads the list',
        () async {
          final session = FakeBackendSession();
          addTearDown(session.close);
          final repo = _FakeWorkflowRepository()..seedDefaults();
          final container = ProviderContainer.test(
            overrides: [
              workflowRepositoryProvider.overrideWithValue(repo),
              backendConnectionProvider.overrideWith(
                () => FakeBackendConnection(session),
              ),
            ],
          )..listen(workflowsListControllerProvider, (_, _) {});

          await container.read(workflowsListControllerProvider.future);
          final before = repo.listedScopes.length;

          for (var i = 0; i < 5; i++) {
            await Future<void>.delayed(Duration.zero);
          }
          await Future<void>.delayed(HiveMotionTokens.standard.short);

          session.emit(
            workflowsChangedEnvelope(
              const WorkflowsChangedPayload(
                kind: WorkflowChangeKind.created,
                id: 'x',
              ),
            ),
          );
          await Future<void>.delayed(Duration.zero);
          await Future<void>.delayed(Duration.zero);

          expect(repo.listedScopes.length, before + 1);
        },
      );

      test('manual refresh keeps data and never emits AsyncLoading after the '
          'first load', () async {
        final repo = _FakeWorkflowRepository()..seedDefaults();
        final states = <AsyncValue<WorkflowsListState>>[];
        final container =
            ProviderContainer.test(
              overrides: [workflowRepositoryProvider.overrideWithValue(repo)],
            )..listen(
              workflowsListControllerProvider,
              (_, next) => states.add(next),
            );

        await container.read(workflowsListControllerProvider.future);
        states.clear();

        final gate = Completer<void>();
        repo.listGate = gate;
        repo.items.add(
          WorkflowSummary(
            id: 'wf-3',
            name: 'New Flow',
            nodeCount: 0,
            edgeCount: 0,
            hasValidationErrors: false,
            updatedAt: repo.now,
          ),
        );

        final refreshFuture = container
            .read(workflowsListControllerProvider.notifier)
            .refresh();
        await Future<void>.delayed(Duration.zero);

        final inFlight = container.read(workflowsListControllerProvider);
        expect(inFlight, isA<AsyncData<WorkflowsListState>>());
        expect(inFlight.requireValue.isRefreshing, isTrue);
        expect(inFlight.requireValue.workflows, hasLength(2));

        gate.complete();
        await refreshFuture;

        expect(states.any((s) => s.isLoading), isFalse);
        final done = container
            .read(workflowsListControllerProvider)
            .requireValue;
        expect(done.isRefreshing, isFalse);
        expect(done.workflows, hasLength(3));
      });

      test(
        'a failed manual refresh keeps the list and sets actionFailure',
        () async {
          final repo = _FakeWorkflowRepository()..seedDefaults();
          final container = ProviderContainer.test(
            overrides: [workflowRepositoryProvider.overrideWithValue(repo)],
          )..listen(workflowsListControllerProvider, (_, _) {});

          await container.read(workflowsListControllerProvider.future);
          repo.listOverride = const FailureResult(NetworkFailure('offline'));

          await container
              .read(workflowsListControllerProvider.notifier)
              .refresh();

          final current = container.read(workflowsListControllerProvider);
          expect(current, isA<AsyncData<WorkflowsListState>>());
          expect(current.requireValue.workflows, hasLength(2));
          expect(current.requireValue.isRefreshing, isFalse);
          expect(current.requireValue.actionFailure, isA<NetworkFailure>());
        },
      );

      test('refresh after a failed first load shows AsyncLoading', () async {
        final repo = _FakeWorkflowRepository()
          ..listOverride = const FailureResult(NetworkFailure('offline'));
        final states = <AsyncValue<WorkflowsListState>>[];
        final container =
            ProviderContainer.test(
              retry: (_, _) => null,
              overrides: [workflowRepositoryProvider.overrideWithValue(repo)],
            )..listen(
              workflowsListControllerProvider,
              (_, next) => states.add(next),
            );

        await expectLater(
          container.read(workflowsListControllerProvider.future),
          throwsA(isA<NetworkFailure>()),
        );
        states.clear();

        repo
          ..listOverride = null
          ..seedDefaults();
        await container
            .read(workflowsListControllerProvider.notifier)
            .refresh();

        expect(states.any((s) => s.isLoading), isTrue);
        expect(
          container
              .read(workflowsListControllerProvider)
              .requireValue
              .workflows,
          hasLength(2),
        );
      });
    });
  });
}
