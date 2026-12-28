import 'dart:ui' show PointerDeviceKind;

import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/hive_test_harness.dart';

const _modelOptions = <HiveSelectOption<String>>[
  HiveSelectOption<String>(value: 'opus', label: 'Opus 4.6'),
  HiveSelectOption<String>(value: 'sonnet', label: 'Sonnet 4.5'),
  HiveSelectOption<String>(value: 'gpt5', label: 'GPT 5.2'),
];

void main() {
  group('HiveMenuPanel', () {
    testWidgets('hovering the trigger does not open the panel', (tester) async {
      await tester.pumpWidget(
        hiveTestApp(
          child: Align(
            alignment: Alignment.topLeft,
            child: HiveMenuPanel(
              children: <Widget>[
                const HiveMenuSectionHeader('MODEL'),
                HiveMenuItem(label: 'Harness', onPressed: () {}),
              ],
              builder: (context, open, toggle, focusNode) => HiveToolChip(
                label: 'Opus 4.6',
                semanticLabel: 'Model settings',
                open: open,
                focusNode: focusNode,
                onPressed: toggle,
              ),
            ),
          ),
        ),
      );

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(gesture.removePointer);
      await gesture.addPointer(location: Offset.zero);
      await tester.pump();
      await gesture.moveTo(tester.getCenter(find.byType(HiveToolChip)));
      await tester.pumpAndSettle();

      expect(find.text('MODEL'), findsNothing);
      expect(find.text('Harness'), findsNothing);
    });

    testWidgets(
      'click opens panel, focuses first row, and chip reports open + expanded',
      (tester) async {
        final handle = tester.ensureSemantics();
        await tester.pumpWidget(
          hiveTestApp(
            child: Align(
              alignment: Alignment.topLeft,
              child: HiveMenuPanel(
                children: <Widget>[
                  const HiveMenuSectionHeader('MODEL'),
                  const HiveMenuDivider(),
                  HiveMenuItem(label: 'First row', onPressed: () {}),
                  HiveMenuItem(label: 'Second row', onPressed: () {}),
                ],
                builder: (context, open, toggle, focusNode) => HiveToolChip(
                  label: 'Opus 4.6',
                  semanticLabel: 'Model settings',
                  open: open,
                  focusNode: focusNode,
                  onPressed: toggle,
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.byType(HiveToolChip));
        await tester.pumpAndSettle();

        expect(find.text('MODEL'), findsOneWidget);
        expect(find.text('First row'), findsOneWidget);

        final chip = tester.widget<HiveToolChip>(find.byType(HiveToolChip));
        expect(chip.open, isTrue);
        expect(
          tester.getSemantics(find.byType(HiveToolChip)),
          isSemantics(
            label: 'Model settings',
            hasExpandedState: true,
            isExpanded: true,
          ),
        );

        final firstRowCtx = tester.element(find.text('First row'));
        expect(Focus.of(firstRowCtx).hasPrimaryFocus, isTrue);
        handle.dispose();
      },
    );

    testWidgets(
      'Enter and Space on focused trigger open with first row focused',
      (tester) async {
        final controller = MenuController();
        await tester.pumpWidget(
          hiveTestApp(
            child: Align(
              alignment: Alignment.topLeft,
              child: HiveMenuPanel(
                controller: controller,
                children: <Widget>[
                  HiveMenuItem(label: 'First row', onPressed: () {}),
                ],
                builder: (context, open, toggle, focusNode) => HiveToolChip(
                  label: 'Opus 4.6',
                  semanticLabel: 'Model settings',
                  open: open,
                  focusNode: focusNode,
                  autofocus: true,
                  onPressed: toggle,
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(controller.isOpen, isTrue);
        expect(
          Focus.of(tester.element(find.text('First row'))).hasPrimaryFocus,
          isTrue,
        );

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(controller.isOpen, isFalse);

        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pumpAndSettle();
        expect(controller.isOpen, isTrue);
        expect(
          Focus.of(tester.element(find.text('First row'))).hasPrimaryFocus,
          isTrue,
        );
      },
    );

    testWidgets(
      'ArrowDown and ArrowUp move between rows skipping header and divider',
      (tester) async {
        await tester.pumpWidget(
          hiveTestApp(
            child: Align(
              alignment: Alignment.topLeft,
              child: HiveMenuPanel(
                children: <Widget>[
                  const HiveMenuSectionHeader('MODEL'),
                  HiveMenuItem(label: 'Row A', onPressed: () {}),
                  const HiveMenuDivider(),
                  HiveMenuItem(label: 'Row B', onPressed: () {}),
                ],
                builder: (context, open, toggle, focusNode) => HiveToolChip(
                  label: 'Opus 4.6',
                  semanticLabel: 'Model settings',
                  open: open,
                  focusNode: focusNode,
                  onPressed: toggle,
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.byType(HiveToolChip));
        await tester.pumpAndSettle();
        expect(
          Focus.of(tester.element(find.text('Row A'))).hasPrimaryFocus,
          isTrue,
        );

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        expect(
          Focus.of(tester.element(find.text('Row B'))).hasPrimaryFocus,
          isTrue,
        );

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pumpAndSettle();
        expect(
          Focus.of(tester.element(find.text('Row A'))).hasPrimaryFocus,
          isTrue,
        );
      },
    );

    testWidgets('ArrowRight opens submenu to the right of the row', (
      tester,
    ) async {
      await tester.pumpWidget(
        hiveTestApp(
          child: Align(
            alignment: Alignment.topLeft,
            child: HiveMenuPanel(
              children: <Widget>[
                HiveMenuSubmenu<String>(
                  label: 'Model',
                  value: 'Opus 4.6',
                  options: _modelOptions,
                  selected: 'opus',
                  onSelected: (_) {},
                ),
              ],
              builder: (context, open, toggle, focusNode) => HiveToolChip(
                label: 'Opus 4.6',
                semanticLabel: 'Model settings',
                open: open,
                focusNode: focusNode,
                onPressed: toggle,
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byType(HiveToolChip));
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();

      expect(find.text('Sonnet 4.5'), findsOneWidget);
      final rowRight = tester.getTopRight(find.text('Model')).dx;
      final submenuLeft = tester.getTopLeft(find.text('Sonnet 4.5')).dx;
      expect(submenuLeft, greaterThanOrEqualTo(rowRight - 1));
    });

    testWidgets(
      'Escape closes submenu first; second closes panel and refocuses trigger',
      (tester) async {
        FocusNode? capturedTriggerFocus;
        await tester.pumpWidget(
          hiveTestApp(
            child: Align(
              alignment: Alignment.topLeft,
              child: HiveMenuPanel(
                children: <Widget>[
                  HiveMenuSubmenu<String>(
                    label: 'Model',
                    value: 'Opus 4.6',
                    options: _modelOptions,
                    selected: 'opus',
                    onSelected: (_) {},
                  ),
                ],
                builder: (context, open, toggle, focusNode) {
                  capturedTriggerFocus = focusNode;
                  return HiveToolChip(
                    label: 'Opus 4.6',
                    semanticLabel: 'Model settings',
                    open: open,
                    focusNode: focusNode,
                    onPressed: toggle,
                  );
                },
              ),
            ),
          ),
        );

        await tester.tap(find.byType(HiveToolChip));
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
        expect(find.text('Sonnet 4.5'), findsOneWidget);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('Sonnet 4.5'), findsNothing);
        expect(find.text('Model'), findsOneWidget);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('Model'), findsNothing);
        expect(capturedTriggerFocus!.hasFocus, isTrue);
      },
    );

    testWidgets('ArrowLeft in submenu closes submenu and keeps main panel', (
      tester,
    ) async {
      await tester.pumpWidget(
        hiveTestApp(
          child: Align(
            alignment: Alignment.topLeft,
            child: HiveMenuPanel(
              children: <Widget>[
                HiveMenuSubmenu<String>(
                  label: 'Model',
                  value: 'Opus 4.6',
                  options: _modelOptions,
                  selected: 'opus',
                  onSelected: (_) {},
                ),
              ],
              builder: (context, open, toggle, focusNode) => HiveToolChip(
                label: 'Opus 4.6',
                semanticLabel: 'Model settings',
                open: open,
                focusNode: focusNode,
                onPressed: toggle,
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byType(HiveToolChip));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.text('Sonnet 4.5'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(find.text('Sonnet 4.5'), findsNothing);
      expect(find.text('Model'), findsOneWidget);
    });

    testWidgets('outside tap closes panel and restores focus to trigger', (
      tester,
    ) async {
      FocusNode? capturedTriggerFocus;
      await tester.pumpWidget(
        hiveTestApp(
          child: Align(
            alignment: Alignment.topLeft,
            child: HiveMenuPanel(
              children: <Widget>[
                HiveMenuItem(label: 'Harness', onPressed: () {}),
              ],
              builder: (context, open, toggle, focusNode) {
                capturedTriggerFocus = focusNode;
                return HiveToolChip(
                  label: 'Opus 4.6',
                  semanticLabel: 'Model settings',
                  open: open,
                  focusNode: focusNode,
                  onPressed: toggle,
                );
              },
            ),
          ),
        ),
      );

      await tester.tap(find.byType(HiveToolChip));
      await tester.pumpAndSettle();
      expect(find.text('Harness'), findsOneWidget);

      await tester.tapAt(const Offset(700, 500));
      await tester.pumpAndSettle();
      expect(find.text('Harness'), findsNothing);
      expect(capturedTriggerFocus!.hasFocus, isTrue);
    });

    testWidgets(
      'flips upward when trigger is at bottom-center; opens below at top',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        Widget buildAt(Alignment alignment, Key key) => hiveTestApp(
          child: Align(
            alignment: alignment,
            child: HiveMenuPanel(
              key: key,
              children: <Widget>[
                for (var i = 0; i < 6; i++)
                  HiveMenuItem(label: 'Option $i', onPressed: () {}),
              ],
              builder: (context, open, toggle, focusNode) => HiveToolChip(
                label: 'Opus 4.6',
                semanticLabel: 'Model settings',
                open: open,
                focusNode: focusNode,
                onPressed: toggle,
              ),
            ),
          ),
        );

        // Bottom-center: panel bottom <= trigger top.
        await tester.pumpWidget(
          buildAt(Alignment.bottomCenter, const ValueKey('b')),
        );
        await tester.tap(find.byType(HiveToolChip));
        await tester.pumpAndSettle();

        final triggerTop = tester.getTopLeft(find.byType(HiveToolChip)).dy;
        final panelBottom = tester.getBottomLeft(find.text('Option 5')).dy;
        expect(panelBottom, lessThanOrEqualTo(triggerTop));

        // Top-left: panel top >= trigger bottom.
        await tester.pumpWidget(
          buildAt(Alignment.topLeft, const ValueKey('t')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(HiveToolChip));
        await tester.pumpAndSettle();

        final triggerBottom = tester
            .getBottomLeft(find.byType(HiveToolChip))
            .dy;
        final panelTop = tester.getTopLeft(find.text('Option 0')).dy;
        expect(panelTop, greaterThanOrEqualTo(triggerBottom));
      },
    );

    testWidgets(
      'submenu search filters, preserves space, and shows emptyLabel',
      (tester) async {
        await tester.pumpWidget(
          hiveTestApp(
            child: Align(
              alignment: Alignment.topLeft,
              child: HiveMenuPanel(
                children: <Widget>[
                  HiveMenuSubmenu<String>(
                    label: 'Model',
                    value: 'Opus 4.6',
                    options: _modelOptions,
                    selected: 'opus',
                    searchHint: 'Search models',
                    emptyLabel: 'No models match',
                    onSelected: (_) {},
                  ),
                ],
                builder: (context, open, toggle, focusNode) => HiveToolChip(
                  label: 'Opus 4.6',
                  semanticLabel: 'Model settings',
                  open: open,
                  focusNode: focusNode,
                  onPressed: toggle,
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.byType(HiveToolChip));
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField), 'opus');
        await tester.pumpAndSettle();
        expect(find.text('Opus 4.6'), findsWidgets);
        expect(find.text('Sonnet 4.5'), findsNothing);

        // Typing 'gpt 5' keeps the space and filters to GPT 5.2.
        await tester.tap(find.byType(TextField));
        await tester.pump();
        await tester.enterText(find.byType(TextField), 'gpt 5');
        await tester.pumpAndSettle();
        expect(find.text('GPT 5.2'), findsOneWidget);
        expect(find.text('Sonnet 4.5'), findsNothing);

        // ArrowLeft inside the search field should keep the submenu open.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pumpAndSettle();
        expect(find.text('GPT 5.2'), findsOneWidget);

        await tester.enterText(find.byType(TextField), 'zzz');
        await tester.pumpAndSettle();
        expect(find.text('No models match'), findsOneWidget);
      },
    );

    testWidgets(
      'loading submenu shows HiveSpinner and loadingLabel without options',
      (tester) async {
        await tester.pumpWidget(
          hiveTestApp(
            child: Align(
              alignment: Alignment.topLeft,
              child: HiveMenuPanel(
                children: <Widget>[
                  HiveMenuSubmenu<String>(
                    label: 'Model',
                    loading: true,
                    loadingLabel: 'Loading models…',
                    options: _modelOptions,
                    onSelected: (_) {},
                  ),
                ],
                builder: (context, open, toggle, focusNode) => HiveToolChip(
                  label: 'Opus 4.6',
                  semanticLabel: 'Model settings',
                  open: open,
                  focusNode: focusNode,
                  onPressed: toggle,
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.byType(HiveToolChip));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.byType(HiveSpinner), findsOneWidget);
        expect(find.text('Loading models…'), findsOneWidget);
        expect(find.text('Sonnet 4.5'), findsNothing);
      },
    );

    testWidgets(
      'errorText + onRetry calls onRetry once and keeps submenu open',
      (tester) async {
        var retries = 0;
        await tester.pumpWidget(
          hiveTestApp(
            child: Align(
              alignment: Alignment.topLeft,
              child: HiveMenuPanel(
                children: <Widget>[
                  HiveMenuSubmenu<String>(
                    label: 'Model',
                    errorText: 'Failed to load models',
                    retryLabel: 'Retry',
                    onRetry: () => retries++,
                    onSelected: (_) {},
                  ),
                ],
                builder: (context, open, toggle, focusNode) => HiveToolChip(
                  label: 'Opus 4.6',
                  semanticLabel: 'Model settings',
                  open: open,
                  focusNode: focusNode,
                  onPressed: toggle,
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.byType(HiveToolChip));
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();

        expect(find.text('Failed to load models'), findsOneWidget);
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        expect(retries, 1);
        expect(find.text('Retry'), findsOneWidget);
      },
    );

    testWidgets(
      'free text submits on Enter and freeTextLabel row; blank calls nothing',
      (tester) async {
        final submitted = <String>[];
        await tester.pumpWidget(
          hiveTestApp(
            child: Align(
              alignment: Alignment.topLeft,
              child: HiveMenuPanel(
                children: <Widget>[
                  HiveMenuSubmenu<String>(
                    label: 'Model',
                    options: _modelOptions,
                    searchHint: 'Search models',
                    onFreeText: submitted.add,
                    freeTextLabel: (q) => 'Use "$q"',
                    onSelected: (_) {},
                  ),
                ],
                builder: (context, open, toggle, focusNode) => HiveToolChip(
                  label: 'Opus 4.6',
                  semanticLabel: 'Model settings',
                  open: open,
                  focusNode: focusNode,
                  onPressed: toggle,
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.byType(HiveToolChip));
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();

        // Blank query does nothing on submit.
        await tester.enterText(find.byType(TextField), '   ');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(submitted, isEmpty);

        // Submit 'my-model' via Enter.
        await tester.enterText(find.byType(TextField), 'my-model');
        await tester.pumpAndSettle();
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(submitted, <String>['my-model']);

        // Reopen and tap the freeTextLabel row.
        await tester.tap(find.byType(HiveToolChip));
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField), 'my-model');
        await tester.pumpAndSettle();
        await tester.tap(find.text('Use "my-model"'));
        await tester.pumpAndSettle();
        expect(submitted, <String>['my-model', 'my-model']);
      },
    );

    testWidgets(
      'disabled row has tooltip + hint; switch and segmented honor onChanged',
      (tester) async {
        final handle = tester.ensureSemantics();
        var switchValue = false;
        var effort = 'medium';

        await tester.pumpWidget(
          hiveTestApp(
            child: Align(
              alignment: Alignment.topLeft,
              child: StatefulBuilder(
                builder: (context, setState) => HiveMenuPanel(
                  children: <Widget>[
                    const HiveMenuItem(
                      label: 'Locked item',
                      disabledReason: 'Cannot change while a turn is running',
                    ),
                    HiveMenuSwitchRow(
                      label: 'Full permissions',
                      value: switchValue,
                      onChanged: (v) => setState(() => switchValue = v),
                    ),
                    HiveMenuSegmentedRow<String>(
                      label: 'Effort',
                      segments: const <HiveSegment<String>>[
                        HiveSegment<String>(value: 'low', label: 'Low'),
                        HiveSegment<String>(value: 'medium', label: 'Medium'),
                        HiveSegment<String>(value: 'high', label: 'High'),
                      ],
                      selected: effort,
                      onChanged: (v) => setState(() => effort = v),
                    ),
                  ],
                  builder: (context, open, toggle, focusNode) => HiveToolChip(
                    label: 'Opus 4.6',
                    semanticLabel: 'Model settings',
                    open: open,
                    focusNode: focusNode,
                    onPressed: toggle,
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.byType(HiveToolChip));
        await tester.pumpAndSettle();

        // Disabled row tooltip and semantics hint.
        final tooltip = tester.widget<Tooltip>(find.byType(Tooltip));
        expect(tooltip.message, 'Cannot change while a turn is running');
        expect(
          tester.getSemantics(find.text('Locked item')),
          isSemantics(hint: 'Cannot change while a turn is running'),
        );
        await tester.tap(find.text('Locked item'));
        await tester.pumpAndSettle();
        expect(find.text('Locked item'), findsOneWidget);

        // Switch row toggles.
        await tester.tap(find.byType(HiveSwitch));
        await tester.pumpAndSettle();
        expect(switchValue, isTrue);

        // Segmented row changes selection.
        await tester.tap(find.text('High'));
        await tester.pumpAndSettle();
        expect(effort, 'high');

        handle.dispose();
      },
    );

    testWidgets(
      'HiveMenuItem closeOnActivate: false keeps panel open; default closes it',
      (tester) async {
        var staysOpenCount = 0;
        var closesCount = 0;
        await tester.pumpWidget(
          hiveTestApp(
            child: Align(
              alignment: Alignment.topLeft,
              child: HiveMenuPanel(
                children: <Widget>[
                  HiveMenuItem(
                    label: 'Stay open',
                    closeOnActivate: false,
                    onPressed: () => staysOpenCount++,
                  ),
                  HiveMenuItem(
                    label: 'Close me',
                    onPressed: () => closesCount++,
                  ),
                ],
                builder: (context, open, toggle, focusNode) => HiveToolChip(
                  label: 'Workspace',
                  semanticLabel: 'Workspace',
                  open: open,
                  focusNode: focusNode,
                  onPressed: toggle,
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.byType(HiveToolChip));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Stay open'));
        await tester.pumpAndSettle();
        expect(staysOpenCount, 1);
        expect(find.text('Close me'), findsOneWidget);

        await tester.tap(find.text('Close me'));
        await tester.pumpAndSettle();
        expect(closesCount, 1);
        expect(find.text('Close me'), findsNothing);
      },
    );

    testWidgets(
      'HiveMenuSubmenu closeOnActivate: false keeps the menu open after an '
      'option and after free text',
      (tester) async {
        var model = 'opus';
        await tester.pumpWidget(
          hiveTestApp(
            child: Align(
              alignment: Alignment.topLeft,
              child: StatefulBuilder(
                builder: (context, setState) => HiveMenuPanel(
                  children: <Widget>[
                    HiveMenuSubmenu<String>(
                      label: 'Model',
                      value: model,
                      options: _modelOptions,
                      selected: model,
                      closeOnActivate: false,
                      searchHint: 'Search models',
                      onSelected: (v) => setState(() => model = v),
                      onFreeText: (v) => setState(() => model = v),
                      freeTextLabel: (q) => 'Use "$q"',
                    ),
                  ],
                  builder: (context, open, toggle, focusNode) => HiveToolChip(
                    label: 'Settings',
                    semanticLabel: 'Model settings',
                    open: open,
                    focusNode: focusNode,
                    onPressed: toggle,
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.byType(HiveToolChip));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sonnet 4.5'));
        await tester.pumpAndSettle();
        expect(model, 'sonnet');
        expect(find.text('Sonnet 4.5'), findsOneWidget);

        await tester.enterText(find.byType(TextField), 'my-model');
        await tester.pumpAndSettle();
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(model, 'my-model');
        expect(find.text('Use "my-model"'), findsNothing);
        expect(find.text('Sonnet 4.5'), findsOneWidget);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('Sonnet 4.5'), findsNothing);
        expect(find.text('Model'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('Model'), findsNothing);
      },
    );

    testWidgets(
      'HiveMenuOptions lists choices in the panel for the keyboard and closes '
      'on choice',
      (tester) async {
        FocusNode? triggerFocus;
        String? picked;
        await tester.pumpWidget(
          hiveTestApp(
            child: Align(
              alignment: Alignment.topLeft,
              child: HiveMenuPanel(
                children: <Widget>[
                  HiveMenuOptions<String>(
                    options: _modelOptions,
                    selected: 'opus',
                    onSelected: (v) => picked = v,
                  ),
                ],
                builder: (context, open, toggle, focusNode) {
                  triggerFocus = focusNode;
                  return HiveToolChip(
                    label: 'Opus 4.6',
                    semanticLabel: 'Model',
                    open: open,
                    focusNode: focusNode,
                    onPressed: toggle,
                  );
                },
              ),
            ),
          ),
        );

        triggerFocus!.requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();

        expect(picked, 'sonnet');
        expect(find.text('Sonnet 4.5'), findsNothing);
        expect(triggerFocus!.hasFocus, isTrue);
      },
    );

    testWidgets('Escape closes a panel whose rows are all disabled', (
      tester,
    ) async {
      await tester.pumpWidget(
        hiveTestApp(
          child: Align(
            alignment: Alignment.topLeft,
            child: HiveMenuPanel(
              children: const <Widget>[
                HiveMenuItem(label: 'Locked', disabledReason: 'Turn running'),
              ],
              builder: (context, open, toggle, focusNode) => HiveToolChip(
                label: 'High',
                semanticLabel: 'Effort',
                open: open,
                focusNode: focusNode,
                onPressed: toggle,
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byType(HiveToolChip));
      await tester.pumpAndSettle();
      expect(find.text('Locked'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Locked'), findsNothing);
    });

    testWidgets(
      'meets textContrastGuideline with panel and submenu open in dark/light',
      (tester) async {
        for (final theme in <ThemeData>[HiveTheme.dark(), HiveTheme.light()]) {
          final handle = tester.ensureSemantics();
          await tester.pumpWidget(
            hiveTestApp(
              theme: theme,
              child: Align(
                alignment: Alignment.topLeft,
                child: HiveMenuPanel(
                  children: <Widget>[
                    const HiveMenuSectionHeader('MODEL'),
                    HiveMenuSubmenu<String>(
                      label: 'Model',
                      value: 'Opus 4.6',
                      options: _modelOptions,
                      selected: 'opus',
                      onSelected: (_) {},
                    ),
                  ],
                  builder: (context, open, toggle, focusNode) => HiveToolChip(
                    label: 'Opus 4.6',
                    semanticLabel: 'Model settings',
                    open: open,
                    focusNode: focusNode,
                    onPressed: toggle,
                  ),
                ),
              ),
            ),
          );

          await tester.tap(find.byType(HiveToolChip));
          await tester.pumpAndSettle();
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
          await tester.pumpAndSettle();

          await expectLater(tester, meetsGuideline(textContrastGuideline));
          handle.dispose();
        }
      },
    );

    testWidgets('submenu row right inset equals left inset', (tester) async {
      late double space2;
      await tester.pumpWidget(
        hiveTestApp(
          child: Builder(
            builder: (context) {
              space2 = context.hiveSpacing.space2;
              return Align(
                alignment: Alignment.topLeft,
                child: HiveMenuPanel(
                  children: <Widget>[
                    HiveMenuItem(
                      label: 'Item',
                      selected: true,
                      onPressed: () {},
                    ),
                    HiveMenuSubmenu<String>(
                      label: 'Model',
                      value: 'Opus 4.6',
                      options: _modelOptions,
                      selected: 'opus',
                      onSelected: (_) {},
                    ),
                  ],
                  builder: (context, open, toggle, focusNode) => HiveToolChip(
                    label: 'Opus 4.6',
                    semanticLabel: 'Model settings',
                    open: open,
                    focusNode: focusNode,
                    onPressed: toggle,
                  ),
                ),
              );
            },
          ),
        ),
      );

      await tester.tap(find.byType(HiveToolChip));
      await tester.pumpAndSettle();

      final submenuRect = tester.getRect(find.byType(SubmenuButton));
      final labelRect = tester.getRect(find.text('Model'));
      final chevronRect = tester.getRect(
        find.descendant(
          of: find.byType(SubmenuButton),
          matching: find.byType(HiveIcon),
        ),
      );
      final checkRect = tester.getRect(
        find.descendant(
          of: find.byType(MenuItemButton),
          matching: find.byType(HiveIcon),
        ),
      );

      final leftInset = labelRect.left - submenuRect.left;
      final rightInset = submenuRect.right - chevronRect.right;

      expect(leftInset, closeTo(space2, 0.5));
      expect(rightInset, closeTo(leftInset, 0.5));
      expect(chevronRect.right, closeTo(checkRect.right, 0.5));
    });

    testWidgets(
      'updatingLabel shows liveRegion non-focusable footer while options '
      'remain selectable',
      (tester) async {
        final handle = tester.ensureSemantics();
        String? picked;
        await tester.pumpWidget(
          hiveTestApp(
            child: Align(
              alignment: Alignment.topLeft,
              child: HiveMenuPanel(
                children: <Widget>[
                  HiveMenuSubmenu<String>(
                    label: 'Model',
                    value: 'Opus 4.6',
                    options: _modelOptions,
                    selected: 'opus',
                    updatingLabel: 'Updating models…',
                    onSelected: (v) => picked = v,
                  ),
                ],
                builder: (context, open, toggle, focusNode) => HiveToolChip(
                  label: 'Opus 4.6',
                  semanticLabel: 'Model settings',
                  open: open,
                  focusNode: focusNode,
                  onPressed: toggle,
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.byType(HiveToolChip));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.text('Updating models…'), findsOneWidget);
        expect(find.text('Sonnet 4.5'), findsOneWidget);

        final footerSemantics = tester.getSemantics(
          find.text('Updating models…'),
        );
        expect(footerSemantics.flagsCollection.isLiveRegion, isTrue);

        // ArrowDown from each option never focuses the footer.
        for (var i = 0; i < _modelOptions.length + 2; i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pump();
          final footerCtx = tester.element(find.text('Updating models…'));
          expect(Focus.maybeOf(footerCtx)?.hasFocus ?? false, isFalse);
        }

        // Tab also never focuses the footer.
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(
          Focus.maybeOf(tester.element(find.text('Updating models…')))
                  ?.hasFocus ??
              false,
          isFalse,
        );

        await tester.tap(find.text('Sonnet 4.5'));
        await tester.pump();
        expect(picked, 'sonnet');
        handle.dispose();
      },
    );

    testWidgets(
      'errorText with non-empty options keeps options selectable and renders '
      'error + retry below',
      (tester) async {
        String? picked;
        var retried = 0;
        await tester.pumpWidget(
          hiveTestApp(
            child: Align(
              alignment: Alignment.topLeft,
              child: HiveMenuPanel(
                children: <Widget>[
                  HiveMenuSubmenu<String>(
                    label: 'Model',
                    value: 'Opus 4.6',
                    options: _modelOptions,
                    selected: 'opus',
                    searchHint: 'Search models',
                    errorText: 'Could not refresh catalog',
                    retryLabel: 'Retry',
                    onRetry: () => retried++,
                    onSelected: (v) => picked = v,
                  ),
                ],
                builder: (context, open, toggle, focusNode) => HiveToolChip(
                  label: 'Opus 4.6',
                  semanticLabel: 'Model settings',
                  open: open,
                  focusNode: focusNode,
                  onPressed: toggle,
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.byType(HiveToolChip));
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();

        expect(find.text('Opus 4.6'), findsWidgets);
        expect(find.text('Sonnet 4.5'), findsOneWidget);
        expect(find.text('Could not refresh catalog'), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);

        // Error appears below the last option.
        final lastOptionBottom = tester.getBottomLeft(find.text('GPT 5.2')).dy;
        final errorTop = tester
            .getTopLeft(find.text('Could not refresh catalog'))
            .dy;
        expect(errorTop, greaterThanOrEqualTo(lastOptionBottom));

        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(retried, 1);

        await tester.tap(find.text('Sonnet 4.5'));
        await tester.pumpAndSettle();
        expect(picked, 'sonnet');
      },
    );

    testWidgets(
      'errorText with empty options hides options and shows error + retry',
      (tester) async {
        var retried = 0;
        await tester.pumpWidget(
          hiveTestApp(
            child: Align(
              alignment: Alignment.topLeft,
              child: HiveMenuPanel(
                children: <Widget>[
                  HiveMenuSubmenu<String>(
                    label: 'Model',
                    options: const <HiveSelectOption<String>>[],
                    errorText: 'Could not reach catalog',
                    retryLabel: 'Retry',
                    onRetry: () => retried++,
                  ),
                ],
                builder: (context, open, toggle, focusNode) => HiveToolChip(
                  label: 'Model',
                  semanticLabel: 'Model settings',
                  open: open,
                  focusNode: focusNode,
                  onPressed: toggle,
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.byType(HiveToolChip));
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();

        expect(find.text('Could not reach catalog'), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(retried, 1);
      },
    );
  });
}
