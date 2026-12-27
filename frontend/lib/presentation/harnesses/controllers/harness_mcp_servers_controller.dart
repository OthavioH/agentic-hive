import 'package:agentic_hive_frontend/core/di/use_case_providers.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'harness_mcp_servers_controller.g.dart';

/// View state for user-level MCP server management on one harness card.
final class HarnessMcpServersState {
  /// Creates a [HarnessMcpServersState].
  const new({
    required this.response,
    this.isRefreshing = false,
    this.busyServers = const <String>{},
    this.actionError,
  });

  /// Latest secret-masked server list returned by the backend.
  final HarnessMcpConfigListResponse response;

  /// Whether a refresh or add operation is currently in flight.
  final bool isRefreshing;

  /// Server names whose edit or remove request is currently in flight.
  final Set<String> busyServers;

  /// Latest failed mutation message, shown inline without losing the list.
  final Failure? actionError;

  /// Returns a copy with selectively updated fields.
  HarnessMcpServersState copyWith({
    HarnessMcpConfigListResponse? response,
    bool? isRefreshing,
    Set<String>? busyServers,
    Failure? actionError,
    bool clearActionError = false,
  }) => HarnessMcpServersState(
    response: response ?? this.response,
    isRefreshing: isRefreshing ?? this.isRefreshing,
    busyServers: busyServers ?? this.busyServers,
    actionError: clearActionError ? null : (actionError ?? this.actionError),
  );
}

/// Manages CRUD actions for user-level MCP servers of a single [HarnessId] on
/// the Harnesses page.
@riverpod
class HarnessMcpServersController extends _$HarnessMcpServersController {
  @override
  Future<HarnessMcpServersState> build(HarnessId harnessId) async {
    final listServers = ref.watch(listHarnessMcpServersUseCaseProvider);
    final result = await listServers(harnessId);
    return switch (result) {
      Success<HarnessMcpConfigListResponse>(:final value) =>
        HarnessMcpServersState(response: value),
      FailureResult<HarnessMcpConfigListResponse>(:final failure) =>
        Error.throwWithStackTrace(failure, StackTrace.current),
    };
  }

  /// Refreshes the harness's masked MCP server list.
  Future<Result<void>> refresh() async {
    final current = state.value;
    if (current == null || current.isRefreshing) {
      return const Success<void>(null);
    }
    state = AsyncData(
      current.copyWith(isRefreshing: true, clearActionError: true),
    );
    final result = await ref.read(listHarnessMcpServersUseCaseProvider)(
      harnessId,
    );
    if (!ref.mounted) {
      return const FailureResult<void>(
        UnexpectedFailure('MCP servers controller was disposed.'),
      );
    }
    final latest = state.value ?? current;
    return switch (result) {
      Success<HarnessMcpConfigListResponse>(:final value) => () {
        state = AsyncData(
          latest.copyWith(
            response: value,
            isRefreshing: false,
            clearActionError: true,
          ),
        );
        return const Success<void>(null);
      }(),
      FailureResult<HarnessMcpConfigListResponse>(:final failure) => () {
        state = AsyncData(
          latest.copyWith(isRefreshing: false, actionError: failure),
        );
        return FailureResult<void>(failure);
      }(),
    };
  }

  /// Adds a new MCP server using [request].
  Future<Result<void>> addServer(SaveMcpServerRequest request) async {
    final current = state.value;
    if (current == null || current.isRefreshing) {
      return const Success<void>(null);
    }
    state = AsyncData(
      current.copyWith(isRefreshing: true, clearActionError: true),
    );
    final result = await ref.read(addHarnessMcpServerUseCaseProvider)(
      harnessId,
      request,
    );
    if (!ref.mounted) {
      return const FailureResult<void>(
        UnexpectedFailure('MCP servers controller was disposed.'),
      );
    }
    final latest = state.value ?? current;
    return switch (result) {
      Success<HarnessMcpConfigListResponse>(:final value) => () {
        state = AsyncData(
          latest.copyWith(
            response: value,
            isRefreshing: false,
            clearActionError: true,
          ),
        );
        return const Success<void>(null);
      }(),
      FailureResult<HarnessMcpConfigListResponse>(:final failure) => () {
        state = AsyncData(latest.copyWith(isRefreshing: false));
        return FailureResult<void>(failure);
      }(),
    };
  }

  /// Updates [serverName] using [request].
  Future<Result<void>> updateServer(
    String serverName,
    SaveMcpServerRequest request,
  ) async {
    final current = state.value;
    if (current == null || current.busyServers.contains(serverName)) {
      return const Success<void>(null);
    }
    state = AsyncData(
      current.copyWith(
        busyServers: <String>{...current.busyServers, serverName},
        clearActionError: true,
      ),
    );
    final result = await ref.read(updateHarnessMcpServerUseCaseProvider)(
      harnessId,
      serverName,
      request,
    );
    if (!ref.mounted) {
      return const FailureResult<void>(
        UnexpectedFailure('MCP servers controller was disposed.'),
      );
    }
    final latest = state.value ?? current;
    final remaining = Set<String>.of(latest.busyServers)..remove(serverName);
    return switch (result) {
      Success<HarnessMcpConfigListResponse>(:final value) => () {
        state = AsyncData(
          latest.copyWith(
            response: value,
            busyServers: remaining,
            clearActionError: true,
          ),
        );
        return const Success<void>(null);
      }(),
      FailureResult<HarnessMcpConfigListResponse>(:final failure) => () {
        state = AsyncData(latest.copyWith(busyServers: remaining));
        return FailureResult<void>(failure);
      }(),
    };
  }

  /// Removes [serverName] from the harness's configuration.
  Future<Result<void>> removeServer(String serverName) async {
    final current = state.value;
    if (current == null || current.busyServers.contains(serverName)) {
      return const Success<void>(null);
    }
    state = AsyncData(
      current.copyWith(
        busyServers: <String>{...current.busyServers, serverName},
        clearActionError: true,
      ),
    );
    final result = await ref.read(removeHarnessMcpServerUseCaseProvider)(
      harnessId,
      serverName,
    );
    if (!ref.mounted) {
      return const FailureResult<void>(
        UnexpectedFailure('MCP servers controller was disposed.'),
      );
    }
    final latest = state.value ?? current;
    final remaining = Set<String>.of(latest.busyServers)..remove(serverName);
    return switch (result) {
      Success<HarnessMcpConfigListResponse>(:final value) => () {
        state = AsyncData(
          latest.copyWith(
            response: value,
            busyServers: remaining,
            clearActionError: true,
          ),
        );
        return const Success<void>(null);
      }(),
      FailureResult<HarnessMcpConfigListResponse>(:final failure) => () {
        state = AsyncData(
          latest.copyWith(busyServers: remaining, actionError: failure),
        );
        return FailureResult<void>(failure);
      }(),
    };
  }
}
