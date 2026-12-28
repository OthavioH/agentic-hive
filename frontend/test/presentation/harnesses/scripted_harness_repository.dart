import 'dart:async';

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/harnesses/harness_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Builds a [HarnessInfo] fixture for skill UI and controller tests.
HarnessInfo harnessWith({
  HarnessId id = HarnessId.claudeCode,
  HarnessStatus status = HarnessStatus.ready,
  HarnessSkillStatus? skill,
  String? skillMessage,
  HarnessMcpStatus mcp = HarnessMcpStatus.installed,
  String? mcpMessage,
  String? version = '1.0.5',
  String? executablePath = '/usr/local/bin/claude',
}) => HarnessInfo(
  id: id,
  displayName: id.displayName,
  status: status,
  version: version,
  executablePath: executablePath,
  mcpStatus: mcp,
  mcpMessage: mcpMessage,
  skillStatus: skill,
  skillMessage: skillMessage,
  checkedAt: DateTime.utc(2026, 11, 20),
);

/// Scripted [HarnessRepository] fake with controllable responses, pending
/// [Completer]s, update stream, and call logs.
final class ScriptedHarnessRepository implements HarnessRepository {
  Completer<Result<List<HarnessInfo>>>? pendingGet;
  Completer<Result<List<HarnessInfo>>>? pendingRefreshAll;
  Completer<Result<HarnessInfo>>? pendingRefreshOne;
  Completer<Result<HarnessInfo>>? pendingInstallMcp;
  Completer<Result<HarnessInfo>>? pendingInstallSkill;
  Completer<Result<HarnessInfo>>? pendingRemoveSkill;
  Map<HarnessId, HarnessMcpConfigListResponse> mcpServersByHarness =
      <HarnessId, HarnessMcpConfigListResponse>{};
  Result<HarnessMcpConfigListResponse>? nextAddMcpServerResult;
  Result<HarnessMcpConfigListResponse>? nextUpdateMcpServerResult;
  Result<HarnessMcpConfigListResponse>? nextRemoveMcpServerResult;
  Result<HarnessMcpConfigListResponse>? listMcpServersError;
  final List<({HarnessId id, SaveMcpServerRequest request})> addMcpServerCalls =
      <({HarnessId id, SaveMcpServerRequest request})>[];
  final List<({HarnessId id, String name, SaveMcpServerRequest request})>
  updateMcpServerCalls =
      <({HarnessId id, String name, SaveMcpServerRequest request})>[];
  final List<({HarnessId id, String name})> removeMcpServerCalls =
      <({HarnessId id, String name})>[];
  Map<HarnessId, List<McpSignInState>> signInStatesByHarness =
      <HarnessId, List<McpSignInState>>{};
  Result<McpSignInState>? nextStartSignInResult;
  Result<McpSignInState>? nextCancelSignInResult;
  Completer<Result<McpSignInState>>? pendingStartSignIn;
  Completer<Result<McpSignInState>>? pendingCancelSignIn;
  final List<({HarnessId id, String name, String? chatId})> startSignInCalls =
      <({HarnessId id, String name, String? chatId})>[];
  final List<({HarnessId id, String name})> cancelSignInCalls =
      <({HarnessId id, String name})>[];
  final StreamController<McpSignInState> signInUpdates =
      StreamController<McpSignInState>.broadcast();

  Result<List<HarnessInfo>> getResult = const Success(<HarnessInfo>[]);
  Result<List<HarnessInfo>> refreshAllResult = const Success(<HarnessInfo>[]);
  Result<HarnessInfo> refreshOneResult = const FailureResult<HarnessInfo>(
    NotFoundFailure('missing'),
  );
  Result<HarnessInfo> installMcpResult = const FailureResult<HarnessInfo>(
    NotFoundFailure('missing'),
  );
  Result<HarnessInfo> installSkillResult = const FailureResult<HarnessInfo>(
    NotFoundFailure('missing'),
  );
  Result<HarnessInfo> removeSkillResult = const FailureResult<HarnessInfo>(
    NotFoundFailure('missing'),
  );

  final StreamController<HarnessInfo> updates =
      StreamController<HarnessInfo>.broadcast();

  final List<HarnessId> refreshHarnessCalls = <HarnessId>[];
  final List<HarnessId> installMcpCalls = <HarnessId>[];
  final List<({HarnessId id, bool overwriteModified})> installSkillCalls =
      <({HarnessId id, bool overwriteModified})>[];
  final List<HarnessId> removeSkillCalls = <HarnessId>[];

