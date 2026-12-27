import 'package:agentic_hive_shared/src/json_fields.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'chat_context_usage.freezed.dart';
part 'chat_context_usage.g.dart';

/// Last reported context window and turn token usage for a chat.
///
/// Values that the harness did not report remain `null` and must be omitted
/// rather than estimated.
@freezed
sealed class ChatContextUsage with _$ChatContextUsage {
  /// Creates a context usage snapshot.
  const factory({
    /// Context tokens currently in use, from ACP `usage_update.used`.
    int? usedTokens,

    /// Context window size in tokens, from ACP `usage_update.size`.
    /// `null` when not reported or non-positive.
    int? limitTokens,

    /// Input tokens reported by the latest `session/prompt` result.
    int? inputTokens,

    /// Output tokens reported by the latest `session/prompt` result.
    int? outputTokens,

    /// Total tokens reported by the latest `session/prompt` result.
    int? totalTokens,

    /// Cache-read tokens reported by the latest `session/prompt` result.
    int? cachedReadTokens,

    /// Cache-write tokens reported by the latest `session/prompt` result.
    int? cachedWriteTokens,

    /// Reasoning/thought tokens reported by the latest `session/prompt` result.
    int? thoughtTokens,

    /// Model reported by the harness (from `usage_update` metadata or ACP
    /// model config option), when known.
    String? model,

    /// UTC timestamp when this snapshot was last updated.
    DateTime? updatedAt,
  }) = _ChatContextUsage;

  const new _();

  /// Decodes a context usage snapshot; throws a [FormatException] on a bad
  /// shape.
  factory fromJson(JsonMap json) => parseJson(json, _$ChatContextUsageFromJson);

  /// Fraction of the context window used (`usedTokens / limitTokens`), or
  /// `null` when either value is missing or [limitTokens] is not positive.
  double? get usedFraction {
    final used = usedTokens;
    final limit = limitTokens;
    if (used == null || limit == null || limit <= 0) return null;
    return used / limit;
  }

  /// Whether at least one numeric usage metric was reported.
  bool get hasMetrics =>
      usedTokens != null ||
      limitTokens != null ||
      inputTokens != null ||
      outputTokens != null ||
      totalTokens != null ||
      cachedReadTokens != null ||
      cachedWriteTokens != null ||
      thoughtTokens != null;
}
