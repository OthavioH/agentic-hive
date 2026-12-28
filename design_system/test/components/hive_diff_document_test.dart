import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('HiveDiffDocument.fromTexts', () {
    test('treats null oldText as a created file with added line numbers', () {
      final doc = HiveDiffDocument.fromTexts(
        oldText: null,
        newText: 'alpha\nbeta\n',
      );
      expect(doc.addedCount, 2);
      expect(doc.removedCount, 0);
      expect(doc.hunks, hasLength(1));
      expect(doc.hunks.single.lines.map((l) => (l.kind, l.newLineNumber)), [
        (HiveDiffLineKind.added, 1),
        (HiveDiffLineKind.added, 2),
      ]);
      expect(
        doc.hunks.single.lines.every((l) => l.oldLineNumber == null),
        isTrue,
      );
    });

    test(
      'treats empty newText as a deleted file with removed line numbers',
      () {
        final doc = HiveDiffDocument.fromTexts(
          oldText: 'one\ntwo',
          newText: '',
        );
        expect(doc.addedCount, 0);
        expect(doc.removedCount, 2);
        expect(doc.hunks, hasLength(1));
        expect(doc.hunks.single.lines.map((l) => (l.kind, l.oldLineNumber)), [
          (HiveDiffLineKind.removed, 1),
          (HiveDiffLineKind.removed, 2),
        ]);
        expect(
          doc.hunks.single.lines.every((l) => l.newLineNumber == null),
          isTrue,
        );
      },
    );

    test('returns empty hunks for identical text', () {
      final doc = HiveDiffDocument.fromTexts(
        oldText: 'same\nline\n',
        newText: 'same\nline\n',
      );
      expect(doc.hunks, isEmpty);
      expect(doc.addedCount, 0);
      expect(doc.removedCount, 0);
    });

    test('splits distant edits into separate hunks with unchanged context', () {
      final oldLines = <String>[for (var i = 1; i <= 20; i++) 'line $i'];
      final newLines = List<String>.of(oldLines)
        ..[2] = 'line three'
        ..[17] = 'line eighteen';

      final doc = HiveDiffDocument.fromTexts(
        oldText: oldLines.join('\n'),
        newText: newLines.join('\n'),
        contextLines: 2,
      );

      expect(doc.addedCount, 2);
      expect(doc.removedCount, 2);
      expect(doc.hunks, hasLength(2));
      expect(doc.hunks[0].formattedHeader, '@@ -1,5 +1,5 @@');
      expect(doc.hunks[1].formattedHeader, '@@ -16,5 +16,5 @@');
      expect(
        doc.hunks[0].lines
            .where((l) => l.kind == HiveDiffLineKind.context)
            .length,
        4,
      );
    });

    test('computes word-level highlights for paired modified lines', () {
      final doc = HiveDiffDocument.fromTexts(
        oldText: 'final greeting = "hello";\n',
        newText: 'final greeting = "world";\n',
      );
      final removed = doc.hunks.single.lines.firstWhere(
        (l) => l.kind == HiveDiffLineKind.removed,
      );
      final added = doc.hunks.single.lines.firstWhere(
        (l) => l.kind == HiveDiffLineKind.added,
      );

      expect(removed.highlights, hasLength(1));
      expect(
        removed.text.substring(
          removed.highlights.single.start,
          removed.highlights.single.end,
        ),
        'hello',
      );
      expect(added.highlights, hasLength(1));
      expect(
        added.text.substring(
          added.highlights.single.start,
          added.highlights.single.end,
        ),
        'world',
      );
    });

    test('handles huge completely rewritten files via linear fallback', () {
      final oldText = <String>[for (var i = 0; i < 6000; i++) 'old $i']
          .join('\n');
      final newText = <String>[for (var i = 0; i < 6000; i++) 'new $i']
          .join('\n');

      final doc = HiveDiffDocument.fromTexts(
        oldText: oldText,
        newText: newText,
        maxLines: 500,
      );

      expect(doc.addedCount, 6000);
      expect(doc.removedCount, 6000);
      expect(doc.truncated, isTrue);
      expect(doc.shownLineCount, 500);
      expect(doc.totalLineCount, 12000);
    });
  });

  group('HiveDiffDocument.fromEdits', () {
    test('collapses chained create and edit into one created diff', () {
      final doc = HiveDiffDocument.fromEdits(const <HiveDiffEdit>[
        (oldText: null, newText: 'alpha\nbeta\n'),
        (oldText: 'alpha\nbeta', newText: 'alpha\ngamma\n'),
      ]);

      expect(doc.hunks, hasLength(1));
      expect(doc.addedCount, 2);
      expect(doc.removedCount, 0);
      expect(doc.hunks.single.lines.map((l) => l.text), ['alpha', 'gamma']);
    });

    test('keeps disjoint snippet edits as separate hunks and sums counts', () {
      final doc = HiveDiffDocument.fromEdits(const <HiveDiffEdit>[
        (oldText: 'a = 1;', newText: 'a = 2;'),
        (oldText: 'b = 3;', newText: 'b = 4;\nc = 5;'),
      ]);

      expect(doc.hunks, hasLength(2));
      expect(doc.addedCount, 3);
      expect(doc.removedCount, 2);
    });
  });

  group('HiveDiffDocument.fromUnifiedDiff', () {
    test(
      'parses git metadata, multiple hunks, line numbers and highlights',
      () {
        const patch = r'''
diff --git a/lib/main.dart b/lib/main.dart
index 1111111..2222222 100644
--- a/lib/main.dart
+++ b/lib/main.dart
@@ -10,3 +10,3 @@ void main() {
   final a = 1;
-  final b = 'old';
+  final b = 'new';
   print(a);
\ No newline at end of file
@@ -30,2 +30,3 @@ void helper() {
   final x = 0;
+  final y = 1;
   return;
''';
        final doc = HiveDiffDocument.fromUnifiedDiff(patch);
        expect(doc.addedCount, 2);
        expect(doc.removedCount, 1);
        expect(doc.hunks, hasLength(2));
        expect(doc.hunks[0].header, 'void main() {');
        expect(
          doc.hunks[0].lines.map((l) => (l.oldLineNumber, l.newLineNumber)),
          [(10, 10), (11, null), (null, 11), (12, 12)],
        );
        final removed = doc.hunks[0].lines[1];
        expect(
          removed.text.substring(
            removed.highlights.single.start,
            removed.highlights.single.end,
          ),
          'old',
        );
        expect(doc.hunks[1].lines[1].newLineNumber, 31);
      },
    );

    test('parses headerless snippet without inventing line numbers', () {
      final doc = HiveDiffDocument.fromUnifiedDiff('- old\n+ new\n  ctx');
      expect(doc.addedCount, 1);
      expect(doc.removedCount, 1);
      expect(doc.hunks.single.formattedHeader, isEmpty);
      expect(
        doc.hunks.single.lines.every(
          (l) => l.oldLineNumber == null && l.newLineNumber == null,
        ),
        isTrue,
      );
    });

    test('truncates huge unified diffs while keeping exact counts', () {
      final lines = <String>[
        '@@ -1,0 +1,200 @@',
        for (var i = 1; i <= 200; i++) '+line $i',
      ];
      final doc = HiveDiffDocument.fromUnifiedDiff(
        lines.join('\n'),
        maxLines: 50,
      );
      expect(doc.addedCount, 200);
      expect(doc.removedCount, 0);
      expect(doc.truncated, isTrue);
      expect(doc.shownLineCount, 50);
      expect(doc.totalLineCount, 200);
    });
  });
}
