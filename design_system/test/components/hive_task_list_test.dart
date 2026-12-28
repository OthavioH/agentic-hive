import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/hive_test_harness.dart';

const List<HiveTaskItem> _items = <HiveTaskItem>[
  HiveTaskItem(
    text: 'Inspect scheduler',
    status: HiveTaskStatus.completed,
    statusLabel: 'Completed',
  ),
  HiveTaskItem(
    text: 'Patch cancellation',
    status: HiveTaskStatus.inProgress,
    statusLabel: 'In progress',
  ),
  HiveTaskItem(
    text: 'Run tests',
    status: HiveTaskStatus.pending,
    statusLabel: 'Pending',
  ),
];

void main() {
  setUpAll(loadHiveFonts);

  testWidgets('starts collapsed on one line and expands to the task list '
      'with finished items struck through', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      hiveTestApp(
        child: const HiveTaskList(
          currentTask: 'Patch cancellation',
          currentStatus: HiveTaskStatus.inProgress,
          progress: '1/3',
          items: _items,
        ),
      ),
    );

    expect(find.text('Patch cancellation'), findsOneWidget);
    expect(find.text('1/3'), findsOneWidget);
    expect(find.text('Inspect scheduler'), findsNothing);
    expect(find.text('Run tests'), findsNothing);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

    // Expand by tapping the header.
    await tester.tap(find.text('1/3'));
    await tester.pumpAndSettle();

    expect(find.text('Inspect scheduler'), findsOneWidget);
    expect(find.text('Patch cancellation'), findsNWidgets(2));
    expect(find.text('Run tests'), findsOneWidget);

    final completedText = tester.widget<Text>(find.text('Inspect scheduler'));
    expect(completedText.style?.decoration, TextDecoration.lineThrough);

    final pendingText = tester.widget<Text>(find.text('Run tests'));
    expect(pendingText.style?.decoration, isNull);

    expect(
      tester.getSemantics(find.text('Inspect scheduler')),
      isSemantics(label: 'Completed: Inspect scheduler'),
    );
    expect(
      tester.getSemantics(find.text('Run tests')),
      isSemantics(label: 'Pending: Run tests'),
    );
    semantics.dispose();
  });

  testWidgets('toggles with keyboard and respects reduced motion', (
    tester,
  ) async {
    final focusNode = FocusNode();
    addTearDown(focusNode.dispose);
    var expanded = false;

    await tester.pumpWidget(
      hiveTestApp(
        child: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: HiveTaskList(
            currentTask: 'Patch cancellation',
            currentStatus: HiveTaskStatus.inProgress,
            progress: '1/3',
            items: _items,
            focusNode: focusNode,
            onExpansionChanged: (value) => expanded = value,
          ),
        ),
      ),
    );

    focusNode.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    expect(expanded, isTrue);
    expect(find.text('Inspect scheduler'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();

    expect(expanded, isFalse);
    expect(find.text('Inspect scheduler'), findsNothing);
  });

  testWidgets('scrolls inside a short space at large text scale', (
    tester,
  ) async {
    await tester.pumpWidget(
      hiveTestApp(
        child: Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            height: 120,
            child: MediaQuery.withClampedTextScaling(
              minScaleFactor: 1.5,
              maxScaleFactor: 1.5,
              child: HiveTaskList(
                currentTask: 'Task 3',
                currentStatus: HiveTaskStatus.inProgress,
                progress: '2/6',
                initiallyExpanded: true,
                items: <HiveTaskItem>[
                  for (var i = 1; i <= 6; i++)
                    HiveTaskItem(
                      text: 'Task $i',
                      status: i < 3
                          ? HiveTaskStatus.completed
                          : i == 3
                          ? HiveTaskStatus.inProgress
                          : HiveTaskStatus.pending,
                      statusLabel: i < 3
                          ? 'Completed'
                          : i == 3
                          ? 'In progress'
                          : 'Pending',
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Task 6'));
    await tester.pumpAndSettle();
    expect(find.text('Task 6').hitTestable(), findsOneWidget);
  });
}
