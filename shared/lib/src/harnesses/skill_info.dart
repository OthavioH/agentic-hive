import 'package:agentic_hive_shared/src/harnesses/harness_id.dart';
import 'package:agentic_hive_shared/src/harnesses/mcp_server_info.dart';
import 'package:agentic_hive_shared/src/json_fields.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'skill_info.freezed.dart';
part 'skill_info.g.dart';

/// Where a skill came from.
enum SkillOrigin {
  /// Found inside the chat's folder or its repository.
  @JsonValue('workspace')
  workspace,

  /// Found inside one of the user's own skill folders.
  @JsonValue('global')
  global,

  /// Shipped with an installed harness plugin.
  @JsonValue('plugin')
  plugin,
}

/// What to open for a skill.
enum SkillOpenTarget {
  /// The skill's folder, in the system file manager.
  @JsonValue('folder')
  folder,

  /// The skill's `SKILL.md`, in a text editor.
  @JsonValue('skill_file')
  skillFile,
}

/// One skill available to a harness (ADR 0047).
@freezed
sealed class SkillInfo with _$SkillInfo {
  /// Creates a [SkillInfo].
  const factory({
    /// Opaque identifier issued by the backend. Clients send it back to switch
    /// or open the skill and never send a path.
    required String id,
    required String name,
    required String description,
    required SkillOrigin origin,
    required bool enabled,

    /// Location of `SKILL.md`, for display only.
    required String skillFilePath,

    /// Plugin name when [origin] is [SkillOrigin.plugin].
    String? pluginName,

    /// Where the switch applies, or `null` when the harness has no switch for
    /// this skill.
    McpServerReach? reach,
  }) = _SkillInfo;

  /// Decodes a [SkillInfo]; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$SkillInfoFromJson);
}

/// Response body of the skill list and switch routes of chats and harnesses.
@freezed
sealed class HarnessSkillsResponse with _$HarnessSkillsResponse {
  /// Creates a [HarnessSkillsResponse].
  const factory({
    required HarnessId harnessId,
    required List<SkillInfo> skills,

    /// Non-secret note about something that could not be read.
    String? message,
  }) = _HarnessSkillsResponse;

  /// Decodes a [HarnessSkillsResponse]; throws a [FormatException] on a bad
  /// shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$HarnessSkillsResponseFromJson);
}

/// Request body of `PUT .../skills/:skillId`.
@freezed
sealed class SetSkillEnabledRequest with _$SetSkillEnabledRequest {
  /// Creates a [SetSkillEnabledRequest].
  const factory({required bool enabled}) = _SetSkillEnabledRequest;

  /// Decodes a [SetSkillEnabledRequest]; throws a [FormatException] on a bad
  /// shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$SetSkillEnabledRequestFromJson);
}

/// Request body of `POST .../skills/:skillId/open`.
@freezed
sealed class OpenSkillRequest with _$OpenSkillRequest {
  /// Creates an [OpenSkillRequest].
  const factory({required SkillOpenTarget target}) = _OpenSkillRequest;

  /// Decodes an [OpenSkillRequest]; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$OpenSkillRequestFromJson);
}
