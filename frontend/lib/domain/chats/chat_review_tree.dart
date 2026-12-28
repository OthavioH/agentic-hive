import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;

/// A node in the hierarchical, searchable file tree shown in the review panel.
sealed class ChatReviewTreeNode {
  const new({required this.depth});

  /// Zero-based nesting depth inside the tree.
  final int depth;
}

/// A folder node aggregating changed files beneath [path].
final class ChatReviewTreeFolder extends ChatReviewTreeNode {
  /// Creates a folder node.
  const new({
    required this.path,
    required this.label,
    required this.fileCount,
    required this.expanded,
    required super.depth,
  });

  /// Full POSIX relative directory path (for example `lib/src/domain`).
  final String path;

  /// Compact display label, collapsing single-child directory chains.
  final String label;

  /// Total number of matching changed files beneath this folder.
  final int fileCount;

  /// Whether this folder's children are currently shown.
  final bool expanded;
}

/// A leaf file node in the review tree.
final class ChatReviewTreeFile extends ChatReviewTreeNode {
  /// Creates a file node.
  const new({required this.file, required this.name, required super.depth});

  /// Backing review file entry.
  final ChatReviewFile file;

  /// File basename displayed in the tree row.
  final String name;
}

/// Filters [files] by [query] (matching current or previous path
/// case-insensitively) and returns a flat list of visible tree rows in depth
/// order with single-child directory chains compacted.
///
/// When [query] is non-empty, all matching folders stay expanded so every
/// hit is immediately visible regardless of [collapsedDirs].
List<ChatReviewTreeNode> buildChatReviewTree(
  List<ChatReviewFile> files, {
  String query = '',
  Set<String> collapsedDirs = const <String>{},
}) {
  final needle = query.trim().toLowerCase();
  final filtered = <ChatReviewFile>[
    for (final file in files)
      if (needle.isEmpty ||
          file.path.toLowerCase().contains(needle) ||
          (file.oldPath?.toLowerCase().contains(needle) ?? false))
        file,
  ];
  if (filtered.isEmpty) return const <ChatReviewTreeNode>[];

  final root = _MutableDir(segment: '', fullPath: '');
  for (final file in filtered) {
    final parts = p.posix.split(file.path);
    if (parts.isEmpty) continue;
    var cursor = root;
    for (var i = 0; i < parts.length - 1; i++) {
      final seg = parts[i];
      if (seg.isEmpty || seg == '.') continue;
      final dirPath = cursor.fullPath.isEmpty ? seg : '${cursor.fullPath}/$seg';
      cursor = cursor.subdirs.putIfAbsent(
        seg,
        () => _MutableDir(segment: seg, fullPath: dirPath),
      );
    }
    cursor.files.add(file);
  }

  final expandAll = needle.isNotEmpty;
  final rows = <ChatReviewTreeNode>[];

  void emit(_MutableDir dir, int depth) {
    final sortedDirs = dir.subdirs.values.toList()
      ..sort((a, b) => a.segment.compareTo(b.segment));
    for (final child in sortedDirs) {
      // Compact single-child directory chains (no direct files, one subdir).
      var current = child;
      final segments = <String>[child.segment];
      while (current.files.isEmpty && current.subdirs.length == 1) {
        final next = current.subdirs.values.single;
        segments.add(next.segment);
        current = next;
      }
      final expanded = expandAll || !collapsedDirs.contains(current.fullPath);
      rows.add(
        ChatReviewTreeFolder(
          path: current.fullPath,
          label: segments.join('/'),
          fileCount: current.totalFileCount,
          expanded: expanded,
          depth: depth,
        ),
      );
      if (expanded) {
        emit(current, depth + 1);
      }
    }

    final sortedFiles = List<ChatReviewFile>.of(dir.files)
      ..sort(
        (a, b) => p.posix.basename(a.path).compareTo(p.posix.basename(b.path)),
      );
    for (final file in sortedFiles) {
      rows.add(
        ChatReviewTreeFile(
          file: file,
          name: p.posix.basename(file.path),
          depth: depth,
        ),
      );
    }
  }

  emit(root, 0);
  return rows;
}

/// Counts files in [files] matching [query].
int countFilteredReviewFiles(List<ChatReviewFile> files, String query) {
  final needle = query.trim().toLowerCase();
  if (needle.isEmpty) return files.length;
  var count = 0;
  for (final file in files) {
    if (file.path.toLowerCase().contains(needle) ||
        (file.oldPath?.toLowerCase().contains(needle) ?? false)) {
      count++;
    }
  }
  return count;
}

final class _MutableDir {
  new({required this.segment, required this.fullPath});

  final String segment;
  final String fullPath;
  final Map<String, _MutableDir> subdirs = <String, _MutableDir>{};
  final List<ChatReviewFile> files = <ChatReviewFile>[];

  int get totalFileCount {
    var count = files.length;
    for (final sub in subdirs.values) {
      count += sub.totalFileCount;
    }
    return count;
  }
}
