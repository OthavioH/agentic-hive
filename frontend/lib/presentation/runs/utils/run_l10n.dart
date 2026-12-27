import 'dart:convert';

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/workflows/node_visuals.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// Localization, formatting, and visual status mapping helpers for Runs UI.
abstract final class RunL10n {
  static final DateFormat _timestampFormat = DateFormat.yMMMd().add_Hms();
  static const JsonEncoder _prettyJsonEncoder = JsonEncoder.withIndent('  ');

  /// Returns localized copy for a run [Failure] or arbitrary error object.
  static String localizeError(AppLocalizations l10n, Object? error) {
    if (error is Failure) {
      return localizeFailure(l10n, error);
    }
    return l10n.runsFailureUnexpected;
  }

  /// Returns localized copy for a typed [Failure].
  static String localizeFailure(AppLocalizations l10n, Failure failure) {
    return switch (failure) {
      NetworkFailure() => l10n.runsFailureNetwork,
      NotFoundFailure() => l10n.runsFailureNotFound,
      ValidationFailure() => l10n.runsFailureValidation,
      ConflictFailure() ||
      BackendFailure(statusCode: 409) => l10n.runsFailureConflict,
      BackendFailure() => l10n.runsFailureBackend,
      UnexpectedFailure() => l10n.runsFailureUnexpected,
    };
  }

  /// Returns whether [failure] represents a 409 Conflict response.
  static bool isConflict(Failure failure) {
    return failure is ConflictFailure ||
        (failure is BackendFailure && failure.statusCode == 409);
  }

  /// Returns the localized label for [status].
  static String localizeStatus(AppLocalizations l10n, RunStatus status) {
    return switch (status) {
      RunStatus.preparing => l10n.runsStatusPreparing,
      RunStatus.running => l10n.runsStatusRunning,
      RunStatus.paused => l10n.runsStatusPaused,
      RunStatus.cancelling => l10n.runsStatusCancelling,
      RunStatus.cancellationUncertain => l10n.runsStatusCancellationUncertain,
      RunStatus.interrupted => l10n.runsStatusInterrupted,
      RunStatus.succeeded => l10n.runsStatusSucceeded,
      RunStatus.failed => l10n.runsStatusFailed,
      RunStatus.cancelled => l10n.runsStatusCancelled,
    };
  }

  /// Returns the localized label for a [HiveNodeStatus].
  static String localizeNodeStatus(
    AppLocalizations l10n,
    HiveNodeStatus status,
  ) {
    return switch (status) {
      HiveNodeStatus.idle => l10n.runsStatusIdle,
      HiveNodeStatus.running => l10n.runsStatusRunning,
      HiveNodeStatus.paused => l10n.runsStatusPaused,
      HiveNodeStatus.cancelling => l10n.runsStatusCancelling,
      HiveNodeStatus.cancellationUncertain =>
        l10n.runsStatusCancellationUncertain,
      HiveNodeStatus.interrupted => l10n.runsStatusInterrupted,
      HiveNodeStatus.succeeded => l10n.runsStatusSucceeded,
      HiveNodeStatus.failed => l10n.runsStatusFailed,
      HiveNodeStatus.cancelled => l10n.runsStatusCancelled,
    };
  }

  /// Maps a [RunStatus] to its [HiveNodeStatus] visual shape and color.
  static HiveNodeStatus nodeStatusFor(RunStatus status) {
    return switch (status) {
      RunStatus.preparing => HiveNodeStatus.idle,
      RunStatus.running => HiveNodeStatus.running,
      RunStatus.paused => HiveNodeStatus.paused,
      RunStatus.cancelling => HiveNodeStatus.cancelling,
      RunStatus.cancellationUncertain => HiveNodeStatus.cancellationUncertain,
      RunStatus.interrupted => HiveNodeStatus.interrupted,
      RunStatus.succeeded => HiveNodeStatus.succeeded,
      RunStatus.failed => HiveNodeStatus.failed,
      RunStatus.cancelled => HiveNodeStatus.cancelled,
    };
  }

  /// Maps a [RunStatus] to a [HiveBadgeTone].
  static HiveBadgeTone badgeToneFor(RunStatus status) {
    return switch (status) {
      RunStatus.preparing => HiveBadgeTone.info,
      RunStatus.running => HiveBadgeTone.info,
      RunStatus.paused => HiveBadgeTone.warning,
      RunStatus.cancelling => HiveBadgeTone.warning,
      RunStatus.cancellationUncertain => HiveBadgeTone.danger,
      RunStatus.interrupted => HiveBadgeTone.warning,
      RunStatus.succeeded => HiveBadgeTone.success,
      RunStatus.failed => HiveBadgeTone.danger,
      RunStatus.cancelled => HiveBadgeTone.neutral,
    };
  }

  /// Maps a [RunEventType] to a [HiveBadgeTone].
  static HiveBadgeTone eventToneFor(RunEventType type) {
    return switch (type) {
      RunEventType.runPreparing ||
      RunEventType.runStarted ||
      RunEventType.runResumed ||
      RunEventType.nodeStarted => HiveBadgeTone.info,
      RunEventType.runPaused ||
      RunEventType.runCancelling ||
      RunEventType.runInterrupted ||
      RunEventType.nodeRetried ||
      RunEventType.nodeFallback ||
      RunEventType.snapshotWarning ||
      RunEventType.warning ||
      RunEventType.worktreeRemovalSkipped => HiveBadgeTone.warning,
      RunEventType.runSucceeded ||
      RunEventType.nodeCompleted ||
      RunEventType.snapshotRestored => HiveBadgeTone.success,
      RunEventType.runFailed ||
      RunEventType.runCancellationUncertain ||
      RunEventType.nodeFailed => HiveBadgeTone.danger,
      RunEventType.runCancelled ||
      RunEventType.checkpointSaved ||
      RunEventType.snapshotCaptured ||
      RunEventType.worktreeRemoved => HiveBadgeTone.neutral,
    };
  }

