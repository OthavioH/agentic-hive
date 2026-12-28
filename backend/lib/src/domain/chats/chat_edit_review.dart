import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;

/// Review data for "This chat": every file diff the harness reported in the
/// chat's tool calls (ADR 0051). It needs no git, so it works in any folder.
///
/// shortcut: each reported edit shows only its changed middle lines, without
/// line numbers and without a line diff between edits, upgrade when users need
/// exact positions.
ChatReviewSummary chatEditSummary(
  Iterable<ChatBlock> blocks, {
  required String rootDir,
  p.Context? pathContext,
}) {
  final files = [
    for (final file in _collect(
      blocks,
      rootDir,
      pathContext ?? p.context,
    ).values)
      file.toFile(),
  ]..sort((a, b) => a.path.compareTo(b.path));
  return ChatReviewSummary(
    gitAvailable: false,
    isGitRepo: false,
    hasCommits: false,
    folderMissing: false,
    source: ChatReviewSource.thisChat,
    files: files,
    totalAddedLines: files.fold(0, (sum, f) => sum + f.addedLines),
    totalRemovedLines: files.fold(0, (sum, f) => sum + f.removedLines),
    totalFileCount: files.length,
  );
}

/// The reported diff of [path] in [blocks], or `null` when the chat never
/// reported a change to it.
ChatReviewFileDiff? chatEditFileDiff(
  Iterable<ChatBlock> blocks,
  String path, {
  required String rootDir,
  p.Context? pathContext,
}) {
  final file = _collect(blocks, rootDir, pathContext ?? p.context)[path];
  if (file == null) return null;
  final entry = file.toFile();
  return ChatReviewFileDiff(
    path: path,
    status: entry.status,
    isBinary: false,
    unifiedDiff: file.diff.toString(),
    addedLines: entry.addedLines,
    removedLines: entry.removedLines,
  );
}

Map<String, _ReportedFile> _collect(
  Iterable<ChatBlock> blocks,
  String rootDir,
  p.Context pathContext,
) {
  final calls = blocks.whereType<ChatBlockToolCall>().toList()
    ..sort((a, b) => a.sequence.compareTo(b.sequence));
  final files = <String, _ReportedFile>{};
  for (final call in calls) {
    for (final diff in call.diffs) {
      final key = _relativeToRoot(diff.path, rootDir, pathContext);
      files.putIfAbsent(key, () => _ReportedFile(key)).add(diff);
    }
  }
  return files;
}

/// [path] relative to [rootDir] with forward slashes when it is inside it;
/// otherwise [path] unchanged. Stored `/C:/x` URI paths are normalized first.
String _relativeToRoot(String path, String rootDir, p.Context pathContext) {
  final normalized = normalizeAcpPath(path);
  if (rootDir.isEmpty || !pathContext.isAbsolute(normalized)) return normalized;
  final rel = pathContext.relative(normalized, from: rootDir);
  if (rel == '.' ||
      pathContext.isAbsolute(rel) ||
      rel == '..' ||
      rel.startsWith('..${pathContext.separator}')) {
    return normalized;
  }
  return rel.replaceAll(r'\', '/');
}

/// Accumulates the edits reported for one file, in the order they happened.
final class _ReportedFile {
  new(this.path);

  final String path;
  final StringBuffer diff = StringBuffer();
  bool _created = false;
  bool _started = false;
  int _added = 0;
  int _removed = 0;

  void add(ChatFileDiff edit) {
    if (!_started) {
      _started = true;
      _created = edit.oldText == null;
    }
    final oldLines = _lines(edit.oldText ?? '');
    final newLines = _lines(edit.newText);
    var start = 0;
    while (start < oldLines.length &&
        start < newLines.length &&
        oldLines[start] == newLines[start]) {
      start++;
    }
    var oldEnd = oldLines.length;
    var newEnd = newLines.length;
    while (oldEnd > start &&
        newEnd > start &&
        oldLines[oldEnd - 1] == newLines[newEnd - 1]) {
      oldEnd--;
      newEnd--;
    }
    for (final line in oldLines.sublist(start, oldEnd)) {
      diff.writeln('-$line');
      _removed++;
    }
    for (final line in newLines.sublist(start, newEnd)) {
      diff.writeln('+$line');
      _added++;
    }
  }

  ChatReviewFile toFile() => ChatReviewFile(
    path: path,
    status: _created
        ? ChatReviewFileStatus.added
        : ChatReviewFileStatus.modified,
    addedLines: _added,
    removedLines: _removed,
  );

  static List<String> _lines(String text) {
    if (text.isEmpty) return const <String>[];
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    if (text.endsWith('\n')) lines.removeLast();
    return lines;
  }
}
