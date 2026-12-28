import 'package:agentic_hive_shared/src/harnesses/harness_id.dart';
import 'package:agentic_hive_shared/src/json_fields.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'permission_request.freezed.dart';
part 'permission_request.g.dart';

/// What a harness asked in a permission request pause (ADR 0034), shaped
/// from ACP `session/request_permission`. Strings are kept verbatim.
@freezed
sealed class PermissionRequest with _$PermissionRequest {
  /// Creates a permission request.
  const factory({
    /// Harness that asked (for the header "{harness} wants to use a tool").
    required HarnessId harness,

    /// ACP `toolCall.title`.
    required String toolTitle,

    /// ACP `toolCall.kind` verbatim (for example `edit`, `execute`, `other`).
    required String toolKind,

    /// Tool details when ACP gives them; null otherwise.
    String? details,

    /// Options in the harness's order.
    @Default(<PermissionOption>[]) List<PermissionOption> options,

    /// Name of the hive subagent that triggered this request, if any.
    String? subagentName,
  }) = _PermissionRequest;

  /// Decodes a permission request; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$PermissionRequestFromJson);
}

/// One option a harness offered in a permission request.
@freezed
sealed class PermissionOption with _$PermissionOption {
  /// Creates a permission option.
  const factory({
    /// ACP `optionId`, sent back unchanged in `AnswerPauseRequest.optionId`.
    required String id,

    /// ACP `name`, shown verbatim.
    required String label,

    /// ACP option kind verbatim (`allow_once`, `allow_always`, `reject_once`,
    /// `reject_always`).
    required String kind,
  }) = _PermissionOption;

  /// Decodes a permission option; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$PermissionOptionFromJson);
}