  /// Formats [timestamp] in local time for display.
  static String formatTimestamp(DateTime timestamp) =>
      _timestampFormat.format(timestamp.toLocal());

  /// Formats the active elapsed duration between [startedAt] and [finishedAt]
  /// (or [now] when active) for a run in [status], excluding paused time.
  static String formatDuration(
    AppLocalizations l10n,
    RunStatus status,
    DateTime startedAt,
    DateTime? finishedAt, {
    int pausedDurationMs = 0,
    DateTime? pausedSince,
    DateTime? now,
  }) {
    final Duration duration;
    if (finishedAt != null) {
      duration = computeActiveDuration(
        startedAt: startedAt,
        finishedAt: finishedAt,
        pausedDurationMs: pausedDurationMs,
      );
    } else if (now != null && status.isActive) {
      duration = computeActiveDuration(
        startedAt: startedAt,
        pausedDurationMs: pausedDurationMs,
        pausedSince: pausedSince,
        now: now,
      );
    } else {
      if (status.isActive) return l10n.runsDurationInProgress;
      if (status == RunStatus.interrupted) return l10n.runsStatusInterrupted;
      return l10n.runsDurationUnavailable;
    }
    return formatSpan(duration);
  }

  /// Formats [duration] in its largest units, such as `1h 2m 3s` or `7s`.
  static String formatSpan(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    final seconds = duration.inSeconds.remainder(60);
    if (hours > 0) return '${hours}h ${minutes}m ${seconds}s';
    if (minutes > 0) return '${minutes}m ${seconds}s';
    if (duration.inSeconds > 0) return '${duration.inSeconds}s';
    return '${duration.inMilliseconds}ms';
  }

  /// Formats [elapsed] as `m:ss` under one hour or `h:mm:ss` from one hour up.
  ///
  /// Negative durations are clamped to `0:00`.
  static String formatElapsedClock(Duration elapsed) {
    final totalSeconds = elapsed.isNegative ? 0 : elapsed.inSeconds;
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    final ss = seconds.toString().padLeft(2, '0');
    if (hours > 0) {
      final mm = minutes.toString().padLeft(2, '0');
      return '$hours:$mm:$ss';
    }
    return '$minutes:$ss';
  }

  /// Formats an attachment byte count in KB or MB.
  static String formatAttachmentSize(AppLocalizations l10n, int bytes) {
    // shortcut: toStringAsFixed is not locale-aware; use NumberFormat when a
    // 2nd locale lands.
    if (bytes < 1024 * 1024) {
      return l10n.attachmentSizeKb((bytes / 1024).toStringAsFixed(1));
    }
    return l10n.attachmentSizeMb((bytes / 1048576).toStringAsFixed(1));
  }

  /// Pretty-prints [value] as indented JSON, returning an empty string when
  /// [value] is an empty map.
  static String prettyJsonMap(JsonMap value) {
    if (value.isEmpty) return '';
    return _prettyJsonEncoder.convert(value);
  }

  /// Formats [entry] as `<Harness>` or `<Harness> · <model>` when a non-blank
  /// model is present.
  static String fallbackEntryLabel(
    BuildContext context,
    AppLocalizations l10n,
    FallbackEntry entry,
  ) {
    final harnessLabel = resolveNodeTypeLabel(context, l10n, entry.harness);
    final model = entry.model?.trim();
    if (model == null || model.isEmpty) return harnessLabel;
    return l10n.runDetailFallbackEntry(harnessLabel, model);
  }

  /// Formats a one-line summary for a temporary-worktree lifecycle [event].
  static String worktreeEventSummary(AppLocalizations l10n, RunEvent event) {
    if (event.type == RunEventType.worktreeRemoved) {
      final path = event.payload['worktreePath'] as String? ?? '';
      final branch = event.payload['worktreeBranch'];
      if (branch is String && branch.isNotEmpty) {
        return l10n.runDetailWorktreeRemoved(path, branch);
      }
      return l10n.runDetailWorktreeRemovedNoBranch(path);
    }
    final rawReason = event.payload['reason'];
    final reasonEnum = rawReason is String
        ? WorktreeRemovalSkipReason.values.asNameMap()[rawReason]
        : null;
    final reasonText = switch (reasonEnum) {
      WorktreeRemovalSkipReason.uncommittedChanges =>
        l10n.runDetailWorktreeKeptReasonUncommittedChanges,
      WorktreeRemovalSkipReason.reusedByAnotherRun =>
        l10n.runDetailWorktreeKeptReasonReusedByAnotherRun,
      WorktreeRemovalSkipReason.runActive =>
        l10n.runDetailWorktreeKeptReasonRunActive,
      WorktreeRemovalSkipReason.removalFailed =>
        l10n.runDetailWorktreeKeptReasonRemovalFailed(
          event.payload['error'] as String? ?? '',
        ),
      null => rawReason is String ? rawReason : '',
    };
    return l10n.runDetailWorktreeKept(reasonText);
  }
}
