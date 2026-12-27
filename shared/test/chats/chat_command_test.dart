import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

void main() {
  test('ChatAvailableCommand round-trips JSON with defaults', () {
    final minimal = ChatAvailableCommand.fromJson(const {'name': 'compact'});
    expect(minimal.name, 'compact');
    expect(minimal.description, isEmpty);
    expect(minimal.inputHint, isNull);
    expect(minimal.group, ChatCommandGroup.harness);
    expect(minimal.skillPath, isNull);

    const skill = ChatAvailableCommand(
      name: r'$my-skill',
      description: 'Runs a skill',
      inputHint: 'target',
      group: ChatCommandGroup.skills,
      skillPath: '/home/u/.agents/skills/my-skill/SKILL.md',
    );
    expect(ChatAvailableCommand.fromJson(skill.toJson()), skill);
  });

  test('ChatCommandsResponse round-trips JSON', () {
    const response = ChatCommandsResponse(
      commands: <ChatAvailableCommand>[
        ChatAvailableCommand(name: 'review', description: 'Review diff'),
      ],
    );
    expect(ChatCommandsResponse.fromJson(response.toJson()), response);
  });

  test('ChatEventPayload.availableCommandsUpdated round-trips JSON', () {
    const event = ChatEventPayload.availableCommandsUpdated(
      chatId: 'c1',
      commands: <ChatAvailableCommand>[
        ChatAvailableCommand(name: 'compact', description: 'Compact context'),
        ChatAvailableCommand(
          name: 'my-skill',
          description: 'Skill',
          group: ChatCommandGroup.skills,
        ),
      ],
    );
    expect(ChatEventPayload.fromJson(event.toJson()), event);
  });
}
