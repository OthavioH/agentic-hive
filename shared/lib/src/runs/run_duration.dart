import 'package:agentic_hive_shared/src/runs/run_status.dart';

/// Computes the active (non-paused, non-interrupted) duration of a run or
/// active node.
///
/// Uses [finishedAt] when set, otherwise [pausedSince] (freezing the clock
/// while paused or interrupted), otherwise [now] (or `DateTime.now()`).
/// Subtracts [pausedDurationMs] and clamps negative results to [Duration.zero].
Duration computeActiveDuration({
  required DateTime startedAt,
  DateTime? finishedAt,
  int pausedDurationMs = 0,
  DateTime? pausedSince,
  DateTime? now,
}) {
  final end = (finishedAt ?? pausedSince ?? now ?? DateTime.now()).toUtc();
  final elapsed =
      end.difference(startedAt.toUtc()) -
      Duration(milliseconds: pausedDurationMs);
  return elapsed.isNegative ? Duration.zero : elapsed;
}

/// Updates [pausedDurationMs] and [pausedSince] for a transition to [status]
/// at [at].
///
/// Transitions into [RunStatus.paused] or [RunStatus.interrupted] preserve an
/// existing [pausedSince] (preventing double-counting on overlapping pauses)
/// or open a new interval at `at.toUtc()`. Any other target status closes an
/// open interval by adding `max(0, at - pausedSince)` milliseconds and clearing
/// `pausedSince`.
({int pausedDurationMs, DateTime? pausedSince}) applyRunStatusPause({
  required RunStatus status,
  required DateTime at,
  required int pausedDurationMs,
  DateTime? pausedSince,
}) {
  final atUtc = at.toUtc();
  if (status == RunStatus.paused || status == RunStatus.interrupted) {
    return (
      pausedDurationMs: pausedDurationMs,
      pausedSince: pausedSince?.toUtc() ?? atUtc,
    );
  }
  if (pausedSince == null) {
    return (pausedDurationMs: pausedDurationMs, pausedSince: null);
  }
  final deltaMs = atUtc.difference(pausedSince.toUtc()).inMilliseconds;
  return (
    pausedDurationMs: pausedDurationMs + (deltaMs > 0 ? deltaMs : 0),
    pausedSince: null,
  );
}
