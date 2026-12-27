import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// How an edited file changed overall.
enum HiveDiffFileStatus {
  /// Existing file with content changes.
  modified,

  /// Newly created file.
  created,

  /// Deleted file.
  deleted,
}

/// Kind of a single line inside a [HiveDiffHunk].
enum HiveDiffLineKind {
  /// Unchanged context line present in both old and new versions.
  context,

  /// Line added in the new version.
  added,

  /// Line removed from the old version.
  removed,
}

/// A half-open character range `[start, end)` within a diff line's text.
@immutable
class HiveDiffRange {
  /// Creates a character range.
  const new(this.start, this.end)
    : assert(start >= 0, 'start must not be negative'),
      assert(end >= start, 'end must be >= start');

  /// Inclusive start offset.
  final int start;

  /// Exclusive end offset.
  final int end;

  @override
  bool operator ==(Object other) =>
      other is HiveDiffRange && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);
}

/// One line inside a [HiveDiffHunk].
@immutable
class HiveDiffLine {
  /// Creates a diff line.
  const new({
    required this.kind,
    required this.text,
    this.oldLineNumber,
    this.newLineNumber,
    this.highlights = const <HiveDiffRange>[],
  });

  /// Whether this line was unchanged, added, or removed.
  final HiveDiffLineKind kind;

  /// Line text without a leading `+`, `-`, or space marker.
  final String text;

  /// 1-based line number in the old text, or null for added/headerless lines.
  final int? oldLineNumber;

  /// 1-based line number in the new text, or null for removed/headerless lines.
  final int? newLineNumber;

  /// Word-level character ranges that changed relative to a paired line.
  final List<HiveDiffRange> highlights;
}

/// A contiguous block of unchanged context and changes.
@immutable
class HiveDiffHunk {
  /// Creates a hunk.
  const new({
    required this.lines,
    this.oldStart,
    this.oldCount = 0,
    this.newStart,
    this.newCount = 0,
    this.header = '',
  });

  /// 1-based start line in the old text, or null when unknown.
  final int? oldStart;

  /// Number of old lines covered by this hunk.
  final int oldCount;

  /// 1-based start line in the new text, or null when unknown.
  final int? newStart;

  /// Number of new lines covered by this hunk.
  final int newCount;

  /// Optional section heading following `@@ ... @@`.
  final String header;

  /// Lines of this hunk in display order.
  final List<HiveDiffLine> lines;

  /// Formatted unified hunk header (empty when line starts are unknown).
  String get formattedHeader {
    final oldStart = this.oldStart;
    final newStart = this.newStart;
    if (oldStart == null || newStart == null) return header;
    final suffix = header.isEmpty ? '' : ' $header';
    return '@@ -$oldStart,$oldCount +$newStart,$newCount @@$suffix';
  }
}

/// An old/new text edit pair for [HiveDiffDocument.fromEdits].
typedef HiveDiffEdit = ({String? oldText, String newText});

/// Parsed or computed structured diff, reusable across inline transcript diffs
/// and the review panel.
@immutable
class HiveDiffDocument {
  /// Creates a diff document.
  const new({
    required this.hunks,
    required this.addedCount,
    required this.removedCount,
    this.truncated = false,
    this.totalLineCount = 0,
  });

