import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:design_system/design_system.dart';
import 'package:intl/intl.dart';

/// Pure formatting and threshold helpers for harness usage limits.
abstract final class UsageLimitsL10n {
  static const int _minutesPerHour = 60;
  static const int _minutesPerDay = 1440;
  static const int _minutesPerWeek = 10080;
  static const int _maxPercent = 100;
  static const double _warningThreshold = 0.70;
  static const double _dangerThreshold = 0.90;

  /// Formats a limit window duration in minutes into a localized label.
  static String windowLabel(AppLocalizations l10n, int durationMinutes) {
    if (durationMinutes == _minutesPerWeek) {
      return l10n.usageLimitWindowWeekly;
    }
    if (durationMinutes > 0 && durationMinutes % _minutesPerDay == 0) {
      return l10n.usageLimitWindowDays(durationMinutes ~/ _minutesPerDay);
    }
    if (durationMinutes > 0 &&
        durationMinutes < _minutesPerDay &&
        durationMinutes % _minutesPerHour == 0) {
      return l10n.usageLimitWindowHours(durationMinutes ~/ _minutesPerHour);
    }
    return l10n.usageLimitWindowMinutes(durationMinutes);
  }

  /// Converts a `usedFraction` into a clamped integer percentage `[0, 100]`.
  static int percentUsed(double usedFraction) {
    if (usedFraction.isNaN) return 0;
    return (usedFraction * _maxPercent).round().clamp(0, _maxPercent);
  }

  /// Maps a `usedFraction` to its feedback tone, or `null` when neutral.
  static HiveFeedbackTone? toneFor(double usedFraction) {
    if (usedFraction.isNaN) return null;
    if (usedFraction >= _dangerThreshold) return HiveFeedbackTone.danger;
    if (usedFraction >= _warningThreshold) return HiveFeedbackTone.warning;
    return null;
  }

  /// Formats a relative reset duration from [now] until [resetsAt].
  static String resetRelative(
    AppLocalizations l10n,
    DateTime resetsAt,
    DateTime now,
  ) {
    final diff = resetsAt.toUtc().difference(now.toUtc());
    if (diff.inMinutes < 1) {
      return l10n.usageLimitResetsSoon;
    }
    if (diff.inDays >= 1) {
      return l10n.usageLimitResetsInDays(diff.inDays);
    }
    if (diff.inHours >= 1) {
      return l10n.usageLimitResetsInHours(diff.inHours);
    }
    return l10n.usageLimitResetsInMinutes(diff.inMinutes);
  }

  /// Formats [resetsAt] in local time for the tooltip.
  static String resetAbsolute(DateTime resetsAt) =>
      DateFormat.yMMMd().add_jm().format(resetsAt.toLocal());

  /// Formats a relative update age from [checkedAt] until [now].
  static String updatedRelative(
    AppLocalizations l10n,
    DateTime checkedAt,
    DateTime now,
  ) {
    final diff = now.toUtc().difference(checkedAt.toUtc());
    final minutes = diff.inMinutes;
    if (minutes < 1) {
      return l10n.usageLimitUpdatedJustNow;
    }
    if (minutes < _minutesPerHour) {
      return l10n.usageLimitUpdatedMinutesAgo(minutes);
    }
    return l10n.usageLimitUpdatedHoursAgo(minutes ~/ _minutesPerHour);
  }

  /// Formats [checkedAt] in local time for the updated tooltip.
  static String updatedAbsolute(DateTime checkedAt) =>
      DateFormat.MMMd().add_jm().format(checkedAt.toLocal());
}
