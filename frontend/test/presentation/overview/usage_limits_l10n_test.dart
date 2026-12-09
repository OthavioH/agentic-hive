import 'package:agentic_hive_frontend/l10n/generated/app_localizations_en.dart';
import 'package:agentic_hive_frontend/presentation/overview/utils/usage_limits_l10n.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final l10n = AppLocalizationsEn();
  final now = DateTime.utc(2026, 12, 4, 12);

  group('UsageLimitsL10n.windowLabel', () {
    test('formats 10080 minutes as Weekly', () {
      expect(UsageLimitsL10n.windowLabel(l10n, 10080), 'Weekly');
    });

    test('formats multiples of 1440 as days', () {
      expect(UsageLimitsL10n.windowLabel(l10n, 43200), '30-day');
      expect(UsageLimitsL10n.windowLabel(l10n, 2880), '2-day');
    });

    test('formats multiples of 60 below 1440 as hours', () {
      expect(UsageLimitsL10n.windowLabel(l10n, 300), '5-hour');
      expect(UsageLimitsL10n.windowLabel(l10n, 120), '2-hour');
    });

    test('falls back to minutes for other durations', () {
      expect(UsageLimitsL10n.windowLabel(l10n, 90), '90-minute');
    });
  });

  group('UsageLimitsL10n.percentUsed', () {
    test('rounds and clamps to [0, 100]', () {
      expect(UsageLimitsL10n.percentUsed(0.62), 62);
      expect(UsageLimitsL10n.percentUsed(0.745), 75);
      expect(UsageLimitsL10n.percentUsed(1.3), 100);
      expect(UsageLimitsL10n.percentUsed(-0.1), 0);
      expect(UsageLimitsL10n.percentUsed(double.nan), 0);
    });
  });

  group('UsageLimitsL10n.toneFor', () {
    test('maps thresholds to null, warning, and danger', () {
      expect(UsageLimitsL10n.toneFor(0.69), isNull);
      expect(UsageLimitsL10n.toneFor(0.70), HiveFeedbackTone.warning);
      expect(UsageLimitsL10n.toneFor(0.89), HiveFeedbackTone.warning);
      expect(UsageLimitsL10n.toneFor(0.90), HiveFeedbackTone.danger);
      expect(UsageLimitsL10n.toneFor(1), HiveFeedbackTone.danger);
    });
  });

  group('UsageLimitsL10n.resetRelative', () {
    test('formats future and past reset timestamps', () {
      expect(
        UsageLimitsL10n.resetRelative(
          l10n,
          DateTime.utc(2026, 12, 4, 12, 0, 30),
          now,
        ),
        'resets soon',
      );
      expect(
        UsageLimitsL10n.resetRelative(
          l10n,
          DateTime.utc(2026, 12, 4, 11, 55),
          now,
        ),
        'resets soon',
      );
      expect(
        UsageLimitsL10n.resetRelative(
          l10n,
          DateTime.utc(2026, 12, 4, 12, 45),
          now,
        ),
        'resets in 45 min',
      );
      expect(
        UsageLimitsL10n.resetRelative(
          l10n,
          DateTime.utc(2026, 12, 4, 14, 10),
          now,
        ),
        'resets in 2 h',
      );
      expect(
        UsageLimitsL10n.resetRelative(l10n, DateTime.utc(2026, 12, 7, 12), now),
        'resets in 3 d',
      );
    });
  });

  group('UsageLimitsL10n.updatedRelative', () {
    test(
      'formats relative age with negative skew, seconds, minutes, hours',
      () {
        expect(
          UsageLimitsL10n.updatedRelative(l10n, now, now),
          'Updated just now',
        );
        expect(
          UsageLimitsL10n.updatedRelative(
            l10n,
            DateTime.utc(2026, 12, 4, 12, 0, 30),
            now,
          ),
          'Updated just now',
        );
        expect(
          UsageLimitsL10n.updatedRelative(
            l10n,
            DateTime.utc(2026, 12, 4, 11, 59, 1),
            now,
          ),
          'Updated just now',
        );
        expect(
          UsageLimitsL10n.updatedRelative(
            l10n,
            DateTime.utc(2026, 12, 4, 11, 59),
            now,
          ),
          'Updated 1m ago',
        );
        expect(
          UsageLimitsL10n.updatedRelative(
            l10n,
            DateTime.utc(2026, 12, 4, 11, 1),
            now,
          ),
          'Updated 59m ago',
        );
        expect(
          UsageLimitsL10n.updatedRelative(
            l10n,
            DateTime.utc(2026, 12, 4, 11),
            now,
          ),
          'Updated 1h ago',
        );
        expect(
          UsageLimitsL10n.updatedRelative(
            l10n,
            DateTime.utc(2026, 12, 4, 9, 55),
            now,
          ),
          'Updated 2h ago',
        );
      },
    );
  });

  group('UsageLimitsL10n.updatedAbsolute', () {
    test('formats local timestamp with month, day, and time', () {
      final localSample = DateTime(2026, 12, 9, 8, 40);
      final formatted = UsageLimitsL10n.updatedAbsolute(localSample);
      expect(formatted, contains('Dec 9'));
      expect(formatted, contains('8:40'));
      expect(formatted, contains('AM'));
    });
  });
}
