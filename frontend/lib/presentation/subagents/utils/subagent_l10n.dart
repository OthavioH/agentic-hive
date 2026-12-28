import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';

/// Localization and design-system mapping helpers for hive subagents.
abstract final class SubagentL10n {
  /// Localized status text for [status].
  static String statusLabel(AppLocalizations l10n, SubagentStatus status) =>
      switch (status) {
        SubagentStatus.running => l10n.subagentStatusRunning,
        SubagentStatus.finished => l10n.subagentStatusFinished,
        SubagentStatus.failed => l10n.subagentStatusFailed,
        SubagentStatus.cancelled => l10n.subagentStatusCancelled,
      };

  /// Maps [SubagentStatus] to a design-system [HiveNodeStatus] for status dots.
  static HiveNodeStatus nodeStatus(SubagentStatus status) => switch (status) {
    SubagentStatus.running => HiveNodeStatus.running,
    SubagentStatus.finished => HiveNodeStatus.succeeded,
    SubagentStatus.failed => HiveNodeStatus.failed,
    SubagentStatus.cancelled => HiveNodeStatus.idle,
  };

  /// Maps [SubagentStatus] to a [HiveBadgeTone].
  static HiveBadgeTone badgeTone(SubagentStatus status) => switch (status) {
    SubagentStatus.running => HiveBadgeTone.info,
    SubagentStatus.finished => HiveBadgeTone.success,
    SubagentStatus.failed => HiveBadgeTone.danger,
    SubagentStatus.cancelled => HiveBadgeTone.neutral,
  };

  /// Returns [value] if non-blank, otherwise the localized `"Default"` label.
  static String orDefault(AppLocalizations l10n, String? value) {
    final trimmed = value?.trim();
    if (trimmed == null || trimmed.isEmpty) return l10n.subagentDefaultValue;
    return trimmed;
  }
}