  /// Computes a structured diff between [oldText] (null for a created file)
  /// and [newText] with [contextLines] unchanged lines around each change.
  factory fromTexts({
    required String? oldText,
    required String newText,
    int contextLines = defaultContextLines,
    int maxLines = defaultMaxLines,
  }) {
    final newLines = _splitLines(newText);
    if (oldText == null) {
      if (newLines.isEmpty) {
        return const HiveDiffDocument(
          hunks: <HiveDiffHunk>[],
          addedCount: 0,
          removedCount: 0,
        );
      }
      final lines = <HiveDiffLine>[
        for (var i = 0; i < newLines.length; i++)
          HiveDiffLine(
            kind: HiveDiffLineKind.added,
            newLineNumber: i + 1,
            text: newLines[i],
          ),
      ];
      return _truncate(
        <HiveDiffHunk>[
          HiveDiffHunk(
            oldStart: 0,
            newStart: 1,
            newCount: newLines.length,
            lines: lines,
          ),
        ],
        addedCount: newLines.length,
        removedCount: 0,
        maxLines: maxLines,
      );
    }

    final oldLines = _splitLines(oldText);
    if (newLines.isEmpty && oldLines.isNotEmpty) {
      final lines = <HiveDiffLine>[
        for (var i = 0; i < oldLines.length; i++)
          HiveDiffLine(
            kind: HiveDiffLineKind.removed,
            oldLineNumber: i + 1,
            text: oldLines[i],
          ),
      ];
      return _truncate(
        <HiveDiffHunk>[
          HiveDiffHunk(
            oldStart: 1,
            oldCount: oldLines.length,
            newStart: 0,
            lines: lines,
          ),
        ],
        addedCount: 0,
        removedCount: oldLines.length,
        maxLines: maxLines,
      );
    }

    final ops = _diffLines(oldLines, newLines);
    var added = 0;
    var removed = 0;
    for (final op in ops) {
      if (op.kind == HiveDiffLineKind.added) added++;
      if (op.kind == HiveDiffLineKind.removed) removed++;
    }
    if (added == 0 && removed == 0) {
      return const HiveDiffDocument(
        hunks: <HiveDiffHunk>[],
        addedCount: 0,
        removedCount: 0,
      );
    }

    final hunks = _buildHunks(ops, contextLines: contextLines);
    return _truncate(
      hunks,
      addedCount: added,
      removedCount: removed,
      maxLines: maxLines,
    );
  }

  /// Combines multiple [edits] to the same file in order.
  ///
  /// Consecutive chained edits (where the next edit starts from the previous
  /// edit's output, ignoring a single trailing newline difference) collapse
  /// into one diff; disjoint snippet edits become sequential hunks.
  factory fromEdits(
    List<HiveDiffEdit> edits, {
    int contextLines = defaultContextLines,
    int maxLines = defaultMaxLines,
  }) {
    if (edits.isEmpty) {
      return const HiveDiffDocument(
        hunks: <HiveDiffHunk>[],
        addedCount: 0,
        removedCount: 0,
      );
    }
    final collapsed = <HiveDiffEdit>[edits.first];
    for (var i = 1; i < edits.length; i++) {
      final prev = collapsed.last;
      final next = edits[i];
      if (next.oldText != null && _sameContent(prev.newText, next.oldText!)) {
        collapsed[collapsed.length - 1] = (
          oldText: prev.oldText,
          newText: next.newText,
        );
      } else {
        collapsed.add(next);
      }
    }
    if (collapsed.length == 1) {
      return HiveDiffDocument.fromTexts(
        oldText: collapsed.single.oldText,
        newText: collapsed.single.newText,
        contextLines: contextLines,
        maxLines: maxLines,
      );
    }
    final allHunks = <HiveDiffHunk>[];
    var added = 0;
    var removed = 0;
    for (final edit in collapsed) {
      final part = HiveDiffDocument.fromTexts(
        oldText: edit.oldText,
        newText: edit.newText,
        contextLines: contextLines,
        maxLines: maxLines,
      );
      allHunks.addAll(part.hunks);
      added += part.addedCount;
      removed += part.removedCount;
    }
    return _truncate(
      allHunks,
      addedCount: added,
      removedCount: removed,
      maxLines: maxLines,
    );
  }

