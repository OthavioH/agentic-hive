import 'package:agentic_hive_backend/src/domain/chats/chat_skill_commands.dart';
import 'package:agentic_hive_backend/src/domain/skills/skill_discovery_service.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  group('normalizeSkillCommandKey', () {
    test('strips leading slash and dollar prefix and lowercases', () {
      expect(normalizeSkillCommandKey('My-Skill'), 'my-skill');
      expect(normalizeSkillCommandKey('/My-Skill'), 'my-skill');
      expect(normalizeSkillCommandKey(r'/$My-Skill'), 'my-skill');
      expect(normalizeSkillCommandKey(r'  $Deploy  '), 'deploy');
    });
  });

  group('mergeCommandsWithSkills', () {
    test('preserves original harness order when no skills are discovered', () {
      const harness = <ChatAvailableCommand>[
        ChatAvailableCommand(name: 'compact', description: 'Compact'),
        ChatAvailableCommand(name: 'review', description: 'Review'),
        ChatAvailableCommand(
          name: 'my-skill',
          description: 'Harness skill',
          group: ChatCommandGroup.skills,
        ),
      ];
      final merged = mergeCommandsWithSkills(
        harnessCommands: harness,
        skills: const <DiscoveredSkill>[],
        pathContext: p.posix,
      );
      expect(merged.map((c) => c.name), ['compact', 'review', 'my-skill']);
    });

    test('deduplicates workspace > global > harness and appends unknown', () {
      const harness = <ChatAvailableCommand>[
        ChatAvailableCommand(name: 'compact', description: 'Compact'),
        ChatAvailableCommand(
          name: r'$override',
          description: 'Global harness copy',
          group: ChatCommandGroup.skills,
          skillPath: '/home/.agents/skills/override/SKILL.md',
        ),
        ChatAvailableCommand(
          name: r'$same',
          description: 'Native global copy',
          inputHint: '<arg>',
          group: ChatCommandGroup.skills,
          skillPath: '/home/.agents/skills/same/SKILL.md',
        ),
        ChatAvailableCommand(
          name: 'same',
          description: 'Duplicate harness copy',
          group: ChatCommandGroup.skills,
          skillPath: '/home/.agents/skills/same/SKILL.md',
        ),
        ChatAvailableCommand(name: 'no-path', group: ChatCommandGroup.skills),
      ];
      const discovered = <DiscoveredSkill>[
        DiscoveredSkill(
          name: 'override',
          description: 'Workspace override',
          directoryPath: '/ws/.agents/skills/override',
          skillFilePath: '/ws/.agents/skills/override/SKILL.md',
          origin: DiscoveredSkillOrigin.workspace,
        ),
        DiscoveredSkill(
          name: 'same',
          description: 'Discovered global',
          directoryPath: '/home/.agents/skills/same',
          skillFilePath: '/home/.agents/skills/same/SKILL.md',
          origin: DiscoveredSkillOrigin.global,
        ),
        DiscoveredSkill(
          name: 'no-path',
          description: 'Filled description',
          directoryPath: '/home/.agents/skills/no-path',
          skillFilePath: '/home/.agents/skills/no-path/SKILL.md',
          origin: DiscoveredSkillOrigin.global,
        ),
        DiscoveredSkill(
          name: 'unknown',
          description: 'Only in workspace',
          directoryPath: '/ws/.agents/skills/unknown',
          skillFilePath: '/ws/.agents/skills/unknown/SKILL.md',
          origin: DiscoveredSkillOrigin.workspace,
        ),
      ];

      final merged = mergeCommandsWithSkills(
        harnessCommands: harness,
        skills: discovered,
        pathContext: p.posix,
      );
      expect(merged.map((c) => c.name), [
        'compact',
        'override',
        r'$same',
        'no-path',
        'unknown',
      ]);
      expect(merged[1].description, 'Workspace override');
      expect(merged[1].skillPath, '/ws/.agents/skills/override/SKILL.md');
      expect(merged[2].inputHint, '<arg>');
      expect(merged[2].skillPath, '/home/.agents/skills/same/SKILL.md');
      expect(merged[3].description, 'Filled description');
      expect(merged[3].skillPath, '/home/.agents/skills/no-path/SKILL.md');
      expect(merged[4].group, ChatCommandGroup.skills);
      expect(merged[4].skillPath, '/ws/.agents/skills/unknown/SKILL.md');
    });
  });

  group('resolveSkillPromptText', () {
    const workspaceSkill = DiscoveredSkill(
      name: 'deploy',
      description: 'Deploy',
      directoryPath: '/ws/.agents/skills/deploy',
      skillFilePath: '/ws/.agents/skills/deploy/SKILL.md',
      origin: DiscoveredSkillOrigin.workspace,
    );
    const globalSkill = DiscoveredSkill(
      name: 'lint',
      description: 'Lint',
      directoryPath: '/home/.agents/skills/lint',
      skillFilePath: '/home/.agents/skills/lint/SKILL.md',
      origin: DiscoveredSkillOrigin.global,
    );

    test('rewrites unknown skill with and without args', () {
      const harness = <ChatAvailableCommand>[
        ChatAvailableCommand(name: 'compact', description: 'Compact'),
      ];
      expect(
        resolveSkillPromptText(
          text: '/deploy',
          skills: const [workspaceSkill],
          harnessCommands: harness,
          pathContext: p.posix,
        ),
        'Use the skill "deploy". Read its instructions from the file below '
        'using your file-reading tool and follow them:\n'
        '/ws/.agents/skills/deploy/SKILL.md',
      );
      expect(
        resolveSkillPromptText(
          text: '/deploy staging\n--dry-run',
          skills: const [workspaceSkill],
          harnessCommands: harness,
          pathContext: p.posix,
        ),
        'Use the skill "deploy". Read its instructions from the file below '
        'using your file-reading tool and follow them:\n'
        '/ws/.agents/skills/deploy/SKILL.md\n\n'
        'staging\n--dry-run',
      );
    });

    test('leaves known skill unchanged and rewrites differing skillPath', () {
      const matchingHarness = <ChatAvailableCommand>[
        ChatAvailableCommand(
          name: r'$lint',
          description: 'Lint',
          group: ChatCommandGroup.skills,
          skillPath: '/home/.agents/skills/lint/SKILL.md',
        ),
        ChatAvailableCommand(
          name: 'deploy',
          description: 'Global deploy',
          group: ChatCommandGroup.skills,
          skillPath: '/home/.agents/skills/deploy/SKILL.md',
        ),
      ];
      expect(
        resolveSkillPromptText(
          text: r'/$lint src/',
          skills: const [globalSkill],
          harnessCommands: matchingHarness,
          pathContext: p.posix,
        ),
        r'/$lint src/',
      );
      expect(
        resolveSkillPromptText(
          text: '/deploy prod',
          skills: const [workspaceSkill],
          harnessCommands: matchingHarness,
          pathContext: p.posix,
        ),
        contains('/ws/.agents/skills/deploy/SKILL.md'),
      );
      expect(
        resolveSkillPromptText(
          text: '/deploy',
          skills: const [workspaceSkill],
          harnessCommands: const <ChatAvailableCommand>[
            ChatAvailableCommand(
              name: 'deploy',
              description: 'Antigravity skill without path',
              group: ChatCommandGroup.skills,
            ),
          ],
          pathContext: p.posix,
        ),
        '/deploy',
      );
    });

    test('rewrites when harness commands have not arrived yet', () {
      expect(
        resolveSkillPromptText(
          text: '/deploy',
          skills: const [workspaceSkill],
          harnessCommands: null,
          pathContext: p.posix,
        ),
        contains('/ws/.agents/skills/deploy/SKILL.md'),
      );
    });

    test(
      'leaves normal text, double-slash, and non-matching commands alone',
      () {
        for (final input in const [
          'hello /deploy',
          '//deploy',
          '/unknown arg',
        ]) {
          expect(
            resolveSkillPromptText(
              text: input,
              skills: const [workspaceSkill],
              harnessCommands: const [],
              pathContext: p.posix,
            ),
            input,
          );
        }
      },
    );
  });
}
