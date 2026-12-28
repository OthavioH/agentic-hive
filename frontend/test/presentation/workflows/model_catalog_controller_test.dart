import 'dart:async';

import 'package:agentic_hive_frontend/core/backend/backend_connection.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/harnesses/harness_repository_impl.dart';
import 'package:agentic_hive_frontend/data/harnesses/model_catalog_repository_impl.dart';
import 'package:agentic_hive_frontend/domain/harnesses/harness_repository.dart';
import 'package:agentic_hive_frontend/presentation/workflows/controllers/model_catalog_controller.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_backend_session.dart';
import '../../support/fake_model_catalog_repository.dart';

final class _FakeHarnessRepository implements HarnessRepository {
  Result<List<HarnessInfo>> getResult = const Success(<HarnessInfo>[]);

  @override
  Future<Result<List<HarnessInfo>>> getHarnesses() async => getResult;

  @override
  Future<Result<List<HarnessInfo>>> refreshAll() async => getResult;

  @override
  Future<Result<HarnessInfo>> refreshHarness(HarnessId id) =>
      throw UnimplementedError();

  @override
  Future<Result<HarnessInfo>> installMcp(HarnessId id) =>
      throw UnimplementedError();

  @override
  Future<Result<HarnessInfo>> installSkill(
    HarnessId id, {
    required bool overwriteModified,
  }) => throw UnimplementedError();

  @override
  Future<Result<HarnessInfo>> removeSkill(HarnessId id) =>
      throw UnimplementedError();

  @override
  Future<Result<HarnessMcpConfigListResponse>> listMcpServers(HarnessId id) =>
      throw UnimplementedError();

  @override
  Future<Result<HarnessMcpConfigListResponse>> addMcpServer(
    HarnessId id,
    SaveMcpServerRequest request,
  ) => throw UnimplementedError();

  @override
  Future<Result<HarnessMcpConfigListResponse>> updateMcpServer(
    HarnessId id,
    String serverName,
    SaveMcpServerRequest request,
  ) => throw UnimplementedError();

  @override
  Future<Result<HarnessMcpConfigListResponse>> removeMcpServer(
    HarnessId id,
    String serverName,
  ) => throw UnimplementedError();

  @override
  Future<Result<List<McpSignInState>>> listMcpSignInStates(HarnessId id) =>
      throw UnimplementedError();

  @override
  Future<Result<McpSignInState>> startMcpSignIn(
    HarnessId id,
    String serverName, {
    String? chatId,
  }) => throw UnimplementedError();

  @override
  Future<Result<McpSignInState>> cancelMcpSignIn(
    HarnessId id,
    String serverName,
  ) => throw UnimplementedError();

  @override
  Stream<HarnessInfo> watchHarnessUpdates() => const Stream.empty();

  @override
  Stream<McpSignInState> watchMcpSignInUpdates() => const Stream.empty();
}

ModelCatalog _sampleCatalog({
  String nodeType = NodeTypeId.claudeCode,
  bool levelsKnown = true,
  List<EffortLevel> levels = const <EffortLevel>[
    EffortLevel(id: 'low', label: 'Low'),
    EffortLevel(id: 'high', label: 'High'),
  ],
}) => ModelCatalog(
  nodeType: nodeType,
  defaultModelId: 'model-a',
  models: <CatalogModel>[
    CatalogModel(
      id: 'model-a',
      label: 'Model A',
      levels: levels,
      levelsKnown: levelsKnown,
    ),
  ],
);

