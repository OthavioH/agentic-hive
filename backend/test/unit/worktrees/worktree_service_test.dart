import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/harnesses/io_process_runner.dart';
import 'package:agentic_hive_backend/src/data/workspace/git_client.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/active_run_lookup.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/worktree_reservation.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/worktree_service.dart';
import 'package:agentic_hive_backend/src/logging/log_event.dart';
import 'package:agentic_hive_backend/src/util/canonical_folder.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../../shelf/support.dart';

final class _FakeLookup implements ActiveRunLookup {
  Set<String> folders = {};
  List<({String path, String? branch})> preparing = [];

  @override
  Future<Result<Set<String>>> activeTargetFolders(String workspaceId) async =>
      Success(folders);

  @override
  Future<Result<List<({String path, String? branch})>>> preparingWorktrees(
    String workspaceId,
  ) async => Success(preparing);
}

final class _RecordingRunner implements ProcessRunner {
  final calls = <List<String>>[];

  @override
  Future<ProcessRunResult> run(
    String executable,
    List<String> arguments, {
    required Duration timeout,
  }) async {
    calls.add(arguments);
    return await const IoProcessRunner().run(
      executable,
      arguments,
      timeout: timeout,
    );
  }
}

final class _FailingRemoveRunner implements ProcessRunner {
  new({required this.deleteFolder, this.unregisterRepo});

  final bool deleteFolder;
  final String? unregisterRepo;
  final calls = <List<String>>[];

  @override
  Future<ProcessRunResult> run(
    String executable,
    List<String> arguments, {
    required Duration timeout,
  }) async {
    calls.add(arguments);
    final i = arguments.indexOf('worktree');
    if (i >= 0 && i + 1 < arguments.length && arguments[i + 1] == 'remove') {
      final target = arguments.last;
      if (deleteFolder) {
        await Directory(target).delete(recursive: true);
      }
      if (unregisterRepo != null) {
        final admin = Directory(
          p.join(unregisterRepo!, '.git', 'worktrees', p.basename(target)),
        );
        if (admin.existsSync()) await admin.delete(recursive: true);
        final dotGit = File(p.join(target, '.git'));
        if (dotGit.existsSync()) await dotGit.delete();
      }
      return const ProcessRunResult(
        exitCode: 1,
        stdout: '',
        stderr: 'error: failed to delete: Permission denied',
      );
    }
    return await const IoProcessRunner().run(
      executable,
      arguments,
      timeout: timeout,
    );
  }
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
  late _FakeLookup lookup;
  late WorktreeService service;

