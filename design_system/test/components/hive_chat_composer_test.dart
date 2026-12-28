import 'dart:ui' show Tristate;

import 'package:design_system/design_system.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/hive_test_harness.dart';

void _noop() {}

void main() {
  group('HiveChatComposer', () {
    testWidgets('(a) 800px centered on 1400px surface; shrinks to 600px', (
      tester,
    ) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.binding.setSurfaceSize(const Size(1400, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        hiveTestApp(
          child: HiveChatComposer(
            controller: controller,
            semanticLabel: 'Message input',
            action: const HiveChatComposerSend(
              semanticLabel: 'Send',
              tooltip: 'Send message',
              onPressed: _noop,
            ),
          ),
        ),
      );

      final cardFinder = find.byType(DecoratedBox).first;
      final rect1400 = tester.getRect(cardFinder);
      expect(rect1400.width, 800);
      expect(rect1400.center.dx, closeTo(700, 0.5));

      await tester.binding.setSurfaceSize(const Size(600, 600));
      await tester.pump();

      final rect600 = tester.getRect(cardFinder);
      expect(rect600.width, 600);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      '(b) surface1 card, radiusCard, borderSubtle hairline, borderless field',
      (tester) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        const colors = HiveColors.dark;
        const radii = HiveRadii.standard;
        const elevation = HiveElevation.dark;

        await tester.pumpWidget(
          hiveTestApp(
            child: HiveChatComposer(
              controller: controller,
              semanticLabel: 'Message input',
              action: const HiveChatComposerSend(
                semanticLabel: 'Send',
                tooltip: 'Send message',
                onPressed: _noop,
              ),
            ),
          ),
        );

        final decoratedBoxes = tester.widgetList<DecoratedBox>(
          find.descendant(
            of: find.byType(HiveChatComposer),
            matching: find.byType(DecoratedBox),
          ),
        );
        final cardDecoration = decoratedBoxes
            .map((box) => box.decoration)
            .whereType<ShapeDecoration>()
            .firstWhere((d) => d.color == colors.surface1);

        expect(cardDecoration.color, colors.surface1);
        expect(
          cardDecoration.shape,
          RoundedRectangleBorder(
            borderRadius: radii.card,
            side: BorderSide(
              color: colors.borderSubtle,
              width: elevation.hairline,
            ),
          ),
        );

        final hasSurface3Frame = decoratedBoxes
            .map((box) => box.decoration)
            .whereType<ShapeDecoration>()
            .any((d) => d.color == colors.surface3);
        expect(hasSurface3Frame, isFalse);

        final textField = tester.widget<TextField>(find.byType(TextField));
        expect(textField.decoration?.border, InputBorder.none);
        expect(textField.decoration?.filled, isNot(true));
      },
    );

    testWidgets('(c) min height 64, grows with 5 lines, caps at 8 lines', (
      tester,
    ) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        hiveTestApp(
          child: HiveChatComposer(
            controller: controller,
            semanticLabel: 'Message input',
            action: const HiveChatComposerSend(
              semanticLabel: 'Send',
              tooltip: 'Send message',
              onPressed: _noop,
            ),
          ),
        ),
      );

      final textAreaFinder = find
          .ancestor(
            of: find.byType(TextField),
            matching: find.byType(ConstrainedBox),
          )
          .first;
      final emptyHeight = tester.getSize(textAreaFinder).height;
      expect(emptyHeight, greaterThanOrEqualTo(64));

      controller.text = 'a\nb\nc\nd\ne';
      await tester.pump();
      final fiveLineHeight = tester.getSize(textAreaFinder).height;
      expect(fiveLineHeight, greaterThan(emptyHeight));

      controller.text = List<String>.generate(8, (i) => 'line $i').join('\n');
      await tester.pump();
      final eightLineHeight = tester.getSize(textAreaFinder).height;

      controller.text = List<String>.generate(20, (i) => 'line $i').join('\n');
      await tester.pump();
      final twentyLineHeight = tester.getSize(textAreaFinder).height;
      expect(twentyLineHeight, eightLineHeight);
    });

    testWidgets(
      '(d) attachment Wrap absent when empty and present with chips',
      (tester) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          hiveTestApp(
            child: HiveChatComposer(
              controller: controller,
              semanticLabel: 'Message input',
              action: const HiveChatComposerSend(
                semanticLabel: 'Send',
                tooltip: 'Send message',
                onPressed: _noop,
              ),
            ),
          ),
        );

        expect(
          find.descendant(
            of: find.byType(HiveChatComposer),
            matching: find.byType(Wrap),
          ),
          findsNothing,
        );

        await tester.pumpWidget(
          hiveTestApp(
            child: HiveChatComposer(
              controller: controller,
              semanticLabel: 'Message input',
              attachments: const <HiveAttachmentCard>[
                HiveAttachmentCard.video(
                  fileName: 'login-bug.mp4',
                  removeSemanticLabel: 'Remove login-bug.mp4',
                  onRemoved: _noop,
                ),
                HiveAttachmentCard.file(
                  fileName: 'spec.md',
                  removeSemanticLabel: 'Remove spec.md',
                  onRemoved: _noop,
                ),
              ],
              action: const HiveChatComposerSend(
                semanticLabel: 'Send',
                tooltip: 'Send message',
                onPressed: _noop,
              ),
            ),
          ),
        );

        expect(
          find.descendant(
            of: find.byType(HiveChatComposer),
            matching: find.byType(Wrap),
          ),
          findsOneWidget,
        );
        expect(find.bySubtype<HiveAttachmentCard>(), findsNWidgets(2));
      },
    );

    testWidgets(
      '(e) toolbar slots vertically centered with 40x40 rightmost Send button',
      (tester) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);

        await tester.binding.setSurfaceSize(const Size(1000, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          hiveTestApp(
            child: HiveChatComposer(
              controller: controller,
              semanticLabel: 'Message input',
              toolbar: const <Widget>[
                HiveToolChip(
                  label: 'Attach',
                  semanticLabel: 'Attach',
                  icon: HiveIcons.add,
                  showChevron: false,
                  onPressed: _noop,
                ),
                HiveToolChip(
                  label: 'Claude Code',
                  semanticLabel: 'Model',
                  icon: HiveIcons.model,
                  onPressed: _noop,
                ),
              ],
              action: const HiveChatComposerSend(
                semanticLabel: 'Send',
                tooltip: 'Send message',
                onPressed: _noop,
              ),
            ),
          ),
        );

        final sendFinder = find.byType(HiveIconButton);
        final sendRect = tester.getRect(sendFinder);
        expect(sendRect.size, const Size(40, 40));

        final chipFinders = find.byType(HiveToolChip);
        expect(chipFinders, findsNWidgets(2));
        for (var i = 0; i < 2; i++) {
          final chipRect = tester.getRect(chipFinders.at(i));
          expect(chipRect.center.dy, closeTo(sendRect.center.dy, 0.5));
          expect(chipRect.right, lessThan(sendRect.left));
        }
      },
    );

    testWidgets(
      '(f) disabled Send with null onPressed blocks tap and disabledReason',
      (tester) async {
        final handle = tester.ensureSemantics();
        final controller = TextEditingController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          hiveTestApp(
            child: HiveChatComposer(
              controller: controller,
              semanticLabel: 'Message input',
              action: const HiveChatComposerSend(
                semanticLabel: 'Send',
                tooltip: 'Send message',
                disabledReason: 'Type a message to send',
              ),
            ),
          ),
        );

        await tester.tap(find.byType(HiveIconButton));
        await tester.pump();

        final semantics = tester.getSemantics(find.bySemanticsLabel('Send'));
        expect(semantics.label, 'Send');
        expect(semantics.hint, 'Type a message to send');
        expect(semantics.flagsCollection.isEnabled, Tristate.isFalse);
        handle.dispose();
      },
    );

    testWidgets('(g) ready Send calls onPressed and shows tooltip on hover', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      var tapped = 0;

      await tester.pumpWidget(
        hiveTestApp(
          child: HiveChatComposer(
            controller: controller,
            semanticLabel: 'Message input',
            action: HiveChatComposerSend(
              semanticLabel: 'Send',
              tooltip: 'Send message',
              onPressed: () => tapped++,
            ),
          ),
        ),
      );

      final semantics = tester.getSemantics(find.byType(HiveIconButton));
      expect(semantics.label, 'Send');
      expect(semantics.flagsCollection.isEnabled, Tristate.isTrue);

      await tester.tap(find.byType(HiveIconButton));
      await tester.pump();
      expect(tapped, 1);

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer();
      await gesture.moveTo(tester.getCenter(find.byType(HiveIconButton)));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Send message'), findsOneWidget);
      await gesture.removePointer();
      handle.dispose();
    });

    testWidgets('(h) sending busy shows HiveSpinner and blocks activation', (
      tester,
    ) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      var tapped = 0;

      await tester.pumpWidget(
        hiveTestApp(
          child: HiveChatComposer(
            controller: controller,
            semanticLabel: 'Message input',
            action: HiveChatComposerSend(
              semanticLabel: 'Send',
              tooltip: 'Send message',
              onPressed: () => tapped++,
              busy: true,
            ),
          ),
        ),
      );

      expect(find.byType(HiveSpinner), findsOneWidget);
      await tester.tap(find.byType(HiveIconButton));
      await tester.tap(find.byType(HiveIconButton));
      await tester.pump();
      expect(tapped, 0);
      expect(find.byType(HiveTooltip), findsNothing);
    });

    testWidgets('(i) Stop shows stop semantics and calls onPressed', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      var stopped = 0;

      await tester.pumpWidget(
        hiveTestApp(
          child: HiveChatComposer(
            controller: controller,
            semanticLabel: 'Message input',
            action: HiveChatComposerStop(
              semanticLabel: 'Stop',
              tooltip: 'Stop response',
              onPressed: () => stopped++,
            ),
          ),
        ),
      );

      final semantics = tester.getSemantics(find.byType(HiveIconButton));
      expect(semantics.label, 'Stop');
      final button = tester.widget<HiveIconButton>(find.byType(HiveIconButton));
      expect(button.icon, HiveIcons.stop);

      await tester.tap(find.byType(HiveIconButton));
      await tester.pump();
      expect(stopped, 1);
      handle.dispose();
    });

    testWidgets('(j) Stop busy shows HiveSpinner and blocks activation', (
      tester,
    ) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      var stopped = 0;

      await tester.pumpWidget(
        hiveTestApp(
          child: HiveChatComposer(
            controller: controller,
            semanticLabel: 'Message input',
            action: HiveChatComposerStop(
              semanticLabel: 'Stop',
              tooltip: 'Stop response',
              onPressed: () => stopped++,
              busy: true,
            ),
          ),
        ),
      );

      expect(find.byType(HiveSpinner), findsOneWidget);
      await tester.tap(find.byType(HiveIconButton));
      await tester.pump();
      expect(stopped, 0);
    });

    testWidgets('(k) rebuilding Send -> Stop -> Send keeps text and focus', (
      tester,
    ) async {
      final controller = TextEditingController(text: 'Draft prompt');
      addTearDown(controller.dispose);
      final focusNode = FocusNode();
      addTearDown(focusNode.dispose);

      Widget buildWith(HiveChatComposerAction action) => hiveTestApp(
        child: HiveChatComposer(
          controller: controller,
          focusNode: focusNode,
          semanticLabel: 'Message input',
          action: action,
        ),
      );

      await tester.pumpWidget(
        buildWith(
          const HiveChatComposerSend(
            semanticLabel: 'Send',
            tooltip: 'Send message',
            onPressed: _noop,
          ),
        ),
      );
      focusNode.requestFocus();
      await tester.pump();
      expect(focusNode.hasFocus, isTrue);

      await tester.pumpWidget(
        buildWith(
          const HiveChatComposerStop(
            semanticLabel: 'Stop',
            tooltip: 'Stop response',
            onPressed: _noop,
          ),
        ),
      );
      await tester.pump();
      expect(controller.text, 'Draft prompt');
      expect(focusNode.hasFocus, isTrue);

      await tester.pumpWidget(
        buildWith(
          const HiveChatComposerSend(
            semanticLabel: 'Send',
            tooltip: 'Send message',
            onPressed: _noop,
          ),
        ),
      );
      await tester.pump();
      expect(controller.text, 'Draft prompt');
      expect(focusNode.hasFocus, isTrue);
    });

    testWidgets('(l) enabled: false disables TextField', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        hiveTestApp(
          child: HiveChatComposer(
            controller: controller,
            semanticLabel: 'Message input',
            enabled: false,
            action: const HiveChatComposerSend(
              semanticLabel: 'Send',
              tooltip: 'Send message',
              onPressed: _noop,
              busy: true,
            ),
          ),
        ),
      );

      final textField = tester.widget<TextField>(find.byType(TextField));
      expect(textField.enabled, isFalse);
    });

    testWidgets(
      '(m) 1.5x text scale keeps toolbar on one row and truncates chips',
      (tester) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);

        for (final width in <double>[800, 600]) {
          await tester.binding.setSurfaceSize(Size(width, 600));
          await tester.pumpWidget(
            hiveTestApp(
              child: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
                child: HiveChatComposer(
                  controller: controller,
                  semanticLabel: 'Message input',
                  toolbar: const <Widget>[
                    HiveToolChip(
                      label: 'Attach files or images to prompt',
                      semanticLabel: 'Attach',
                      icon: HiveIcons.add,
                      showChevron: false,
                      onPressed: _noop,
                    ),
                    HiveToolChip(
                      label: 'Claude Code · Opus 4.6 · High effort',
                      semanticLabel: 'Model',
                      icon: HiveIcons.model,
                      onPressed: _noop,
                    ),
                    HiveToolChip(
                      label: 'agentic-hive-workspace-long-name',
                      semanticLabel: 'Workspace',
                      icon: HiveIcons.folder,
                      onPressed: _noop,
                    ),
                  ],
                  action: const HiveChatComposerSend(
                    semanticLabel: 'Send',
                    tooltip: 'Send message',
                    onPressed: _noop,
                  ),
                ),
              ),
            ),
          );

          expect(tester.takeException(), isNull);

          final sendCenterY = tester.getCenter(find.byType(HiveIconButton)).dy;
          final chips = find.byType(HiveToolChip);
          expect(chips, findsNWidgets(3));
          for (var i = 0; i < 3; i++) {
            expect(tester.getCenter(chips.at(i)).dy, closeTo(sendCenterY, 0.5));
            final textFinder = find.descendant(
              of: chips.at(i),
              matching: find.byType(Text),
            );
            final renderParagraph = tester.renderObject(textFinder);
            expect((renderParagraph as dynamic).didExceedMaxLines, isTrue);
          }
        }
        await tester.binding.setSurfaceSize(null);
      },
    );

    testWidgets(
      '(m2) collapsible controls become icons before another label truncates',
      (tester) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        const model = 'Claude Opus 4.6 (1M context)';

        final seen = <(bool collapsed, bool modelCut)>{};
        for (var width = 820.0; width >= 260; width -= 20) {
          await tester.binding.setSurfaceSize(Size(width, 600));
          await tester.pumpWidget(
            hiveTestApp(
              child: HiveChatComposer(
                controller: controller,
                semanticLabel: 'Message input',
                toolbar: const <Widget>[
                  HiveIconButton(
                    icon: HiveIcons.add,
                    semanticLabel: 'Attach files',
                    size: HiveButtonSize.small,
                    onPressed: _noop,
                  ),
                  HiveToolChip(
                    label: model,
                    semanticLabel: 'Model settings',
                    icon: HiveIcons.model,
                    capped: false,
                    onPressed: _noop,
                  ),
                  HiveToolbarCollapsible(
                    child: HiveToolChip(
                      label: 'High',
                      semanticLabel: 'Effort',
                      icon: HiveIcons.effort,
                      onPressed: _noop,
                    ),
                  ),
                  HiveToolbarCollapsible(
                    child: HiveToolChip(
                      label: 'Reviewer',
                      semanticLabel: 'Agent',
                      icon: HiveIcons.agents,
                      onPressed: _noop,
                    ),
                  ),
                ],
                action: const HiveChatComposerSend(
                  semanticLabel: 'Send',
                  tooltip: 'Send message',
                  onPressed: _noop,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final collapsed =
              find.text('High').evaluate().isEmpty &&
              find.text('Reviewer').evaluate().isEmpty;
          final modelText = find.text(model);
          final modelCut =
              modelText.evaluate().isEmpty ||
              tester.renderObject<RenderParagraph>(modelText).didExceedMaxLines;
          if (modelCut) expect(collapsed, isTrue, reason: 'at $width');
          seen.add((collapsed, modelCut));

          final chips = find.byType(HiveToolChip);
          for (var i = 1; i < 3; i++) {
            expect(
              tester.getTopLeft(chips.at(i)).dx,
              greaterThanOrEqualTo(tester.getTopRight(chips.at(i - 1)).dx),
            );
          }
          expect(
            tester.getTopRight(chips.last).dx,
            lessThanOrEqualTo(
              tester.getTopLeft(find.byType(HiveIconButton).last).dx,
            ),
          );
        }
        expect(seen, <(bool, bool)>{
          (false, false),
          (true, false),
          (true, true),
        });
      },
    );

    testWidgets(
      '(n) Tab focus order: attachment remove -> text area -> chips -> Send',
      (tester) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        final fieldFocus = FocusNode();
        addTearDown(fieldFocus.dispose);
        final chip1Focus = FocusNode();
        addTearDown(chip1Focus.dispose);
        final chip2Focus = FocusNode();
        addTearDown(chip2Focus.dispose);

        await tester.pumpWidget(
          hiveTestApp(
            child: HiveChatComposer(
              controller: controller,
              focusNode: fieldFocus,
              semanticLabel: 'Message input',
              attachments: const <HiveAttachmentCard>[
                HiveAttachmentCard.file(
                  fileName: 'spec.md',
                  removeSemanticLabel: 'Remove spec.md',
                  onRemoved: _noop,
                ),
              ],
              toolbar: <Widget>[
                HiveToolChip(
                  label: 'Attach',
                  semanticLabel: 'Attach',
                  focusNode: chip1Focus,
                  onPressed: _noop,
                ),
                HiveToolChip(
                  label: 'Model',
                  semanticLabel: 'Model',
                  focusNode: chip2Focus,
                  onPressed: _noop,
                ),
              ],
              action: const HiveChatComposerSend(
                semanticLabel: 'Send',
                tooltip: 'Send message',
                onPressed: _noop,
              ),
            ),
          ),
        );

        fieldFocus.requestFocus();
        await tester.pump();
        expect(fieldFocus.hasFocus, isTrue);

        // Shift+Tab -> attachment remove button, above the text area
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();
        expect(
          find.ancestor(
            of: find.byWidget(
              FocusManager.instance.primaryFocus!.context!.widget,
            ),
            matching: find.bySubtype<HiveAttachmentCard>(),
          ),
          findsOneWidget,
        );

        // Tab -> text area
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(fieldFocus.hasFocus, isTrue);

        // Tab -> chip 1
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(chip1Focus.hasFocus, isTrue);

        // Tab -> chip 2
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(chip2Focus.hasFocus, isTrue);

        // Tab -> Send button
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(chip2Focus.hasFocus, isFalse);
        final sendFocus = FocusManager.instance.primaryFocus;
        expect(sendFocus, isNotNull);
      },
    );

    testWidgets(
      '(o) card shows HiveFocusRing(focused: true) while text area has focus',
      (tester) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        final focusNode = FocusNode();
        addTearDown(focusNode.dispose);

        await tester.pumpWidget(
          hiveTestApp(
            child: HiveChatComposer(
              controller: controller,
              focusNode: focusNode,
              semanticLabel: 'Message input',
              toolbar: const <Widget>[
                HiveToolChip(
                  label: 'Attach',
                  semanticLabel: 'Attach',
                  onPressed: _noop,
                ),
              ],
              action: const HiveChatComposerSend(
                semanticLabel: 'Send',
                tooltip: 'Send message',
                onPressed: _noop,
              ),
            ),
          ),
        );

        HiveFocusRing cardRing() => tester.widget<HiveFocusRing>(
          find
              .descendant(
                of: find.byType(HiveChatComposer),
                matching: find.byType(HiveFocusRing),
              )
              .first,
        );

        expect(cardRing().focused, isFalse);

        focusNode.requestFocus();
        await tester.pump();
        expect(cardRing().focused, isTrue);

        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(cardRing().focused, isFalse);
      },
    );

    testWidgets(
      '(p) footer aligns horizontally with text field and sits below card',
      (tester) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        final fieldFocus = FocusNode();
        addTearDown(fieldFocus.dispose);
        final workspaceFocus = FocusNode();
        addTearDown(workspaceFocus.dispose);

        await tester.binding.setSurfaceSize(const Size(1200, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          hiveTestApp(
            child: HiveChatComposer(
              controller: controller,
              focusNode: fieldFocus,
              semanticLabel: 'Message input',
              action: const HiveChatComposerSend(
                semanticLabel: 'Send',
                tooltip: 'Send message',
                onPressed: _noop,
              ),
              footer: HiveWorkspaceRow(
                leading: HiveWorkspaceButton(
                  workspaceIcon: HiveIcons.folder,
                  workspaceName: 'agentic-hive',
                  branch: 'main',
                  semanticLabel: 'Workspace',
                  focusNode: workspaceFocus,
                  onPressed: _noop,
                ),
                path: '/Users/developer/src/agentic-hive',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final fieldRect = tester.getRect(find.byType(TextField));
        final cardRect = tester.getRect(
          find
              .descendant(
                of: find.byType(HiveChatComposer),
                matching: find.byType(DecoratedBox),
              )
              .first,
        );
        final btnRect = tester.getRect(find.byType(HiveWorkspaceButton));
        final pathRect = tester.getRect(
          find.text('/Users/developer/src/agentic-hive'),
        );

        expect(btnRect.top, greaterThan(cardRect.bottom));
        expect(btnRect.left, closeTo(fieldRect.left, 0.5));
        expect(pathRect.right, closeTo(fieldRect.right, 0.5));

        // Tab: text area -> Send -> workspace button.
        fieldFocus.requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(workspaceFocus.hasFocus, isTrue);
      },
    );
  });
}
