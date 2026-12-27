import 'dart:async';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_prewarmer.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_service.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

final class _FakeHarnessService implements HarnessService {
  int listCalls = 0;
  Result<List<HarnessInfo>> nextList = const Success(<HarnessInfo>[]);

  @override
  Future<Result<List<HarnessInfo>>> listHarnesses() async {
    listCalls++;
    return nextList;
  }

  @override
  Stream<HarnessInfo> get statusUpdates => const Stream<HarnessInfo>.empty();

  @override
  Stream<HarnessInfo> get detections => const Stream<HarnessInfo>.empty();

  @override
  HarnessInfo? cachedInfo(HarnessId id) => null;

  @override
  Future<Result<List<HarnessInfo>>> refreshAll() => listHarnesses();

  @override
  Future<Result<HarnessInfo>> refreshOne(HarnessId id) =>
      throw UnimplementedError();

  @override
  Future<Result<HarnessInfo>> installMcp(HarnessId id) =>
      throw UnimplementedError();

  @override
  Future<Result<HarnessInfo>> installSkill(
    HarnessId id, {
    bool overwriteModified = false,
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
  Future<void> applyExecutableOverrides(
    Map<HarnessId, String> overrides, {
    bool triggerRefresh = true,
  }) async {}

  @override
  void reportAuthError(HarnessId id, {String? message}) {}

  @override
  void reportOutdated(HarnessId id, {String? message}) {}

  @override
  Future<void> dispose() async {}
}

final class _FakeCatalogService implements ModelCatalogService {
  final List<String> calls = [];
  final Map<String, Completer<void>> gates = {};

  @override
  Future<void> prewarm(String nodeType) {
    calls.add(nodeType);
    final gate = Completer<void>();
    gates[nodeType] = gate;
    return gate.future;
  }

  @override
  Future<void> offerSessionCatalog(ModelCatalog offered) async {}

  @override
  Future<Result<ModelCatalogResponse>> read(
    String nodeType, {
    bool refresh = false,
  }) => throw UnimplementedError();

  @override
  Future<Result<ModelEffortsResponse>> readEfforts(
    String nodeType,
    String modelId,
  ) => throw UnimplementedError();
}

HarnessInfo _info(HarnessId id, HarnessStatus status) => HarnessInfo(
  id: id,
  displayName: id.displayName,
  status: status,
  checkedAt: DateTime.utc(2026, 12, 14),
);

void main() {
  late _FakeHarnessService harnesses;
  late _FakeCatalogService catalogs;
  late DefaultModelCatalogPrewarmer prewarmer;

  setUp(() {
    harnesses = _FakeHarnessService()
      ..nextList = Success([
        _info(HarnessId.claudeCode, HarnessStatus.ready),
        _info(HarnessId.codex, HarnessStatus.ready),
        _info(HarnessId.geminiCli, HarnessStatus.notInstalled),
        _info(HarnessId.antigravity, HarnessStatus.authError),
      ]);
    catalogs = _FakeCatalogService();
    prewarmer = DefaultModelCatalogPrewarmer(
      harnesses: harnesses,
      catalogs: catalogs,
    );
  });

  tearDown(() async {
    await prewarmer.dispose();
  });

  test('start returns immediately before any prewarm completes', () async {
    prewarmer.start();

    expect(catalogs.calls, isEmpty);

    await pumpEventQueue();
    expect(catalogs.calls, [NodeTypeId.claudeCode]);
  });

  test(
    'prewarms installed harnesses sequentially, skipping notInstalled',
    () async {
      prewarmer.start();
      await pumpEventQueue();
      expect(catalogs.calls, [NodeTypeId.claudeCode]);

      catalogs.gates[NodeTypeId.claudeCode]!.complete();
      await pumpEventQueue();
      expect(catalogs.calls, [NodeTypeId.claudeCode, NodeTypeId.codex]);

      catalogs.gates[NodeTypeId.codex]!.complete();
      await pumpEventQueue();
      expect(catalogs.calls, [
        NodeTypeId.claudeCode,
        NodeTypeId.codex,
        NodeTypeId.antigravity,
      ]);

      catalogs.gates[NodeTypeId.antigravity]!.complete();
      await pumpEventQueue();
      expect(catalogs.calls, [
        NodeTypeId.claudeCode,
        NodeTypeId.codex,
        NodeTypeId.antigravity,
      ]);
    },
  );

  test('dispose stops loop before next harness without waiting', () async {
    prewarmer.start();
    await pumpEventQueue();
    catalogs.gates[NodeTypeId.claudeCode]!.complete();
    await pumpEventQueue();
    expect(catalogs.calls, [NodeTypeId.claudeCode, NodeTypeId.codex]);

    await prewarmer.dispose();
    catalogs.gates[NodeTypeId.codex]!.complete();
    await pumpEventQueue();

    expect(catalogs.calls, [NodeTypeId.claudeCode, NodeTypeId.codex]);
  });

  test('start is idempotent', () async {
    prewarmer
      ..start()
      ..start();
    await pumpEventQueue();

    expect(harnesses.listCalls, 1);
    expect(catalogs.calls, [NodeTypeId.claudeCode]);
  });

  test(
    'listHarnesses failure makes no prewarm calls and does not throw',
    () async {
      harnesses.nextList = const FailureResult(PersistenceFailure('boom'));

      prewarmer.start();
      await pumpEventQueue();

      expect(catalogs.calls, isEmpty);
    },
  );
}
