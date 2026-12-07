import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Filters and deduplicates [agents] for a chat in [workspaceId].
///
/// When [workspaceId] is `null`, only [GlobalScope] agents are kept. When
/// [workspaceId] is set, [GlobalScope] and matching [WorkspaceScope] agents are
/// included and deduplicated by `name`, with the workspace-scoped agent
/// winning. Results are sorted case-insensitively by `name`.
List<AgentSummary> scopeChatAgents(
  List<AgentSummary> agents, {
  String? workspaceId,
}) {
  final byName = <String, AgentSummary>{};

  for (final agent in agents) {
    final scope = agent.scope;
    if (workspaceId == null) {
      if (scope is GlobalScope) {
        byName[agent.name] = agent;
      }
      continue;
    }

    if (scope is GlobalScope) {
      byName.putIfAbsent(agent.name, () => agent);
    } else if (scope is WorkspaceScope && scope.workspaceId == workspaceId) {
      byName[agent.name] = agent;
    }
  }

  final result = byName.values.toList()
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return result;
}
