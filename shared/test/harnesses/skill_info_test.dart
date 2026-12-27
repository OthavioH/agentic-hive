import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

void main() {
  test('HarnessSkillsResponse round-trips every origin', () {
    final response = HarnessSkillsResponse(
      harnessId: HarnessId.codex,
      message: 'Partial',
      skills: <SkillInfo>[
        for (final origin in SkillOrigin.values)
          SkillInfo(
            id: origin.name,
            name: 'skill',
            description: '',
            origin: origin,
            enabled: false,
            skillFilePath: '/skills/skill/SKILL.md',
            pluginName: origin == SkillOrigin.plugin ? 'tools' : null,
            reach: origin == SkillOrigin.plugin
                ? null
                : McpServerReach.allFolders,
          ),
      ],
    );
    expect(HarnessSkillsResponse.fromJson(response.toJson()), response);
  });

  test('requests round-trip and reject bad shapes', () {
    const open = OpenSkillRequest(target: SkillOpenTarget.skillFile);
    expect(open.toJson(), {'target': 'skill_file'});
    expect(OpenSkillRequest.fromJson(open.toJson()), open);
    expect(
      () => OpenSkillRequest.fromJson(const {'target': '/etc/passwd'}),
      throwsFormatException,
    );
    expect(
      () => SetSkillEnabledRequest.fromJson(const {}),
      throwsFormatException,
    );
  });
}
