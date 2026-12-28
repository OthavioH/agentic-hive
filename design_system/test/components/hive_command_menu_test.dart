import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/hive_test_harness.dart';

void main() {
  setUpAll(loadHiveFonts);

  const sampleGroups = <HiveCommandGroup>[
    HiveCommandGroup(
      label: 'HIVE',
      items: <HiveCommandItem>[
        HiveCommandItem(
          id: 'hive:model',
          label: '/model',
          description: 'Change harness or model',
          icon: HiveIcons.model,
        ),
        HiveCommandItem(
          id: 'hive:effort',
          label: '/effort',
          description: 'Change reasoning effort',
          icon: HiveIcons.effort,
        ),
      ],
    ),
    HiveCommandGroup(
      label: 'SKILLS',
      items: <HiveCommandItem>[
        HiveCommandItem(
          id: 'skill:tdd',
          label: '/tdd',
          description: 'Test-driven workflow',
          icon: HiveIcons.tool,
        ),
      ],
    ),
    HiveCommandGroup(
      label: 'CLAUDE CODE',
      items: <HiveCommandItem>[
        HiveCommandItem(
          id: 'harness:review',
          label: '/review',
          inputHint: '<PR>',
          description: 'Review pull request changes',
          icon: HiveIcons.terminal,
        ),
      ],
    ),
  ];

  testWidgets('renders non-empty groups, skips empty, and handles selection', (
    tester,
  ) async {
    final selectedIds = <String>[];
    final hovered = <int>[];

    await tester.pumpWidget(
      hiveTestApp(
        theme: HiveTheme.dark(),
        child: Center(
          child: SizedBox(
            width: 560,
            child: HiveCommandMenu(
              groups: const <HiveCommandGroup>[
                ...sampleGroups,
                HiveCommandGroup(label: 'EMPTY', items: <HiveCommandItem>[]),
              ],
              selectedIndex: 1,
              semanticLabel: 'Slash commands',
              onHighlightChanged: hovered.add,
              onSelected: (item) => selectedIds.add(item.id),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('HIVE'), findsOneWidget);
    expect(find.text('SKILLS'), findsOneWidget);
    expect(find.text('CLAUDE CODE'), findsOneWidget);
    expect(find.text('EMPTY'), findsNothing);
    expect(find.text('/review'), findsOneWidget);
    expect(find.text('<PR>'), findsOneWidget);

    await tester.tap(find.text('/review'));
    expect(selectedIds, <String>['harness:review']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders loading and empty states without overflow', (
    tester,
  ) async {
    await tester.pumpWidget(
      hiveTestApp(
        theme: HiveTheme.light(),
        child: Center(
          child: SizedBox(
            width: 320,
            child: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
              child: HiveCommandMenu(
                groups: const <HiveCommandGroup>[],
                selectedIndex: 0,
                loading: true,
                loadingLabel: 'Loading commands…',
                onSelected: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Loading commands…'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      hiveTestApp(
        theme: HiveTheme.light(),
        child: Center(
          child: SizedBox(
            width: 320,
            child: HiveCommandMenu(
              groups: const <HiveCommandGroup>[],
              selectedIndex: 0,
              emptyLabel: 'No matching commands',
              onSelected: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('No matching commands'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'HiveChatComposer overlay floats above card and dismisses on outside tap',
    (tester) async {
      final controller = TextEditingController(text: '/');
      addTearDown(controller.dispose);
      var dismissed = 0;

      await tester.pumpWidget(
        hiveTestApp(
          theme: HiveTheme.dark(),
          child: Column(
            children: <Widget>[
              const Expanded(child: SizedBox.expand(key: Key('outside'))),
              Padding(
                padding: const EdgeInsets.all(16),
                child: HiveChatComposer(
                  controller: controller,
                  semanticLabel: 'Message',
                  overlay: HiveCommandMenu(
                    groups: sampleGroups,
                    selectedIndex: 0,
                    onSelected: (_) {},
                  ),
                  onOverlayDismissed: () => dismissed++,
                  action: const HiveChatComposerSend(
                    semanticLabel: 'Send',
                    tooltip: 'Send',
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('/model'), findsOneWidget);
      final menuBottom = tester.getBottomLeft(find.byType(HiveCommandMenu)).dy;
      final composerTop = tester.getTopLeft(find.byType(TextField)).dy;
      expect(menuBottom, lessThan(composerTop));

      await tester.tapAt(const Offset(10, 10));
      await tester.pump();
      expect(dismissed, 1);
    },
  );
}
