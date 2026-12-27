import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/hive_test_harness.dart';
import '../helpers/sample_image.dart';

void main() {
  bool showsIcon(HiveIconData icon) => find
      .byWidgetPredicate((w) => w is HiveIcon && w.icon == icon)
      .evaluate()
      .isNotEmpty;

  testWidgets('image shows a thumbnail named only for screen readers', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      hiveTestApp(
        child: HiveAttachmentCard.image(
          fileName: 'shot.png',
          image: sampleImage,
        ),
      ),
    );
    expect(showsIcon(HiveIcons.image), isTrue, reason: 'still loading');

    final image = find.byType(Image);
    await tester.runAsync(
      () => precacheImage(
        tester.widget<Image>(image).image,
        tester.element(image),
      ),
    );
    await tester.pump();

    expect(showsIcon(HiveIcons.image), isFalse);
    expect(find.text('shot.png'), findsNothing);
    expect(
      tester.getSemantics(find.bySemanticsLabel('shot.png')),
      matchesSemantics(label: 'shot.png', isImage: true),
    );
    semantics.dispose();
  });

  testWidgets('decodes a large image near the size of the thumbnail', (
    tester,
  ) async {
    await tester.pumpWidget(
      hiveTestApp(
        child: HiveAttachmentCard.image(
          fileName: 'shot.png',
          image: sampleImage,
        ),
      ),
    );

    final image = tester.widget<Image>(find.byType(Image)).image;
    expect(image, isA<ResizeImage>());
    expect((image as ResizeImage).width, 72 * 3 * tester.view.devicePixelRatio);
  });

  testWidgets('image that cannot be decoded shows a broken image', (
    tester,
  ) async {
    await tester.pumpWidget(
      hiveTestApp(
        child: HiveAttachmentCard.image(
          fileName: 'shot.png',
          image: MemoryImage(Uint8List.fromList(<int>[0])),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(Durations.short4));
    await tester.pump();

    expect(showsIcon(HiveIcons.imageBroken), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('video and file show their icon and name', (tester) async {
    await tester.pumpWidget(
      hiveTestApp(
        child: const Column(
          children: <Widget>[
            HiveAttachmentCard.video(fileName: 'bug.mp4'),
            HiveAttachmentCard.file(fileName: 'spec.pdf'),
          ],
        ),
      ),
    );

    expect(showsIcon(HiveIcons.video), isTrue);
    expect(showsIcon(HiveIcons.file), isTrue);
    expect(find.text('bug.mp4'), findsOneWidget);
    expect(find.text('spec.pdf'), findsOneWidget);
    expect(showsIcon(HiveIcons.close), isFalse);
  });

  testWidgets('every kind is removed by mouse and keyboard', (tester) async {
    for (final build in <HiveAttachmentCard Function(VoidCallback)>[
      (remove) => HiveAttachmentCard.image(
        fileName: 'a',
        image: sampleImage,
        removeSemanticLabel: 'Remove a',
        onRemoved: remove,
      ),
      (remove) => HiveAttachmentCard.video(
        fileName: 'a',
        removeSemanticLabel: 'Remove a',
        onRemoved: remove,
      ),
      (remove) => HiveAttachmentCard.file(
        fileName: 'a',
        removeSemanticLabel: 'Remove a',
        onRemoved: remove,
      ),
    ]) {
      var removed = 0;
      await tester.pumpWidget(
        hiveTestApp(
          child: KeyedSubtree(key: UniqueKey(), child: build(() => removed++)),
        ),
      );
      await tester.tap(find.bySemanticsLabel('Remove a'));
      expect(removed, 1);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      expect(removed, 3);
    }
  });
}
