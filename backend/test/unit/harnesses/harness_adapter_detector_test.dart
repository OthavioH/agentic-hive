import 'package:agentic_hive_backend/src/domain/harnesses/executable_locator.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_adapter_detector.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

void main() {
  group('CliHarnessAdapterDetector', () {
    test('reports notInstalled and never probes when not on PATH', () async {
      final runner = _RecordingProcessRunner(
        const ProcessRunResult(exitCode: 0, stdout: '0.113.0', stderr: ''),
      );
      final detector = ClaudeAgentAcpDetector(
        executableLocator: _RecordingExecutableLocator({}),
        processRunner: runner,
      );

      final result = await detector.detect();

      expect(result.status, HarnessAdapterStatus.notInstalled);
      expect(result.executablePath, isNull);
      expect(runner.calls, isEmpty);
    });

    test(
      'claude-agent-acp below 0.113.0 is outdated; at or above is acpInUse',
      () async {
        Future<HarnessAdapterDetection> probe(String version) =>
            ClaudeAgentAcpDetector(
              executableLocator: _RecordingExecutableLocator({
                'claude-agent-acp': '/usr/bin/claude-agent-acp',
              }),
              processRunner: _RecordingProcessRunner(
                ProcessRunResult(exitCode: 0, stdout: version, stderr: ''),
              ),
            ).detect();

        final old = await probe('0.112.9');
        expect(old.status, HarnessAdapterStatus.outdated);
        expect(old.version, '0.112.9');

        final exact = await probe('0.113.0');
        expect(exact.status, HarnessAdapterStatus.acpInUse);
        expect(exact.executablePath, '/usr/bin/claude-agent-acp');
        expect(exact.version, '0.113.0');

        expect((await probe('0.114.2')).status, HarnessAdapterStatus.acpInUse);
      },
    );

    test('codex-acp below 2.12.1 is outdated; 2.12.1 is acpInUse', () async {
      Future<HarnessAdapterDetection> probe(String version) => CodexAcpDetector(
        executableLocator: _RecordingExecutableLocator({
          'codex-acp': '/usr/bin/codex-acp',
        }),
        processRunner: _RecordingProcessRunner(
          ProcessRunResult(
            exitCode: 0,
            stdout: 'codex-acp $version\n',
            stderr: '',
          ),
        ),
      ).detect();

      expect((await probe('2.12.0')).status, HarnessAdapterStatus.outdated);
      expect((await probe('2.12.1')).status, HarnessAdapterStatus.acpInUse);
    });

    test('agy below 1.5.0 is outdated; 1.5.0 is acpInUse', () async {
      Future<HarnessAdapterDetection> probe(String version) =>
          AntigravityAcpDetector(
            executableLocator: _RecordingExecutableLocator({
              'agy': '/usr/bin/agy',
            }),
            processRunner: _RecordingProcessRunner(
              ProcessRunResult(exitCode: 0, stdout: version, stderr: ''),
            ),
          ).detect();

      expect((await probe('1.4.9')).status, HarnessAdapterStatus.outdated);
      expect((await probe('1.5.0')).status, HarnessAdapterStatus.acpInUse);
    });

    test(
      'an unparsable, timed-out or launch-failed probe is outdated',
      () async {
        ClaudeAgentAcpDetector detectorWith(ProcessRunResult result) =>
            ClaudeAgentAcpDetector(
              executableLocator: _RecordingExecutableLocator({
                'claude-agent-acp': '/usr/bin/claude-agent-acp',
              }),
              processRunner: _RecordingProcessRunner(result),
            );

        final unparsable = await detectorWith(
          const ProcessRunResult(exitCode: 0, stdout: 'usage: ...', stderr: ''),
        ).detect();
        expect(unparsable.status, HarnessAdapterStatus.outdated);
        expect(unparsable.version, isNull);

        final timedOut = await detectorWith(
          const ProcessRunResult(
            exitCode: -1,
            stdout: '',
            stderr: '',
            timedOut: true,
          ),
        ).detect();
        expect(timedOut.status, HarnessAdapterStatus.outdated);
        expect(timedOut.executablePath, '/usr/bin/claude-agent-acp');

        final launchFailed = await detectorWith(
          const ProcessRunResult(
            exitCode: -1,
            stdout: '',
            stderr: '',
            launchError: 'boom',
          ),
        ).detect();
        expect(launchFailed.status, HarnessAdapterStatus.outdated);
      },
    );

    test('a crashed adapter is outdated and reports no version', () async {
      final detector = ClaudeAgentAcpDetector(
        executableLocator: _RecordingExecutableLocator({
          'claude-agent-acp': '/usr/bin/claude-agent-acp',
        }),
        processRunner: _RecordingProcessRunner(
          const ProcessRunResult(
            exitCode: 1,
            stdout: '',
            stderr: "Error: Cannot find module 'x'\n\nNode.js v24.12.0",
          ),
        ),
      );

      final result = await detector.detect();

      expect(result.status, HarnessAdapterStatus.outdated);
      expect(result.version, isNull);
    });

    test('probes a Windows .cmd shim with --version exactly once', () async {
      const shim = r'C:\Users\dev\AppData\Roaming\npm\claude-agent-acp.cmd';
      final runner = _RecordingProcessRunner(
        const ProcessRunResult(exitCode: 0, stdout: '0.113.0', stderr: ''),
      );
      final locator = _RecordingExecutableLocator({'claude-agent-acp': shim});

      final result = await ClaudeAgentAcpDetector(
        executableLocator: locator,
        processRunner: runner,
      ).detect();

      expect(runner.calls, [
        (shim, const ['--version']),
      ]);
      expect(result.executablePath, shim);
      expect(locator.requested, ['claude-agent-acp']);
    });
  });
}

final class _RecordingExecutableLocator implements ExecutableLocator {
  new(this.paths);

  final Map<String, String> paths;
  final List<String> requested = [];

  @override
  Future<String?> locate(String executableName) async {
    requested.add(executableName);
    return paths[executableName];
  }
}

final class _RecordingProcessRunner implements ProcessRunner {
  new(this.result);

  final ProcessRunResult result;
  final List<(String, List<String>)> calls = [];

  @override
  Future<ProcessRunResult> run(
    String executable,
    List<String> arguments, {
    required Duration timeout,
    String? workingDirectory,
    Map<String, String>? environment,
  }) async {
    calls.add((executable, arguments));
    return result;
  }
}
