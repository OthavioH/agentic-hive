import 'dart:convert';

import 'package:agentic_hive_backend/src/domain/nodes/claude_code_node.dart';
import 'package:test/test.dart';

void main() {
  group('ClaudeCodeNode.parseRateLimitEvent', () {
    test('parses five_hour and seven_day windows with UTC resetsAt', () {
      final line = jsonEncode(<String, Object?>{
        'type': 'rate_limit_event',
        'rate_limit_info': <String, Object?>{
          'unifiedWindows': <String, Object?>{
            'five_hour': <String, Object?>{
              'utilization': 0.23,
              'resetsAt': 1765300000,
            },
            'seven_day': <String, Object?>{
              'utilization': 0.42,
              'resetsAt': 1765800000,
            },
          },
        },
      });

      final windows = ClaudeCodeNode.parseRateLimitEvent(line);
      expect(windows, hasLength(2));

      expect(windows[0].id, 'current-session');
      expect(windows[0].durationMinutes, 300);
      expect(windows[0].usedFraction, 0.23);
      expect(
        windows[0].resetsAt,
        DateTime.fromMillisecondsSinceEpoch(1765300000000, isUtc: true),
      );
      expect(windows[0].resetsAt!.isUtc, isTrue);

      expect(windows[1].id, 'current-week-all-models');
      expect(windows[1].durationMinutes, 10080);
      expect(windows[1].usedFraction, 0.42);
      expect(
        windows[1].resetsAt,
        DateTime.fromMillisecondsSinceEpoch(1765800000000, isUtc: true),
      );
      expect(windows[1].resetsAt!.isUtc, isTrue);
    });

    test('parses single five_hour window', () {
      final line = jsonEncode(<String, Object?>{
        'type': 'rate_limit_event',
        'rate_limit_info': <String, Object?>{
          'unifiedWindows': <String, Object?>{
            'five_hour': <String, Object?>{
              'utilization': 0.5,
              'resetsAt': 1765300000.5,
            },
          },
        },
      });

      final windows = ClaudeCodeNode.parseRateLimitEvent(line);
      expect(windows, hasLength(1));
      expect(windows.single.id, 'current-session');
      expect(windows.single.durationMinutes, 300);
      expect(windows.single.usedFraction, 0.5);
      expect(
        windows.single.resetsAt,
        DateTime.fromMillisecondsSinceEpoch(1765300000500, isUtc: true),
      );
    });

    test('keeps window with null resetsAt when missing or non-numeric', () {
      final line = jsonEncode(<String, Object?>{
        'type': 'rate_limit_event',
        'rate_limit_info': <String, Object?>{
          'unifiedWindows': <String, Object?>{
            'five_hour': <String, Object?>{'utilization': 0.1},
            'seven_day': <String, Object?>{
              'utilization': 0.2,
              'resetsAt': 'soon',
            },
          },
        },
      });

      final windows = ClaudeCodeNode.parseRateLimitEvent(line);
      expect(windows, hasLength(2));
      expect(windows[0].resetsAt, isNull);
      expect(windows[1].resetsAt, isNull);
    });

    test('skips windows with missing or non-numeric utilization', () {
      final line = jsonEncode(<String, Object?>{
        'type': 'rate_limit_event',
        'rate_limit_info': <String, Object?>{
          'unifiedWindows': <String, Object?>{
            'five_hour': <String, Object?>{'utilization': 'x'},
            'seven_day': <String, Object?>{'resetsAt': 1765800000},
          },
        },
      });

      expect(ClaudeCodeNode.parseRateLimitEvent(line), isEmpty);
    });

    test('handles out-of-range and non-finite resetsAt and utilization without '
        'throwing', () {
      const outOfRangeResetsAt =
          '{"type":"rate_limit_event","rate_limit_info":{"unifiedWindows":'
          '{"five_hour":{"utilization":0.25,"resetsAt":1e20},'
          '"seven_day":{"utilization":0.5,"resetsAt":1e999}}}}';

      final windows = ClaudeCodeNode.parseRateLimitEvent(outOfRangeResetsAt);
      expect(windows, hasLength(2));
      expect(windows[0].id, 'current-session');
      expect(windows[0].usedFraction, 0.25);
      expect(windows[0].resetsAt, isNull);
      expect(windows[1].id, 'current-week-all-models');
      expect(windows[1].usedFraction, 0.5);
      expect(windows[1].resetsAt, isNull);

      const infiniteUtilization =
          '{"type":"rate_limit_event","rate_limit_info":{"unifiedWindows":'
          '{"five_hour":{"utilization":1e999,"resetsAt":1765300000},'
          '"seven_day":{"utilization":-1e999,"resetsAt":1765800000}}}}';

      expect(ClaudeCodeNode.parseRateLimitEvent(infiniteUtilization), isEmpty);
    });

    test('returns empty for malformed, wrong-shape, or non-matching lines', () {
      final cases = <String>[
        '{"type":"rate_limit_event",',
        '["rate_limit_event"]',
        jsonEncode(<String, Object?>{
          'type': 'rate_limit_event',
          'rate_limit_info': <String, Object?>{'unifiedWindows': 'not-a-map'},
        }),
        jsonEncode(<String, Object?>{
          'type': 'rate_limit_event',
          'rate_limit_info': <String, Object?>{
            'status': 'allowed',
            'rateLimitType': 'five_hour',
          },
        }),
        jsonEncode(<String, Object?>{
          'type': 'assistant',
          'message': <String, Object?>{
            'content': <Object?>[
              <String, Object?>{
                'type': 'text',
                'text': 'saw rate_limit_event in logs',
              },
            ],
          },
        }),
        'plain text rate_limit_event without json',
      ];

      for (final line in cases) {
        expect(
          ClaudeCodeNode.parseRateLimitEvent(line),
          isEmpty,
          reason: 'Expected empty for: $line',
        );
      }
    });
  });
}