  /// Parses a standard git unified diff string into hunks with line numbers
  /// and word-level highlights.
  ///
  /// Headerless `+` / `-` / ` ` snippets are also accepted with null line
  /// numbers.
  factory fromUnifiedDiff(
    String unifiedDiff, {
    int maxLines = defaultMaxLines,
  }) {
    final rawLines = _splitLines(unifiedDiff);
    if (rawLines.isEmpty) {
      return const HiveDiffDocument(
        hunks: <HiveDiffHunk>[],
        addedCount: 0,
        removedCount: 0,
      );
    }

    final hunks = <HiveDiffHunk>[];
    var added = 0;
    var removed = 0;
    var currentLines = <HiveDiffLine>[];
    int? hunkOldStart;
    var hunkOldCount = 0;
    int? hunkNewStart;
    var hunkNewCount = 0;
    var hunkHeader = '';
    var oldLine = 0;
    var newLine = 0;
    var hasHeader = false;
    var inHunk = false;

    void flushHunk() {
      if (currentLines.isEmpty) return;
      hunks.add(
        HiveDiffHunk(
          oldStart: hasHeader ? hunkOldStart : null,
          oldCount: hasHeader ? hunkOldCount : 0,
          newStart: hasHeader ? hunkNewStart : null,
          newCount: hasHeader ? hunkNewCount : 0,
          header: hunkHeader,
          lines: _applyWordHighlights(currentLines),
        ),
      );
      currentLines = <HiveDiffLine>[];
    }

    for (final raw in rawLines) {
      final headerMatch = _hunkHeaderPattern.firstMatch(raw);
      if (headerMatch != null) {
        flushHunk();
        hasHeader = true;
        inHunk = true;
        hunkOldStart = int.parse(headerMatch.group(1)!);
        hunkOldCount = int.tryParse(headerMatch.group(2) ?? '') ?? 1;
        hunkNewStart = int.parse(headerMatch.group(3)!);
        hunkNewCount = int.tryParse(headerMatch.group(4) ?? '') ?? 1;
        hunkHeader = (headerMatch.group(5) ?? '').trim();
        oldLine = hunkOldStart;
        newLine = hunkNewStart;
        continue;
      }

      if (!inHunk) {
        if (_isGitMetadataLine(raw)) continue;
      }

      if (raw.startsWith(r'\')) {
        // "\ No newline at end of file" marker.
        continue;
      }

      if (raw.startsWith('+') && (!raw.startsWith('+++') || inHunk)) {
        inHunk = true;
        added++;
        currentLines.add(
          HiveDiffLine(
            kind: HiveDiffLineKind.added,
            newLineNumber: hasHeader ? newLine++ : null,
            text: raw.substring(1),
          ),
        );
      } else if (raw.startsWith('-') && (!raw.startsWith('---') || inHunk)) {
        inHunk = true;
        removed++;
        currentLines.add(
          HiveDiffLine(
            kind: HiveDiffLineKind.removed,
            oldLineNumber: hasHeader ? oldLine++ : null,
            text: raw.substring(1),
          ),
        );
      } else if (raw.startsWith(' ')) {
        inHunk = true;
        currentLines.add(
          HiveDiffLine(
            kind: HiveDiffLineKind.context,
            oldLineNumber: hasHeader ? oldLine++ : null,
            newLineNumber: hasHeader ? newLine++ : null,
            text: raw.substring(1),
          ),
        );
      }
    }
    flushHunk();

    return _truncate(
      hunks,
      addedCount: added,
      removedCount: removed,
      maxLines: maxLines,
    );
  }

  /// Default maximum number of diff lines retained for display so huge diffs
  /// stay bounded in memory and fast to render.
  static const int defaultMaxLines = 5000;

  /// Default number of unchanged context lines around each change.
  static const int defaultContextLines = 3;

  static const int _maxMyersDistance = 512;
  static const int _maxMyersLength = 4000;
  static const int _maxWordRunLines = 50;
  static const int _maxWordLineLength = 500;
  static const int _maxWordTokens = 256;
  static const int _maxWordDistance = 64;

  /// Hunks retained for display.
  final List<HiveDiffHunk> hunks;

  /// Total added lines across the full diff (even when [truncated]).
  final int addedCount;

  /// Total removed lines across the full diff (even when [truncated]).
  final int removedCount;

  /// Whether display lines were capped at `maxLines`.
  final bool truncated;

  /// Total line count across all hunks before truncation.
  final int totalLineCount;

  /// Number of lines retained across [hunks].
  int get shownLineCount => hunks.fold(0, (sum, h) => sum + h.lines.length);
}

final RegExp _hunkHeaderPattern = RegExp(
  r'^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@(.*)$',
);

final RegExp _wordTokenPattern = RegExp(r'\w+|\s+|[^\w\s]');

bool _isGitMetadataLine(String line) =>
    line.startsWith('diff --git ') ||
    line.startsWith('index ') ||
    line.startsWith('--- ') ||
    line.startsWith('+++ ') ||
    line.startsWith('new file mode ') ||
    line.startsWith('deleted file mode ') ||
    line.startsWith('old mode ') ||
    line.startsWith('new mode ') ||
    line.startsWith('similarity index ') ||
    line.startsWith('rename from ') ||
    line.startsWith('rename to ') ||
    line.startsWith('Binary files ');

bool _sameContent(String a, String b) {
  if (a == b) return true;
  if (a.length == b.length + 1 && a.endsWith('\n')) {
    return a.substring(0, a.length - 1) == b;
  }
  if (b.length == a.length + 1 && b.endsWith('\n')) {
    return b.substring(0, b.length - 1) == a;
  }
  return false;
}

List<String> _splitLines(String text) {
  if (text.isEmpty) return const <String>[];
  var normalized = text;
  if (normalized.contains('\r')) {
    normalized = normalized.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  }
  if (normalized.endsWith('\n')) {
    normalized = normalized.substring(0, normalized.length - 1);
  }
  return normalized.split('\n');
}

class _DiffOp {
  const new(this.kind, this.oldIndex, this.newIndex, this.text);

