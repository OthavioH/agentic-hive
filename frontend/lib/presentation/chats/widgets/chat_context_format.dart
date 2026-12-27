import 'package:design_system/design_system.dart';
import 'package:intl/intl.dart';

/// Formats a token count concisely for chips and meter headers (for example
/// `842`, `19.8k`, `258k`, `1M`).
String formatCompactTokens(int count) {
  if (count < 1000) return '$count';
  if (count < 100000) {
    return '${_stripTrailingZero((count / 1000).toStringAsFixed(1))}k';
  }
  if (count < 1000000) {
    return '${(count / 1000).round()}k';
  }
  return '${_stripTrailingZero((count / 1000000).toStringAsFixed(1))}M';
}

/// Formats an exact integer token or message count using [locale].
String formatExactCount(int count, String locale) =>
    NumberFormat.decimalPattern(locale).format(count);

/// Formats a context window [fraction] as a human-readable percentage.
///
/// Positive fractions that would round to `0.0%` return [lessThanPointOne] so
/// non-zero usage is never shown as `0%`.
String formatContextPercentage(
  double fraction, {
  required String lessThanPointOne,
}) {
  final percent = fraction * 100;
  if (percent <= 0) return '0%';
  if (percent < 0.05) return lessThanPointOne;
  if (percent < 10) {
    return '${_stripTrailingZero(percent.toStringAsFixed(1))}%';
  }
  return '${percent.round()}%';
}

/// Returns the feedback tone for a context meter at [fraction] fill.
HiveFeedbackTone? contextUsageTone(double fraction) {
  if (fraction >= 0.9) return HiveFeedbackTone.danger;
  if (fraction >= 0.75) return HiveFeedbackTone.warning;
  return null;
}

String _stripTrailingZero(String formatted) => formatted.endsWith('.0')
    ? formatted.substring(0, formatted.length - 2)
    : formatted;
