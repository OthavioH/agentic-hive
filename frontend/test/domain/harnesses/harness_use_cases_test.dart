import 'dart:async';

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/harnesses/get_harnesses_use_case.dart';
import 'package:agentic_hive_frontend/domain/harnesses/harness_repository.dart';
import 'package:agentic_hive_frontend/domain/harnesses/install_harness_mcp_use_case.dart';
import 'package:agentic_hive_frontend/domain/harnesses/refresh_harness_use_case.dart';
import 'package:agentic_hive_frontend/domain/harnesses/refresh_harnesses_use_case.dart';
import 'package:agentic_hive_frontend/domain/harnesses/watch_harness_updates_use_case.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeHarnessRepository implements HarnessRepository {
  Result<List<HarnessInfo>> getResult = const Success(<HarnessInfo>[]);
  Result<List<HarnessInfo>> refreshAllResult = const Success(<HarnessInfo>[]);
  Result<HarnessInfo> refreshOneResult = const FailureResult<HarnessInfo>(
    NotFoundFailure('missing'),
  );
  Result<HarnessInfo> installMcpResult = const FailureResult<HarnessInfo>(
    NotFoundFailure('missing'),
  );
  final StreamController<HarnessInfo> updates =
      StreamController<HarnessInfo>.broadcast();

  int getCalls = 0;
  int refreshAllCalls = 0;
  final List<HarnessId> refreshedIds = <HarnessId>[];
  final List<HarnessId> installedMcpIds = <HarnessId>[];

  @override
  Future<Result<List<HarnessInfo>>> getHarnesses() async {
    getCalls++;
    return getResult;
  }

  @override
  Future<Result<List<HarnessInfo>>> refreshAll() async {
    refreshAllCalls++;
    return refreshAllResult;
  }

  @override
  Future<Result<HarnessInfo>> refreshHarness(HarnessId id) async {
    refreshedIds.add(id);
    return refreshOneResult;
  }

  @override
  Future<Result<HarnessInfo>> installMcp(HarnessId id) async {
    installedMcpIds.add(id);
    return installMcpResult;
  }

  @override
  Future<Result<HarnessInfo>> installSkill(
    HarnessId id, {
    required bool overwriteModified,
  }) async =>
      const FailureResult<HarnessInfo>(UnexpectedFailure('not scripted'));

  @override
  Future<Result<HarnessInfo>> removeSkill(HarnessId id) async =>
      const FailureResult<HarnessInfo>(UnexpectedFailure('not scripted'));

  @override
  Future<Result<HarnessMcpConfigListResponse>> listMcpServers(
    HarnessId id,
  ) async => Success(
    HarnessMcpConfigListResponse(
      harnessId: id,
      supported: false,
      reach: McpServerReach.allFolders,
    ),
  );

  @override
  Future<Result<HarnessMcpConfigListResponse>> addMcpServer(
    HarnessId id,
    SaveMcpServerRequest request,
  ) async => const FailureResult(UnexpectedFailure('not scripted'));

  @override
  Future<Result<HarnessMcpConfigListResponse>> updateMcpServer(
    HarnessId id,
    String serverName,
    SaveMcpServerRequest request,
  ) async => const FailureResult(UnexpectedFailure('not scripted'));

  @override
  Future<Result<HarnessMcpConfigListResponse>> removeMcpServer(
    HarnessId id,
    String serverName,
  ) async => const FailureResult(UnexpectedFailure('not scripted'));

  @override
  Future<Result<List<McpSignInState>>> listMcpSignInStates(
    HarnessId id,
  ) async => const Success(<McpSignInState>[]);

  @override
  Future<Result<McpSignInState>> startMcpSignIn(
    HarnessId id,
    String serverName, {
    String? chatId,
  }) async => const FailureResult(UnexpectedFailure('not scripted'));

  @override
  Future<Result<McpSignInState>> cancelMcpSignIn(
    HarnessId id,
    String serverName,
  ) async => const FailureResult(UnexpectedFailure('not scripted'));

  @override
  Stream<HarnessInfo> watchHarnessUpdates() => updates.stream;

  @override
  Stream<McpSignInState> watchMcpSignInUpdates() => const Stream.empty();

  Future<void> dispose() => updates.close();
}

void main() {
  final sample = HarnessInfo(
    id: HarnessId.claudeCode,
    displayName: 'Claude Code',
    status: HarnessStatus.ready,
    version: '1.0.0',
    executablePath: '/usr/local/bin/claude',
    checkedAt: DateTime.utc(2026, 11, 20),
  );

  group('Harness use cases', () {
    test('GetHarnessesUseCase delegates to repository', () async {
      final repo = _FakeHarnessRepository()
        ..getResult = Success(<HarnessInfo>[sample]);
      addTearDown(repo.dispose);

      final result = await GetHarnessesUseCase(repo)();
      expect(repo.getCalls, 1);
      expect(result.valueOrNull, <HarnessInfo>[sample]);
    });

    test('RefreshHarnessesUseCase delegates to repository', () async {
      final repo = _FakeHarnessRepository()
        ..refreshAllResult = const FailureResult(NetworkFailure('offline'));
      addTearDown(repo.dispose);

      final result = await RefreshHarnessesUseCase(repo)();
      expect(repo.refreshAllCalls, 1);
      expect(result.failureOrNull, isA<NetworkFailure>());
    });

    test('RefreshHarnessUseCase passes HarnessId to repository', () async {
      final repo = _FakeHarnessRepository()..refreshOneResult = Success(sample);
      addTearDown(repo.dispose);

      final result = await RefreshHarnessUseCase(repo)(HarnessId.claudeCode);
      expect(repo.refreshedIds, <HarnessId>[HarnessId.claudeCode]);
      expect(result.valueOrNull, sample);
    });

    test('InstallHarnessMcpUseCase passes HarnessId to repository', () async {
      final installed = sample.copyWith(mcpStatus: HarnessMcpStatus.installed);
      final repo = _FakeHarnessRepository()
        ..installMcpResult = Success(installed);
      addTearDown(repo.dispose);

      final result = await InstallHarnessMcpUseCase(repo)(HarnessId.claudeCode);
      expect(repo.installedMcpIds, <HarnessId>[HarnessId.claudeCode]);
      expect(result.valueOrNull, installed);
    });

    test(
      'WatchHarnessUpdatesUseCase exposes repository update stream',
      () async {
        final repo = _FakeHarnessRepository();
        addTearDown(repo.dispose);

        final received = <HarnessInfo>[];
        final sub = WatchHarnessUpdatesUseCase(repo)().listen(received.add);
        addTearDown(sub.cancel);

        repo.updates.add(sample);
        await pumpEventQueue();
        expect(received, <HarnessInfo>[sample]);
      },
    );
  });
}
