@Timeout(Duration(seconds: 120))
library;

import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/backend.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../http/support/harness.dart';
import 'support/run_polling.dart';
import 'support/slow_hook_repo.dart';

Future<ProcessResult> _git(String dir, List<String> args) =>
    Process.run('git', ['-C', dir, ...args]);

Future<bool> _branchExists(String repoDir, String branch) async {
  final res = await _git(repoDir, [
    'rev-parse',
    '--verify',
    '--quiet',
    'refs/heads/$branch',
  ]);
  return res.exitCode == 0;
}

Future<String> _branchSha(String repoDir, String branch) async {
  final res = await _git(repoDir, ['rev-parse', 'refs/heads/$branch']);
  expect(res.exitCode, 0, reason: 'git rev-parse failed: ${res.stderr}');
  return (res.stdout as String).trim();
}

void main() {
  late String dataDir;
  late Backend backend;
  late SocketHttpClient http;
  late String workflowId;
  final started = <String>[];

  Future<String> registerWorkspace(Directory dir) async {
    final res = await http.post(
      '/api/v1/workspaces',
      body: jsonEncode(CreateWorkspaceRequest(rootPath: dir.path).toJson()),
    );
    expect(res.statusCode, 201);
    return Workspace.fromJson(res.json).id;
  }

  Future<String> createCommandWorkflow() async {
    final res = await http.post(
      '/api/v1/workflows',
      body: jsonEncode(
        const CreateWorkflowRequest(
          name: 'QuickCommand',
          entryNodeId: 'n1',
          nodes: <WorkflowNode>[
            WorkflowNode(
              id: 'n1',
              type: NodeTypeId.command,
              label: 'Git version',
              position: WorkflowPosition(x: 0, y: 0),
              config: <String, Object?>{
                'command': 'git',
                'args': <String>['--version'],
              },
            ),
          ],
        ).toJson(),
      ),
    );
    expect(res.statusCode, 201);
    return WorkflowResponse.fromJson(res.json).workflow.id;
  }

  Future<SocketResponse> postRun(
    String workspaceId,
    RunTarget target, {
    List<RunAttachmentPayload>? attachments,
  }) async {
    final res = await http.post(
      '/api/v1/runs',
      body: jsonEncode(
        StartRunRequest(
          workflowId: workflowId,
          workspaceId: workspaceId,
          target: target,
          attachments: attachments,
        ).toJson(),
      ),
    );
    if (res.statusCode == 201) {
      started.add(res.json['id']! as String);
    }
    return res;
  }

  setUp(() async {
    started.clear();
    dataDir = (await createTempDir()).path;
    backend = await startBackend(dataDir);
    http = SocketHttpClient(backend.socketPath);
    addTearDown(() async {
      for (final id in started) {
        try {
          await waitUntilNotPreparing(http, id);
        } on Object {
          // Best-effort wait during teardown.
        }
        await http.post('/api/v1/runs/$id/cancel');
      }
      http.close();
    });
    workflowId = await createCommandWorkflow();
  });

  test(
    'invalid name, missing base, existing branch, ref conflict, taken folder, '
    'unborn HEAD and detached HEAD fail synchronously with no run or branch',
    () async {
      final repo = await SlowHookRepo.create()
        ..release();
      final wsId = await registerWorkspace(repo.dir);
      final mainSha = await _branchSha(repo.dir.path, 'main');

      // Create existing branch `taken-branch` and `x` (for `x/y` ref conflict).
      await _git(repo.dir.path, ['branch', 'taken-branch', 'main']);
      await _git(repo.dir.path, ['branch', 'x', 'main']);
      final takenSha = await _branchSha(repo.dir.path, 'taken-branch');

      // Pre-create a folder at the managed worktree path.
      final takenDir = Directory(p.join(dataDir, 'worktrees', wsId, 'taken-wt'))
        ..createSync(recursive: true);

      // 1. Invalid name -> 400
      final badName = await postRun(
        wsId,
        const RunTarget.newWorktree(name: '../bad', branch: 'bad-name-br'),
      );
      expect(badName.statusCode, 400);
      expect(await _branchExists(repo.dir.path, 'bad-name-br'), isFalse);

      // 2. Missing base -> 400
      final badBase = await postRun(
        wsId,
        const RunTarget.newWorktree(
          name: 'wt-missing-base',
          branch: 'br-missing-base',
          baseBranch: 'no-such-base',
        ),
      );
      expect(badBase.statusCode, 400);
      expect(await _branchExists(repo.dir.path, 'br-missing-base'), isFalse);

      // 3. Existing branch -> 409, sha unchanged
      final dupBranch = await postRun(
        wsId,
        const RunTarget.newWorktree(
          name: 'wt-dup-branch',
          branch: 'taken-branch',
        ),
      );
      expect(dupBranch.statusCode, 409);
      expect(await _branchSha(repo.dir.path, 'taken-branch'), takenSha);
      expect(
        Directory(p.join(dataDir, 'worktrees', wsId, 'wt-dup-branch'))
            .existsSync(),
        isFalse,
      );

      // 4. Directory/file ref conflict `x/y` while `x` exists -> 409
      final refConflict = await postRun(
        wsId,
        const RunTarget.newWorktree(name: 'wt-ref-conflict', branch: 'x/y'),
      );
      expect(refConflict.statusCode, 409);
      expect(await _branchExists(repo.dir.path, 'x'), isTrue);
      expect(
        Directory(p.join(dataDir, 'worktrees', wsId, 'wt-ref-conflict'))
            .existsSync(),
        isFalse,
      );

      // 5. Taken folder -> 409
      final dupFolder = await postRun(
        wsId,
        const RunTarget.newWorktree(name: 'taken-wt', branch: 'br-taken-wt'),
      );
      expect(dupFolder.statusCode, 409);
      expect(await _branchExists(repo.dir.path, 'br-taken-wt'), isFalse);
      expect(takenDir.existsSync(), isTrue);

      // 6. Detached primary HEAD with no explicit base -> 400
      await _git(repo.dir.path, ['checkout', '--detach', mainSha]);
      final detached = await postRun(
        wsId,
        const RunTarget.newWorktree(name: 'wt-detached', branch: 'br-detached'),
      );
      expect(detached.statusCode, 400);
      expect(await _branchExists(repo.dir.path, 'br-detached'), isFalse);

      // 7. Unborn HEAD -> 400
      final unbornDir = await createTempDir();
      await _git(unbornDir.path, ['init', '-b', 'main']);
      final unbornWsId = await registerWorkspace(unbornDir);
      final unborn = await postRun(
        unbornWsId,
        const RunTarget.newWorktree(name: 'wt-unborn', branch: 'br-unborn'),
      );
      expect(unborn.statusCode, 400);

      // No runs were persisted for any of these failures.
      final runs = await http.get('/api/v1/runs');
      expect(runs.statusCode, 200);
      expect(runs.json['items'], isEmpty);
    },
  );

  test('concurrent starts on same branch or same folder yield one 201 and one '
      '409 with no orphan branch', () async {
    final repo = await SlowHookRepo.create()
      ..release();
    final wsId = await registerWorkspace(repo.dir);

    // Same branch, different folder names.
    final sameBranch = await Future.wait([
      postRun(
        wsId,
        const RunTarget.newWorktree(name: 'sb-a', branch: 'shared-br'),
      ),
      postRun(
        wsId,
        const RunTarget.newWorktree(name: 'sb-b', branch: 'shared-br'),
      ),
    ]);
    expect(sameBranch.map((r) => r.statusCode).toList()..sort(), [201, 409]);

    // Same folder name, different branches: loser must not leave a branch.
    final sameFolder = await Future.wait([
      postRun(
        wsId,
        const RunTarget.newWorktree(name: 'same-wt', branch: 'br-one'),
      ),
      postRun(
        wsId,
        const RunTarget.newWorktree(name: 'same-wt', branch: 'br-two'),
      ),
    ]);
    expect(sameFolder.map((r) => r.statusCode).toList()..sort(), [201, 409]);
    final winner = sameFolder.firstWhere((r) => r.statusCode == 201);
    final winnerBranch = winner.json['worktreeBranch']! as String;
    final loserBranch = winnerBranch == 'br-one' ? 'br-two' : 'br-one';
    expect(await _branchExists(repo.dir.path, loserBranch), isFalse);
  });

  test('failing post-checkout hook fails the run with git stderr and cleans up '
      'worktree, branch and attachments', () async {
    final repo =
        await SlowHookRepo.create(
            hookExitCode: 1,
            beforeExit: const ['echo "hook stderr boom" >&2'],
          )
          ..release();
    final wsId = await registerWorkspace(repo.dir);

    final res = await postRun(
      wsId,
      const RunTarget.newWorktree(name: 'fail-wt', branch: 'fail-br'),
      attachments: [
        RunAttachmentPayload(
          fileName: 'note.png',
          mimeType: 'image/png',
          data: base64Encode(const <int>[
            0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, // PNG header
          ]),
        ),
      ],
    );
    expect(res.statusCode, 201);
    expect(res.json['status'], 'preparing');
    final runId = res.json['id']! as String;
    final wtPath = res.json['worktreePath']! as String;

    final failedRun = await waitUntilRunStatus(http, runId, const {'failed'});
    final err = failedRun['errorMessage']! as String;
    expect(err, contains('hook stderr boom'));
    expect(err, isNot(contains('failed (exit')));
    expect(err, err.trim());

    final eventsRes = await http.get('/api/v1/runs/$runId/events');
    expect(eventsRes.statusCode, 200);
    final types = (eventsRes.json['items']! as List<Object?>)
        .map((e) => (e! as Map<String, Object?>)['type'])
        .toList();
    expect(types, containsAllInOrder(<String>['run.preparing', 'run.failed']));
    expect(types, isNot(contains('run.started')));

    // Cleanup runs after status becomes failed: poll until folder & branch
    // are gone.
    await pollUntil(
      () async =>
          !Directory(wtPath).existsSync() &&
          !(await _branchExists(repo.dir.path, 'fail-br')),
      reason: 'Unfinished worktree and branch were not cleaned up.',
    );
    expect(
      Directory(p.join(dataDir, 'runs', runId, 'attachments')).existsSync(),
      isFalse,
    );
  });

  test('branch with a commit made during a failing hook survives while the '
      'worktree folder is removed', () async {
    final repo =
        await SlowHookRepo.create(
            hookExitCode: 1,
            beforeExit: const ['git commit --allow-empty -m "from hook"'],
          )
          ..release();
    final wsId = await registerWorkspace(repo.dir);

    final res = await postRun(
      wsId,
      const RunTarget.newWorktree(name: 'keep-br-wt', branch: 'keep-br'),
    );
    expect(res.statusCode, 201);
    final runId = res.json['id']! as String;
    final wtPath = res.json['worktreePath']! as String;

    await waitUntilRunStatus(http, runId, const {'failed'});
    await pollUntil(
      () => !Directory(wtPath).existsSync(),
      reason: 'Worktree folder was not removed after failed hook.',
    );
    expect(await _branchExists(repo.dir.path, 'keep-br'), isTrue);
  });

  test(
    'preparing worktree is listed as preparing, blocks removals and competing '
    'starts, and settles normally after release',
    () async {
      final repo = await SlowHookRepo.create();
      addTearDown(repo.release);
      final wsId = await registerWorkspace(repo.dir);

      final res = await postRun(
        wsId,
        const RunTarget.newWorktree(name: 'prep-wt', branch: 'prep-br'),
      );
      expect(res.statusCode, 201);
      final runId = res.json['id']! as String;
      expect(res.json['status'], 'preparing');

      await repo.waitUntilHookEntered();

      // Listed exactly once as preparing, not broken.
      final listRes = await http.get('/api/v1/workspaces/$wsId/worktrees');
      expect(listRes.statusCode, 200);
      final items = WorktreeListResponse.fromJson(listRes.json).items;
      final prepItems = items.where((w) => w.id == 'prep-wt').toList();
      expect(prepItems, hasLength(1));
      expect(prepItems.single.isPreparing, isTrue);
      expect(prepItems.single.isBroken, isFalse);
      expect(prepItems.single.hasUncommittedChanges, isFalse);
      expect(prepItems.single.branch, 'prep-br');

      // Remove worktree (normal and force) -> 409.
      expect(
        (await http.delete('/api/v1/workspaces/$wsId/worktrees/prep-wt'))
            .statusCode,
        409,
      );
      expect(
        (await http.delete(
          '/api/v1/workspaces/$wsId/worktrees/prep-wt?force=true',
        )).statusCode,
        409,
      );

      // Remove workspace -> 409.
      expect((await http.delete('/api/v1/workspaces/$wsId')).statusCode, 409);

      // Start on existing-worktree target -> 409.
      expect(
        (await postRun(
          wsId,
          const RunTarget.worktree(worktreeId: 'prep-wt'),
        )).statusCode,
        409,
      );

      // Second new-worktree start on same folder while blocked -> 409.
      expect(
        (await postRun(
          wsId,
          const RunTarget.newWorktree(name: 'prep-wt', branch: 'other-br'),
        )).statusCode,
        409,
      );

      // Cancel while preparing -> 409 (interim behaviour until #290).
      expect((await http.post('/api/v1/runs/$runId/cancel')).statusCode, 409);

      // Release hook and verify normal completion.
      repo.release();
      await waitUntilRunStatus(http, runId, const {'succeeded'});

      final afterList = await http.get('/api/v1/workspaces/$wsId/worktrees');
      final afterItems = WorktreeListResponse.fromJson(afterList.json).items
          .where((w) => w.id == 'prep-wt')
          .toList();
      expect(afterItems, hasLength(1));
      expect(afterItems.single.isPreparing, isFalse);
      expect(afterItems.single.isBroken, isFalse);

      final eventsRes = await http.get('/api/v1/runs/$runId/events');
      final types = (eventsRes.json['items']! as List<Object?>)
          .map((e) => (e! as Map<String, Object?>)['type'])
          .toList();
      expect(
        types,
        containsAllInOrder(<String>[
          'run.preparing',
          'run.started',
          'run.succeeded',
        ]),
      );
      expect(types.where((t) => t == 'run.started'), hasLength(1));
    },
  );
}