  @override
  Future<Result<List<HarnessInfo>>> getHarnesses() =>
      pendingGet?.future ?? Future<Result<List<HarnessInfo>>>.value(getResult);

  @override
  Future<Result<List<HarnessInfo>>> refreshAll() =>
      pendingRefreshAll?.future ??
      Future<Result<List<HarnessInfo>>>.value(refreshAllResult);

  @override
  Future<Result<HarnessInfo>> refreshHarness(HarnessId id) {
    refreshHarnessCalls.add(id);
    return pendingRefreshOne?.future ??
        Future<Result<HarnessInfo>>.value(refreshOneResult);
  }

  @override
  Future<Result<HarnessInfo>> installMcp(HarnessId id) {
    installMcpCalls.add(id);
    return pendingInstallMcp?.future ??
        Future<Result<HarnessInfo>>.value(installMcpResult);
  }

  @override
  Future<Result<HarnessInfo>> installSkill(
    HarnessId id, {
    required bool overwriteModified,
  }) {
    installSkillCalls.add((id: id, overwriteModified: overwriteModified));
    return pendingInstallSkill?.future ??
        Future<Result<HarnessInfo>>.value(installSkillResult);
  }

  @override
  Future<Result<HarnessInfo>> removeSkill(HarnessId id) {
    removeSkillCalls.add(id);
    return pendingRemoveSkill?.future ??
        Future<Result<HarnessInfo>>.value(removeSkillResult);
  }

  @override
  Future<Result<HarnessMcpConfigListResponse>> listMcpServers(
    HarnessId id,
  ) async {
    if (listMcpServersError case final err?) return err;
    return Success(
      mcpServersByHarness[id] ??
          HarnessMcpConfigListResponse(
            harnessId: id,
            supported: false,
            reach: McpServerReach.allFolders,
          ),
    );
  }

  @override
  Future<Result<HarnessMcpConfigListResponse>> addMcpServer(
    HarnessId id,
    SaveMcpServerRequest request,
  ) async {
    addMcpServerCalls.add((id: id, request: request));
    return nextAddMcpServerResult ??
        const FailureResult(UnexpectedFailure('not scripted'));
  }

  @override
  Future<Result<HarnessMcpConfigListResponse>> updateMcpServer(
    HarnessId id,
    String serverName,
    SaveMcpServerRequest request,
  ) async {
    updateMcpServerCalls.add((id: id, name: serverName, request: request));
    return nextUpdateMcpServerResult ??
        const FailureResult(UnexpectedFailure('not scripted'));
  }

  @override
  Future<Result<HarnessMcpConfigListResponse>> removeMcpServer(
    HarnessId id,
    String serverName,
  ) async {
    removeMcpServerCalls.add((id: id, name: serverName));
    return nextRemoveMcpServerResult ??
        const FailureResult(UnexpectedFailure('not scripted'));
  }

  @override
  Future<Result<List<McpSignInState>>> listMcpSignInStates(
    HarnessId id,
  ) async => Success(signInStatesByHarness[id] ?? const <McpSignInState>[]);

  @override
  Future<Result<McpSignInState>> startMcpSignIn(
    HarnessId id,
    String serverName, {
    String? chatId,
  }) {
    startSignInCalls.add((id: id, name: serverName, chatId: chatId));
    if (pendingStartSignIn case final pending?) return pending.future;
    return Future<Result<McpSignInState>>.value(
      nextStartSignInResult ??
          const FailureResult(UnexpectedFailure('not scripted')),
    );
  }

  @override
  Future<Result<McpSignInState>> cancelMcpSignIn(
    HarnessId id,
    String serverName,
  ) {
    cancelSignInCalls.add((id: id, name: serverName));
    if (pendingCancelSignIn case final pending?) return pending.future;
    return Future<Result<McpSignInState>>.value(
      nextCancelSignInResult ??
          const FailureResult(UnexpectedFailure('not scripted')),
    );
  }

  @override
  Stream<HarnessInfo> watchHarnessUpdates() => updates.stream;

  @override
  Stream<McpSignInState> watchMcpSignInUpdates() => signInUpdates.stream;

  Future<void> dispose() async {
    await updates.close();
    await signInUpdates.close();
  }
}
