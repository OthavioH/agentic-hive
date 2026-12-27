import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/harnesses/harnesses_remote_data_source.dart';
import 'package:agentic_hive_frontend/domain/harnesses/harness_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'harness_repository_impl.g.dart';

/// [HarnessRepository] backed by [HarnessesRemoteDataSource].
final class HarnessRepositoryImpl implements HarnessRepository {
  /// Creates a [HarnessRepositoryImpl].
  const new(this._remoteDataSource);

  final HarnessesRemoteDataSource _remoteDataSource;

  @override
  Future<Result<List<HarnessInfo>>> getHarnesses() async {
    final result = await _remoteDataSource.getHarnesses();
    return result.map((response) => response.harnesses);
  }

  @override
  Future<Result<List<HarnessInfo>>> refreshAll() async {
    final result = await _remoteDataSource.refreshAll();
    return result.map((response) => response.harnesses);
  }

  @override
  Future<Result<HarnessInfo>> refreshHarness(HarnessId id) =>
      _remoteDataSource.refreshHarness(id);

  @override
  Future<Result<HarnessInfo>> installMcp(HarnessId id) =>
      _remoteDataSource.installMcp(id);

  @override
  Future<Result<HarnessInfo>> installSkill(
    HarnessId id, {
    required bool overwriteModified,
  }) =>
      _remoteDataSource.installSkill(id, overwriteModified: overwriteModified);

  @override
  Future<Result<HarnessInfo>> removeSkill(HarnessId id) =>
      _remoteDataSource.removeSkill(id);

  @override
  Future<Result<HarnessMcpConfigListResponse>> listMcpServers(HarnessId id) =>
      _remoteDataSource.listMcpServers(id);

  @override
  Future<Result<HarnessMcpConfigListResponse>> addMcpServer(
    HarnessId id,
    SaveMcpServerRequest request,
  ) => _remoteDataSource.addMcpServer(id, request);

  @override
  Future<Result<HarnessMcpConfigListResponse>> updateMcpServer(
    HarnessId id,
    String serverName,
    SaveMcpServerRequest request,
  ) => _remoteDataSource.updateMcpServer(id, serverName, request);

  @override
  Future<Result<HarnessMcpConfigListResponse>> removeMcpServer(
    HarnessId id,
    String serverName,
  ) => _remoteDataSource.removeMcpServer(id, serverName);

  @override
  Future<Result<List<McpSignInState>>> listMcpSignInStates(HarnessId id) async {
    final result = await _remoteDataSource.listMcpSignInStates(id);
    return result.map((response) => response.sessions);
  }

  @override
  Future<Result<McpSignInState>> startMcpSignIn(
    HarnessId id,
    String serverName, {
    String? chatId,
  }) => _remoteDataSource.startMcpSignIn(id, serverName, chatId: chatId);

  @override
  Future<Result<McpSignInState>> cancelMcpSignIn(
    HarnessId id,
    String serverName,
  ) => _remoteDataSource.cancelMcpSignIn(id, serverName);

  @override
  Stream<HarnessInfo> watchHarnessUpdates() =>
      _remoteDataSource.watchHarnessUpdates();

  @override
  Stream<McpSignInState> watchMcpSignInUpdates() =>
      _remoteDataSource.watchMcpSignInUpdates();
}

/// Provides the [HarnessRepository] implementation.
@riverpod
HarnessRepository harnessRepository(Ref ref) =>
    HarnessRepositoryImpl(ref.watch(harnessesRemoteDataSourceProvider));
