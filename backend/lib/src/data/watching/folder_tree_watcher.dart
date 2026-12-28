import 'dart:async';
import 'dart:io';

import 'package:agentic_hive_backend/src/data/workspace/git_client.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:path/path.dart' as p;

/// Watches a folder and everything below it.
abstract interface class FolderTreeWatcher {
  /// Emits each time something that [isRelevant] may have changed under [root].
  Stream<void> watch(
    String root, {
    required bool Function(FileSystemEvent event) isRelevant,
  });
}

/// Creates the [FolderTreeWatcher] for [operatingSystem]
/// (`Platform.operatingSystem`).
FolderTreeWatcher folderTreeWatcherFor(
  String operatingSystem, {
  required ProcessRunner processRunner,
}) => switch (operatingSystem) {
  'windows' || 'macos' => const NativeFolderTreeWatcher(),
  'linux' => PerFolderTreeWatcher(processRunner: processRunner),
  _ => throw UnsupportedError('Unsupported platform: $operatingSystem'),
};

/// The [FolderTreeWatcher] for the current operating system.
FolderTreeWatcher currentFolderTreeWatcher({
  required ProcessRunner processRunner,
}) => folderTreeWatcherFor(
  Platform.operatingSystem,
  processRunner: processRunner,
);

/// Uses the operating system's own recursive watch (Windows and macOS).
final class NativeFolderTreeWatcher implements FolderTreeWatcher {
  /// Creates a native recursive watcher.
  const new();

  @override
  Stream<void> watch(
    String root, {
    required bool Function(FileSystemEvent event) isRelevant,
  }) => Directory(root).watch(recursive: true).where(isRelevant);
}

/// Watches each folder on its own, because `inotify` has no recursive watch and
/// `Directory.watch(recursive: true)` only sees the root on Linux.
///
/// Folders git ignores and nested repositories are not watched. Outside a git
/// repository only the root is watched, enough to notice a `git init`. Emits
/// once after each scan, since files may change before their folder is watched.
final class PerFolderTreeWatcher implements FolderTreeWatcher {
  /// Creates a per-folder watcher.
  const new({
    required this._processRunner,
    this._rescanDelay = const Duration(milliseconds: 250),
  });

  final ProcessRunner _processRunner;
  final Duration _rescanDelay;

  @override
  Stream<void> watch(
    String root, {
    required bool Function(FileSystemEvent event) isRelevant,
  }) {
    late final _PerFolderWatch watch;
    final controller = StreamController<void>(
      onListen: () => unawaited(watch.scan()),
      onCancel: () => watch.close(),
    );
    watch = _PerFolderWatch(
      root: p.normalize(root),
      isRelevant: isRelevant,
      processRunner: _processRunner,
      rescanDelay: _rescanDelay,
      changes: controller,
    );
    return controller.stream;
  }
}

final class _PerFolderWatch {
  new({
    required this.root,
    required this.isRelevant,
    required this.processRunner,
    required this.rescanDelay,
    required this.changes,
  });

  final String root;
  final bool Function(FileSystemEvent event) isRelevant;
  final ProcessRunner processRunner;
  final Duration rescanDelay;
  final StreamController<void> changes;

  final _folders = <String, StreamSubscription<FileSystemEvent>>{};
  Timer? _rescanTimer;
  bool _scanning = false;
  bool _scanAgain = false;
  bool _watchLimitReached = false;
  bool _closed = false;

