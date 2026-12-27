import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Whose skills to manage: those of a chat's folder, or the user's own ones of
/// a harness when `chatId` is null (ADR 0047).
typedef SkillsScope = ({HarnessId harnessId, String? chatId});

/// Lists, switches and opens the skills of a harness.
abstract interface class SkillsRepository {
  /// Lists the skills of [scope].
  Future<Result<HarnessSkillsResponse>> listSkills(SkillsScope scope);

  /// Switches the skill [skillId] and returns the refreshed list.
  Future<Result<HarnessSkillsResponse>> setSkillEnabled(
    SkillsScope scope,
    String skillId, {
    required bool enabled,
  });

  /// Opens the folder or the `SKILL.md` of the skill [skillId].
  Future<Result<void>> openSkill(
    SkillsScope scope,
    String skillId,
    SkillOpenTarget target,
  );
}
