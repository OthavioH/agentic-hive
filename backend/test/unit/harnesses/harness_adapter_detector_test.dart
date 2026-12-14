import 'dart:async';
import 'dart:io';

import 'package:agentic_hive_backend/src/domain/harnesses/executable_locator.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_adapter_detector.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_detector.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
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

    test(
      'fallbackAdapterProbeTimeout is 10 s and tolerates a 4.8 s --version',
      () async {
        expect(fallbackAdapterProbeTimeout, const Duration(seconds: 10));
        expect(defaultHarnessProbeTimeout, const Duration(seconds: 4));

        final runner = _TimeoutAwareProcessRunner(
          probeDuration: const Duration(milliseconds: 4800),
          versionOutput: '0.113.0',
        );
        final locator = _RecordingExecutableLocator({
          'claude-agent-acp': '/usr/bin/claude-agent-acp',
        });

        final defaultResult = await ClaudeAgentAcpDetector(
          executableLocator: locator,
          processRunner: runner,
        ).detect();
        expect(defaultResult.status, HarnessAdapterStatus.outdated);
        expect(defaultResult.version, isNull);

        final fallbackResult = await ClaudeAgentAcpDetector(
          executableLocator: locator,
          processRunner: runner,
          timeout: fallbackAdapterProbeTimeout,
        ).detect();
        expect(fallbackResult.status, HarnessAdapterStatus.acpInUse);
        expect(fallbackResult.version, '0.113.0');
      },
    );

    test('cacheByFingerprint probes once per fingerprint including concurrent '
        'calls and invalidates on file change or removal', () async {
      final tempDir = Directory.systemTemp.createTempSync('hive-adapter-');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final binary = File(p.join(tempDir.path, 'claude-agent-acp'))
        ..writeAsStringSync('v1');

      final runner = _ControllableProcessRunner();
      final paths = {'claude-agent-acp': binary.path};
      final detector = ClaudeAgentAcpDetector(
        executableLocator: _MutableExecutableLocator(paths),
        processRunner: runner,
        timeout: fallbackAdapterProbeTimeout,
        cacheByFingerprint: true,
      );

      // Concurrent calls share a single --version probe.
      final c1 = Completer<ProcessRunResult>();
      final started = Completer<void>();
      runner.nextResults.add(c1.future);
      runner.onRun = () {
        if (!started.isCompleted) started.complete();
      };
      final f1 = detector.detect();
      final f2 = detector.detect();
      await started.future;
      expect(runner.calls, hasLength(1));
      c1.complete(
        const ProcessRunResult(exitCode: 0, stdout: '0.113.0', stderr: ''),
      );
      final r1 = await f1;
      final r2 = await f2;
      expect(r1.status, HarnessAdapterStatus.acpInUse);
      expect(r2.status, HarnessAdapterStatus.acpInUse);

      // Repeated call hits cache without spawning --version.
      final r3 = await detector.detect();
      expect(r3.status, HarnessAdapterStatus.acpInUse);
      expect(runner.calls, hasLength(1));

      // Modifying file size invalidates the fingerprint and re-probes.
      binary.writeAsStringSync('v2-longer');
      runner.nextResults.add(
        Future.value(
          const ProcessRunResult(exitCode: 0, stdout: '0.114.0', stderr: ''),
        ),
      );
      final r4 = await detector.detect();
      expect(r4.version, '0.114.0');
      expect(runner.calls, hasLength(2));

      // Modifying mtime without changing size also invalidates.
      final nextMtime = binary.lastModifiedSync().add(
        const Duration(seconds: 5),
      );
      binary.setLastModifiedSync(nextMtime);
      runner.nextResults.add(
        Future.value(
          const ProcessRunResult(exitCode: 0, stdout: '0.115.0', stderr: ''),
        ),
      );
      final r5 = await detector.detect();
      expect(r5.version, '0.115.0');
      expect(runner.calls, hasLength(3));

      // Removing from PATH returns notInstalled instead of stale cache.
      paths.remove('claude-agent-acp');
      final r6 = await detector.detect();
      expect(r6.status, HarnessAdapterStatus.notInstalled);
      expect(runner.calls, hasLength(3));
    });

    test(
      'cacheByFingerprint does not cache transient timeouts or launch errors',
      () async {
        final tempDir = Directory.systemTemp.createTempSync('hive-adapter-');
        addTearDown(() => tempDir.deleteSync(recursive: true));
        final binary = File(p.join(tempDir.path, 'codex-acp'))
          ..writeAsStringSync('bin');

        final runner = _ControllableProcessRunner()
          ..nextResults.add(
            Future.value(
              const ProcessRunResult(
                exitCode: -1,
                stdout: '',
                stderr: '',
                timedOut: true,
              ),
            ),
          )
          ..nextResults.add(
            Future.value(
              const ProcessRunResult(
                exitCode: 0,
                stdout: 'codex-acp 2.12.1',
                stderr: '',
              ),
            ),
          );
        final detector = CodexAcpDetector(
          executableLocator: _RecordingExecutableLocator({
            'codex-acp': binary.path,
          }),
          processRunner: runner,
          timeout: fallbackAdapterProbeTimeout,
          cacheByFingerprint: true,
        );

        final first = await detector.detect();
        expect(first.status, HarnessAdapterStatus.outdated);
        expect(first.version, isNull);

        final second = await detector.detect();
        expect(second.status, HarnessAdapterStatus.acpInUse);
        expect(second.version, '2.12.1');
        expect(runner.calls, hasLength(2));
      },
    );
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

final class _MutableExecutableLocator implements ExecutableLocator {
  new(this.paths);

  final Map<String, String> paths;

  @override
  Future<String?> locate(String executableName) async => paths[executableName];
}

final class _TimeoutAwareProcessRunner implements ProcessRunner {
  new({required this.probeDuration, required this.versionOutput});

  final Duration probeDuration;
  final String versionOutput;

  @override
  Future<ProcessRunResult> run(
    String executable,
    List<String> arguments, {
    required Duration timeout,
    Map<String, String>? environment,
    String? workingDirectory,
  }) async {
    if (timeout < probeDuration) {
      return const ProcessRunResult(
        exitCode: -1,
        stdout: '',
        stderr: '',
        timedOut: true,
      );
    }
    return ProcessRunResult(exitCode: 0, stdout: versionOutput, stderr: '');
  }
}

final class _ControllableProcessRunner implements ProcessRunner {
  final List<Future<ProcessRunResult>> nextResults = [];
  final List<(String, List<String>)> calls = [];
  void Function()? onRun;

  @override
  Future<ProcessRunResult> run(
    String executable,
    List<String> arguments, {
    required Duration timeout,
    Map<String, String>? environment,
    String? workingDirectory,
  }) {
    calls.add((executable, arguments));
    onRun?.call();
    return nextResults.removeAt(0);
  }
}
