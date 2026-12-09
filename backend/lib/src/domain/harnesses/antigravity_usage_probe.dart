import 'dart:convert';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_usage_probe.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Usage probe for Antigravity (`agy usage --json`).
final class AntigravityUsageProbe extends CommandUsageProbe {
  /// Creates an Antigravity usage probe.
  new({
    required super.executableLocator,
    required super.processRunner,
    super.timeout,
  });

  static const _windowMinutes = <String, int>{'5h': 300, 'weekly': 10080};

  @override
  HarnessId get harnessId => HarnessId.antigravity;

  @override
  String get executableName => 'agy';

  @override
  List<String> get arguments => const ['usage', '--json'];

  @override
  Map<String, String> get environment => const {
    'AGY_CLI_DISABLE_AUTO_UPDATE': 'true',
  };

  @override
  Result<List<UsageLimitGroup>> parse(String stdout) {
    final Object? decoded;
    try {
      decoded = jsonDecode(stdout);
    } on FormatException {
      return const FailureResult(
        HarnessUsageProbeFailure(
          'Antigravity usage probe returned invalid JSON.',
        ),
      );
    }

    if (decoded case {
      'num_turns': 0,
      'usage': {'total_tokens': 0},
      'command': {
        'name': 'usage',
        'data': {'groups': final List<Object?> rawGroups},
      },
    }) {
      final groups = <UsageLimitGroup>[];
      for (final rawGroup in rawGroups) {
        if (rawGroup case {'buckets': final List<Object?> rawBuckets}) {
          final rawName = rawGroup['name'];
          if (rawName is! String?) {
            return const FailureResult(
              HarnessUsageProbeFailure(
                'Antigravity usage probe returned invalid group name.',
              ),
            );
          }

          final windows = <UsageLimitWindow>[];
          for (final rawBucket in rawBuckets) {
            if (rawBucket case {
              'id': final String id,
              'window': final String window,
              'remaining_fraction': final num remainingFraction,
            }) {
              final durationMinutes = _windowMinutes[window];
              if (durationMinutes == null) {
                return FailureResult(
                  HarnessUsageProbeFailure(
                    'Antigravity usage probe returned unknown window '
                    '"$window".',
                  ),
                );
              }

              final rawReset = rawBucket['reset_time'];
              DateTime? resetsAt;
              String? resetText;
              if (rawReset != null) {
                if (rawReset is! String) {
                  return const FailureResult(
                    HarnessUsageProbeFailure(
                      'Antigravity usage probe returned invalid reset_time.',
                    ),
                  );
                }
                final parsed = DateTime.tryParse(rawReset);
                if (parsed != null) {
                  resetsAt = parsed.toUtc();
                } else {
                  resetText = rawReset;
                }
              }

              windows.add(
                UsageLimitWindow(
                  id: id,
                  durationMinutes: durationMinutes,
                  usedFraction: 1 - remainingFraction.toDouble(),
                  resetsAt: resetsAt,
                  resetText: resetText,
                  disabled: rawBucket['disabled'] == true,
                ),
              );
            } else {
              return const FailureResult(
                HarnessUsageProbeFailure(
                  'Antigravity usage probe returned malformed bucket.',
                ),
              );
            }
          }
          groups.add(UsageLimitGroup(name: rawName, windows: windows));
        } else {
          return const FailureResult(
            HarnessUsageProbeFailure(
              'Antigravity usage probe returned malformed group.',
            ),
          );
        }
      }
      return Success(groups);
    }

    return const FailureResult(
      HarnessUsageProbeFailure(
        'Antigravity usage probe did not return a local zero-turn usage '
        'payload.',
      ),
    );
  }
}
