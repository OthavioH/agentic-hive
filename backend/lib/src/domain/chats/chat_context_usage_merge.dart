import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Returns the current model value from ACP [options], or `null` when absent.
String? modelFromConfigOptions(List<AcpConfigOption> options) {
  for (final option in options) {
    if (option.category == 'model') {
      final value = _nonBlank(option.currentValue);
      if (value != null) return value;
    }
  }
  return null;
}

/// Merges an ACP `usage_update` context window notification into [previous].
///
/// Negative `used` values and non-positive `size` values are omitted (`null`).
/// Existing turn token counts on [previous] are preserved because
/// `usage_update` only reports context window occupancy.
///
/// Returns `null` when neither `used` nor a positive `size` is valid and
/// [previous] is `null`.
ChatContextUsage? mergeContextUsageUpdate({
  required ChatContextUsage? previous,
  required AcpUsageUpdate update,
  required DateTime now,
  String? updateModel,
  String? configModel,
  String? selectedModel,
}) {
  final used = _nonNegative(update.used);
  final limit = _positive(update.size);
  if (used == null && limit == null && previous == null) {
    return null;
  }
  final model =
      _nonBlank(updateModel) ??
      _nonBlank(configModel) ??
      _nonBlank(selectedModel) ??
      _nonBlank(previous?.model);
  return (previous ?? const ChatContextUsage()).copyWith(
    usedTokens: used,
    limitTokens: limit,
    model: model,
    updatedAt: now.toUtc(),
  );
}

/// Merges turn token counts from a `session/prompt` result into [previous].
///
/// Existing context window occupancy (`usedTokens` / `limitTokens`) is left
/// untouched because prompt usage sums every model request of the turn rather
/// than measuring the context window.
///
/// Returns `null` when [usage] has no non-negative reported counts.
ChatContextUsage? mergePromptTokenUsage({
  required ChatContextUsage? previous,
  required AcpTokenUsage? usage,
  required DateTime now,
  String? configModel,
  String? selectedModel,
}) {
  if (usage == null) return null;
  final input = _nonNegative(usage.inputTokens);
  final output = _nonNegative(usage.outputTokens);
  final total = _nonNegative(usage.totalTokens);
  final cachedRead = _nonNegative(usage.cachedReadTokens);
  final cachedWrite = _nonNegative(usage.cachedWriteTokens);
  final thought = _nonNegative(usage.thoughtTokens);
  if (input == null &&
      output == null &&
      total == null &&
      cachedRead == null &&
      cachedWrite == null &&
      thought == null) {
    return null;
  }
  final model =
      _nonBlank(previous?.model) ??
      _nonBlank(configModel) ??
      _nonBlank(selectedModel);
  return (previous ?? const ChatContextUsage()).copyWith(
    inputTokens: input,
    outputTokens: output,
    totalTokens: total,
    cachedReadTokens: cachedRead,
    cachedWriteTokens: cachedWrite,
    thoughtTokens: thought,
    model: model,
    updatedAt: now.toUtc(),
  );
}

int? _nonNegative(int? value) => value != null && value >= 0 ? value : null;

int? _positive(int? value) => value != null && value > 0 ? value : null;

String? _nonBlank(String? value) {
  if (value == null) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}
