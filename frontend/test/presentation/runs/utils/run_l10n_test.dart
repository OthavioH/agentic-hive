import 'package:agentic_hive_frontend/l10n/generated/app_localizations_en.dart';
import 'package:agentic_hive_frontend/presentation/runs/utils/run_l10n.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const negFive = -5;
  const sixtyFive = 65;
  const justUnderHour = 3599;
  const oneHour = 3600;
  const oneHourTwoMinFiveSec = 3725;

  group('RunL10n.formatElapsedClock', () {
    test('formats zero and negative durations as 0:00', () {
      expect(RunL10n.formatElapsedClock(Duration.zero), '0:00');
      expect(
        RunL10n.formatElapsedClock(const Duration(seconds: negFive)),
        '0:00',
      );
    });

    test('formats durations under one hour as m:ss', () {
      expect(
        RunL10n.formatElapsedClock(const Duration(seconds: sixtyFive)),
        '1:05',
      );
      expect(
        RunL10n.formatElapsedClock(const Duration(seconds: justUnderHour)),
        '59:59',
      );
    });

    test('formats durations of one hour or more as h:mm:ss', () {
      expect(
        RunL10n.formatElapsedClock(const Duration(seconds: oneHour)),
        '1:00:00',
      );
      expect(
        RunL10n.formatElapsedClock(
          const Duration(seconds: oneHourTwoMinFiveSec),
        ),
        '1:02:05',
      );
    });
  });

  group('RunL10n.formatDuration', () {
    final l10n = AppLocalizationsEn();
    final t0 = DateTime.utc(2026, 11, 20, 12);
    DateTime at(int seconds) => t0.add(Duration(seconds: seconds));

    test('excludes pausedDurationMs for finished runs', () {
      expect(
        RunL10n.formatDuration(
          l10n,
          RunStatus.succeeded,
          t0,
          at(75),
          pausedDurationMs: 15000,
        ),
        '1m 0s',
      );
    });

    test('freezes active paused run across two now values', () {
      expect(
        RunL10n.formatDuration(
          l10n,
          RunStatus.paused,
          t0,
          null,
          pausedDurationMs: 5000,
          pausedSince: at(25),
          now: at(40),
        ),
        '20s',
      );
      expect(
        RunL10n.formatDuration(
          l10n,
          RunStatus.paused,
          t0,
          null,
          pausedDurationMs: 5000,
          pausedSince: at(25),
          now: at(100),
        ),
        '20s',
      );
    });

    test('returns In progress and Interrupted when now is omitted', () {
      expect(
        RunL10n.formatDuration(
          l10n,
          RunStatus.paused,
          t0,
          null,
          pausedDurationMs: 5000,
          pausedSince: at(25),
        ),
        l10n.runsDurationInProgress,
      );
      expect(
        RunL10n.formatDuration(l10n, RunStatus.interrupted, t0, null),
        l10n.runsStatusInterrupted,
      );
    });
  });
}
