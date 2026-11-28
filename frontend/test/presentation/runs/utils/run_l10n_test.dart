import 'package:agentic_hive_frontend/presentation/runs/utils/run_l10n.dart';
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
}
