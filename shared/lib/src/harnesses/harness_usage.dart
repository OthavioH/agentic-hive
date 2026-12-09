import 'package:agentic_hive_shared/src/harnesses/harness_id.dart';
import 'package:agentic_hive_shared/src/json_fields.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'harness_usage.freezed.dart';
part 'harness_usage.g.dart';

/// Body of `GET /api/v1/harnesses/usage`.
@freezed
sealed class HarnessUsageReport with _$HarnessUsageReport {
  /// Creates a harness usage report.
  const factory({
    required List<HarnessUsage> harnesses,

    /// Whether any harness usage lane is currently refreshing.
    @Default(false) bool anyRefreshing,
  }) = _HarnessUsageReport;

  /// Decodes a harness usage report; throws a [FormatException] on a bad
  /// shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$HarnessUsageReportFromJson);
}

/// Usage limits snapshot for a single CLI harness.
@freezed
sealed class HarnessUsage with _$HarnessUsage {
  /// Creates a harness usage snapshot.
  const factory({
    required HarnessId harnessId,
    required DateTime checkedAt,
    required List<UsageLimitGroup> groups,

    /// Whether this harness usage lane is currently refreshing.
    @Default(false) bool isRefreshing,

    /// Whether the last refresh failed and this snapshot is stale.
    @Default(false) bool isStale,
  }) = _HarnessUsage;

  /// Decodes a harness usage snapshot; throws a [FormatException] on a bad
  /// shape.
  factory fromJson(JsonMap json) => parseJson(json, _$HarnessUsageFromJson);
}

/// A named or unnamed group of usage limit windows reported by a harness.
@freezed
sealed class UsageLimitGroup with _$UsageLimitGroup {
  /// Creates a usage limit group.
  const factory({required List<UsageLimitWindow> windows, String? name}) =
      _UsageLimitGroup;

  /// Decodes a usage limit group; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$UsageLimitGroupFromJson);
}

/// A single usage limit window for a harness.
@freezed
sealed class UsageLimitWindow with _$UsageLimitWindow {
  /// Creates a usage limit window.
  ///
  /// [usedFraction] is the fraction of the quota already used (not remaining).
  const factory({
    required String id,
    required int durationMinutes,

    /// Fraction of the quota already used (not remaining).
    required double usedFraction,
    DateTime? resetsAt,
    String? resetText,
    @Default(false) bool disabled,
  }) = _UsageLimitWindow;

  /// Decodes a usage limit window; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$UsageLimitWindowFromJson);
}
