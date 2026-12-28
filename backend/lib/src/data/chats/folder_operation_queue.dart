import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Serializes asynchronous operations that touch the same folder while letting
/// operations on different folders run concurrently.
final class FolderOperationQueue {
  /// Creates a [FolderOperationQueue].
  new({p.Context? pathContext}) : _path = pathContext ?? p.context;

  final p.Context _path;
  final Map<String, Future<void>> _tails = <String, Future<void>>{};

  /// Runs [action] exclusively for [folderPath], queued behind any in-flight
  /// operations on the same canonical folder.
  Future<T> run<T>(String folderPath, Future<T> Function() action) {
    final key = _normalizeKey(folderPath);
    final previous = _tails[key] ?? Future<void>.value();
    final completer = Completer<void>();
    final next = previous
        .catchError((Object _) {})
        .then((_) => completer.future);
    _tails[key] = next;

    return previous.catchError((Object _) {}).then((_) async {
      try {
        return await action();
      } finally {
        completer.complete();
        if (identical(_tails[key], next)) {
          unawaited(_tails.remove(key));
        }
      }
    });
  }

  String _normalizeKey(String folderPath) {
    String resolved;
    try {
      final dir = Directory(folderPath);
      resolved = dir.existsSync()
          ? dir.resolveSymbolicLinksSync()
          : _path.normalize(_path.absolute(folderPath));
    } on FileSystemException {
      resolved = _path.normalize(_path.absolute(folderPath));
    }
    return _path.style == p.Style.windows ? resolved.toLowerCase() : resolved;
  }
}