  final workspace = Workspace(
    id: 'ws-1',
    name: 'repo',
    rootPath: '',
    isGit: true,
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  setUp(() async {
    root = await Directory.systemTemp.createTemp('hive_wt_service_');
    repo = Directory(p.join(root.path, 'repo'))..createSync();
    await _git(repo.path, ['init', '-b', 'main']);
    File(p.join(repo.path, 'a.txt')).writeAsStringSync('a');
    await _git(repo.path, ['add', '.']);
    await _git(repo.path, ['commit', '-m', 'init']);
    lookup = _FakeLookup();
    service = WorktreeService(
      git: const GitClient(IoProcessRunner()),
      activeRuns: lookup,
      worktreesDir: p.join(root.path, 'worktrees'),
    );
  });

  tearDown(() async {
    try {
      await root.delete(recursive: true);
    } on FileSystemException {
      // Best effort cleanup of temp folders.
    }
  });

  Workspace target() => workspace.copyWith(rootPath: repo.path);

  void breakWorktree(String worktreePath) {
    final dotGit = File(p.join(worktreePath, '.git'));
    if (dotGit.existsSync()) dotGit.deleteSync();
    dotGit.writeAsStringSync('gitdir: ${p.join(root.path, 'nowhere')}\n');
  }

  test(
    'list reports a broken worktree and still lists the healthy ones',
    () async {
      await service.create(target(), const CreateWorktreeRequest(name: 'ok'));
      final bad = (await service.create(
        target(),
        const CreateWorktreeRequest(name: 'bad'),
      )).valueOrNull!;
      breakWorktree(bad.path);

      final result = await service.list(target());

      expect(result.isSuccess, isTrue);
      final items = result.valueOrNull!;
      expect(items, hasLength(3));
      final listedBad = items.firstWhere((w) => w.id == 'bad');
      expect(listedBad.isBroken, isTrue);
      expect(listedBad.hasUncommittedChanges, isTrue);
      expect(items.firstWhere((w) => w.id == 'ok').isBroken, isFalse);
      expect(items.firstWhere((w) => w.isPrimary).isBroken, isFalse);
    },
  );

  test('removal is blocked while a run is active in the worktree', () async {
    final created = (await service.create(
      target(),
      const CreateWorktreeRequest(name: 'busy'),
    )).valueOrNull!;
    lookup.folders = {created.path};

    final result = await service.remove(target(), 'busy');

    expect(result, isA<FailureResult<RemoveWorktreeResponse>>());
    expect(result.failureOrNull, isA<ConflictFailure>());
    expect(Directory(created.path).existsSync(), isTrue);
  });

  test('removal works once the run is no longer active', () async {
    final created = (await service.create(
      target(),
      const CreateWorktreeRequest(name: 'free'),
    )).valueOrNull!;
    lookup.folders = {p.join(repo.path)};

    final result = await service.remove(target(), 'free');

    expect(result.isSuccess, isTrue);
    expect(Directory(created.path).existsSync(), isFalse);
  });

  test('inspectHead returns the HEAD commit and a clean flag', () async {
    final headResult = await Process.run('git', [
      '-C',
      repo.path,
      'rev-parse',
      'HEAD',
    ]);
    final expectedCommit = (headResult.stdout as String).trim();

    final result = await service.inspectHead(repo.path);

    expect(result.isSuccess, isTrue);
    final head = result.valueOrNull!;
    expect(head.commit, expectedCommit);
    expect(head.hasUncommittedChanges, isFalse);
  });

  test('inspectHead reports uncommitted changes', () async {
    await File(p.join(repo.path, 'untracked.txt')).writeAsString('hi');

    final result = await service.inspectHead(repo.path);

    expect(result.isSuccess, isTrue);
    expect(result.valueOrNull!.hasUncommittedChanges, isTrue);
  });

  test('inspectHead fails on a folder without commits', () async {
    final emptyRepo = Directory(p.join(root.path, 'empty-repo'))..createSync();
    await Process.run('git', ['init', emptyRepo.path]);

    final result = await service.inspectHead(emptyRepo.path);

    expect(result, isA<FailureResult<FolderHead>>());
  });

  group('remove', () {
    late LogCapture logs;

    setUp(() {
      logs = LogCapture()..attach();
    });

    tearDown(() => logs.detach());

    WorktreeService serviceWithRunner(_FailingRemoveRunner runner) =>
        WorktreeService(
          git: GitClient(runner),
          activeRuns: lookup,
          worktreesDir: p.join(root.path, 'worktrees'),
        );

    test('succeeds, prunes, deletes merged branch and logs warning when git '
        'remove fails but the folder is gone', () async {
      await service.create(target(), const CreateWorktreeRequest(name: 'gone'));
      final runner = _FailingRemoveRunner(deleteFolder: true);

      final result = await serviceWithRunner(runner).remove(target(), 'gone');

      expect(result.isSuccess, isTrue);
      final body = result.valueOrNull!;
      expect(body.deleted, isTrue);
      expect(body.branchDeleted, isTrue);
      expect(
        runner.calls,
        containsAll([
          ['-C', repo.path, 'worktree', 'prune'],
          ['-C', repo.path, 'branch', '-d', 'gone'],
        ]),
      );
      final warnings = logs.records.where((r) => r.level == Level.WARNING);
      expect(
        warnings.any(
          (r) =>
              r.object is LogEvent &&
              (r.object! as LogEvent).name == 'worktrees.remove_failed' &&
              (r.object! as LogEvent).fields['workspaceId'] == 'ws-1' &&
              (r.object! as LogEvent).fields['worktreeId'] == 'gone' &&
              '${r.error}'.contains('Permission denied'),
        ),
        isTrue,
      );
    });

    test('keeps unmerged branch with notice when git remove fails and folder '
        'is gone', () async {
      final created = (await service.create(
        target(),
        const CreateWorktreeRequest(name: 'wip-gone'),
      )).valueOrNull!;
      File(p.join(created.path, 'b.txt')).writeAsStringSync('b');
      await _git(created.path, ['add', '.']);
      await _git(created.path, ['commit', '-m', 'work']);
      final runner = _FailingRemoveRunner(deleteFolder: true);

      final result = await serviceWithRunner(runner)
          .remove(target(), 'wip-gone');

      expect(result.isSuccess, isTrue);
      final body = result.valueOrNull!;
      expect(body.deleted, isTrue);
      expect(body.branchDeleted, isFalse);
      expect(body.notice, contains('wip-gone'));
    });

    test('returns ConflictFailure without git stderr when git remove fails '
        'and the folder remains', () async {
      final created = (await service.create(
        target(),
        const CreateWorktreeRequest(name: 'locked'),
      )).valueOrNull!;
      final runner = _FailingRemoveRunner(deleteFolder: false);

      final result = await serviceWithRunner(runner).remove(target(), 'locked');

      expect(result.failureOrNull, isA<ConflictFailure>());
      final message = result.failureOrNull!.message;
      expect(message, contains('in use or could not be deleted'));
      expect(message, contains('locked'));
      expect(message, isNot(contains('Permission denied')));
      expect(Directory(created.path).existsSync(), isTrue);
      final warnings = logs.records.where((r) => r.level == Level.WARNING);
      expect(
        warnings.any(
          (r) =>
              r.object is LogEvent &&
              (r.object! as LogEvent).name == 'worktrees.remove_failed' &&
              (r.object! as LogEvent).fields['workspaceId'] == 'ws-1' &&
              (r.object! as LogEvent).fields['worktreeId'] == 'locked' &&
              '${r.error}'.contains('Permission denied'),
        ),
        isTrue,
      );
    });

    test('retries and removes an orphaned folder after git unregisters it on '
        'delete failure', () async {
      final created = (await service.create(
        target(),
        const CreateWorktreeRequest(name: 'orphan'),
      )).valueOrNull!;
      final runner = _FailingRemoveRunner(
        deleteFolder: false,
        unregisterRepo: repo.path,
      );

      final first = await serviceWithRunner(runner).remove(target(), 'orphan');
      expect(first.failureOrNull, isA<ConflictFailure>());
      expect(Directory(created.path).existsSync(), isTrue);

      final withoutForce = await service.remove(target(), 'orphan');
      expect(withoutForce.failureOrNull, isA<ConflictFailure>());
      expect(withoutForce.failureOrNull!.message, contains('uncommitted'));

      final retried = await service.remove(target(), 'orphan', force: true);
      expect(retried.isSuccess, isTrue);
      final body = retried.valueOrNull!;
      expect(body.deleted, isTrue);
      expect(body.branchDeleted, isFalse);
      expect(body.notice, isNotNull);
      expect(Directory(created.path).existsSync(), isFalse);

      final after = await service.remove(target(), 'orphan', force: true);
      expect(after.failureOrNull, isA<NotFoundFailure>());
    });

    test(
      'is idempotent for a registered worktree whose folder is already gone',
      () async {
        final created = (await service.create(
          target(),
          const CreateWorktreeRequest(name: 'stale'),
        )).valueOrNull!;
        await Directory(created.path).delete(recursive: true);

        final first = await service.remove(target(), 'stale');
        expect(first.isSuccess, isTrue);

        final listed = await Process.run('git', [
          '-C',
          repo.path,
          'worktree',
          'list',
          '--porcelain',
        ]);
        expect(listed.stdout as String, isNot(contains('stale')));

        final second = await service.remove(target(), 'stale');
        expect(second.failureOrNull, isA<NotFoundFailure>());
      },
    );

    test('preserves primary, unknown, and dirty guards', () async {
      final primary = await service.remove(target(), primaryWorktreeId);
      expect(primary.failureOrNull, isA<ValidationFailure>());

      final unknown = await service.remove(target(), 'missing');
      expect(unknown.failureOrNull, isA<NotFoundFailure>());

      final created = (await service.create(
        target(),
        const CreateWorktreeRequest(name: 'dirty'),
      )).valueOrNull!;
      File(p.join(created.path, 'dirty.txt')).writeAsStringSync('x');

      final blocked = await service.remove(target(), 'dirty');
      expect(blocked.failureOrNull, isA<ConflictFailure>());
      expect(blocked.failureOrNull!.message, contains('uncommitted'));
      expect(Directory(created.path).existsSync(), isTrue);

      final forced = await service.remove(target(), 'dirty', force: true);
      expect(forced.isSuccess, isTrue);
      expect(Directory(created.path).existsSync(), isFalse);
    });

    test('does not treat case or trailing-dot aliases of a registered worktree '
        'as an orphaned folder', () async {
      final created = (await service.create(
        target(),
        const CreateWorktreeRequest(name: 'foo'),
      )).valueOrNull!;

      final upper = await service.remove(target(), 'FOO', force: true);
      expect(upper.failureOrNull, isA<NotFoundFailure>());

      final dotted = await service.remove(target(), 'foo.', force: true);
      expect(dotted.failureOrNull, isA<NotFoundFailure>());

      expect(Directory(created.path).existsSync(), isTrue);
    });

    test('refuses a broken worktree without force as uncommitted', () async {
      final created = (await service.create(
        target(),
        const CreateWorktreeRequest(name: 'bad-noforce'),
      )).valueOrNull!;
      breakWorktree(created.path);

      final result = await service.remove(target(), 'bad-noforce');

      expect(result.failureOrNull, isA<ConflictFailure>());
      expect(result.failureOrNull!.message, contains('uncommitted'));
      expect(Directory(created.path).existsSync(), isTrue);
    });

    test(
      'force-removes a broken worktree inside the managed folder, prunes and '
      'deletes its branch',
      () async {
        final created = (await service.create(
          target(),
          const CreateWorktreeRequest(name: 'bad'),
        )).valueOrNull!;
        breakWorktree(created.path);
        final runner = _FailingRemoveRunner(deleteFolder: false);

        final result = await serviceWithRunner(runner)
            .remove(target(), 'bad', force: true);

        expect(result.isSuccess, isTrue);
        final body = result.valueOrNull!;
        expect(body.deleted, isTrue);
        expect(body.branchDeleted, isTrue);
        expect(Directory(created.path).existsSync(), isFalse);
        expect(
          runner.calls,
          containsAll([
            ['-C', repo.path, 'worktree', 'prune'],
            ['-C', repo.path, 'branch', '-d', 'bad'],
          ]),
        );
      },
    );

    test(
      'never deletes a broken worktree outside the managed folder',
      () async {
        final outside = p.join(root.path, 'outside', 'ext');
        await _git(repo.path, ['worktree', 'add', '-b', 'outside', outside]);
        breakWorktree(outside);

        final listed = await service.list(target());
        expect(listed.isSuccess, isTrue);
        expect(listed.valueOrNull!.any((w) => w.id == 'ext'), isFalse);

        final removed = await service.remove(target(), 'ext', force: true);
        expect(removed.failureOrNull, isA<NotFoundFailure>());
        expect(Directory(outside).existsSync(), isTrue);
      },
    );

    test(
      'returns in-use conflict when the broken folder cannot be deleted',
      () async {
        final created = (await service.create(
          target(),
          const CreateWorktreeRequest(name: 'bad-locked-win'),
        )).valueOrNull!;
        breakWorktree(created.path);
        final handle = File(p.join(created.path, 'a.txt'))
            .openSync(mode: FileMode.write);
        addTearDown(handle.closeSync);
        final runner = _FailingRemoveRunner(deleteFolder: false);

        final result = await serviceWithRunner(runner)
            .remove(target(), 'bad-locked-win', force: true);

        expect(result.failureOrNull, isA<ConflictFailure>());
        expect(
          result.failureOrNull!.message,
          contains('in use or could not be deleted'),
        );
        expect(Directory(created.path).existsSync(), isTrue);
      },
      testOn: 'windows',
    );

    test(
      'returns in-use conflict when the broken folder cannot be deleted',
      () async {
        final created = (await service.create(
          target(),
          const CreateWorktreeRequest(name: 'bad-locked-posix'),
        )).valueOrNull!;
        final sub = Directory(p.join(created.path, 'sub'))..createSync();
        File(p.join(sub.path, 'file.txt')).writeAsStringSync('x');
        breakWorktree(created.path);
        await Process.run('chmod', ['555', sub.path]);
        addTearDown(() => Process.run('chmod', ['755', sub.path]));
        final runner = _FailingRemoveRunner(deleteFolder: false);

        final result = await serviceWithRunner(runner)
            .remove(target(), 'bad-locked-posix', force: true);

        expect(result.failureOrNull, isA<ConflictFailure>());
        expect(
          result.failureOrNull!.message,
          contains('in use or could not be deleted'),
        );
        expect(Directory(created.path).existsSync(), isTrue);
      },
      testOn: 'posix',
    );
  });

  group('find', () {
    test('returns a created worktree by id', () async {
      final created = (await service.create(
        target(),
        const CreateWorktreeRequest(name: 'wt-1', branch: 'feat/wt-1'),
      )).valueOrNull!;

      final result = await service.find(target(), 'wt-1');

      expect(result.isSuccess, isTrue);
      final found = result.valueOrNull!;
      expect(found.id, 'wt-1');
      expect(
        canonicalFolder(found.path, p.context),
        canonicalFolder(created.path, p.context),
      );
      expect(found.branch, 'feat/wt-1');
      expect(found.isBroken, isFalse);
      expect(found.isPrimary, isFalse);
    });

    test('returns the primary checkout for primaryWorktreeId', () async {
      final result = await service.find(target(), primaryWorktreeId);

      expect(result.isSuccess, isTrue);
      final found = result.valueOrNull!;
      expect(found.id, primaryWorktreeId);
      expect(found.isPrimary, isTrue);
      expect(
        canonicalFolder(found.path, p.context),
        canonicalFolder(repo.path, p.context),
      );
    });

    test(
      'returns null for unknown id, non-git workspace, or deleted folder',
      () async {
        final unknown = await service.find(target(), 'does-not-exist');
        expect(unknown.isSuccess, isTrue);
        expect(unknown.valueOrNull, isNull);

        final nonGit = await service.find(
          target().copyWith(isGit: false),
          'wt-1',
        );
        expect(nonGit.isSuccess, isTrue);
        expect(nonGit.valueOrNull, isNull);

        final created = (await service.create(
          target(),
          const CreateWorktreeRequest(name: 'deleted-wt'),
        )).valueOrNull!;
        Directory(created.path).deleteSync(recursive: true);

        final deleted = await service.find(target(), 'deleted-wt');
        expect(deleted.isSuccess, isTrue);
        expect(deleted.valueOrNull, isNull);
      },
    );

    test('reports a broken worktree as broken and dirty', () async {
      final created = (await service.create(
        target(),
        const CreateWorktreeRequest(name: 'wt-1'),
      )).valueOrNull!;
      breakWorktree(created.path);

      final result = await service.find(target(), 'wt-1');

      expect(result.isSuccess, isTrue);
      final found = result.valueOrNull!;
      expect(found.isBroken, isTrue);
      expect(found.hasUncommittedChanges, isTrue);
    });

    test('does not inspect other worktrees', () async {
      final runner = _RecordingRunner();
      final recordedService = WorktreeService(
        git: GitClient(runner),
        activeRuns: lookup,
        worktreesDir: p.join(root.path, 'worktrees'),
      );
      await recordedService.create(
        target(),
        const CreateWorktreeRequest(name: 'wt-1'),
      );
      final wt2 = (await recordedService.create(
        target(),
        const CreateWorktreeRequest(name: 'wt-2'),
      )).valueOrNull!;
      breakWorktree(wt2.path);
      runner.calls.clear();

      final result = await recordedService.find(target(), 'wt-1');

      expect(result.isSuccess, isTrue);
      final found = result.valueOrNull!;
      expect(found.isBroken, isFalse);
      final listCalls = runner.calls.where(
        (c) => c.contains('worktree') && c.contains('list'),
      );
      final statusCalls = runner.calls.where((c) => c.contains('status'));
      expect(listCalls, hasLength(1));
      expect(statusCalls.length, lessThanOrEqualTo(1));
      expect(
        runner.calls.any((c) => c.any((arg) => arg.contains(wt2.path))),
        isFalse,
      );
    });

    test('skips a stale entry whose folder was deleted and returns the live '
        'worktree with the same id', () async {
      await service.create(
        target().copyWith(id: 'ws-old'),
        const CreateWorktreeRequest(name: 'wt-1', branch: 'old-branch'),
      );
      await service.create(
        target().copyWith(id: 'ws-new'),
        const CreateWorktreeRequest(name: 'wt-1', branch: 'new-branch'),
      );
      final matching = (await service.list(target())).valueOrNull!
          .where((w) => w.id == 'wt-1')
          .toList();
      expect(matching, hasLength(2));
      final stale = matching.first;
      final live = matching.last;
      Directory(stale.path).deleteSync(recursive: true);

      final result = await service.find(target(), 'wt-1');

      expect(result.isSuccess, isTrue);
      final found = result.valueOrNull!;
      expect(found.id, 'wt-1');
      expect(p.equals(found.path, live.path), isTrue);
      expect(found.branch, live.branch);
      expect(found.isBroken, isFalse);
    });

    test('passes through a git worktree list failure', () async {
      final notARepo = Directory(p.join(root.path, 'not-a-repo'))..createSync();

      final result = await service.find(
        target().copyWith(rootPath: notARepo.path),
        'wt-1',
      );

      expect(result, isA<FailureResult<Worktree?>>());
      expect(result.failureOrNull, isA<UnexpectedFailure>());
    });
  });

  group('preparing worktrees', () {
    test(
      'preparing row without a folder is listed, found, and refused on remove',
      () async {
        final missingPath = p.join(
          p.join(root.path, 'worktrees'),
          'ws-1',
          'prep-1',
        );
        lookup.preparing = [(path: missingPath, branch: 'hive/prep-1')];

        final listed = (await service.list(target())).valueOrNull!;
        final matches = listed.where((w) => w.id == 'prep-1').toList();
        expect(matches, hasLength(1));
        expect(matches.single.isPreparing, isTrue);
        expect(matches.single.isBroken, isFalse);
        expect(matches.single.hasUncommittedChanges, isFalse);
        expect(matches.single.isPrimary, isFalse);
        expect(matches.single.branch, 'hive/prep-1');

        final found = (await service.find(target(), 'prep-1')).valueOrNull;
        expect(found, isNotNull);
        expect(found!.isPreparing, isTrue);

        final removed = await service.remove(target(), 'prep-1');
        expect(removed.failureOrNull, isA<ConflictFailure>());
        expect(
          removed.failureOrNull!.message,
          'A run is active in worktree "prep-1".',
        );

        final forced = await service.remove(target(), 'prep-1', force: true);
        expect(forced.failureOrNull, isA<ConflictFailure>());
        expect(
          forced.failureOrNull!.message,
          'A run is active in worktree "prep-1".',
        );
      },
    );

    test(
      'list drops git entry matching a preparing row and never runs git status '
      'on it',
      () async {
        final created = (await service.create(
          target(),
          const CreateWorktreeRequest(name: 'prep-live', branch: 'feat/live'),
        )).valueOrNull!;
        lookup.preparing = [(path: created.path, branch: 'feat/live')];

        final runner = _RecordingRunner();
        final recorded = WorktreeService(
          git: GitClient(runner),
          activeRuns: lookup,
          worktreesDir: p.join(root.path, 'worktrees'),
        );

        final listed = (await recorded.list(target())).valueOrNull!;
        final matches = listed.where((w) => w.id == 'prep-live').toList();
        expect(matches, hasLength(1));
        expect(matches.single.isPreparing, isTrue);
        expect(matches.single.isBroken, isFalse);

        final statusOnPrep = runner.calls.where(
          (c) =>
              c.contains('status') && c.any((arg) => arg.contains('prep-live')),
        );
        expect(statusOnPrep, isEmpty);
      },
    );
  });

  group('removeUnfinished', () {
    Future<String> headSha() async {
      final res = await Process.run('git', [
        '-C',
        repo.path,
        'rev-parse',
        'HEAD',
      ]);
      return (res.stdout as String).trim();
    }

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

    test('deletes folder and branch when createdBranch is true and tip equals '
        'baseCommit', () async {
      final base = await headSha();
      final created = (await service.create(
        target(),
        const CreateWorktreeRequest(name: 'uf-del', branch: 'uf/del'),
      )).valueOrNull!;

      await service.removeUnfinished(
        workspaceRoot: repo.path,
        path: created.path,
        branch: 'uf/del',
        reservation: WorktreeReservation(createdBranch: true, baseCommit: base),
      );

      expect(Directory(created.path).existsSync(), isFalse);
      expect(await branchExists('uf/del'), isFalse);
    });

    test('keeps branch when createdBranch is false', () async {
      final base = await headSha();
      final created = (await service.create(
        target(),
        const CreateWorktreeRequest(name: 'uf-keep', branch: 'uf/keep'),
      )).valueOrNull!;

      await service.removeUnfinished(
        workspaceRoot: repo.path,
        path: created.path,
        branch: 'uf/keep',
        reservation: WorktreeReservation(
          createdBranch: false,
          baseCommit: base,
        ),
      );

      expect(Directory(created.path).existsSync(), isFalse);
      expect(await branchExists('uf/keep'), isTrue);
    });

    test('keeps branch when it has its own commit beyond baseCommit', () async {
      final base = await headSha();
      final created = (await service.create(
        target(),
        const CreateWorktreeRequest(name: 'uf-commit', branch: 'uf/commit'),
      )).valueOrNull!;
      File(p.join(created.path, 'extra.txt')).writeAsStringSync('x');
      await _git(created.path, ['add', '.']);
      await _git(created.path, ['commit', '-m', 'own commit']);

      await service.removeUnfinished(
        workspaceRoot: repo.path,
        path: created.path,
        branch: 'uf/commit',
        reservation: WorktreeReservation(createdBranch: true, baseCommit: base),
      );

      expect(Directory(created.path).existsSync(), isFalse);
      expect(await branchExists('uf/commit'), isTrue);
    });

    test('does not throw when branch is already missing', () async {
      final base = await headSha();
      final missingPath = p.join(
        p.join(root.path, 'worktrees'),
        'ws-1',
        'uf-missing',
      );

      await service.removeUnfinished(
        workspaceRoot: repo.path,
        path: missingPath,
        branch: 'uf/missing',
        reservation: WorktreeReservation(createdBranch: true, baseCommit: base),
      );

      expect(Directory(missingPath).existsSync(), isFalse);
    });

    test('keeps branch when checked out in another worktree', () async {
      final base = await headSha();
      final other = (await service.create(
        target(),
        const CreateWorktreeRequest(name: 'uf-other', branch: 'uf/shared'),
      )).valueOrNull!;
      final ghostPath = p.join(
        p.join(root.path, 'worktrees'),
        'ws-1',
        'uf-ghost',
      );

      await service.removeUnfinished(
        workspaceRoot: repo.path,
        path: ghostPath,
        branch: 'uf/shared',
        reservation: WorktreeReservation(createdBranch: true, baseCommit: base),
      );

      expect(Directory(other.path).existsSync(), isTrue);
      expect(await branchExists('uf/shared'), isTrue);
    });

    test('refuses and leaves untouched any path outside the managed worktrees '
        'folder', () async {
      final base = await headSha();
      final outside = Directory(p.join(root.path, 'outside'))..createSync();
      File(p.join(outside.path, 'keep.txt')).writeAsStringSync('safe');

      await service.removeUnfinished(
        workspaceRoot: repo.path,
        path: outside.path,
        branch: 'main',
        reservation: WorktreeReservation(createdBranch: true, baseCommit: base),
      );

      expect(outside.existsSync(), isTrue);
      expect(File(p.join(outside.path, 'keep.txt')).existsSync(), isTrue);
    });

    test(
      'leaves worktree untouched when registered on a different branch',
      () async {
        final base = await headSha();
        final created = (await service.create(
          target(),
          const CreateWorktreeRequest(name: 'uf-diff', branch: 'uf/actual'),
        )).valueOrNull!;

        await service.removeUnfinished(
          workspaceRoot: repo.path,
          path: created.path,
          branch: 'uf/expected',
          reservation: WorktreeReservation(
            createdBranch: true,
            baseCommit: base,
          ),
        );

        expect(Directory(created.path).existsSync(), isTrue);
        expect(await branchExists('uf/actual'), isTrue);
      },
    );

    test(
      'unlocks and removes a locked initializing worktree and its branch',
      () async {
        final base = await headSha();
        final created = (await service.create(
          target(),
          const CreateWorktreeRequest(name: 'uf-locked', branch: 'uf/locked'),
        )).valueOrNull!;
        final adminDir = Directory(
          p.join(repo.path, '.git', 'worktrees', 'uf-locked'),
        );
        expect(adminDir.existsSync(), isTrue);
        File(p.join(adminDir.path, 'locked'))
            .writeAsStringSync('initializing\n');

        await service.removeUnfinished(
          workspaceRoot: repo.path,
          path: created.path,
          branch: 'uf/locked',
          reservation: WorktreeReservation(
            createdBranch: true,
            baseCommit: base,
          ),
        );

        expect(Directory(created.path).existsSync(), isFalse);
        expect(adminDir.existsSync(), isFalse);
        expect(await branchExists('uf/locked'), isFalse);
      },
    );

    test('removes a half-built managed folder without .git and deletes its '
        'branch', () async {
      final base = await headSha();
      await _git(repo.path, ['branch', 'uf/half', base]);
      final halfPath = p.join(
        p.join(root.path, 'worktrees'),
        'ws-1',
        'uf-half',
      );
      Directory(halfPath).createSync(recursive: true);
      File(p.join(halfPath, 'partial.txt')).writeAsStringSync('partial');

      await service.removeUnfinished(
        workspaceRoot: repo.path,
        path: halfPath,
        branch: 'uf/half',
        reservation: WorktreeReservation(createdBranch: true, baseCommit: base),
      );

      expect(Directory(halfPath).existsSync(), isFalse);
      expect(await branchExists('uf/half'), isFalse);
    });

    test(
      'deletes reserved branch when worktreesDir goes through a link and the '
      'target folder does not exist yet',
      () async {
        final realData = Directory(p.join(root.path, 'real-data'))
          ..createSync();
        final linkData = Link(p.join(root.path, 'link-data'));
        try {
          linkData.createSync(realData.path);
        } on FileSystemException {
          markTestSkipped('Links are not available on this machine.');
          return;
        }
        final linkedWorktreesDir = p.join(linkData.path, 'worktrees');
        Directory(p.join(linkedWorktreesDir, 'ws-1', 'existing-wt'))
            .createSync(recursive: true);

        final linkedService = WorktreeService(
          git: const GitClient(IoProcessRunner()),
          activeRuns: lookup,
          worktreesDir: linkedWorktreesDir,
        );
        final base = await headSha();
        await _git(repo.path, ['branch', 'uf/linked', base]);
        final missingTarget = p.join(linkedWorktreesDir, 'ws-1', 'uf-linked');
        expect(Directory(missingTarget).existsSync(), isFalse);

        await linkedService.removeUnfinished(
          workspaceRoot: repo.path,
          path: missingTarget,
          branch: 'uf/linked',
          reservation: WorktreeReservation(
            createdBranch: true,
            baseCommit: base,
          ),
        );

        expect(await branchExists('uf/linked'), isFalse);
      },
    );
  });
}
