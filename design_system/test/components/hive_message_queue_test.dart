import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/hive_test_harness.dart';

void main() {
  setUpAll(loadHiveFonts);

  testWidgets('moves messages by keyboard, keeping the focus on the moved row '
      'and hopping to the other button at the end', (tester) async {
    final order = <String>['a', 'b', 'c'];
    await tester.pumpWidget(
      hiveTestApp(
        child: StatefulBuilder(
          builder: (context, setState) => HiveMessageQueue(
            title: '3 queued messages',
            children: _rows(
              order,
              onMove: (id, delta) => setState(() {
                final index = order.indexOf(id);
                order
                  ..removeAt(index)
                  ..insert(index + delta, id);
              }),
            ),
          ),
        ),
      ),
    );

    final up = find.bySemanticsLabel('Move c up');
    Focus.of(
      tester.element(
        find.descendant(of: up, matching: find.byType(HiveIcon)).first,
      ),
    ).requestFocus();
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(order, ['a', 'c', 'b']);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(order, ['c', 'a', 'b']);

    // The up button is off now; the focus is on "Move c down".
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(order, ['a', 'c', 'b']);
  });

  testWidgets('announces the title and the notice, and has labelled buttons', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var resumed = 0;
    await tester.pumpWidget(
      hiveTestApp(
        child: HiveMessageQueue(
          title: '1 queued message',
          notice: 'Paused because the last turn failed.',
          action: HiveButton(
            label: 'Resume',
            size: HiveButtonSize.small,
            variant: HiveButtonVariant.secondary,
            onPressed: () => resumed++,
          ),
          children: _rows(['a']),
        ),
      ),
    );
    for (final text in [
      '1 queued message',
      'Paused because the last turn failed.',
    ]) {
      expect(
        tester.getSemantics(find.text(text)),
        isSemantics(label: text, isLiveRegion: true),
      );
    }
    // A single message cannot move.
    expect(find.bySemanticsLabel('Move a up'), findsNothing);
    expect(find.bySemanticsLabel('Edit a'), findsOneWidget);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await tester.tap(find.text('Resume'));
    expect(resumed, 1);
    semantics.dispose();
  });

  testWidgets('scrolls inside a short space', (tester) async {
    await tester.pumpWidget(
      hiveTestApp(
        child: Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            height: 120,
            child: MediaQuery.withClampedTextScaling(
              minScaleFactor: 1.5,
              maxScaleFactor: 1.5,
              child: HiveMessageQueue(
                title: '6 queued messages',
                notice: 'Paused because you stopped the turn.',
                children: _rows(['a', 'b', 'c', 'd', 'e', 'f']),
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Message f'));
    await tester.pumpAndSettle();
    expect(find.text('Message f').hitTestable(), findsOneWidget);
  });
}

List<Widget> _rows(
  List<String> ids, {
  void Function(String id, int delta)? onMove,
}) => <Widget>[
  for (final (index, id) in ids.indexed)
    HiveQueuedMessage(
      key: ValueKey<String>(id),
      position: index + 1,
      text: 'Message $id',
      labels: HiveQueuedMessageLabels(
        edit: 'Edit $id',
        moveUp: 'Move $id up',
        moveDown: 'Move $id down',
        remove: 'Remove $id',
      ),
      onEdit: () {},
      onMoveUp: index == 0 ? null : () => onMove?.call(id, -1),
      onMoveDown: index == ids.length - 1 ? null : () => onMove?.call(id, 1),
      onRemove: () {},
    ),
];