void main() {
  group('ModelCatalogController', () {
    test('keepAlive retains state after all listeners are removed', () async {
      final repo = FakeModelCatalogRepository(
        responses: <String, ModelCatalogResponse>{
          NodeTypeId.claudeCode: ModelCatalogResponse.available(
            catalog: _sampleCatalog(),
          ),
        },
      );
      final container = ProviderContainer.test(
        overrides: [modelCatalogRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);

      final provider = modelCatalogControllerProvider(NodeTypeId.claudeCode);
      final sub = container.listen(provider, (_, _) {});
      final initial = await container.read(provider.future);
      expect(initial.catalog?.defaultModelId, 'model-a');
      expect(repo.calls, hasLength(1));

      sub.close();
      await pumpEventQueue();

      // Reading again does not re-fetch; state is still alive.
      final retained = container.read(provider).value;
      expect(retained?.catalog?.defaultModelId, 'model-a');
      expect(repo.calls, hasLength(1));
    });

    test(
      'refresh keeps previous value while loading and sets refreshFailure on '
      'error',
      () async {
        final completer = Completer<ModelCatalogResponse>();
        final repo = FakeModelCatalogRepository(
          responses: <String, ModelCatalogResponse>{
            NodeTypeId.claudeCode: ModelCatalogResponse.available(
              catalog: _sampleCatalog(),
            ),
          },
        );
        final container = ProviderContainer.test(
          overrides: [modelCatalogRepositoryProvider.overrideWithValue(repo)],
        );
        addTearDown(container.dispose);

        final provider = modelCatalogControllerProvider(NodeTypeId.claudeCode);
        await container.read(provider.future);

        repo.pendingCompleters[NodeTypeId.claudeCode] = completer;
        final refreshFuture = container.read(provider.notifier).refresh();
        await pumpEventQueue();

        final duringRefresh = container.read(provider);
        expect(duringRefresh.isLoading, isTrue);
        expect(duringRefresh.value?.catalog?.models, hasLength(1));

        repo.pendingCompleters.remove(NodeTypeId.claudeCode);
        repo.failure = const NetworkFailure('offline');
        completer.complete(
          const ModelCatalogResponse.unavailable(
            nodeType: NodeTypeId.claudeCode,
            reason: ModelCatalogUnavailableReason.probeFailed,
          ),
        );
        await refreshFuture;

        final afterError = container.read(provider).value!;
        expect(afterError.catalog?.models, hasLength(1));
        expect(
          afterError.refreshFailure?.reason,
          ModelCatalogUnavailableReason.probeFailed,
        );
      },
    );

    test('applyChange handles available, unavailable, and listing', () async {
      final repo = FakeModelCatalogRepository(
        responses: <String, ModelCatalogResponse>{
          NodeTypeId.claudeCode: const ModelCatalogResponse.listing(
            nodeType: NodeTypeId.claudeCode,
          ),
        },
      );
      final container = ProviderContainer.test(
        overrides: [modelCatalogRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);

      final provider = modelCatalogControllerProvider(NodeTypeId.claudeCode);
      final notifier = container.read(provider.notifier);
      final initial = await container.read(provider.future);
      expect(initial.response, isA<ModelCatalogListing>());

      // Listing -> available resolves to catalog.
      notifier.applyChange(
        ModelCatalogResponse.available(catalog: _sampleCatalog()),
      );
      expect(container.read(provider).value!.catalog?.models, hasLength(1));
      expect(container.read(provider).value!.refreshFailure, isNull);

      // Listing over a catalog is ignored.
      notifier.applyChange(
        const ModelCatalogResponse.listing(nodeType: NodeTypeId.claudeCode),
      );
      expect(container.read(provider).value!.catalog?.models, hasLength(1));

      // Unavailable over a catalog keeps the list and sets refreshFailure.
      notifier.applyChange(
        const ModelCatalogResponse.unavailable(
          nodeType: NodeTypeId.claudeCode,
          reason: ModelCatalogUnavailableReason.probeFailed,
        ),
      );
      final withFailure = container.read(provider).value!;
      expect(withFailure.catalog?.models, hasLength(1));
      expect(
        withFailure.refreshFailure?.reason,
        ModelCatalogUnavailableReason.probeFailed,
      );

      // Available clears refreshFailure.
      notifier.applyChange(
        ModelCatalogResponse.available(catalog: _sampleCatalog()),
      );
      expect(container.read(provider).value!.refreshFailure, isNull);

      // Listing -> unavailable when no catalog resolves to unavailable.
      final codexProvider = modelCatalogControllerProvider(NodeTypeId.codex);
      repo.responses[NodeTypeId.codex] = const ModelCatalogResponse.listing(
        nodeType: NodeTypeId.codex,
      );
      await container.read(codexProvider.future);
      container
          .read(codexProvider.notifier)
          .applyChange(
            const ModelCatalogResponse.unavailable(
              nodeType: NodeTypeId.codex,
              reason: ModelCatalogUnavailableReason.adapterMissing,
            ),
          );
      expect(
        container.read(codexProvider).value!.response,
        isA<ModelCatalogUnavailable>(),
      );
    });

    test('applyLevels merges levels and sets levelsKnown=true', () async {
      final repo = FakeModelCatalogRepository(
        responses: <String, ModelCatalogResponse>{
          NodeTypeId.codex: ModelCatalogResponse.available(
            catalog: _sampleCatalog(
              nodeType: NodeTypeId.codex,
              levelsKnown: false,
              levels: const <EffortLevel>[],
            ),
          ),
        },
      );
      final container = ProviderContainer.test(
        overrides: [modelCatalogRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);

      final provider = modelCatalogControllerProvider(NodeTypeId.codex);
      await container.read(provider.future);

      container.read(provider.notifier).applyLevels(
        'model-a',
        const <EffortLevel>[
          EffortLevel(id: 'low', label: 'Low'),
          EffortLevel(id: 'medium', label: 'Medium'),
        ],
      );

      final model = container.read(provider).value!.catalog!.models.single;
      expect(model.levelsKnown, isTrue);
      expect(model.levels.map((l) => l.id), <String>['low', 'medium']);
    });

    testWidgets(
      'watchdog times out refreshing and listing after 90s and cancels on '
      'event',
      (tester) async {
        final repo = FakeModelCatalogRepository(
          responses: <String, ModelCatalogResponse>{
            NodeTypeId.claudeCode: ModelCatalogResponse.available(
              catalog: _sampleCatalog(),
              refreshing: true,
            ),
            NodeTypeId.codex: const ModelCatalogResponse.listing(
              nodeType: NodeTypeId.codex,
            ),
            NodeTypeId.antigravity: const ModelCatalogResponse.listing(
              nodeType: NodeTypeId.antigravity,
            ),
          },
        );
        final container = ProviderContainer.test(
          overrides: [modelCatalogRepositoryProvider.overrideWithValue(repo)],
        );
        addTearDown(container.dispose);

        final claudeProvider = modelCatalogControllerProvider(
          NodeTypeId.claudeCode,
        );
        final codexProvider = modelCatalogControllerProvider(NodeTypeId.codex);
        final agyProvider = modelCatalogControllerProvider(
          NodeTypeId.antigravity,
        );

        unawaited(container.read(claudeProvider.future));
        unawaited(container.read(codexProvider.future));
        unawaited(container.read(agyProvider.future));
        await tester.pump();

        // Event before 90s cancels watchdog for antigravity.
        const earlySeconds = 30;
        await tester.pump(const Duration(seconds: earlySeconds));
        container
            .read(agyProvider.notifier)
            .applyChange(
              ModelCatalogResponse.available(
                catalog: _sampleCatalog(nodeType: NodeTypeId.antigravity),
              ),
            );

        // Advance past 90s total.
        const remainingSeconds = 61;
        await tester.pump(const Duration(seconds: remainingSeconds));

        final claudeState = container.read(claudeProvider).value!;
        expect(claudeState.updating, isFalse);
        expect(claudeState.catalog?.models, hasLength(1));
        expect(
          claudeState.refreshFailure?.reason,
          ModelCatalogUnavailableReason.probeFailed,
        );

        final codexState = container.read(codexProvider).value!;
        expect(codexState.response, isA<ModelCatalogUnavailable>());

        final agyState = container.read(agyProvider).value!;
        expect(agyState.catalog?.models, hasLength(1));
        expect(agyState.refreshFailure, isNull);
      },
    );
  });

  group('modelEfforts', () {
    test(
      'success merges into controller; failure returns unavailable',
      () async {
        final repo = FakeModelCatalogRepository(
          responses: <String, ModelCatalogResponse>{
            NodeTypeId.codex: ModelCatalogResponse.available(
              catalog: _sampleCatalog(
                nodeType: NodeTypeId.codex,
                levelsKnown: false,
                levels: const <EffortLevel>[],
              ),
            ),
          },
          effortsResponses: <(String, String), ModelEffortsResponse>{
            (NodeTypeId.codex, 'model-a'): const ModelEffortsResponse.available(
              nodeType: NodeTypeId.codex,
              modelId: 'model-a',
              levels: <EffortLevel>[EffortLevel(id: 'high', label: 'High')],
            ),
          },
        );
        final container = ProviderContainer.test(
          overrides: [modelCatalogRepositoryProvider.overrideWithValue(repo)],
        );
        addTearDown(container.dispose);

        final catalogProvider = modelCatalogControllerProvider(
          NodeTypeId.codex,
        );
        await container.read(catalogProvider.future);

        final res = await container.read(
          modelEffortsProvider(NodeTypeId.codex, 'model-a').future,
        );
        expect(res, isA<ModelEffortsAvailable>());
        final updatedModel = container
            .read(catalogProvider)
            .value!
            .catalog!
            .models
            .single;
        expect(updatedModel.levelsKnown, isTrue);
        expect(updatedModel.levels.single.id, 'high');

        // Failure returns unavailable and does not touch catalog.
        repo.effortsFailure = const NetworkFailure('offline');
        final failRes = await container.read(
          modelEffortsProvider(NodeTypeId.codex, 'other').future,
        );
        expect(
          failRes,
          isA<ModelEffortsUnavailable>().having(
            (u) => u.reason,
            'reason',
            ModelCatalogUnavailableReason.probeFailed,
          ),
        );
      },
    );
  });

  group('modelCatalogSync', () {
    test('preloads ready harnesses, invalidates on reconnect, and applies WS '
        'events only to existing controllers', () async {
      final session1 = FakeBackendSession();
      final conn = FakeBackendConnection(session1);
      final harnessRepo = _FakeHarnessRepository()
        ..getResult = Success<List<HarnessInfo>>(<HarnessInfo>[
          HarnessInfo(
            id: HarnessId.claudeCode,
            displayName: 'Claude Code',
            status: HarnessStatus.ready,
            checkedAt: DateTime(2026),
          ),
          HarnessInfo(
            id: HarnessId.codex,
            displayName: 'Codex',
            status: HarnessStatus.notInstalled,
            checkedAt: DateTime(2026),
          ),
        ]);
      final catalogRepo = FakeModelCatalogRepository();
      final container = ProviderContainer.test(
        overrides: [
          backendConnectionProvider.overrideWith(() => conn),
          harnessRepositoryProvider.overrideWithValue(harnessRepo),
          modelCatalogRepositoryProvider.overrideWithValue(catalogRepo),
        ],
      );
      addTearDown(() async {
        await session1.close();
        container.dispose();
      });

      container.read(modelCatalogSyncProvider);
      await pumpEventQueue();

      // Preloaded ready harness (claudeCode), skipped notInstalled (codex).
      expect(catalogRepo.calls.map((c) => c.$1).toList(), <String>[
        NodeTypeId.claudeCode,
      ]);

      // WS event for existing controller updates it.
      session1.emit(
        modelCatalogChangedEnvelope(
          ModelCatalogChangedPayload(
            nodeType: NodeTypeId.claudeCode,
            response: ModelCatalogResponse.available(catalog: _sampleCatalog()),
          ),
        ),
      );
      await pumpEventQueue();
      expect(
        container
            .read(modelCatalogControllerProvider(NodeTypeId.claudeCode))
            .value
            ?.catalog
            ?.defaultModelId,
        'model-a',
      );

      // WS event for non-existent controller does not create one.
      session1.emit(
        modelCatalogChangedEnvelope(
          ModelCatalogChangedPayload(
            nodeType: NodeTypeId.antigravity,
            response: ModelCatalogResponse.available(
              catalog: _sampleCatalog(nodeType: NodeTypeId.antigravity),
            ),
          ),
        ),
      );
      await pumpEventQueue();
      expect(
        container.read(
          modelCatalogControllerProvider(NodeTypeId.antigravity).exists,
        ),
        isFalse,
      );

      // Reconnect re-reads existing controller while keeping its value.
      final session2 = FakeBackendSession();
      addTearDown(session2.close);
      conn.reconnectWith(session2);
      await pumpEventQueue();

      expect(
        catalogRepo.calls.where((c) => c.$1 == NodeTypeId.claudeCode).length,
        2,
      );
    });
  });
}
