import 'dart:convert';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_usage_probe.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Usage probe for Claude Code (`claude -p /usage --output-format json` with
/// workspace/MCP/settings isolation flags).
final class ClaudeCodeUsageProbe extends CommandUsageProbe {
  /// Creates a Claude Code usage probe.
  new({
    required super.executableLocator,
    required super.processRunner,
    super.timeout,
  });

  static final _linePattern = RegExp(
    r'^\s*(.+?):\s*(\d+(?:\.\d+)?)%\s*used(?:\s*[·•|-]\s*[^·•|]*?)*?(?:\s*[·•|-]\s*resets\s+(.+?))?\s*$',
  );
  static final _nonAlphanumericRun = RegExp('[^a-z0-9]+');
  static final _edgeDashes = RegExp(r'^-+|-+$');

  @override
  HarnessId get harnessId => HarnessId.claudeCode;

  @override
  String get executableName => 'claude';

  @override
  List<String> get arguments => const [
    '-p',
    '/usage',
    '--output-format',
    'json',
    '--strict-mcp-config',
    '--no-session-persistence',
    '--setting-sources',
    '',
  ];

  @override
  Result<List<UsageLimitGroup>> parse(String stdout) {
    final Object? decoded;
    try {
      decoded = jsonDecode(stdout);
    } on FormatException {
      return const FailureResult(
        HarnessUsageProbeFailure(
          'Claude Code usage probe returned invalid JSON.',
        ),
      );
    }

    if (decoded case {
      'local_command': 'usage',
      'num_turns': 0,
      'result': final String text,
    }) {
      final windows = <UsageLimitWindow>[];
      for (final line in LineSplitter.split(text)) {
        final match = _linePattern.firstMatch(line);
        if (match == null) continue;

        final label = match.group(1)!.trim();
        final durationMinutes = _durationForLabel(label);
        if (durationMinutes == null) continue;

        final percent = double.parse(match.group(2)!);
        final rawReset = match.group(3)?.trim();
        DateTime? resetsAt;
        String? resetText;
        if (rawReset != null && rawReset.isNotEmpty) {
          // shortcut: only ISO-8601 reset text becomes resetsAt; Claude's
          // "3pm (Zone)" stays in resetText. Upgrade when the UI needs real
          // times for Claude.
          final parsed = DateTime.tryParse(rawReset);
          if (parsed != null) {
            resetsAt = parsed.toUtc();
          } else {
            resetText = rawReset;
          }
        }

        windows.add(
          UsageLimitWindow(
            id: _slugify(label),
            durationMinutes: durationMinutes,
            usedFraction: percent / 100,
            resetsAt: resetsAt,
            resetText: resetText,
          ),
        );
      }

      if (windows.isEmpty) {
        return const FailureResult(
          HarnessUsageProbeFailure(
            'Claude Code usage probe returned no usable usage windows.',
          ),
        );
      }

      return Success([UsageLimitGroup(windows: windows)]);
    }

    return const FailureResult(
      HarnessUsageProbeFailure(
        'Claude Code usage probe did not return a local zero-turn usage '
        'payload.',
      ),
    );
  }

  static int? _durationForLabel(String label) {
    if (label.startsWith('Current session')) return 300;
    if (label.startsWith('Current week')) return 10080;
    return null;
  }

  static String _slugify(String label) => label
      .toLowerCase()
      .replaceAll(_nonAlphanumericRun, '-')
      .replaceAll(_edgeDashes, '');
}
