import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

void main() {
  final t0 = DateTime.utc(2026, 11, 20, 12);
  DateTime at(int seconds) => t0.add(Duration(seconds: seconds));

  group('computeActiveDuration', () {
    test('returns elapsed time for running run with no pauses', () {
      expect(
        computeActiveDuration(startedAt: t0, now: at(45)),
        const Duration(seconds: 45),
      );
    });

    test('freezes duration when paused regardless of now', () {
      expect(
        computeActiveDuration(startedAt: t0, pausedSince: at(20), now: at(45)),
        const Duration(seconds: 20),
      );
      expect(
        computeActiveDuration(startedAt: t0, pausedSince: at(20), now: at(120)),
        const Duration(seconds: 20),
      );
    });

    test(
      'subtracts accumulated pausedDurationMs after one and several pauses',
      () {
        expect(
          computeActiveDuration(
            startedAt: t0,
            pausedDurationMs: 15000,
            now: at(45),
          ),
          const Duration(seconds: 30),
        );
        expect(
          computeActiveDuration(
            startedAt: t0,
            pausedDurationMs: 15000 + 10000,
            pausedSince: at(40),
            now: at(90),
          ),
          const Duration(seconds: 15),
        );
      },
    );

    test('ignores pausedSince when finishedAt is set', () {
      expect(
        computeActiveDuration(
          startedAt: t0,
          finishedAt: at(60),
          pausedDurationMs: 10000,
          pausedSince: at(50),
          now: at(120),
        ),
        const Duration(seconds: 50),
      );
    });

    test('clamps negative durations to zero', () {
      expect(
        computeActiveDuration(
          startedAt: t0,
          pausedDurationMs: 60000,
          now: at(10),
        ),
        Duration.zero,
      );
      expect(
        computeActiveDuration(startedAt: at(10), finishedAt: t0),
        Duration.zero,
      );
    });

    test('returns zero when startedAt equals pausedSince', () {
      expect(
        computeActiveDuration(startedAt: t0, pausedSince: t0, now: at(30)),
        Duration.zero,
      );
    });

    test('handles non-UTC inputs identically to UTC', () {
      final localStart = DateTime(2026, 11, 20, 9).toLocal();
      final utcStart = localStart.toUtc();
      final localNow = localStart.add(const Duration(seconds: 30));
      final utcNow = utcStart.add(const Duration(seconds: 30));
      final localPaused = localStart.add(const Duration(seconds: 20));
      final utcPaused = utcStart.add(const Duration(seconds: 20));

      expect(
        computeActiveDuration(
          startedAt: localStart,
          pausedSince: localPaused,
          now: localNow,
        ),
        computeActiveDuration(
          startedAt: utcStart,
          pausedSince: utcPaused,
          now: utcNow,
        ),
      );
    });
  });

  group('applyRunStatusPause', () {
    test('paused to paused keeps the original pausedSince', () {
      final result = applyRunStatusPause(
        status: RunStatus.paused,
        at: at(30),
        pausedDurationMs: 5000,
        pausedSince: at(10),
      );
      expect(result.pausedDurationMs, 5000);
      expect(result.pausedSince, at(10));
    });

    test('running to paused opens pausedSince as UTC', () {
      final localAt = DateTime(2026, 11, 20, 9, 0, 10);
      final result = applyRunStatusPause(
        status: RunStatus.paused,
        at: localAt,
        pausedDurationMs: 0,
      );
      expect(result.pausedDurationMs, 0);
      expect(result.pausedSince, localAt.toUtc());
      expect(result.pausedSince?.isUtc, isTrue);
    });

    test('paused to running closes the interval', () {
      final result = applyRunStatusPause(
        status: RunStatus.running,
        at: at(35),
        pausedDurationMs: 5000,
        pausedSince: at(10),
      );
      expect(result.pausedDurationMs, 30000);
      expect(result.pausedSince, isNull);
    });

    test('interrupted to cancelled closes the interval', () {
      final result = applyRunStatusPause(
        status: RunStatus.cancelled,
        at: at(50),
        pausedDurationMs: 2000,
        pausedSince: at(20),
      );
      expect(result.pausedDurationMs, 32000);
      expect(result.pausedSince, isNull);
    });

    test('preparing to running is a no-op', () {
      final result = applyRunStatusPause(
        status: RunStatus.running,
        at: at(10),
        pausedDurationMs: 0,
      );
      expect(result.pausedDurationMs, 0);
      expect(result.pausedSince, isNull);
    });

    test('at earlier than pausedSince adds 0', () {
      final result = applyRunStatusPause(
        status: RunStatus.running,
        at: at(5),
        pausedDurationMs: 1000,
        pausedSince: at(10),
      );
      expect(result.pausedDurationMs, 1000);
      expect(result.pausedSince, isNull);
    });
  });
}
