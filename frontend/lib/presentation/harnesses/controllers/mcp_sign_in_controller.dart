import 'dart:async';

import 'package:agentic_hive_frontend/core/di/use_case_providers.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'mcp_sign_in_controller.g.dart';

/// Immutable map of per-server MCP sign-in states and latest action errors for
/// a single harness.
@immutable
final class McpSignInViewState {
  /// Creates an [McpSignInViewState].
  const new({
    this.states = const <String, McpSignInState>{},
    this.errors = const <String, Failure>{},
  });

  /// Active or latest completed sign-in state keyed by MCP server name.
  final Map<String, McpSignInState> states;

  /// Latest synchronous start/cancel request failure keyed by server name.
  final Map<String, Failure> errors;

  /// Returns a copy with updated maps.
  McpSignInViewState copyWith({
    Map<String, McpSignInState>? states,
    Map<String, Failure>? errors,
  }) => McpSignInViewState(
    states: states ?? this.states,
    errors: errors ?? this.errors,
  );
}

/// Coordinates asynchronous MCP server sign-in flows and live WebSocket state
/// updates for one [HarnessId].
@riverpod
class McpSignInController extends _$McpSignInController {
  @override
  Future<McpSignInViewState> build(HarnessId harnessId) async {
    final pendingDuringBuild = <String, McpSignInState>{};
    final sub = ref
        .watch(watchMcpSignInUpdatesUseCaseProvider)()
        .where((update) => update.harnessId == harnessId)
        .listen((update) {
          if (!ref.mounted) return;
          final current = state.asData?.value;
          if (current == null) {
            pendingDuringBuild[update.serverName] = _mergeState(
              pendingDuringBuild[update.serverName],
              update,
            );
            return;
          }
          _applyUpdate(update);
        });
    ref.onDispose(() => unawaited(sub.cancel()));

    final initial = await ref.watch(listMcpSignInStatesUseCaseProvider)(
      harnessId,
    );
    final states = <String, McpSignInState>{};
    if (initial case Success<List<McpSignInState>>(:final value)) {
      for (final entry in value) {
        states[entry.serverName] = _mergeState(states[entry.serverName], entry);
      }
    }
    for (final entry in pendingDuringBuild.entries) {
      states[entry.key] = _mergeState(states[entry.key], entry.value);
    }
    return McpSignInViewState(states: states);
  }

  /// Launches browser-based sign-in for [serverName].
  Future<Result<McpSignInState>> startSignIn(
    String serverName, {
    String? chatId,
  }) async {
    final current = state.asData?.value ?? const McpSignInViewState();
    final clearedErrors = Map<String, Failure>.of(current.errors)
      ..remove(serverName);
    state = AsyncData<McpSignInViewState>(
      current.copyWith(errors: clearedErrors),
    );

    final result = await ref.read(startMcpSignInUseCaseProvider)(
      harnessId,
      serverName,
      chatId: chatId,
    );
    if (!ref.mounted) {
      return const FailureResult<McpSignInState>(
        UnexpectedFailure('Sign-in controller was disposed.'),
      );
    }
    final latest = state.asData?.value ?? current;
    switch (result) {
      case Success<McpSignInState>(:final value):
        final nextStates = Map<String, McpSignInState>.of(latest.states);
        nextStates[serverName] = _mergeState(nextStates[serverName], value);
        final nextErrors = Map<String, Failure>.of(latest.errors)
          ..remove(serverName);
        state = AsyncData<McpSignInViewState>(
          latest.copyWith(states: nextStates, errors: nextErrors),
        );
        return result;
      case FailureResult<McpSignInState>(:final failure):
        final nextErrors = Map<String, Failure>.of(latest.errors)
          ..[serverName] = failure;
        state = AsyncData<McpSignInViewState>(
          latest.copyWith(errors: nextErrors),
        );
        return result;
    }
  }

  /// Requests cancellation of an active sign-in for [serverName] and awaits
  /// confirmed process-tree exit.
  Future<Result<McpSignInState>> cancelSignIn(String serverName) async {
    final current = state.asData?.value ?? const McpSignInViewState();
    final previous = current.states[serverName];
    if (previous != null && previous.status == McpSignInStatus.inProgress) {
      final optimistic = Map<String, McpSignInState>.of(current.states)
        ..[serverName] = previous.copyWith(status: McpSignInStatus.cancelling);
      final clearedErrors = Map<String, Failure>.of(current.errors)
        ..remove(serverName);
      state = AsyncData<McpSignInViewState>(
        current.copyWith(states: optimistic, errors: clearedErrors),
      );
    }

    final result = await ref.read(cancelMcpSignInUseCaseProvider)(
      harnessId,
      serverName,
    );
    if (!ref.mounted) {
      return const FailureResult<McpSignInState>(
        UnexpectedFailure('Sign-in controller was disposed.'),
      );
    }
    final latest = state.asData?.value ?? current;
    switch (result) {
      case Success<McpSignInState>(:final value):
        final nextStates = Map<String, McpSignInState>.of(latest.states);
        nextStates[serverName] = _mergeState(nextStates[serverName], value);
        final nextErrors = Map<String, Failure>.of(latest.errors)
          ..remove(serverName);
        state = AsyncData<McpSignInViewState>(
          latest.copyWith(states: nextStates, errors: nextErrors),
        );
        return result;
      case FailureResult<McpSignInState>(:final failure):
        final nextStates = Map<String, McpSignInState>.of(latest.states);
        final active = nextStates[serverName];
        if (previous != null &&
            active != null &&
            active.sessionId == previous.sessionId &&
            active.status == McpSignInStatus.cancelling) {
          nextStates[serverName] = previous;
        }
        final nextErrors = Map<String, Failure>.of(latest.errors)
          ..[serverName] = failure;
        state = AsyncData<McpSignInViewState>(
          latest.copyWith(states: nextStates, errors: nextErrors),
        );
        return result;
    }
  }

  void _applyUpdate(McpSignInState incoming) {
    final current = state.asData?.value ?? const McpSignInViewState();
    final nextStates = Map<String, McpSignInState>.of(current.states);
    final merged = _mergeState(nextStates[incoming.serverName], incoming);
    nextStates[incoming.serverName] = merged;
    final nextErrors = Map<String, Failure>.of(current.errors);
    if (merged.status == McpSignInStatus.succeeded) {
      nextErrors.remove(incoming.serverName);
    }
    state = AsyncData<McpSignInViewState>(
      current.copyWith(states: nextStates, errors: nextErrors),
    );
  }

  /// Prevents stale HTTP responses from overwriting newer terminal or
  /// cancelling WebSocket updates for the same sign-in session.
  static McpSignInState _mergeState(
    McpSignInState? current,
    McpSignInState incoming,
  ) {
    if (current == null || current.sessionId != incoming.sessionId) {
      return incoming;
    }
    if (current.status.isTerminal && !incoming.status.isTerminal) {
      return current;
    }
    if (current.status == McpSignInStatus.cancelling &&
        incoming.status == McpSignInStatus.inProgress) {
      return current;
    }
    return incoming;
  }
}
