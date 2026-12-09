import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/claude_code_usage_probe.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/executable_locator.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

const _resultText =
    'Current session: 12% used · resets 3pm (America/Sao_Paulo)\n'
    'Current week (all models): 47% used · resets Dec 9, 10am '
    '(America/Sao_Paulo)';

String _payload({
  Object? result = _resultText,
  Object? numTurns = 0,
  Object? localCommand = 'usage',
  bool includeResult = true,
  bool includeLocalCommand = true,
}) {
  final map = <String, Object?>{
    'type': 'result',
    'subtype': 'success',
    'is_error': false,
    'num_turns': numTurns,
    if (includeLocalCommand) 'local_command': localCommand,
    if (includeResult) 'result': result,
    'total_cost_usd': 0,
  };
  return jsonEncode(map);
}

void main() {
  group('ClaudeCodeUsageProbe', () {
    test(
      'parses real-shape fixture into 1 unnamed group with 2 windows',
      () async {
        final probe = ClaudeCodeUsageProbe(
          executableLocator: _FakeExecutableLocator({
            'claude': '/usr/bin/claude',
          }),
          processRunner: _FakeProcessRunner(
            ProcessRunResult(exitCode: 0, stdout: _payload(), stderr: ''),
          ),
        );

        final result = await probe.probe();
        expect(result, isA<Success<List<UsageLimitGroup>>>());
        final groups = (result as Success<List<UsageLimitGroup>>).value;

        expect(groups, hasLength(1));
        expect(groups[0].name, isNull);
        expect(groups[0].windows, hasLength(2));

        final session = groups[0].windows[0];
        expect(session.id, 'current-session');
        expect(session.durationMinutes, 300);
        expect(session.usedFraction, closeTo(0.12, 1e-6));
        expect(session.resetsAt, isNull);
        expect(session.resetText, '3pm (America/Sao_Paulo)');
        expect(session.disabled, isFalse);

        final week = groups[0].windows[1];
        expect(week.id, 'current-week-all-models');
        expect(week.durationMinutes, 10080);
        expect(week.usedFraction, closeTo(0.47, 1e-6));
        expect(week.resetsAt, isNull);
        expect(week.resetText, 'Dec 9, 10am (America/Sao_Paulo)');
        expect(week.disabled, isFalse);
      },
    );

    test('parses ISO-8601 reset timestamp into UTC resetsAt', () async {
      final probe = ClaudeCodeUsageProbe(
        executableLocator: _FakeExecutableLocator({
          'claude': '/usr/bin/claude',
        }),
        processRunner: _FakeProcessRunner(
          ProcessRunResult(
            exitCode: 0,
            stdout: _payload(
              result:
                  'Current session: 25.5% used · resets 2026-12-08T06:40:26Z',
            ),
            stderr: '',
          ),
        ),
      );

      final result = await probe.probe();
      expect(result, isA<Success<List<UsageLimitGroup>>>());
      final window =
          (result as Success<List<UsageLimitGroup>>).value[0].windows[0];
      expect(window.usedFraction, closeTo(0.255, 1e-6));
      expect(window.resetsAt, DateTime.utc(2026, 12, 8, 6, 40, 26));
      expect(window.resetText, isNull);
    });

    test('handles lines without reset, ignores unknown/blank lines, and parses '
        'per-model weekly lines', () async {
      const text =
          'Usage summary:\n'
          '\n'
          'Current session: 10% used\n'
          'Something else: 5% used\n'
          'Current week (all models): 20% used - resets tomorrow\n'
          'Current week (Opus): 3% used | resets Friday\n';
      final probe = ClaudeCodeUsageProbe(
        executableLocator: _FakeExecutableLocator({
          'claude': '/usr/bin/claude',
        }),
        processRunner: _FakeProcessRunner(
          ProcessRunResult(
            exitCode: 0,
            stdout: _payload(result: text),
            stderr: '',
          ),
        ),
      );

      final result = await probe.probe();
      expect(result, isA<Success<List<UsageLimitGroup>>>());
      final windows =
          (result as Success<List<UsageLimitGroup>>).value[0].windows;

      expect(windows, hasLength(3));

      expect(windows[0].id, 'current-session');
      expect(windows[0].durationMinutes, 300);
      expect(windows[0].usedFraction, closeTo(0.10, 1e-6));
      expect(windows[0].resetsAt, isNull);
      expect(windows[0].resetText, isNull);

      expect(windows[1].id, 'current-week-all-models');
      expect(windows[1].durationMinutes, 10080);
      expect(windows[1].resetText, 'tomorrow');

      expect(windows[2].id, 'current-week-opus');
      expect(windows[2].durationMinutes, 10080);
      expect(windows[2].usedFraction, closeTo(0.03, 1e-6));
      expect(windows[2].resetText, 'Friday');
    });

    test(
      'parses lines with middle progress segments and optional resets',
      () async {
        const text =
            'Current session: 23% used · 2h 59m of 5h · resets Dec 8, 10:40pm '
            '(America/Sao_Paulo)\n'
            'Current week (all models): 42% used · day 3 of 7 · resets Dec 12, '
            '11pm (America/Sao_Paulo)\n'
            'Current week (Opus): 5% used · day 3 of 7 · resets Dec 12, 11pm '
            '(America/Sao_Paulo)\n'
            'Current session: 19% used · 2h 59m of 5h\n';
        final probe = ClaudeCodeUsageProbe(
          executableLocator: _FakeExecutableLocator({
            'claude': '/usr/bin/claude',
          }),
          processRunner: _FakeProcessRunner(
            ProcessRunResult(
              exitCode: 0,
              stdout: _payload(result: text),
              stderr: '',
            ),
          ),
        );

        final result = await probe.probe();
        expect(result, isA<Success<List<UsageLimitGroup>>>());
        final windows =
            (result as Success<List<UsageLimitGroup>>).value[0].windows;

        expect(windows, hasLength(4));

        expect(windows[0].id, 'current-session');
        expect(windows[0].usedFraction, closeTo(0.23, 1e-6));
        expect(windows[0].resetText, 'Dec 8, 10:40pm (America/Sao_Paulo)');

        expect(windows[1].id, 'current-week-all-models');
        expect(windows[1].usedFraction, closeTo(0.42, 1e-6));
        expect(windows[1].resetText, 'Dec 12, 11pm (America/Sao_Paulo)');

        expect(windows[2].id, 'current-week-opus');
        expect(windows[2].usedFraction, closeTo(0.05, 1e-6));
        expect(windows[2].resetText, 'Dec 12, 11pm (America/Sao_Paulo)');

        expect(windows[3].id, 'current-session');
        expect(windows[3].usedFraction, closeTo(0.19, 1e-6));
        expect(windows[3].resetsAt, isNull);
        expect(windows[3].resetText, isNull);
      },
    );

    test('rejects model-turn output (num_turns != 0, missing or wrong '
        'local_command)', () async {
      for (final stdout in [
        _payload(numTurns: 1),
        _payload(includeLocalCommand: false),
        _payload(localCommand: 'cost'),
      ]) {
        final probe = ClaudeCodeUsageProbe(
          executableLocator: _FakeExecutableLocator({
            'claude': '/usr/bin/claude',
          }),
          processRunner: _FakeProcessRunner(
            ProcessRunResult(exitCode: 0, stdout: stdout, stderr: ''),
          ),
        );
        final result = await probe.probe();
        expect(result, isA<FailureResult<List<UsageLimitGroup>>>());
        expect(
          (result as FailureResult<List<UsageLimitGroup>>).failure,
          isA<HarnessUsageProbeFailure>(),
        );
      }
    });

    test('fails on malformed JSON', () async {
      final probe = ClaudeCodeUsageProbe(
        executableLocator: _FakeExecutableLocator({
          'claude': '/usr/bin/claude',
        }),
        processRunner: _FakeProcessRunner(
          const ProcessRunResult(exitCode: 0, stdout: 'not json', stderr: ''),
        ),
      );

      final result = await probe.probe();
      expect(result, isA<FailureResult<List<UsageLimitGroup>>>());
      expect(
        (result as FailureResult<List<UsageLimitGroup>>).failure,
        isA<HarnessUsageProbeFailure>(),
      );
    });

    test('fails on missing/non-string result or when no usable percentage line '
        'is found', () async {
      for (final stdout in [
        _payload(includeResult: false),
        _payload(result: 123),
        _payload(result: 'Current session: resets 3pm'),
      ]) {
        final probe = ClaudeCodeUsageProbe(
          executableLocator: _FakeExecutableLocator({
            'claude': '/usr/bin/claude',
          }),
          processRunner: _FakeProcessRunner(
            ProcessRunResult(exitCode: 0, stdout: stdout, stderr: ''),
          ),
        );
        final result = await probe.probe();
        expect(result, isA<FailureResult<List<UsageLimitGroup>>>());
        expect(
          (result as FailureResult<List<UsageLimitGroup>>).failure,
          isA<HarnessUsageProbeFailure>(),
        );
      }
    });

    test('fails on timeout, non-zero exit, and launch error', () async {
      for (final runResult in const [
        ProcessRunResult(exitCode: -1, stdout: '', stderr: '', timedOut: true),
        ProcessRunResult(exitCode: 1, stdout: '', stderr: 'err'),
        ProcessRunResult(
          exitCode: -1,
          stdout: '',
          stderr: '',
          launchError: 'ENOENT',
        ),
      ]) {
        final probe = ClaudeCodeUsageProbe(
          executableLocator: _FakeExecutableLocator({
            'claude': '/usr/bin/claude',
          }),
          processRunner: _FakeProcessRunner(runResult),
        );
        final result = await probe.probe();
        expect(result, isA<FailureResult<List<UsageLimitGroup>>>());
        expect(
          (result as FailureResult<List<UsageLimitGroup>>).failure,
          isA<HarnessUsageProbeFailure>(),
        );
      }
    });

    test('passes exact argument list without shell', () async {
      final runner = _FakeProcessRunner(
        ProcessRunResult(exitCode: 0, stdout: _payload(), stderr: ''),
      );
      final probe = ClaudeCodeUsageProbe(
        executableLocator: _FakeExecutableLocator({
          'claude': '/usr/bin/claude',
        }),
        processRunner: runner,
      );

      await probe.probe();

      expect(runner.lastExecutable, '/usr/bin/claude');
      expect(runner.lastArguments, [
        '-p',
        '/usage',
        '--output-format',
        'json',
        '--strict-mcp-config',
        '--no-session-persistence',
        '--setting-sources',
        '',
      ]);
      expect(runner.lastArguments, isNot(contains('--bare')));
      expect(runner.lastWorkingDirectory, Directory.systemTemp.path);
    });

    test('uses executableOverride without calling locator', () async {
      final locator = _FakeExecutableLocator({'claude': '/usr/bin/claude'});
      final runner = _FakeProcessRunner(
        ProcessRunResult(exitCode: 0, stdout: _payload(), stderr: ''),
      );
      final probe = ClaudeCodeUsageProbe(
        executableLocator: locator,
        processRunner: runner,
      );

      await probe.probe(executableOverride: r'C:\custom\claude.exe');

      expect(runner.lastExecutable, r'C:\custom\claude.exe');
      expect(locator.calls, 0);
    });

    test(
      'ignores blank executableOverride and falls back to locator',
      () async {
        final locator = _FakeExecutableLocator({'claude': '/usr/bin/claude'});
        final runner = _FakeProcessRunner(
          ProcessRunResult(exitCode: 0, stdout: _payload(), stderr: ''),
        );
        final probe = ClaudeCodeUsageProbe(
          executableLocator: locator,
          processRunner: runner,
        );

        await probe.probe(executableOverride: '   ');

        expect(runner.lastExecutable, '/usr/bin/claude');
        expect(locator.calls, 1);
      },
    );

    test(
      'prefers executableOverride over executablePath without calling locator',
      () async {
        final locator = _FakeExecutableLocator({'claude': '/usr/bin/claude'});
        final runner = _FakeProcessRunner(
          ProcessRunResult(exitCode: 0, stdout: _payload(), stderr: ''),
        );
        final probe = ClaudeCodeUsageProbe(
          executableLocator: locator,
          processRunner: runner,
        );

        await probe.probe(
          executableOverride: r'C:\override\claude.exe',
          executablePath: '/cached/claude',
        );

        expect(runner.lastExecutable, r'C:\override\claude.exe');
        expect(locator.calls, 0);
      },
    );

    test(
      'uses executablePath when executableOverride is absent without calling '
      'locator',
      () async {
        final locator = _FakeExecutableLocator({'claude': '/usr/bin/claude'});
        final runner = _FakeProcessRunner(
          ProcessRunResult(exitCode: 0, stdout: _payload(), stderr: ''),
        );
        final probe = ClaudeCodeUsageProbe(
          executableLocator: locator,
          processRunner: runner,
        );

        await probe.probe(executablePath: ' /cached/claude ');

        expect(runner.lastExecutable, '/cached/claude');
        expect(locator.calls, 0);
      },
    );

    test('ignores blank executablePath and falls back to locator', () async {
      final locator = _FakeExecutableLocator({'claude': '/usr/bin/claude'});
      final runner = _FakeProcessRunner(
        ProcessRunResult(exitCode: 0, stdout: _payload(), stderr: ''),
      );
      final probe = ClaudeCodeUsageProbe(
        executableLocator: locator,
        processRunner: runner,
      );

      await probe.probe(executablePath: '  ');

      expect(runner.lastExecutable, '/usr/bin/claude');
      expect(locator.calls, 1);
    });

    test('fails without calling runner when executable is not found', () async {
      final runner = _FakeProcessRunner(
        ProcessRunResult(exitCode: 0, stdout: _payload(), stderr: ''),
      );
      final probe = ClaudeCodeUsageProbe(
        executableLocator: _FakeExecutableLocator({}),
        processRunner: runner,
      );

      final result = await probe.probe();
      expect(result, isA<FailureResult<List<UsageLimitGroup>>>());
      expect(runner.calls, 0);
    });
  });
}

final class _FakeExecutableLocator implements ExecutableLocator {
  new(this.paths);

  final Map<String, String> paths;
  int calls = 0;

  @override
  Future<String?> locate(String executableName) async {
    calls++;
    return paths[executableName];
  }
}

final class _FakeProcessRunner implements ProcessRunner {
  new(this.result);

  final ProcessRunResult result;
  int calls = 0;
  String? lastExecutable;
  List<String>? lastArguments;
  String? lastWorkingDirectory;
  Map<String, String>? lastEnvironment;

  @override
  Future<ProcessRunResult> run(
    String executable,
    List<String> arguments, {
    required Duration timeout,
    String? workingDirectory,
    Map<String, String>? environment,
  }) async {
    calls++;
    lastExecutable = executable;
    lastArguments = arguments;
    lastWorkingDirectory = workingDirectory;
    lastEnvironment = environment;
    return result;
  }
}
