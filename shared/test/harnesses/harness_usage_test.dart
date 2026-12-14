import 'dart:convert';

import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

JsonMap _overTheWire(JsonMap json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

void main() {
  group('HarnessUsageReport', () {
    test(
      'round-trips report with named and unnamed groups and all window shapes',
      () {
        final checkedAt = DateTime.utc(2026, 12, 3, 23);
        final resetsAt = DateTime.utc(2026, 12, 8, 6, 40, 26);
        final report = HarnessUsageReport(
          harnesses: [
            HarnessUsage(
              harnessId: HarnessId.antigravity,
              checkedAt: checkedAt,
              groups: [
                UsageLimitGroup(
                  name: 'Gemini Models',
                  windows: [
                    UsageLimitWindow(
                      id: 'gemini-weekly',
                      durationMinutes: 10080,
                      usedFraction: 0.6119,
                      resetsAt: resetsAt,
                    ),
                    const UsageLimitWindow(
                      id: 'gemini-5h',
                      durationMinutes: 300,
                      usedFraction: 0.25,
                      resetText: 'soon',
                    ),
                  ],
                ),
                const UsageLimitGroup(
                  windows: [
                    UsageLimitWindow(
                      id: '3p-5h',
                      durationMinutes: 300,
                      usedFraction: 0,
                      disabled: true,
                    ),
                  ],
                ),
              ],
            ),
          ],
        );

        final wire = _overTheWire(report.toJson());
        final decoded = HarnessUsageReport.fromJson(wire);
        expect(decoded, report);
        expect(decoded.harnesses.single.groups[1].name, isNull);
        expect(
          decoded.harnesses.single.groups[1].windows.single.disabled,
          isTrue,
        );
      },
    );

    test('decodes integer usedFraction as double', () {
      final decoded = UsageLimitWindow.fromJson({
        'id': '3p-5h',
        'durationMinutes': 300,
        'usedFraction': 0,
      });

      expect(decoded.usedFraction, 0.0);
      expect(decoded.usedFraction, isA<double>());
    });

    test('throws FormatException on invalid JSON shape', () {
      expect(
        () => HarnessUsageReport.fromJson({'harnesses': 'not-a-list'}),
        throwsFormatException,
      );
    });

    test(
      'round-trips anyRefreshing, isRefreshing, and isStale over the wire',
      () {
        final report = HarnessUsageReport(
          anyRefreshing: true,
          harnesses: [
            HarnessUsage(
              harnessId: HarnessId.claudeCode,
              checkedAt: DateTime.utc(2026, 12, 8, 12),
              groups: const [],
              isRefreshing: true,
              isStale: true,
            ),
          ],
        );

        final wire = _overTheWire(report.toJson());
        final decoded = HarnessUsageReport.fromJson(wire);
        expect(decoded, report);
        expect(decoded.anyRefreshing, isTrue);
        expect(decoded.harnesses.single.isRefreshing, isTrue);
        expect(decoded.harnesses.single.isStale, isTrue);
      },
    );

    test('defaults anyRefreshing, isRefreshing, and isStale when omitted', () {
      final decoded = HarnessUsageReport.fromJson({
        'harnesses': [
          {
            'harnessId': 'claude_code',
            'checkedAt': '2026-12-08T12:00:00.000Z',
            'groups': <Object?>[],
          },
        ],
      });

      expect(decoded.anyRefreshing, isFalse);
      expect(decoded.harnesses.single.isRefreshing, isFalse);
      expect(decoded.harnesses.single.isStale, isFalse);
    });
  });
}
