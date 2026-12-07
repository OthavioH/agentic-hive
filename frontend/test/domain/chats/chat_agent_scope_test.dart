import 'package:agentic_hive_frontend/domain/chats/chat_agent_scope.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime.utc(2026, 12, 7, 10);

  AgentSummary agent({
    required String id,
    required String name,
    DefinitionScope scope = const GlobalScope(),
  }) {
    return AgentSummary(
      id: id,
      name: name,
      contentHash: 'hash-$id',
      updatedAt: now,
      scope: scope,
    );
  }

  group('scopeChatAgents', () {
    test('returns empty list when input is empty', () {
      expect(
        scopeChatAgents(const <AgentSummary>[], workspaceId: 'ws-1'),
        isEmpty,
      );
    });

    test(
      'keeps only GlobalScope agents sorted by name when workspaceId is null',
      () {
        final result = scopeChatAgents(<AgentSummary>[
          agent(id: 'g-b', name: 'beta'),
          agent(id: 'w-a', name: 'alpha', scope: const WorkspaceScope('ws-1')),
          agent(id: 'g-a', name: 'alpha'),
        ]);

        expect(result.map((a) => a.id).toList(), <String>['g-a', 'g-b']);
      },
    );

    test(
      'dedupes by name with WorkspaceScope winning when workspaceId is set',
      () {
        final result = scopeChatAgents(<AgentSummary>[
          agent(id: 'g-shared', name: 'reviewer'),
          agent(
            id: 'w-shared',
            name: 'reviewer',
            scope: const WorkspaceScope('ws-1'),
          ),
          agent(
            id: 'w-other',
            name: 'other-ws',
            scope: const WorkspaceScope('ws-2'),
          ),
          agent(id: 'g-only', name: 'planner'),
        ], workspaceId: 'ws-1');

        expect(result.map((a) => '${a.id}:${a.name}').toList(), <String>[
          'g-only:planner',
          'w-shared:reviewer',
        ]);
      },
    );
  });
}
