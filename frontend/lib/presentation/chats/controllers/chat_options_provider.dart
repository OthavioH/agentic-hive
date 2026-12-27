import 'dart:async';

import 'package:agentic_hive_frontend/core/di/use_case_providers.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_agent_scope.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_tree_changes_source.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'chat_options_provider.g.dart';

/// Available harnesses, unavailable ACP harnesses, and scoped agents for a
/// chat in a given workspace (or global when `workspaceId` is null).
@immutable
final class ChatOptions {
  /// Creates a [ChatOptions] snapshot.
  const new({
    required this.availableHarnesses,
    required this.unavailableHarnesses,
    required this.agents,
  });

  /// Harnesses whose ACP adapter is in use and ready to chat.
  final List<HarnessInfo> availableHarnesses;

  /// Harnesses with a non-null `adapterStatus` other than `acpInUse`.
  final List<HarnessInfo> unavailableHarnesses;

  /// Agents deduplicated for the target workspace (or global only).
  final List<AgentSummary> agents;
}

/// Loads [ChatOptions] for [workspaceId] (or global scope when null).
@riverpod
Future<ChatOptions> chatOptions(Ref ref, {String? workspaceId}) async {
  final getHarnesses = ref.watch(getHarnessesUseCaseProvider);
  final listAgents = ref.watch(listAgentsUseCaseProvider);

  final results = await Future.wait<Object>(<Future<Object>>[
    getHarnesses(),
    listAgents(
      scope: workspaceId == null
          ? const GlobalScope()
          : WorkspaceScope(workspaceId),
    ),
  ]);

  final harnessesResult = results[0] as Result<List<HarnessInfo>>;
  final agentsResult = results[1] as Result<List<AgentSummary>>;

  final harnesses = switch (harnessesResult) {
    Success<List<HarnessInfo>>(:final value) => value,
    FailureResult<List<HarnessInfo>>() => const <HarnessInfo>[],
  };

  final allAgents = switch (agentsResult) {
    Success<List<AgentSummary>>(:final value) => value,
    FailureResult<List<AgentSummary>>() => const <AgentSummary>[],
  };

  final available = <HarnessInfo>[
    for (final h in harnesses)
      if (h.adapterStatus == HarnessAdapterStatus.acpInUse) h,
  ];
  final unavailable = <HarnessInfo>[
    for (final h in harnesses)
      if (h.adapterStatus != null &&
          h.adapterStatus != HarnessAdapterStatus.acpInUse)
        h,
  ];

  return ChatOptions(
    availableHarnesses: available,
    unavailableHarnesses: unavailable,
    agents: scopeChatAgents(allAgents, workspaceId: workspaceId),
  );
}

/// Loads git worktrees for [workspaceId] and refreshes when worktree,
/// workspace, or reconnect events arrive.
@riverpod
Future<List<Worktree>> chatWorktrees(Ref ref, String workspaceId) async {
  final sub = ref.watch(watchWorkspaceTreeChangesProvider)().listen((change) {
    if (change == WorkspaceTreeChange.worktree ||
        change == WorkspaceTreeChange.workspace ||
        change == WorkspaceTreeChange.resync) {
      ref.invalidateSelf();
    }
  });
  ref.onDispose(() => unawaited(sub.cancel()));
  final result = await ref.watch(listWorktreesProvider)(workspaceId);
  return switch (result) {
    Success<List<Worktree>>(:final value) => value,
    FailureResult<List<Worktree>>() => const <Worktree>[],
  };
}
