import 'dart:math' as math;

import 'package:design_system/design_system.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/hive_test_harness.dart';

void main() {
  const destinations = <HiveRailDestination>[
    HiveRailDestination(icon: HiveIcons.overview, label: 'Overview'),
    HiveRailDestination(icon: HiveIcons.workflows, label: 'Workflows'),
    HiveRailDestination(icon: HiveIcons.runs, label: 'Runs'),
  ];

  Widget buildRail({
    List<HiveRailDestination> items = destinations,
    List<HiveRailDestination> footerDestinations =
        const <HiveRailDestination>[],
    int? selectedIndex = 0,
    ValueChanged<int>? onSelected,
    bool? expanded,
    bool initiallyExpanded = false,
    ValueChanged<bool>? onExpandedChanged,
    HiveRailSection? section,
  }) {
    return hiveTestApp(
      child: Row(
        children: <Widget>[
          HiveSideRail(
            destinations: items,
            footerDestinations: footerDestinations,
            selectedIndex: selectedIndex,
            onSelected: onSelected ?? (_) {},
            markLabel: 'Agentic Hive',
            expandLabel: 'Expand navigation',
            collapseLabel: 'Collapse navigation',
            expanded: expanded,
            initiallyExpanded: initiallyExpanded,
            onExpandedChanged: onExpandedChanged,
            section: section,
          ),
        ],
      ),
    );
  }

  group('HiveSideRail', () {
    testWidgets('is collapsed by default and hides destination labels', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildRail());

      expect(find.text('Overview'), findsNothing);
      expect(find.text('Workflows'), findsNothing);
      expect(find.bySemanticsLabel('Expand navigation'), findsOneWidget);
      expect(find.bySemanticsLabel('Agentic Hive'), findsOneWidget);
    });

    testWidgets('expands to show labels and collapses back', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildRail());

      await tester.tap(find.bySemanticsLabel('Expand navigation'));
      await tester.pumpAndSettle();

      expect(find.text('Overview'), findsOneWidget);
      expect(find.text('Workflows'), findsOneWidget);
      expect(find.text('Runs'), findsOneWidget);
      expect(find.bySemanticsLabel('Collapse navigation'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Collapse navigation'));
      await tester.pumpAndSettle();

      expect(find.text('Overview'), findsNothing);
      expect(find.bySemanticsLabel('Expand navigation'), findsOneWidget);
    });

    testWidgets('fires onSelected with tapped destination index', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      int? selected;
      await tester.pumpWidget(
        buildRail(
          initiallyExpanded: true,
          onSelected: (index) => selected = index,
        ),
      );

      await tester.tap(find.text('Workflows'));
      await tester.pump();

      expect(selected, 1);
    });

    testWidgets('supports controlled expanded state and onExpandedChanged', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      bool? requested;
      await tester.pumpWidget(
        buildRail(
          expanded: false,
          onExpandedChanged: (value) => requested = value,
        ),
      );

      await tester.tap(find.bySemanticsLabel('Expand navigation'));
      await tester.pump();

      expect(requested, isTrue);
      // Still collapsed because parent owns `expanded: false`.
      expect(find.text('Overview'), findsNothing);
    });

    testWidgets('supports keyboard activation on toggle', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildRail());

      // Tab to focus the toggle button in the header, then Space.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(find.text('Overview'), findsOneWidget);

      // Collapse back with Enter.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Overview'), findsNothing);
    });

    testWidgets('uses 58 px collapsed width and 256 px expanded width', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildRail());
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(HiveSideRail)).width, 58);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(buildRail(initiallyExpanded: true));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(HiveSideRail)).width, 256);
    });

    testWidgets('lays out header in collapsed and expanded states', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildRail());
      await tester.pumpAndSettle();

      var markRect = tester.getRect(find.byType(HiveHexMark));
      var toggleRect = tester.getRect(find.byType(HiveIconButton));
      var firstItemRect = tester.getRect(find.byType(HiveRailItem).first);
      expect(tester.getSize(find.byType(HiveHexMark)), const Size(40, 40));
      expect(toggleRect.top, markRect.bottom + 8);
      expect(toggleRect.center.dx, closeTo(markRect.center.dx, 0.01));
      expect(
        firstItemRect.top,
        math.max(markRect.bottom, toggleRect.bottom) + 24,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(buildRail(initiallyExpanded: true));
      await tester.pumpAndSettle();

      final railRect = tester.getRect(find.byType(HiveSideRail));
      markRect = tester.getRect(find.byType(HiveHexMark));
      toggleRect = tester.getRect(find.byType(HiveIconButton));
      firstItemRect = tester.getRect(find.byType(HiveRailItem).first);
      expect(tester.getSize(find.byType(HiveHexMark)), const Size(40, 40));
      expect(markRect.center.dy, closeTo(toggleRect.center.dy, 0.01));
      expect(markRect.right, lessThanOrEqualTo(toggleRect.left));
      expect(toggleRect.right, closeTo(railRect.right - 8 - 1, 0.01));
      expect(
        firstItemRect.top,
        math.max(markRect.bottom, toggleRect.bottom) + 24,
      );
    });

    testWidgets('spaces rail items by spaceHalf (4 px)', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildRail());
      await tester.pumpAndSettle();

      final items = find.byType(HiveRailItem);
      expect(items, findsNWidgets(3));
      for (var i = 0; i < 2; i++) {
        final current = tester.getRect(items.at(i));
        final next = tester.getRect(items.at(i + 1));
        expect(next.top - current.bottom, 4);
      }
    });

    testWidgets(
      'renders footer hairline only when footerDestinations non-empty',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          buildRail(
            section: const HiveRailSection(
              icon: HiveIcons.folder,
              label: 'Workspaces',
              title: 'Workspaces',
              child: SizedBox.shrink(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final colors = tester.element(find.byType(HiveSideRail)).hiveColors;
        final hairlineFinder = find.byWidgetPredicate(
          (w) => w is ColoredBox && w.color == colors.borderSubtle,
        );
        expect(hairlineFinder, findsNothing);

        await tester.pumpWidget(
          buildRail(
            footerDestinations: const <HiveRailDestination>[
              HiveRailDestination(icon: HiveIcons.settings, label: 'Settings'),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(hairlineFinder, findsOneWidget);
        final hairlineRect = tester.getRect(hairlineFinder);
        final footerItemRect = tester.getRect(find.byType(HiveRailItem).last);
        expect(footerItemRect.top, greaterThan(hairlineRect.bottom));
      },
    );

    testWidgets('indexes footer destinations after main destinations', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final handle = tester.ensureSemantics();

      int? selected;
      await tester.pumpWidget(
        buildRail(
          selectedIndex: 3,
          onSelected: (index) => selected = index,
          footerDestinations: const <HiveRailDestination>[
            HiveRailDestination(
              icon: HiveIcons.settings,
              label: 'Settings',
              badgeCount: 5,
              semanticLabel: 'Settings, 5',
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      final footerItem = tester.widget<HiveRailItem>(
        find.byType(HiveRailItem).last,
      );
      expect(footerItem.selected, isTrue);
      expect(find.text('5'), findsOneWidget);
      expect(find.bySemanticsLabel('Settings, 5'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Settings, 5'));
      await tester.pump();
      expect(selected, 3);
      handle.dispose();
    });

    for (final expanded in <bool>[false, true]) {
      final stateLabel = expanded ? 'expanded' : 'collapsed';
      testWidgets(
        'keeps header and footer pinned on short viewport ($stateLabel)',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(1280, 480));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          final manyDestinations = List<HiveRailDestination>.generate(
            10,
            (i) => HiveRailDestination(icon: HiveIcons.runs, label: 'Item $i'),
          );
          int? selected;
          bool? toggledTo;

          await tester.pumpWidget(
            buildRail(
              items: manyDestinations,
              initiallyExpanded: expanded,
              onExpandedChanged: (value) => toggledTo = value,
              onSelected: (index) => selected = index,
              footerDestinations: const <HiveRailDestination>[
                HiveRailDestination(
                  icon: HiveIcons.settings,
                  label: 'Settings',
                ),
              ],
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final scrollState = tester.state<ScrollableState>(
            find.byType(Scrollable),
          );
          expect(scrollState.position.maxScrollExtent, greaterThan(0));

          final toggleBefore = tester.getRect(find.byType(HiveIconButton));
          final footerBefore = tester.getRect(find.byType(HiveRailItem).last);

          await tester.drag(
            find.byType(SingleChildScrollView),
            const Offset(0, -300),
          );
          await tester.pumpAndSettle();

          final toggleAfter = tester.getRect(find.byType(HiveIconButton));
          final footerAfter = tester.getRect(find.byType(HiveRailItem).last);
          expect(toggleAfter, toggleBefore);
          expect(footerAfter, footerBefore);

          const surface = Rect.fromLTWH(0, 0, 1280, 480);
          expect(surface.contains(toggleAfter.topLeft), isTrue);
          expect(surface.contains(toggleAfter.bottomRight), isTrue);
          expect(surface.contains(footerAfter.topLeft), isTrue);
          expect(surface.contains(footerAfter.bottomRight), isTrue);

          await tester.tap(find.byType(HiveRailItem).last);
          await tester.pump();
          expect(selected, 10);

          await tester.tap(find.byType(HiveIconButton));
          await tester.pumpAndSettle();
          expect(toggledTo, !expanded);
        },
      );
    }

    testWidgets('animates expand without header overflow', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildRail());
      await tester.tap(find.bySemanticsLabel('Expand navigation'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.takeException(), isNull);
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('focuses toggle, destinations, section, then footer in order', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        buildRail(
          section: const HiveRailSection(
            icon: HiveIcons.folder,
            label: 'Workspaces',
            title: 'Workspaces',
            child: SizedBox.shrink(),
          ),
          footerDestinations: const <HiveRailDestination>[
            HiveRailDestination(icon: HiveIcons.settings, label: 'Settings'),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<HiveIconButton>(),
        isNotNull,
      );

      for (var i = 0; i < 3; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final item = FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<HiveRailItem>();
        expect(item, isNotNull);
        expect(item!.label, destinations[i].label);
      }

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<HiveRailItem>(),
        isNull,
      );
      expect(
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<HiveSideRail>(),
        isNotNull,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final footerItem = FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<HiveRailItem>();
      expect(footerItem, isNotNull);
      expect(footerItem!.label, 'Settings');
    });
  });

  group('HiveSideRail section', () {
    Widget buildWithSection({
      bool expanded = false,
      bool pinned = false,
      int? badgeCount,
      String? semanticLabel,
      ValueChanged<bool>? onPinnedChanged,
      HiveRailSectionController? controller,
      bool disableAnimations = false,
      Widget? panelChild,
    }) {
      final rail = HiveSideRail(
        destinations: destinations,
        selectedIndex: 0,
        onSelected: (_) {},
        markLabel: 'Agentic Hive',
        expandLabel: 'Expand navigation',
        collapseLabel: 'Collapse navigation',
        initiallyExpanded: expanded,
        section: HiveRailSection(
          icon: HiveIcons.folder,
          label: 'Workspaces',
          title: 'Workspaces',
          badgeCount: badgeCount,
          semanticLabel: semanticLabel,
          pinned: pinned,
          onPinnedChanged: onPinnedChanged,
          controller: controller,
          child:
              panelChild ??
              ListView(
                children: <Widget>[
                  HiveButton(label: 'Panel Action', onPressed: () {}),
                ],
              ),
        ),
      );

      final child = Row(
        children: <Widget>[
          rail,
          const Expanded(child: SizedBox()),
        ],
      );

      return hiveTestApp(
        child: disableAnimations
            ? MediaQuery(
                data: const MediaQueryData(disableAnimations: true),
                child: child,
              )
            : child,
      );
    }

    testWidgets('renders section entry with badge excluded from semantics', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        buildWithSection(
          badgeCount: 2,
          semanticLabel: 'Workspaces, 2 active runs',
        ),
      );

      expect(
        find.bySemanticsLabel('Workspaces, 2 active runs'),
        findsOneWidget,
      );
      expect(find.text('2'), findsOneWidget);
      expect(find.bySemanticsLabel('2'), findsNothing);
      expect(find.text('Panel Action'), findsNothing);
    });

    testWidgets('click toggles unpinned panel and controller closes it', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final controller = HiveRailSectionController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(buildWithSection(controller: controller));

      await tester.tap(find.bySemanticsLabel('Workspaces'));
      await tester.pumpAndSettle();
      expect(find.text('Panel Action'), findsOneWidget);

      controller.close();
      await tester.pumpAndSettle();
      expect(find.text('Panel Action'), findsNothing);
    });

    testWidgets('hover opens after short and closes after medium', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildWithSection());

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);

      await gesture.moveTo(
        tester.getCenter(find.bySemanticsLabel('Workspaces')),
      );
      await tester.pump();
      expect(find.text('Panel Action'), findsNothing);

      // Motion short is 120ms.
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pumpAndSettle();
      expect(find.text('Panel Action'), findsOneWidget);

      // Move pointer away; closes after medium (220ms).
      await gesture.moveTo(const Offset(1000, 400));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Panel Action'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(find.text('Panel Action'), findsNothing);
    });

    testWidgets('respects MediaQuery.disableAnimations on hover', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildWithSection(disableAnimations: true));

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);

      await gesture.moveTo(
        tester.getCenter(find.bySemanticsLabel('Workspaces')),
      );
      await tester.pump();
      expect(find.text('Panel Action'), findsOneWidget);
    });

    testWidgets('Enter opens and focuses panel; Escape closes and returns', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildWithSection());

      // Tab past the toggle and 3 destinations to focus the section entry.
      for (var i = 0; i < 5; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      }
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Panel Action'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Panel Action'), findsNothing);
    });

    testWidgets('pinned panel stays open in layout and toggles via pin', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      bool? nextPinned;
      await tester.pumpWidget(
        buildWithSection(
          pinned: true,
          onPinnedChanged: (value) => nextPinned = value,
        ),
      );

      expect(find.text('Panel Action'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Unpin panel'));
      await tester.pump();
      expect(nextPinned, isFalse);
    });

    testWidgets(
      'expanded rail with section shows label, chevron, and excluded badge',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          buildWithSection(
            expanded: true,
            badgeCount: 2,
            semanticLabel: 'Workspaces, 2 active runs',
          ),
        );

        expect(find.text('Workspaces'), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (w) => w is HiveIcon && w.icon == HiveIcons.chevronRight,
          ),
          findsOneWidget,
        );
        expect(find.text('2'), findsOneWidget);
        expect(find.bySemanticsLabel('2'), findsNothing);
        expect(
          find.bySemanticsLabel('Workspaces, 2 active runs'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'moving pointer from entry into panel keeps unpinned panel open',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(buildWithSection());

        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: Offset.zero);
        addTearDown(gesture.removePointer);

        await gesture.moveTo(
          tester.getCenter(find.bySemanticsLabel('Workspaces')),
        );
        await tester.pump(const Duration(milliseconds: 150));
        await tester.pumpAndSettle();
        expect(find.text('Panel Action'), findsOneWidget);

        await gesture.moveTo(tester.getCenter(find.text('Panel Action')));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        expect(find.text('Panel Action'), findsOneWidget);
      },
    );

    testWidgets(
      'ArrowRight opens and focuses panel; Escape closes and returns focus',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(buildWithSection());

        // Tab past the toggle and 3 destinations to focus the section entry.
        for (var i = 0; i < 5; i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        }
        await tester.pump();
        final entryFocus = FocusManager.instance.primaryFocus;
        expect(entryFocus, isNotNull);

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
        expect(find.text('Panel Action'), findsOneWidget);
        expect(FocusManager.instance.primaryFocus, isNot(same(entryFocus)));

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('Panel Action'), findsNothing);
        expect(FocusManager.instance.primaryFocus, same(entryFocus));
      },
    );

    testWidgets('clicking outside closes unpinned panel', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildWithSection());

      await tester.tap(find.bySemanticsLabel('Workspaces'));
      await tester.pumpAndSettle();
      expect(find.text('Panel Action'), findsOneWidget);

      await tester.tapAt(const Offset(900, 400));
      await tester.pumpAndSettle();
      expect(find.text('Panel Action'), findsNothing);
    });

    testWidgets(
      'modal dialog opened from inside panel keeps unpinned panel open',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          buildWithSection(
            panelChild: ListView(
              children: <Widget>[
                Builder(
                  builder: (context) => HiveButton(
                    label: 'Open Dialog',
                    onPressed: () => showHiveDialog<void>(
                      context: context,
                      barrierLabel: 'Close',
                      builder: (dialogContext) => HiveDialog(
                        title: 'Confirm Action',
                        message: 'Dialog body',
                        actions: <Widget>[
                          HiveButton(
                            label: 'Dismiss',
                            onPressed: () => Navigator.of(dialogContext).pop(),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );

        await tester.tap(find.bySemanticsLabel('Workspaces'));
        await tester.pumpAndSettle();
        expect(find.text('Open Dialog'), findsOneWidget);

        await tester.tap(find.text('Open Dialog'));
        await tester.pumpAndSettle();
        expect(find.text('Confirm Action'), findsOneWidget);
        expect(find.text('Open Dialog'), findsOneWidget);

        // Move pointer outside and tap inside the dialog: panel stays open.
        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: const Offset(1000, 400));
        addTearDown(gesture.removePointer);
        await tester.tap(find.text('Dialog body'));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Confirm Action'), findsOneWidget);
        expect(find.text('Open Dialog'), findsOneWidget);

        // Dismiss dialog: panel remains open until closed normally.
        await tester.tap(find.text('Dismiss'));
        await tester.pumpAndSettle();
        expect(find.text('Confirm Action'), findsNothing);
        expect(find.text('Open Dialog'), findsOneWidget);
      },
    );

    testWidgets(
      'section entry is 40 px high, 4 px below last item, handles 99+ badge',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        for (final expanded in <bool>[false, true]) {
          await tester.pumpWidget(
            buildWithSection(expanded: expanded, badgeCount: 1000),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('99+'), findsOneWidget);

          final lastItemRect = tester.getRect(find.byType(HiveRailItem).last);
          final sectionRect = tester.getRect(
            find.bySemanticsLabel('Workspaces'),
          );
          expect(sectionRect.height, 40);
          expect(sectionRect.top - lastItemRect.bottom, 4);
        }
      },
    );
  });
}
