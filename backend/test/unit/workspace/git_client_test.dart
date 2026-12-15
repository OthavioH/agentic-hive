import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/workspace/git_client.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_execution_context.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:test/test.dart';

final class _UnusedRunner implements ProcessRunner {
  const new();

  @override
  Future<ProcessRunResult> run(
    String executable,
    List<String> arguments, {
    required Duration timeout,
    String? workingDirectory,
    Map<String, String>? environment,
  }) => throw UnimplementedError();
}

final class _FakeTrackedRunner implements NodeProcessRunner {
  new(this.handler);

  final Future<Result<ProcessExecutionResult>> Function(ProcessInvocation)
  handler;
  ProcessInvocation? lastInvocation;

  @override
  Future<Result<ProcessExecutionResult>> run(
    ProcessInvocation invocation, {
    NodeOutputCallback? onOutput,
  }) async {
    lastInvocation = invocation;
    return await handler(invocation);
  }
}

void main() {
  group('GitClient.runTrackedWithoutTimeout', () {
    test(
      'invokes git with timeout null, runId, empty nodeId and workingDirectory',
      () async {
        final tracked = _FakeTrackedRunner(
          (_) async => const Success(ProcessExecutionResult(exitCode: 0)),
        );
        final client = GitClient(const _UnusedRunner(), tracked: tracked);

        final res = await client.runTrackedWithoutTimeout(
          const ['-C', '/repo', 'worktree', 'add', '/wt', 'hive/r1'],
          workingDirectory: '/repo',
          runId: 'run-1',
        );

        expect(res.isSuccess, isTrue);
        final inv = tracked.lastInvocation!;
        expect(inv.executable, 'git');
        expect(inv.arguments, const [
          '-C',
          '/repo',
          'worktree',
          'add',
          '/wt',
          'hive/r1',
        ]);
        expect(inv.workingDirectory, '/repo');
        expect(inv.timeout, isNull);
        expect(inv.runId, 'run-1');
        expect(inv.nodeId, '');
      },
    );

    test('returns trimmed stderr verbatim with no prefix', () async {
      final tracked = _FakeTrackedRunner(
        (_) async => const Success(
          ProcessExecutionResult(
            exitCode: 1,
            stdout: 'ignored stdout',
            stderr: '  fatal: hook failed\n',
          ),
        ),
      );
      final client = GitClient(const _UnusedRunner(), tracked: tracked);

      final res = await client.runTrackedWithoutTimeout(
        const ['worktree', 'add'],
        workingDirectory: '/repo',
        runId: 'run-1',
      );

      expect(res.failureOrNull, isA<UnexpectedFailure>());
      expect(res.failureOrNull!.message, 'fatal: hook failed');
    });

    test('falls back to trimmed stdout when stderr is blank', () async {
      final tracked = _FakeTrackedRunner(
        (_) async => const Success(
          ProcessExecutionResult(
            exitCode: 2,
            stdout: '  stdout detail  \n',
            stderr: '   \n',
          ),
        ),
      );
      final client = GitClient(const _UnusedRunner(), tracked: tracked);

      final res = await client.runTrackedWithoutTimeout(
        const ['worktree', 'add'],
        workingDirectory: '/repo',
        runId: 'run-1',
      );

      expect(res.failureOrNull, isA<UnexpectedFailure>());
      expect(res.failureOrNull!.message, 'stdout detail');
    });

    test(
      'falls back to exit code message when both streams are empty',
      () async {
        final tracked = _FakeTrackedRunner(
          (_) async => const Success(
            ProcessExecutionResult(exitCode: 128, stdout: '  '),
          ),
        );
        final client = GitClient(const _UnusedRunner(), tracked: tracked);

        final res = await client.runTrackedWithoutTimeout(
          const ['worktree', 'add'],
          workingDirectory: '/repo',
          runId: 'run-1',
        );

        expect(res.failureOrNull, isA<UnexpectedFailure>());
        expect(
          res.failureOrNull!.message,
          'git worktree add exited with code 128.',
        );
      },
    );

    test('passes through launch failures from the tracked runner', () async {
      const launchFailure = NodeExecutionFailure('Failed to start "git"');
      final tracked = _FakeTrackedRunner(
        (_) async => const FailureResult(launchFailure),
      );
      final client = GitClient(const _UnusedRunner(), tracked: tracked);

      final res = await client.runTrackedWithoutTimeout(
        const ['worktree', 'add'],
        workingDirectory: '/repo',
        runId: 'run-1',
      );

      expect(res.failureOrNull, same(launchFailure));
    });
  });
}
