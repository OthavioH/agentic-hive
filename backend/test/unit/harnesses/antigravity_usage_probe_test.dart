import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/antigravity_usage_probe.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/executable_locator.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

const _fixture =
    '{"conversation_id":"","status":"SUCCESS","response":"...", '
    '"duration_seconds":0,"num_turns":0, '
    '"usage":{"input_tokens":0,"output_tokens":0,"thinking_tokens":0, '
    '"cache_read_tokens":0,"total_tokens":0}, '
    '"command":{"name":"usage","data":{"description":"...", '
    '"groups":[{"name":"Gemini Models","description":"...", '
    '"buckets":[{"id":"gemini-weekly","name":"Weekly Limit Remaining", '
    '"description":"...","window":"weekly", '
    '"remaining_fraction":0.3880622088909149, '
    '"reset_time":"2026-12-08T06:40:26Z"}, '
    '{"id":"gemini-5h","name":"Five Hour Limit Remaining", '
    '"description":"...","window":"5h", '
    '"remaining_fraction":0.9899333119392395, '
    '"reset_time":"2026-12-04T07:33:36Z"}]}, '
    '{"name":"Claude and GPT models","description":"...", '
    '"buckets":[{"id":"3p-weekly","name":"Weekly Limit Remaining", '
    '"description":"...","window":"weekly","remaining_fraction":0, '
    '"reset_time":"2026-12-07T00:03:47Z"}, '
    '{"id":"3p-5h","name":"Five Hour Limit Remaining", '
    '"description":"...","window":"5h","disabled":true, '
    '"remaining_fraction":1}]}]}}}';

