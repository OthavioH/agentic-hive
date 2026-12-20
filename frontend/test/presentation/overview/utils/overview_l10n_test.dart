import 'package:agentic_hive_frontend/presentation/overview/utils/overview_l10n.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('OverviewL10n.formatElapsed', () {
    final t0 = DateTime.utc(2026, 11, 20, 12);
    DateTime at(int seconds) => t0.add(Duration(seconds: seconds));

    test('formats running elapsed excluding pausedDurationMs', () {
      expect(
        OverviewL10n.formatElapsed(t0, at(75), pausedDurationMs: 15000),
        '1m 0s',
      );
    });

    test('freezes elapsed when pausedSince is set regardless of now', () {
      expect(
        OverviewL10n.formatElapsed(
          t0,
          at(50),
          pausedDurationMs: 5000,
          pausedSince: at(25),
        ),
        '20s',
      );
      expect(
        OverviewL10n.formatElapsed(
          t0,
          at(120),
          pausedDurationMs: 5000,
          pausedSince: at(25),
        ),
        '20s',
      );
    });

    test('clamps negative active duration to 0s', () {
      expect(
        OverviewL10n.formatElapsed(t0, at(10), pausedDurationMs: 30000),
        '0s',
      );
    });
  });
}