  final HiveDiffLineKind kind;
  final int? oldIndex;
  final int? newIndex;
  final String text;
}

enum _EditStep { equal, remove, add }

List<_DiffOp> _diffLines(List<String> oldLines, List<String> newLines) {
  var prefix = 0;
  final minLen = math.min(oldLines.length, newLines.length);
  while (prefix < minLen && oldLines[prefix] == newLines[prefix]) {
    prefix++;
  }
  var suffix = 0;
  while (suffix < minLen - prefix &&
      oldLines[oldLines.length - 1 - suffix] ==
          newLines[newLines.length - 1 - suffix]) {
    suffix++;
  }

  final oldMid = oldLines.sublist(prefix, oldLines.length - suffix);
  final newMid = newLines.sublist(prefix, newLines.length - suffix);
  final ops = <_DiffOp>[
    for (var i = 0; i < prefix; i++)
      _DiffOp(HiveDiffLineKind.context, i, i, oldLines[i]),
  ];

  final steps = _myersSteps(
    oldMid,
    newMid,
    maxDistance: HiveDiffDocument._maxMyersDistance,
    maxLength: HiveDiffDocument._maxMyersLength,
  );
  var oi = prefix;
  var ni = prefix;
  if (steps != null) {
    for (final step in steps) {
      switch (step) {
        case _EditStep.equal:
          ops.add(_DiffOp(HiveDiffLineKind.context, oi, ni, oldLines[oi]));
          oi++;
          ni++;
        case _EditStep.remove:
          ops.add(_DiffOp(HiveDiffLineKind.removed, oi, null, oldLines[oi]));
          oi++;
        case _EditStep.add:
          ops.add(_DiffOp(HiveDiffLineKind.added, null, ni, newLines[ni]));
          ni++;
      }
    }
  } else {
    // Budget exceeded: linear fallback avoids freezing the UI thread.
    for (final line in oldMid) {
      ops.add(_DiffOp(HiveDiffLineKind.removed, oi++, null, line));
    }
    for (final line in newMid) {
      ops.add(_DiffOp(HiveDiffLineKind.added, null, ni++, line));
    }
  }

  for (var i = 0; i < suffix; i++) {
    ops.add(_DiffOp(HiveDiffLineKind.context, oi, ni, oldLines[oi]));
    oi++;
    ni++;
  }
  return ops;
}

/// Computes minimal edit steps using Myers' algorithm, or returns null if
/// [maxLength] or [maxDistance] is exceeded.
List<_EditStep>? _myersSteps<T>(
  List<T> a,
  List<T> b, {
  required int maxDistance,
  required int maxLength,
}) {
  final n = a.length;
  final m = b.length;
  if (n == 0 && m == 0) return const <_EditStep>[];
  if (n == 0) return List<_EditStep>.filled(m, _EditStep.add);
  if (m == 0) return List<_EditStep>.filled(n, _EditStep.remove);
  if (n + m > maxLength) return null;

  final budget = math.min(n + m, maxDistance);
  final v = Int32List(2 * budget + 1);
  final offset = budget;
  final trace = <Int32List>[];

  for (var d = 0; d <= budget; d++) {
    // Snapshot the frontier from the previous step for k in [-d, d].
    trace.add(Int32List.fromList(v.sublist(offset - d, offset + d + 1)));
    for (var k = -d; k <= d; k += 2) {
      final goDown =
          k == -d || (k != d && v[offset + k - 1] < v[offset + k + 1]);
      var x = goDown ? v[offset + k + 1] : v[offset + k - 1] + 1;
      var y = x - k;
      while (x < n && y < m && a[x] == b[y]) {
        x++;
        y++;
      }
      v[offset + k] = x;
      if (x >= n && y >= m) {
        return _backtrack(trace, n, m);
      }
    }
  }
  return null;
}

List<_EditStep> _backtrack(List<Int32List> trace, int n, int m) {
  final steps = <_EditStep>[];
  var x = n;
  var y = m;
  for (var d = trace.length - 1; d > 0; d--) {
    final prevV = trace[d];
    final k = x - y;
    final goDown = k == -d || (k != d && prevV[d + k - 1] < prevV[d + k + 1]);
    final prevK = goDown ? k + 1 : k - 1;
    final prevX = prevV[d + prevK];
    final prevY = prevX - prevK;
    while (x > prevX && y > prevY) {
      steps.add(_EditStep.equal);
      x--;
      y--;
    }
    if (y > prevY) {
      steps.add(_EditStep.add);
    } else if (x > prevX) {
      steps.add(_EditStep.remove);
    }
    x = prevX;
    y = prevY;
  }
  while (x > 0 && y > 0) {
    steps.add(_EditStep.equal);
    x--;
    y--;
  }
  return steps.reversed.toList();
}

List<HiveDiffHunk> _buildHunks(List<_DiffOp> ops, {required int contextLines}) {
  final changed = <int>[
    for (var i = 0; i < ops.length; i++)
      if (ops[i].kind != HiveDiffLineKind.context) i,
  ];
  if (changed.isEmpty) return const <HiveDiffHunk>[];

  final hunks = <HiveDiffHunk>[];
  var start = math.max(0, changed.first - contextLines);
  var end = math.min(ops.length, changed.first + contextLines + 1);

  void emitHunk(int s, int e) {
    final slice = ops.sublist(s, e);
    int? oldStart;
    int? newStart;
    var oldCount = 0;
    var newCount = 0;
    final lines = <HiveDiffLine>[];
    for (final op in slice) {
      final oldNum = op.oldIndex == null ? null : op.oldIndex! + 1;
      final newNum = op.newIndex == null ? null : op.newIndex! + 1;
      if (oldNum != null) {
        oldStart ??= oldNum;
        oldCount++;
      }
      if (newNum != null) {
        newStart ??= newNum;
        newCount++;
      }
      lines.add(
        HiveDiffLine(
          kind: op.kind,
          oldLineNumber: oldNum,
          newLineNumber: newNum,
          text: op.text,
        ),
      );
    }
    hunks.add(
      HiveDiffHunk(
        oldStart: oldStart ?? 0,
        oldCount: oldCount,
        newStart: newStart ?? 0,
        newCount: newCount,
        lines: _applyWordHighlights(lines),
      ),
    );
  }

  for (var i = 1; i < changed.length; i++) {
    final nextStart = math.max(0, changed[i] - contextLines);
    final nextEnd = math.min(ops.length, changed[i] + contextLines + 1);
    if (nextStart <= end) {
      end = math.max(end, nextEnd);
    } else {
      emitHunk(start, end);
      start = nextStart;
      end = nextEnd;
    }
  }
  emitHunk(start, end);
  return hunks;
}

List<HiveDiffLine> _applyWordHighlights(List<HiveDiffLine> lines) {
  final result = List<HiveDiffLine>.of(lines);
  var i = 0;
  while (i < result.length) {
    if (result[i].kind != HiveDiffLineKind.removed) {
      i++;
      continue;
    }
    final remStart = i;
    while (i < result.length && result[i].kind == HiveDiffLineKind.removed) {
      i++;
    }
    final addStart = i;
    while (i < result.length && result[i].kind == HiveDiffLineKind.added) {
      i++;
    }
    final remCount = addStart - remStart;
    final addCount = i - addStart;
    final pairs = math.min(remCount, addCount);
    if (pairs == 0 ||
        remCount > HiveDiffDocument._maxWordRunLines ||
        addCount > HiveDiffDocument._maxWordRunLines) {
      continue;
    }
    for (var p = 0; p < pairs; p++) {
      final oldLine = result[remStart + p];
      final newLine = result[addStart + p];
      if (oldLine.text.length > HiveDiffDocument._maxWordLineLength ||
          newLine.text.length > HiveDiffDocument._maxWordLineLength) {
        continue;
      }
      final (:removed, :added) = _wordHighlightRanges(
        oldLine.text,
        newLine.text,
      );
      if (removed.isNotEmpty) {
        result[remStart + p] = HiveDiffLine(
          kind: oldLine.kind,
          oldLineNumber: oldLine.oldLineNumber,
          newLineNumber: oldLine.newLineNumber,
          text: oldLine.text,
          highlights: removed,
        );
      }
      if (added.isNotEmpty) {
        result[addStart + p] = HiveDiffLine(
          kind: newLine.kind,
          oldLineNumber: newLine.oldLineNumber,
          newLineNumber: newLine.newLineNumber,
          text: newLine.text,
          highlights: added,
        );
      }
    }
  }
  return result;
}

typedef _Token = ({String text, int start, int end});

List<_Token> _tokenizeWords(String line) => <_Token>[
  for (final m in _wordTokenPattern.allMatches(line))
    (text: m.group(0)!, start: m.start, end: m.end),
];

({List<HiveDiffRange> removed, List<HiveDiffRange> added}) _wordHighlightRanges(
  String oldText,
  String newText,
) {
  if (oldText == newText) {
    return (removed: const <HiveDiffRange>[], added: const <HiveDiffRange>[]);
  }
  final oldTokens = _tokenizeWords(oldText);
  final newTokens = _tokenizeWords(newText);

  var prefix = 0;
  final minLen = math.min(oldTokens.length, newTokens.length);
  while (prefix < minLen && oldTokens[prefix].text == newTokens[prefix].text) {
    prefix++;
  }
  var suffix = 0;
  while (suffix < minLen - prefix &&
      oldTokens[oldTokens.length - 1 - suffix].text ==
          newTokens[newTokens.length - 1 - suffix].text) {
    suffix++;
  }

  final oldMid = oldTokens.sublist(prefix, oldTokens.length - suffix);
  final newMid = newTokens.sublist(prefix, newTokens.length - suffix);
  final steps = _myersSteps(
    <String>[for (final t in oldMid) t.text],
    <String>[for (final t in newMid) t.text],
    maxDistance: HiveDiffDocument._maxWordDistance,
    maxLength: HiveDiffDocument._maxWordTokens * 2,
  );

  if (steps == null) {
    return (
      removed: oldMid.isEmpty
          ? const <HiveDiffRange>[]
          : <HiveDiffRange>[HiveDiffRange(oldMid.first.start, oldMid.last.end)],
      added: newMid.isEmpty
          ? const <HiveDiffRange>[]
          : <HiveDiffRange>[HiveDiffRange(newMid.first.start, newMid.last.end)],
    );
  }

  final removed = <HiveDiffRange>[];
  final added = <HiveDiffRange>[];
  var oi = 0;
  var ni = 0;
  void push(List<HiveDiffRange> list, _Token token) {
    if (list.isNotEmpty && list.last.end == token.start) {
      list[list.length - 1] = HiveDiffRange(list.last.start, token.end);
    } else {
      list.add(HiveDiffRange(token.start, token.end));
    }
  }

  for (final step in steps) {
    switch (step) {
      case _EditStep.equal:
        oi++;
        ni++;
      case _EditStep.remove:
        push(removed, oldMid[oi++]);
      case _EditStep.add:
        push(added, newMid[ni++]);
    }
  }
  return (removed: removed, added: added);
}

HiveDiffDocument _truncate(
  List<HiveDiffHunk> hunks, {
  required int addedCount,
  required int removedCount,
  required int maxLines,
}) {
  final total = hunks.fold(0, (sum, h) => sum + h.lines.length);
  if (total <= maxLines) {
    return HiveDiffDocument(
      hunks: hunks,
      addedCount: addedCount,
      removedCount: removedCount,
      totalLineCount: total,
    );
  }
  final kept = <HiveDiffHunk>[];
  var remaining = maxLines;
  for (final hunk in hunks) {
    if (remaining <= 0) break;
    if (hunk.lines.length <= remaining) {
      kept.add(hunk);
      remaining -= hunk.lines.length;
    } else {
      kept.add(
        HiveDiffHunk(
          oldStart: hunk.oldStart,
          oldCount: hunk.oldCount,
          newStart: hunk.newStart,
          newCount: hunk.newCount,
          header: hunk.header,
          lines: hunk.lines.sublist(0, remaining),
        ),
      );
      remaining = 0;
    }
  }
  return HiveDiffDocument(
    hunks: kept,
    addedCount: addedCount,
    removedCount: removedCount,
    truncated: true,
    totalLineCount: total,
  );
}
