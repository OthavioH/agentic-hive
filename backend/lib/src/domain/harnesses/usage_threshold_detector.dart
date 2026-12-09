import 'dart:async';

import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/usage_limit_announcement_repository.dart';
import 'package:agentic_hive_backend/src/logging/log_event.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';

/// Detects 70/90/100% usage limit threshold crossings per window cycle and
/// emits [UsageLimitThresholdCrossed] events once per threshold per cycle.
final class UsageThresholdDetector {
  /// Creates a threshold detector backed by [_repository].
  new({required this._repository, DateTime Function()? now})
    : _now = now ?? (() => DateTime.now().toUtc());

  static final _log = Logger('harness_usage');

  final UsageLimitAnnouncementRepository _repository;
  final DateTime Function() _now;
  final StreamController<UsageLimitThresholdCrossed> _controller =
      StreamController<UsageLimitThresholdCrossed>.broadcast();

  /// Broadcast stream of newly crossed usage limit thresholds.
  Stream<UsageLimitThresholdCrossed> get crossings => _controller.stream;

  /// Evaluates every window in [usage] and emits crossings whose threshold is
  /// strictly higher than any previously recorded for the same cycle.
  ///
  /// Never throws; repository failures are logged as warnings.
  Future<void> check(HarnessUsage usage) async {
    try {
      final pruneResult = await _repository.pruneResetBefore(_now());
      if (pruneResult case FailureResult<void>(:final failure)) {
        _log.warning(
          LogEvent(
            'harness_usage.threshold_check_failed',
            fields: {
              'harnessId': usage.harnessId.wireName,
              'reason': failure.message,
            },
          ),
        );
      }

      for (final group in usage.groups) {
        for (final window in group.windows) {
          final threshold = thresholdFor(window.usedFraction);
          if (threshold == null) continue;

          final cycleKey =
              window.resetsAt?.toUtc().toIso8601String() ??
              window.resetText ??
              '';
          final result = await _repository.recordIfHigher(
            harnessId: usage.harnessId,
            windowId: window.id,
            cycleKey: cycleKey,
            threshold: threshold,
            resetsAt: window.resetsAt,
          );
          switch (result) {
            case Success<bool>(:final value):
              if (value && !_controller.isClosed) {
                _controller.add(
                  UsageLimitThresholdCrossed(
                    harnessId: usage.harnessId,
                    windowId: window.id,
                    durationMinutes: window.durationMinutes,
                    groupName: group.name,
                    threshold: threshold,
                    usedFraction: window.usedFraction,
                    resetsAt: window.resetsAt,
                  ),
                );
              }
            case FailureResult<bool>(:final failure):
              _log.warning(
                LogEvent(
                  'harness_usage.threshold_check_failed',
                  fields: {
                    'harnessId': usage.harnessId.wireName,
                    'windowId': window.id,
                    'reason': failure.message,
                  },
                ),
              );
          }
        }
      }
    } on Object catch (error, stackTrace) {
      _log.warning(
        LogEvent(
          'harness_usage.threshold_check_failed',
          fields: {
            'harnessId': usage.harnessId.wireName,
            'reason': error.toString(),
          },
        ),
        error,
        stackTrace,
      );
    }
  }

  /// Records [threshold] for ([harnessId], [windowId], [resetsAt]) without
  /// emitting a crossing event.
  ///
  /// Used when a window transitions from a text cycle key to an exact
  /// `resetsAt` timestamp within the same threshold band so the cycle is not
  /// announced a second time. Never throws; repository failures are logged as
  /// warnings.
  Future<void> recordWithoutEmitting({
    required HarnessId harnessId,
    required String windowId,
    required DateTime resetsAt,
    required int threshold,
  }) async {
    try {
      final result = await _repository.recordIfHigher(
        harnessId: harnessId,
        windowId: windowId,
        cycleKey: resetsAt.toUtc().toIso8601String(),
        threshold: threshold,
        resetsAt: resetsAt,
      );
      if (result case FailureResult<bool>(:final failure)) {
        _log.warning(
          LogEvent(
            'harness_usage.threshold_check_failed',
            fields: {
              'harnessId': harnessId.wireName,
              'windowId': windowId,
              'reason': failure.message,
            },
          ),
        );
      }
    } on Object catch (error, stackTrace) {
      _log.warning(
        LogEvent(
          'harness_usage.threshold_check_failed',
          fields: {
            'harnessId': harnessId.wireName,
            'windowId': windowId,
            'reason': error.toString(),
          },
        ),
        error,
        stackTrace,
      );
    }
  }

  /// Returns the threshold percentage (`70`, `90`, or `100`) for
  /// [usedFraction], or `null` when below `70%`.
  static int? thresholdFor(double usedFraction) {
    if (usedFraction >= 1.0) return 100;
    if (usedFraction >= 0.9) return 90;
    if (usedFraction >= 0.7) return 70;
    return null;
  }

  /// Closes the crossings broadcast stream.
  Future<void> dispose() => _controller.close();
}
