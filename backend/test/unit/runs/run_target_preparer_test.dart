import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/harnesses/io_process_runner.dart';
import 'package:agentic_hive_backend/src/data/workspace/git_client.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_target_preparer.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/active_run_lookup.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/worktree_service.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../worktrees/recording_workspace_events.dart';

final class _EmptyActiveRuns implements ActiveRunLookup {
  @override
  Future<Result<Set<String>>> activeTargetFolders(String workspaceId) async =>
      const Success({});

  @override
  Future<Result<List<({String path, String? branch})>>> preparingWorktrees(
    String workspaceId,
  ) async => const Success([]);
}

Future<void> _git(String dir, List<String> args) async {
  final result = await Process.run('git', [
    '-c',
    'user.name=Test',
    '-c',
    'user.email=test@example.com',
    ...args,
  ], workingDirectory: dir);
  if (result.exitCode != 0) fail('git ${args.join(' ')}: ${result.stderr}');
}

void main() {
  late Directory root;
  late Directory repo;
  late RecordingWorkspaceEvents events;
  late WorktreeService worktrees;

  final baseWorkspace = Workspace(
    id: 'ws-1',
    name: 'repo',
    rootPath: '',
    isGit: true,
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  Workspace workspace() => baseWorkspace.copyWith(rootPath: repo.path);

  setUp(() async {
    final tempDir = await Directory.systemTemp.createTemp(
      'hive_target_preparer_',
    );
    root = Directory(tempDir.resolveSymbolicLinksSync());
    repo = Directory(p.join(root.path, 'repo'))..createSync();
    await _git(repo.path, ['init', '-b', 'main']);
    File(p.join(repo.path, 'a.txt')).writeAsStringSync('a');
    await _git(repo.path, ['add', '.']);
    await _git(repo.path, ['commit', '-m', 'init']);

    const git = GitClient(IoProcessRunner());
    events = RecordingWorkspaceEvents();
    worktrees = WorktreeService(
      git: git,
      activeRuns: _EmptyActiveRuns(),
      worktreesDir: p.join(root.path, 'worktrees'),
      events: events,
    );
  });

  tearDown(() async {
    try {
      await root.delete(recursive: true);
    } on FileSystemException {
      // Best effort cleanup of temp folders.
    }
  });

  test('forTarget maps each RunTarget variant to its preparer', () {
    expect(
      RunTargetPreparer.forTarget(
        const RunTarget.primary(),
        worktrees: worktrees,
      ),
      isA<PrimaryCheckoutPreparer>(),
    );
    expect(
      RunTargetPreparer.forTarget(
        const RunTarget.worktree(worktreeId: 'wt-1'),
        worktrees: worktrees,
      ),
      isA<ExistingWorktreePreparer>(),
    );
    expect(
      RunTargetPreparer.forTarget(
        const RunTarget.newWorktree(),
        worktrees: worktrees,
      ),
      isA<NewWorktreePreparer>(),
    );
  });

  group('PrimaryCheckoutPreparer', () {
    test('claims workspace root and returns direct mode', () async {
      final claimed = <String>[];
      final result = await const PrimaryCheckoutPreparer().prepare(
        workspace: workspace(),
        runId: 'run-1',
        claim: (folder) async {
          claimed.add(folder);
          return null;
        },
      );

      expect(claimed, [repo.path]);
      final prepared = result.valueOrNull!;
      expect(prepared.targetFolder, repo.path);
      expect(prepared.isolationMode, WorkspaceIsolationMode.direct);
      expect(prepared.worktreePath, isNull);
    });

    test('returns conflict when claim fails', () async {
      const conflict = ConflictFailure('busy');
      final result = await const PrimaryCheckoutPreparer().prepare(
        workspace: workspace(),
        runId: 'run-1',
        claim: (_) async => conflict,
      );

      expect(result.failureOrNull, same(conflict));
    });
  });

  group('ExistingWorktreePreparer', () {
    test('returns UnexpectedFailure when worktree service is null', () async {
      final result =
          await const ExistingWorktreePreparer(
            worktreeId: 'wt-1',
            worktrees: null,
          ).prepare(
            workspace: workspace(),
            runId: 'run-1',
            claim: (_) async => null,
          );

      expect(result.failureOrNull, isA<UnexpectedFailure>());
      expect(
        result.failureOrNull!.message,
        'Worktree service is not configured.',
      );
    });

    test(
      'returns NotFoundFailure for unknown id without calling claim',
      () async {
        var claimCalled = false;
        final result =
            await ExistingWorktreePreparer(
              worktreeId: 'missing',
              worktrees: worktrees,
            ).prepare(
              workspace: workspace(),
              runId: 'run-1',
              claim: (_) async {
                claimCalled = true;
                return null;
              },
            );

        expect(claimCalled, isFalse);
        expect(result.failureOrNull, isA<NotFoundFailure>());
        expect(
          result.failureOrNull!.message,
          'Worktree "missing" was not found.',
        );
      },
    );

    test('primaryWorktreeId claims rootPath and returns direct mode', () async {
      final claimed = <String>[];
      final result =
          await ExistingWorktreePreparer(
            worktreeId: primaryWorktreeId,
            worktrees: worktrees,
          ).prepare(
            workspace: workspace(),
            runId: 'run-1',
            claim: (folder) async {
              claimed.add(folder);
              return null;
            },
          );

      expect(claimed, [repo.path]);
      final prepared = result.valueOrNull!;
      expect(prepared.targetFolder, repo.path);
      expect(prepared.isolationMode, WorkspaceIsolationMode.direct);
      expect(prepared.worktreePath, isNull);
    });

    test(
      'created worktree claims its path and returns worktree mode',
      () async {
        final created = (await worktrees.create(
          workspace(),
          const CreateWorktreeRequest(name: 'wt-1', branch: 'feat/wt-1'),
        )).valueOrNull!;
        final claimed = <String>[];

        final result =
            await ExistingWorktreePreparer(
              worktreeId: created.id,
              worktrees: worktrees,
            ).prepare(
              workspace: workspace(),
              runId: 'run-1',
              claim: (folder) async {
                claimed.add(folder);
                return null;
              },
            );

        expect(claimed, [created.path]);
        final prepared = result.valueOrNull!;
        expect(prepared.targetFolder, created.path);
        expect(prepared.isolationMode, WorkspaceIsolationMode.worktree);
        expect(prepared.worktreePath, created.path);
        expect(prepared.worktreeBranch, 'feat/wt-1');
      },
    );

    test(
      'returns ConflictFailure for broken worktree without calling claim',
      () async {
        final created = (await worktrees.create(
          workspace(),
          const CreateWorktreeRequest(name: 'wt-1'),
        )).valueOrNull!;
        final dotGit = File(p.join(created.path, '.git'));
        if (dotGit.existsSync()) dotGit.deleteSync();
        dotGit.writeAsStringSync('gitdir: ${p.join(root.path, 'nowhere')}\n');
        var claimCalled = false;

        final result =
            await ExistingWorktreePreparer(
              worktreeId: 'wt-1',
              worktrees: worktrees,
            ).prepare(
              workspace: workspace(),
              runId: 'run-1',
              claim: (_) async {
                claimCalled = true;
                return null;
              },
            );

        expect(claimCalled, isFalse);
        expect(result.failureOrNull, isA<ConflictFailure>());
        expect(
          result.failureOrNull!.message,
          'Worktree "wt-1" is broken: git cannot read it. '
          'Remove it and create a new one.',
        );
      },
    );

    test('passes through claim conflict on an existing worktree', () async {
      final created = (await worktrees.create(
        workspace(),
        const CreateWorktreeRequest(name: 'wt-1'),
      )).valueOrNull!;
      const conflict = ConflictFailure('busy');

      final result =
          await ExistingWorktreePreparer(
            worktreeId: created.id,
            worktrees: worktrees,
          ).prepare(
            workspace: workspace(),
            runId: 'run-1',
            claim: (_) async => conflict,
          );

      expect(result.failureOrNull, same(conflict));
    });
  });

  group('NewWorktreePreparer', () {
    Future<bool> branchExists(String name) async {
      final res = await Process.run('git', [
        '-C',
        repo.path,
        'rev-parse',
        '--verify',
        '--quiet',
        'refs/heads/$name',
      ]);
      return res.exitCode == 0;
    }

    test('prepare creates the branch without the folder, then complete creates '
        'the folder', () async {
      final preparer = NewWorktreePreparer(name: '   ', worktrees: worktrees);
      final result = await preparer.prepare(
        workspace: workspace(),
        runId: 'run-42',
        claim: (_) async => null,
      );

      final prepared = result.valueOrNull!;
      expect(prepared.isolationMode, WorkspaceIsolationMode.worktree);
      expect(p.basename(prepared.worktreePath!), 'run-42');
      expect(prepared.worktreeBranch, 'hive/run-42');
      expect(prepared.reservation, isNotNull);
      expect(prepared.reservation!.createdBranch, isTrue);
      expect(prepared.reservation!.baseCommit, isNotEmpty);
      expect(await branchExists('hive/run-42'), isTrue);
      expect(Directory(prepared.worktreePath!).existsSync(), isFalse);

      final completed = await preparer.complete(
        workspace(),
        prepared,
        runId: 'run-42',
      );
      expect(completed.isSuccess, isTrue);
      expect(Directory(prepared.worktreePath!).existsSync(), isTrue);
      expect(events.worktrees, hasLength(1));
      expect(events.worktrees.single.kind, WorktreeChangeKind.created);
      expect(events.worktrees.single.workspaceId, 'ws-1');
      expect(events.worktrees.single.worktreeId, 'run-42');
    });

    test('claim conflict creates neither branch nor folder', () async {
      const conflict = ConflictFailure('busy');
      final preparer = NewWorktreePreparer(
        name: 'wt-conflict',
        worktrees: worktrees,
      );

      final result = await preparer.prepare(
        workspace: workspace(),
        runId: 'run-99',
        claim: (_) async => conflict,
      );

      expect(result.failureOrNull, same(conflict));
      final wtDir = Directory(
        p.join(root.path, 'worktrees', 'ws-1', 'wt-conflict'),
      );
      expect(wtDir.existsSync(), isFalse);
      expect(await branchExists('hive/run-99'), isFalse);
    });

    test('discard removes both the worktree directory and branch', () async {
      final preparer = NewWorktreePreparer(
        name: 'wt-discard',
        worktrees: worktrees,
      );
      final prepared = (await preparer.prepare(
        workspace: workspace(),
        runId: 'run-77',
        claim: (_) async => null,
      )).valueOrNull!;
      final completed = await preparer.complete(
        workspace(),
        prepared,
        runId: 'run-77',
      );
      expect(completed.isSuccess, isTrue);
      expect(Directory(prepared.worktreePath!).existsSync(), isTrue);
      expect(await branchExists('hive/run-77'), isTrue);

      await preparer.discard(workspace(), prepared);

      expect(Directory(prepared.worktreePath!).existsSync(), isFalse);
      expect(await branchExists('hive/run-77'), isFalse);
      expect(
        events.worktrees.map((e) => (e.kind, e.workspaceId, e.worktreeId)),
        [
          (WorktreeChangeKind.created, 'ws-1', 'wt-discard'),
          (WorktreeChangeKind.removed, 'ws-1', 'wt-discard'),
        ],
      );
    });

    test(
      'reserveBranch race returns ConflictFailure and keeps the raced branch',
      () async {
        final racingRunner = _RacingBranchRunner(
          repoPath: repo.path,
          branchToCreate: 'raced-branch',
        );
        final racingWorktrees = WorktreeService(
          git: GitClient(racingRunner),
          activeRuns: _EmptyActiveRuns(),
          worktreesDir: p.join(root.path, 'worktrees'),
        );
        final preparer = NewWorktreePreparer(
          name: 'wt-race',
          branch: 'raced-branch',
          worktrees: racingWorktrees,
        );

        final result = await preparer.prepare(
          workspace: workspace(),
          runId: 'run-race',
          claim: (_) async => null,
        );

        expect(result.failureOrNull, isA<ConflictFailure>());
        expect(await branchExists('raced-branch'), isTrue);
      },
    );
  });
}

final class _RacingBranchRunner implements ProcessRunner {
  new({required this.repoPath, required this.branchToCreate});

  final String repoPath;
  final String branchToCreate;
  bool _raced = false;

  @override
  Future<ProcessRunResult> run(
    String executable,
    List<String> arguments, {
    required Duration timeout,
    String? workingDirectory,
    Map<String, String>? environment,
  }) async {
    final result = await const IoProcessRunner().run(
      executable,
      arguments,
      timeout: timeout,
    );
    if (!_raced &&
        arguments.contains('rev-parse') &&
        arguments.contains('refs/heads/$branchToCreate')) {
      _raced = true;
      await const IoProcessRunner().run('git', [
        '-C',
        repoPath,
        'branch',
        branchToCreate,
        'HEAD',
      ], timeout: timeout);
    }
    return result;
  }
}
