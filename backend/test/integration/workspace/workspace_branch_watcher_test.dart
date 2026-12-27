@Timeout(Duration(seconds: 60))
library;

import 'dart:async';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/workspace/workspace_branch_watcher.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../../unit/worktrees/recording_workspace_events.dart';

Future<void> _git(String dir, List<String> args) async {
  final result = await Process.run('git', [
    '-c',
    'user.name=Test',
    '-c',
    'user.email=test@example.com',
    ...args,
  ], workingDirectory: dir);
  if (result.exitCode != 0) {
    fail('git ${args.join(' ')} failed: ${result.stderr}');
  }
}

Future<Directory> _makeRepo(Directory root, String name) async {
  final repo = Directory(p.join(root.path, name))..createSync(recursive: true);
  await _git(repo.path, ['init', '-b', 'main']);
  File(p.join(repo.path, 'README.md')).writeAsStringSync('hello');
  await _git(repo.path, ['add', '.']);
  await _git(repo.path, ['commit', '-m', 'init']);
  return repo;
}

Future<void> _waitFor(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 10),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out waiting for expected branch change event.');
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

void main() {
  late Directory temp;
  late DateTime now;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('hive_branch_watcher_');
    now = DateTime.utc(2026, 12, 27);
  });

  tearDown(() async {
    if (temp.existsSync()) {
      await temp.delete(recursive: true);
    }
  });

  test(
    'parseGitHeadBranch extracts branch names and returns null otherwise',
    () {
      expect(parseGitHeadBranch('ref: refs/heads/main\n'), 'main');
      expect(parseGitHeadBranch('ref: refs/heads/feat/row\n'), 'feat/row');
      expect(parseGitHeadBranch('0123456789abcdef\n'), isNull);
      expect(parseGitHeadBranch('ref: refs/tags/v1.0.0\n'), isNull);
    },
  );

  test('emits updated events for primary branch switch, detach, return, '
      'and linked worktree switch, without initial duplicates', () async {
    final repo = await _makeRepo(temp, 'repo');
    final plain = Directory(p.join(temp.path, 'plain'))..createSync();
    final worktreesDir = Directory(p.join(temp.path, 'worktrees'))
      ..createSync();
    final wtPath = p.join(worktreesDir.path, 'feat-wt');

    final workspaces = _MemoryWorkspaceRepo([
      Workspace(
        id: 'ws-git',
        name: 'repo',
        rootPath: repo.path,
        isGit: true,
        createdAt: now,
        updatedAt: now,
      ),
      Workspace(
        id: 'ws-plain',
        name: plain.path,
        rootPath: plain.path,
        isGit: false,
        createdAt: now,
        updatedAt: now,
      ),
    ]);
    final events = RecordingWorkspaceEvents();
    final watcher = WorkspaceBranchWatcher(
      workspaces: workspaces,
      events: events,
      debounceDuration: const Duration(milliseconds: 20),
      rescanInterval: const Duration(milliseconds: 150),
    );
    addTearDown(watcher.close);

    await watcher.start();
    // Initial scan must not emit anything.
    expect(events.worktrees, isEmpty);

    // Primary checkout switches branch.
    await _git(repo.path, ['checkout', '-b', 'feat/live']);
    await _waitFor(() => events.worktrees.isNotEmpty);
    expect(events.worktrees.last, (
      kind: WorktreeChangeKind.updated,
      workspaceId: 'ws-git',
      worktreeId: primaryWorktreeId,
      worktree: null,
    ));

    // Primary checkout detaches HEAD.
    final countBeforeDetach = events.worktrees.length;
    await _git(repo.path, ['checkout', '--detach']);
    await _waitFor(() => events.worktrees.length > countBeforeDetach);
    expect(events.worktrees.last, (
      kind: WorktreeChangeKind.updated,
      workspaceId: 'ws-git',
      worktreeId: primaryWorktreeId,
      worktree: null,
    ));

    // Primary checkout returns to main.
    final countBeforeMain = events.worktrees.length;
    await _git(repo.path, ['checkout', 'main']);
    await _waitFor(() => events.worktrees.length > countBeforeMain);
    expect(events.worktrees.last, (
      kind: WorktreeChangeKind.updated,
      workspaceId: 'ws-git',
      worktreeId: primaryWorktreeId,
      worktree: null,
    ));

    // Adding a linked worktree records its initial branch silently.
    final countBeforeWorktreeAdd = events.worktrees.length;
    await _git(repo.path, ['worktree', 'add', '-b', 'wt-branch', wtPath]);
    await watcher.sync();
    expect(events.worktrees.length, countBeforeWorktreeAdd);

    // Switching branches inside the linked worktree emits updated with its id.
    await _git(wtPath, ['checkout', '-b', 'wt-switched']);
    await _waitFor(() => events.worktrees.length > countBeforeWorktreeAdd);
    expect(events.worktrees.last, (
      kind: WorktreeChangeKind.updated,
      workspaceId: 'ws-git',
      worktreeId: 'feat-wt',
      worktree: null,
    ));

    // Unregistering stops watching.
    final countBeforeRemove = events.worktrees.length;
    workspaces.items = const [];
    await watcher.sync();
    await _git(repo.path, ['checkout', 'feat/live']);
    await Future<void>.delayed(const Duration(milliseconds: 250));
    expect(events.worktrees.length, countBeforeRemove);
  });

  test('does not swallow a linked worktree branch switch that races with '
      'worktrees directory event debounce', () async {
    final repo = await _makeRepo(temp, 'repo');
    final worktreesDir = Directory(p.join(temp.path, 'worktrees'))
      ..createSync();
    final wtPath = p.join(worktreesDir.path, 'feat-wt');
    final workspaces = _MemoryWorkspaceRepo([
      Workspace(
        id: 'ws-git',
        name: 'repo',
        rootPath: repo.path,
        isGit: true,
        createdAt: now,
        updatedAt: now,
      ),
    ]);
    final events = RecordingWorkspaceEvents();
    final watcher = WorkspaceBranchWatcher(
      workspaces: workspaces,
      events: events,
      debounceDuration: const Duration(milliseconds: 400),
      rescanInterval: const Duration(seconds: 10),
    );
    addTearDown(watcher.close);

    await watcher.start();
    expect(events.worktrees, isEmpty);

    await _git(repo.path, ['worktree', 'add', '-b', 'wt-branch', wtPath]);
    await watcher.sync();
    expect(events.worktrees, isEmpty);

    await _git(wtPath, ['checkout', '-b', 'wt-switched']);
    await _waitFor(
      () => events.worktrees.isNotEmpty,
      timeout: const Duration(seconds: 5),
    );
    expect(events.worktrees.last, (
      kind: WorktreeChangeKind.updated,
      workspaceId: 'ws-git',
      worktreeId: 'feat-wt',
      worktree: null,
    ));
  });
}

final class _MemoryWorkspaceRepo implements WorkspaceRepository {
  new(this.items);

  List<Workspace> items;

  @override
  Future<Result<List<Workspace>>> list() async => Success(items);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