void main() {
  group('AntigravityUsageProbe', () {
    test(
      'parses real fixture into 2 named groups with 2 windows each',
      () async {
        final probe = AntigravityUsageProbe(
          executableLocator: _FakeExecutableLocator({'agy': '/usr/bin/agy'}),
          processRunner: _FakeProcessRunner(
            const ProcessRunResult(exitCode: 0, stdout: _fixture, stderr: ''),
          ),
        );

        final result = await probe.probe();
        expect(result, isA<Success<List<UsageLimitGroup>>>());
        final groups = (result as Success<List<UsageLimitGroup>>).value;

        expect(groups, hasLength(2));
        expect(groups[0].name, 'Gemini Models');
        expect(groups[0].windows, hasLength(2));
        expect(groups[1].name, 'Claude and GPT models');
        expect(groups[1].windows, hasLength(2));

        final geminiWeekly = groups[0].windows[0];
        expect(geminiWeekly.id, 'gemini-weekly');
        expect(geminiWeekly.usedFraction, closeTo(0.6119, 1e-4));
        expect(geminiWeekly.durationMinutes, 10080);
        expect(geminiWeekly.resetsAt, DateTime.utc(2026, 12, 8, 6, 40, 26));
        expect(geminiWeekly.disabled, isFalse);

        final thirdPartyWeekly = groups[1].windows[0];
        expect(thirdPartyWeekly.id, '3p-weekly');
        expect(thirdPartyWeekly.usedFraction, 1.0);
        expect(thirdPartyWeekly.disabled, isFalse);

        final thirdParty5h = groups[1].windows[1];
        expect(thirdParty5h.id, '3p-5h');
        expect(thirdParty5h.disabled, isTrue);
        expect(thirdParty5h.usedFraction, 0.0);
        expect(thirdParty5h.durationMinutes, 300);
        expect(thirdParty5h.resetsAt, isNull);
        expect(thirdParty5h.resetText, isNull);
      },
    );

    test('fails when an unknown window is encountered and names it', () async {
      final data = jsonDecode(_fixture) as Map<String, Object?>;
      final command = data['command']! as Map<String, Object?>;
      final commandData = command['data']! as Map<String, Object?>;
      final groups = commandData['groups']! as List<Object?>;
      final firstGroup = groups[0]! as Map<String, Object?>;
      final buckets = firstGroup['buckets']! as List<Object?>;
      final firstBucket = buckets[0]! as Map<String, Object?>;
      firstBucket['window'] = '30d';

      final probe = AntigravityUsageProbe(
        executableLocator: _FakeExecutableLocator({'agy': '/usr/bin/agy'}),
        processRunner: _FakeProcessRunner(
          ProcessRunResult(exitCode: 0, stdout: jsonEncode(data), stderr: ''),
        ),
      );

      final result = await probe.probe();
      expect(result, isA<FailureResult<List<UsageLimitGroup>>>());
      final failure = (result as FailureResult<List<UsageLimitGroup>>).failure;
      expect(failure, isA<HarnessUsageProbeFailure>());
      expect(failure.message, contains('30d'));
    });

    test('fails on malformed JSON', () async {
      final probe = AntigravityUsageProbe(
        executableLocator: _FakeExecutableLocator({'agy': '/usr/bin/agy'}),
        processRunner: _FakeProcessRunner(
          const ProcessRunResult(exitCode: 0, stdout: 'not json', stderr: ''),
        ),
      );

      final result = await probe.probe();
      expect(result, isA<FailureResult<List<UsageLimitGroup>>>());
    });

    test('fails on missing remaining_fraction or missing command', () async {
      final missingFraction = jsonDecode(_fixture) as Map<String, Object?>;
      final command = missingFraction['command']! as Map<String, Object?>;
      final commandData = command['data']! as Map<String, Object?>;
      final groups = commandData['groups']! as List<Object?>;
      final firstGroup = groups[0]! as Map<String, Object?>;
      final buckets = firstGroup['buckets']! as List<Object?>;
      (buckets[0]! as Map<String, Object?>).remove('remaining_fraction');

      final probe1 = AntigravityUsageProbe(
        executableLocator: _FakeExecutableLocator({'agy': '/usr/bin/agy'}),
        processRunner: _FakeProcessRunner(
          ProcessRunResult(
            exitCode: 0,
            stdout: jsonEncode(missingFraction),
            stderr: '',
          ),
        ),
      );
      expect(await probe1.probe(), isA<FailureResult<List<UsageLimitGroup>>>());

      final missingCommand = jsonDecode(_fixture) as Map<String, Object?>
        ..remove('command');
      final probe2 = AntigravityUsageProbe(
        executableLocator: _FakeExecutableLocator({'agy': '/usr/bin/agy'}),
        processRunner: _FakeProcessRunner(
          ProcessRunResult(
            exitCode: 0,
            stdout: jsonEncode(missingCommand),
            stderr: '',
          ),
        ),
      );
      expect(await probe2.probe(), isA<FailureResult<List<UsageLimitGroup>>>());
    });

    test('rejects non-local / non-zero-turn output (num_turns, command.name, total_tokens)', () async {
      for (final mutator in <void Function(Map<String, Object?>)>[
        (d) => d['num_turns'] = 1,
        (d) => (d['command']! as Map<String, Object?>)['name'] = 'chat',
        (d) => (d['usage']! as Map<String, Object?>)['total_tokens'] = 5,
      ]) {
        final data = jsonDecode(_fixture) as Map<String, Object?>;
        mutator(data);
        final probe = AntigravityUsageProbe(
          executableLocator: _FakeExecutableLocator({'agy': '/usr/bin/agy'}),
          processRunner: _FakeProcessRunner(
            ProcessRunResult(exitCode: 0, stdout: jsonEncode(data), stderr: ''),
          ),
        );
        expect(
          await probe.probe(),
          isA<FailureResult<List<UsageLimitGroup>>>(),
        );
      }
    });

    test(
      'keeps unparsable reset_time as resetText with null resetsAt',
      () async {
        final data = jsonDecode(_fixture) as Map<String, Object?>;
        final command = data['command']! as Map<String, Object?>;
        final commandData = command['data']! as Map<String, Object?>;
        final groups = commandData['groups']! as List<Object?>;
        final firstGroup = groups[0]! as Map<String, Object?>;
        final buckets = firstGroup['buckets']! as List<Object?>;
        final firstBucket = buckets[0]! as Map<String, Object?>;
        firstBucket['reset_time'] = 'soon';

        final probe = AntigravityUsageProbe(
          executableLocator: _FakeExecutableLocator({'agy': '/usr/bin/agy'}),
          processRunner: _FakeProcessRunner(
            ProcessRunResult(exitCode: 0, stdout: jsonEncode(data), stderr: ''),
          ),
        );

        final result = await probe.probe();
        expect(result, isA<Success<List<UsageLimitGroup>>>());
        final window =
            (result as Success<List<UsageLimitGroup>>).value[0].windows[0];
        expect(window.resetsAt, isNull);
        expect(window.resetText, 'soon');
      },
    );

    test('fails on timeout, non-zero exit, and launch error', () async {
      for (final runResult in const [
        ProcessRunResult(exitCode: -1, stdout: '', stderr: '', timedOut: true),
        ProcessRunResult(exitCode: 1, stdout: _fixture, stderr: 'err'),
        ProcessRunResult(
          exitCode: -1,
          stdout: '',
          stderr: '',
          launchError: 'ENOENT',
        ),
      ]) {
        final probe = AntigravityUsageProbe(
          executableLocator: _FakeExecutableLocator({'agy': '/usr/bin/agy'}),
          processRunner: _FakeProcessRunner(runResult),
        );
        expect(
          await probe.probe(),
          isA<FailureResult<List<UsageLimitGroup>>>(),
        );
      }
    });

    test('passes exact argument list without shell', () async {
      final runner = _FakeProcessRunner(
        const ProcessRunResult(exitCode: 0, stdout: _fixture, stderr: ''),
      );
      final probe = AntigravityUsageProbe(
        executableLocator: _FakeExecutableLocator({'agy': '/usr/bin/agy'}),
        processRunner: runner,
      );

      await probe.probe();

      expect(runner.lastExecutable, '/usr/bin/agy');
      expect(runner.lastArguments, ['usage', '--json']);
      expect(runner.lastWorkingDirectory, Directory.systemTemp.path);
      expect(runner.lastEnvironment, const {
        'AGY_CLI_DISABLE_AUTO_UPDATE': 'true',
      });
    });

    test('uses executableOverride without calling locator', () async {
      final locator = _FakeExecutableLocator({'agy': '/usr/bin/agy'});
      final runner = _FakeProcessRunner(
        const ProcessRunResult(exitCode: 0, stdout: _fixture, stderr: ''),
      );
      final probe = AntigravityUsageProbe(
        executableLocator: locator,
        processRunner: runner,
      );

      await probe.probe(executableOverride: r'C:\custom\agy.exe');

      expect(runner.lastExecutable, r'C:\custom\agy.exe');
      expect(locator.calls, 0);
    });

    test(
      'ignores blank executableOverride and falls back to locator',
      () async {
        final locator = _FakeExecutableLocator({'agy': '/usr/bin/agy'});
        final runner = _FakeProcessRunner(
          const ProcessRunResult(exitCode: 0, stdout: _fixture, stderr: ''),
        );
        final probe = AntigravityUsageProbe(
          executableLocator: locator,
          processRunner: runner,
        );

        await probe.probe(executableOverride: '   ');

        expect(runner.lastExecutable, '/usr/bin/agy');
        expect(locator.calls, 1);
      },
    );

    test('fails without calling runner when executable is not found', () async {
      final runner = _FakeProcessRunner(
        const ProcessRunResult(exitCode: 0, stdout: _fixture, stderr: ''),
      );
      final probe = AntigravityUsageProbe(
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
