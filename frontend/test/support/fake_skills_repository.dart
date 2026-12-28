import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/skills/skills_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// In-memory [SkillsRepository] that records what the UI asks for.
final class FakeSkillsRepository implements SkillsRepository {
  /// Creates a fake answering every scope with [skills].
  new(this.skills, {this.message});

  /// Current skills; switching one updates it.
  List<SkillInfo> skills;

  /// Note sent with the list.
  final String? message;

  /// When set, switching and opening fail with it.
  Failure? actionFailure;

  /// Scopes that were listed.
  final List<SkillsScope> listed = <SkillsScope>[];

  /// Switches that were asked for.
  final List<(String id, bool enabled)> toggled = <(String, bool)>[];

  /// Skills that were opened.
  final List<(String id, SkillOpenTarget target)> opened =
      <(String, SkillOpenTarget)>[];

  HarnessSkillsResponse _response(SkillsScope scope) => HarnessSkillsResponse(
    harnessId: scope.harnessId,
    skills: skills,
    message: message,
  );

  @override
  Future<Result<HarnessSkillsResponse>> listSkills(SkillsScope scope) async {
    listed.add(scope);
    return Success(_response(scope));
  }

  @override
  Future<Result<HarnessSkillsResponse>> setSkillEnabled(
    SkillsScope scope,
    String skillId, {
    required bool enabled,
  }) async {
    toggled.add((skillId, enabled));
    if (actionFailure case final failure?) return FailureResult(failure);
    skills = <SkillInfo>[
      for (final skill in skills)
        if (skill.id == skillId) skill.copyWith(enabled: enabled) else skill,
    ];
    return Success(_response(scope));
  }

  @override
  Future<Result<void>> openSkill(
    SkillsScope scope,
    String skillId,
    SkillOpenTarget target,
  ) async {
    opened.add((skillId, target));
    if (actionFailure case final failure?) return FailureResult(failure);
    return const Success<void>(null);
  }
}

/// Skills of every origin, as a chat on Claude Code gets them.
List<SkillInfo> sampleSkills({
  McpServerReach reach = McpServerReach.thisFolder,
}) => <SkillInfo>[
  SkillInfo(
    id: 'deploy',
    name: 'deploy',
    description: 'Builds the release and publishes it after the checks pass.',
    origin: SkillOrigin.workspace,
    enabled: true,
    skillFilePath: '/work/.claude/skills/deploy/SKILL.md',
    reach: reach,
  ),
  const SkillInfo(
    id: 'diagram',
    name: 'diagram',
    description: 'Draws architecture diagrams.',
    origin: SkillOrigin.plugin,
    enabled: false,
    skillFilePath: '/plugins/tools/skills/diagram/SKILL.md',
    pluginName: 'tools',
  ),
  const SkillInfo(
    id: 'notes',
    name: 'release-notes',
    description: 'Writes release notes from merged pull requests.',
    origin: SkillOrigin.workspace,
    enabled: true,
    skillFilePath: '/work/.agents/skills/release-notes/SKILL.md',
  ),
  SkillInfo(
    id: 'review',
    name: 'review',
    description:
        'Reviews the changes since a fixed point along two axes: the '
        'documented standards of the repository and what the ticket asked '
        'for. Use it before opening a pull request, when a branch is ready, '
        'or whenever a second look is wanted.',
    origin: SkillOrigin.global,
    enabled: false,
    skillFilePath: '/home/me/.claude/skills/review/SKILL.md',
    reach: reach,
  ),
];