  /// Brings the watched folders in line with the disk.
  // shortcut: walks the whole tree each time folders appear or move; scan only
  // the new folders if this shows up on very large repositories.
  Future<void> scan() async {
    if (_scanning) {
      _scanAgain = true;
      return;
    }
    _scanning = true;
    // Watched first, so nothing that appears during the scan is missed.
    _attach(root);
    final found = <String>{root};
    final ignored = await _ignoredFolders();
    if (ignored != null && !ignored.contains(root)) {
      final pending = <String>[root];
      while (pending.isNotEmpty && !_closed) {
        final folder = pending.removeLast();
        _attach(folder);
        final children = await _childFolders(folder);
        if (children == null) continue;
        found.add(folder);
        pending.addAll(children.where((child) => !ignored.contains(child)));
      }
    }
    _scanning = false;
    if (_closed) return;
    _folders.keys
        .where((folder) => !found.contains(folder))
        .toList()
        .forEach(_detach);
    changes.add(null);
    if (_scanAgain) {
      _scanAgain = false;
      _scheduleScan();
    }
  }

  /// Folders git ignores below [root], or `null` outside a repository.
  Future<Set<String>?> _ignoredFolders() async {
    final result = await processRunner.run(
      'git',
      <String>[
        '--no-optional-locks',
        '-c',
        'core.fsmonitor=false',
        '-C',
        root,
        'ls-files',
        '--others',
        '--ignored',
        '--exclude-standard',
        '--directory',
        '-z',
      ],
      timeout: GitClient.longTimeout,
      environment: const <String, String>{
        'GIT_TERMINAL_PROMPT': '0',
        'GIT_OPTIONAL_LOCKS': '0',
      },
    );
    if (result.exitCode != 0) return null;
    return <String>{
      for (final path in result.stdout.split('\x00'))
        if (path.endsWith('/')) p.normalize(p.join(root, path)),
    };
  }

  /// Folders directly in [folder], or `null` when it is gone or is a nested
  /// repository.
  Future<List<String>?> _childFolders(String folder) async {
    final children = <String>[];
    try {
      await for (final entry in Directory(folder).list(followLinks: false)) {
        if (p.basename(entry.path) == '.git') {
          if (folder != root) return null;
        } else if (entry is Directory) {
          children.add(entry.path);
        }
      }
    } on FileSystemException {
      return folder == root ? const <String>[] : null;
    }
    return children;
  }

  void _attach(String folder) {
    if (_closed || _watchLimitReached || _folders.containsKey(folder)) return;
    _folders[folder] = Directory(folder).watch().listen(
      _onEvent,
      onError: (Object error, StackTrace stackTrace) {
        // A folder deleted meanwhile is not a failure. Anything else is most
        // likely the inotify watch limit: report it once and stop there.
        if (_closed || _watchLimitReached) return;
        if (!Directory(folder).existsSync()) return;
        _watchLimitReached = true;
        changes.addError(error, stackTrace);
      },
      onDone: () => _folders.remove(folder),
    );
  }

  void _detach(String folder) => unawaited(_folders.remove(folder)?.cancel());

  void _onEvent(FileSystemEvent event) {
    if (_closed) return;
    final destination = event is FileSystemMoveEvent ? event.destination : null;
    if (event is FileSystemDeleteEvent || event is FileSystemMoveEvent) {
      _detachTree(event.path);
    }
    final newFolder =
        event.isDirectory &&
        (event is FileSystemCreateEvent || event is FileSystemMoveEvent);
    if (newFolder ||
        p.basename(event.path) == '.gitignore' ||
        (destination != null && p.basename(destination) == '.gitignore')) {
      _scheduleScan();
    }
    if (isRelevant(event)) changes.add(null);
  }

  /// A moved folder keeps reporting its old path, so it is watched anew.
  void _detachTree(String folder) {
    if (!_folders.containsKey(folder)) return;
    final below = '$folder${p.separator}';
    _folders.keys
        .where((path) => path == folder || path.startsWith(below))
        .toList()
        .forEach(_detach);
  }

  void _scheduleScan() {
    if (_rescanTimer?.isActive ?? false) return;
    _rescanTimer = Timer(rescanDelay, () => unawaited(scan()));
  }

  Future<void> close() async {
    _closed = true;
    _rescanTimer?.cancel();
    final subscriptions = _folders.values.toList();
    _folders.clear();
    for (final subscription in subscriptions) {
      await subscription.cancel();
    }
  }
}
