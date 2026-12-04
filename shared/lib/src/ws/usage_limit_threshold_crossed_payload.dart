import 'package:agentic_hive_shared/src/harnesses/harness_id.dart';
import 'package:agentic_hive_shared/src/json_fields.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'usage_limit_threshold_crossed_payload.freezed.dart';
part 'usage_limit_threshold_crossed_payload.g.dart';

/// Payload of a `usage.threshold_crossed` WebSocket message.
@freezed
sealed class UsageLimitThresholdCrossed with _$UsageLimitThresholdCrossed {
  /// Creates a usage limit threshold crossed payload.
  const factory({
    required HarnessId harnessId,
    required String windowId,
    required int durationMinutes,
    required int threshold,
    required double usedFraction,
    String? groupName,
    DateTime? resetsAt,
  }) = _UsageLimitThresholdCrossed;

  /// Decodes a usage limit threshold crossed payload; throws a
  /// [FormatException] on a bad shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$UsageLimitThresholdCrossedFromJson);
}
