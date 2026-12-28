import 'package:agentic_hive_frontend/domain/chats/chat_slash_command.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('extractSlashQuery', () {
    test('extracts leading slash token before cursor', () {
      expect(extractSlashQuery('', 0), isNull);
      expect(extractSlashQuery('/', 1), '');
      expect(extractSlashQuery('/mo', 3), 'mo');
      expect(extractSlashQuery('/model', 3), 'mo');
      expect(extractSlashQuery('/review ', 8), isNull);
      expect(extractSlashQuery('/review pr 1', 12), isNull);
      expect(extractSlashQuery('hello /mo', 9), isNull);
      expect(extractSlashQuery('//comment', 4), isNull);
      expect(extractSlashQuery('  /mo', 5), isNull);
    });
  });

  group('buildSlashMenuGroups', () {
    test('registers all 7 Hive commands and hides unbuilt ones', () {
      expect(hiveSlashCommands.map((c) => c.name), <String>[
        'mcp',
        'skills',
        'model',
        'effort',
        'agent',
        'new',
        'changes',
      ]);

      final groups = buildSlashMenuGroups(
        availableHiveCommands: const <HiveSlashCommandId>{
          HiveSlashCommandId.model,
          HiveSlashCommandId.effort,
          HiveSlashCommandId.agent,
          HiveSlashCommandId.newChat,
        },
        commands: const <ChatAvailableCommand>[
          ChatAvailableCommand(name: 'mcp', description: 'Harness MCP'),
          ChatAvailableCommand(name: 'skills', description: 'Harness skills'),
          ChatAvailableCommand(name: 'changes', description: 'Harness changes'),
          ChatAvailableCommand(name: 'model', description: 'Harness model'),
          ChatAvailableCommand(name: 'compact', description: 'Compact'),
          ChatAvailableCommand(
            name: r'$tdd',
            description: 'TDD skill',
            group: ChatCommandGroup.skills,
          ),
        ],
        query: '',
      );

      expect(groups.hive.map((e) => e.name), <String>[
        'model',
        'effort',
        'agent',
        'new',
      ]);
      expect(groups.skills.map((e) => e.name), <String>[r'$tdd']);
      expect(groups.harness.map((e) => e.name), <String>['compact']);
    });

    test('deduplicates skills ahead of harness and sorts prefix first', () {
      final groups = buildSlashMenuGroups(
        availableHiveCommands: const <HiveSlashCommandId>{
          HiveSlashCommandId.model,
        },
        commands: const <ChatAvailableCommand>[
          ChatAvailableCommand(
            name: 'plan',
            description: 'Skill plan',
            group: ChatCommandGroup.skills,
          ),
          ChatAvailableCommand(name: 'plan', description: 'Harness plan'),
          ChatAvailableCommand(name: 'remod', description: 'Not prefix'),
          ChatAvailableCommand(name: 'modx', description: 'Prefix match'),
        ],
        query: 'mod',
      );

      expect(groups.harness.map((e) => e.name), <String>['modx', 'remod']);
      expect(groups.skills, isEmpty);
    });

    test('matches Codex dollar-prefixed skill names and sends verbatim', () {
      const skill = ChatAvailableCommand(
        name: r'$my-skill',
        description: 'Run skill',
        group: ChatCommandGroup.skills,
      );
      final groups = buildSlashMenuGroups(
        availableHiveCommands: const <HiveSlashCommandId>{},
        commands: const <ChatAvailableCommand>[skill],
        query: 'my',
      );
      expect(groups.skills.map((e) => e.name), <String>[r'$my-skill']);
      expect(slashCommandText(skill), r'/$my-skill');
      expect(
        slashCommandText(const ChatAvailableCommand(name: '/compact')),
        '/compact',
      );
    });
  });

  test('matchExactHiveSlashCommand matches only exact available commands', () {
    const available = <HiveSlashCommandId>{
      HiveSlashCommandId.model,
      HiveSlashCommandId.newChat,
    };
    expect(
      matchExactHiveSlashCommand('/model', available),
      HiveSlashCommandId.model,
    );
    expect(
      matchExactHiveSlashCommand(' /NEW ', available),
      HiveSlashCommandId.newChat,
    );
    expect(matchExactHiveSlashCommand('/mcp', available), isNull);
    expect(matchExactHiveSlashCommand('/model extra', available), isNull);
    expect(matchExactHiveSlashCommand('/compact', available), isNull);
  });
}
