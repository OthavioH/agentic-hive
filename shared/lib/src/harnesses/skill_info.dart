import 'package:agentic_hive_shared/src/harnesses/harness_id.dart';
import 'package:agentic_hive_shared/src/json_fields.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'skill_info.freezed.dart';
part 'skill_info.g.dart';

/// Where a discovered skill came from.
enum SkillOrigin {
  /// Found inside the current workspace folder.
  @JsonValue('workspace')
  workspace,

  /// Found inside the user's global home skill folders.
  @JsonValue('global')
  global,

  /// Found inside an installed harness plugin.
  @JsonValue('plugin')
  plugin,
}

/// Where toggling a skill applies in the harness's own configuration
/// (ADR 0047).
enum SkillReach {
  /// Stored for the current chat folder only (e.g. Gemini CLI workspace).
  @JsonValue('this_folder')
  thisFolder,

  /// Stored in the harness's global configuration for every folder
  /// (e.g. Codex `config.toml`, Gemini CLI user settings).
  @JsonValue('all_folders')
  allFolders,
}

/// Which path associated with a discovered skill should be opened.
enum SkillOpenTarget {
  /// Open the skill's folder in the system file manager.
  @JsonValue('folder')
  folder,

  /// Open the skill's `SKILL.md` file in the system default handler.
  @JsonValue('skill_file')
  skillFile,
}

/// Summary of one skill owned by a harness or folder (ADR 0047).
///
/// [id] is an opaque deterministic server-issued identifier; clients never
/// send raw filesystem paths back to open a skill.
@freezed
sealed class SkillInfo with _$SkillInfo {
  /// Creates a [SkillInfo].
  const factory({
    required String id,
    required String name,
    required String description,
    required SkillOrigin origin,
    required bool enabled,
    required bool canToggle,
    required String directoryPath,
    required String skillFilePath,

    /// Plugin name when [origin] is [SkillOrigin.plugin].
    String? pluginName,

    /// Where toggling this skill applies; `null` when [canToggle] is `false`.
    SkillReach? reach,

    /// Optional non-secret note explaining why [canToggle] is `false`.
    String? toggleDisabledReason,
  }) = _SkillInfo;

  /// Decodes a [SkillInfo]; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$SkillInfoFromJson);
}

/// Response body for `GET /api/v1/chats/:id/skills`,
/// `PUT /api/v1/chats/:id/skills/:skillId`,
/// `GET /api/v1/harnesses/:id/skills`, and
/// `PUT /api/v1/harnesses/:id/skills/:skillId`.
@freezed
sealed class HarnessSkillsResponse with _$HarnessSkillsResponse {
  /// Creates a [HarnessSkillsResponse].
  const factory({
    required HarnessId harnessId,
    required bool canToggle,
    required List<SkillInfo> skills,
    SkillReach? defaultReach,
    String? toggleUnsupportedReason,
    String? message,
  }) = _HarnessSkillsResponse;

  /// Decodes a [HarnessSkillsResponse]; throws a [FormatException] on a bad
  /// shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$HarnessSkillsResponseFromJson);
}

/// Request body for `PUT /api/v1/chats/:id/skills/:skillId` and
/// `PUT /api/v1/harnesses/:id/skills/:skillId`.
@freezed
sealed class SetSkillEnabledRequest with _$SetSkillEnabledRequest {
  /// Creates a [SetSkillEnabledRequest].
  const factory({required bool enabled}) = _SetSkillEnabledRequest;

  /// Decodes a [SetSkillEnabledRequest]; throws a [FormatException] on a bad
  /// shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$SetSkillEnabledRequestFromJson);
}

/// Request body for `POST /api/v1/chats/:id/skills/:skillId/open` and
/// `POST /api/v1/harnesses/:id/skills/:skillId/open`.
@freezed
sealed class OpenSkillRequest with _$OpenSkillRequest {
  /// Creates an [OpenSkillRequest].
  const factory({required SkillOpenTarget target}) = _OpenSkillRequest;

  /// Decodes an [OpenSkillRequest]; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$OpenSkillRequestFromJson);
}
