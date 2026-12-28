import 'package:agentic_hive_frontend/core/di/use_case_providers.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'chat_mcp_servers_controller.g.dart';

/// Immutable UI state for a chat's MCP server list and switches.
@immutable
final class ChatMcpServersState {
  /// Creates a [ChatMcpServersState].
  const new({
    required this.response,
    this.togglingServers = const <String>{},
    this.isRefreshing = false,
    this.actionError,
  });

  /// Latest server snapshot returned by the backend.
  final HarnessMcpServersResponse response;

  /// Server names whose switch request is currently in flight.
  final Set<String> togglingServers;

  /// Whether a manual refresh is currently in flight.
  final bool isRefreshing;

  /// Latest toggle or refresh error, if any.
  final Failure? actionError;

  /// Returns a copy with updated fields.
  ChatMcpServersState copyWith({
    HarnessMcpServersResponse? response,
    Set<String>? togglingServers,
    bool? isRefreshing,
    Failure? Function()? actionError,
  }) => ChatMcpServersState(
    response: response ?? this.response,
    togglingServers: togglingServers ?? this.togglingServers,
    isRefreshing: isRefreshing ?? this.isRefreshing,
    actionError: actionError != null ? actionError() : this.actionError,
  );
}

/// Loads and toggles MCP servers for [chatId]'s harness.
@riverpod
class ChatMcpServersController extends _$ChatMcpServersController {
  @override
  Future<ChatMcpServersState> build(String chatId) async {
    final result = await ref.watch(listChatMcpServersProvider)(chatId);
    return switch (result) {
      Success<HarnessMcpServersResponse>(:final value) => ChatMcpServersState(
        response: value,
      ),
      FailureResult<HarnessMcpServersResponse>(:final failure) =>
        throw StateError(failure.message),
    };
  }

  /// Re-queries MCP server states from the backend without losing the current
  /// list while loading.
  Future<void> refresh() async {
    final current = state.asData?.value;
    if (current == null) {
      ref.invalidateSelf();
      return;
    }
    if (current.isRefreshing) return;

    state = AsyncData<ChatMcpServersState>(
      current.copyWith(isRefreshing: true, actionError: () => null),
    );

    final result = await ref.read(listChatMcpServersProvider)(chatId);
    if (!ref.mounted) return;
    final latest = state.asData?.value;
    if (latest == null) return;

    switch (result) {
      case Success<HarnessMcpServersResponse>(:final value):
        state = AsyncData<ChatMcpServersState>(
          latest.copyWith(response: value, isRefreshing: false),
        );
      case FailureResult<HarnessMcpServersResponse>(:final failure):
        state = AsyncData<ChatMcpServersState>(
          latest.copyWith(isRefreshing: false, actionError: () => failure),
        );
    }
  }

  /// Switches [serverName] on or off in the harness's configuration.
  Future<void> setEnabled(String serverName, {required bool enabled}) async {
    final current = state.asData?.value;
    if (current == null || current.togglingServers.contains(serverName)) {
      return;
    }

    state = AsyncData<ChatMcpServersState>(
      current.copyWith(
        togglingServers: <String>{...current.togglingServers, serverName},
        actionError: () => null,
      ),
    );

    final result = await ref.read(setChatMcpServerEnabledProvider)(
      chatId,
      serverName,
      enabled: enabled,
    );
    if (!ref.mounted) return;
    final latest = state.asData?.value;
    if (latest == null) return;

    final nextToggling = Set<String>.of(latest.togglingServers)
      ..remove(serverName);

    switch (result) {
      case Success<HarnessMcpServersResponse>(:final value):
        state = AsyncData<ChatMcpServersState>(
          latest.copyWith(response: value, togglingServers: nextToggling),
        );
      case FailureResult<HarnessMcpServersResponse>(:final failure):
        state = AsyncData<ChatMcpServersState>(
          latest.copyWith(
            togglingServers: nextToggling,
            actionError: () => failure,
          ),
        );
    }
  }
}
