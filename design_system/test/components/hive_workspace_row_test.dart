import 'package:design_system/design_system.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/hive_test_harness.dart';

void _noop() {}

void main() {
  group('HiveWorkspaceButton & HiveWorkspaceRow', () {
    testWidgets('button has no border or background at rest', (tester) async {
      const colors = HiveColors.dark;
      await tester.pumpWidget(
        hiveTestApp(
          child: const HiveWorkspaceButton(
            workspaceIcon: HiveIcons.folder,
            workspaceName: 'agentic-hive',
            branch: 'main',
            semanticLabel: 'Workspace',
            onPressed: _noop,
          ),
        ),
      );

      final container = tester.widget<AnimatedContainer>(
        find.byType(AnimatedContainer),
      );
      final decoration = container.decoration! as ShapeDecoration;
      expect(decoration.color, colors.background.withValues(alpha: 0));
      final shape = decoration.shape as RoundedRectangleBorder;
      expect(shape.side, BorderSide.none);
    });

    testWidgets('shows branch and muted branchDetail only when branch set', (
      tester,
    ) async {
      await tester.pumpWidget(
        hiveTestApp(
          child: const HiveWorkspaceButton(
            workspaceIcon: HiveIcons.folder,
            workspaceName: 'agentic-hive',
            branch: 'feat/row',
            branchDetail: 'from main',
            semanticLabel: 'Workspace',
            onPressed: _noop,
          ),
        ),
      );

      expect(find.text('agentic-hive'), findsOneWidget);
      expect(find.text('feat/row'), findsOneWidget);
      expect(find.text('from main'), findsOneWidget);
      expect(find.byType(HiveIcon), findsNWidgets(3));

      await tester.pumpWidget(
        hiveTestApp(
          child: const HiveWorkspaceButton(
            workspaceIcon: HiveIcons.folder,
            workspaceName: 'plain-notes',
            branchDetail: 'from main',
            semanticLabel: 'Workspace',
            onPressed: _noop,
          ),
        ),
      );

      expect(find.text('plain-notes'), findsOneWidget);
      expect(find.text('from main'), findsNothing);
      // Only folder icon + chevron, no branch icon.
      expect(find.byType(HiveIcon), findsNWidgets(2));
    });

    testWidgets('read-only omits chevron, hover, and focus activation', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        hiveTestApp(
          child: const HiveWorkspaceButton(
            workspaceIcon: HiveIcons.folder,
            workspaceName: 'agentic-hive',
            branch: 'main',
            semanticLabel: 'A chat stays in its folder',
            tooltip: 'A chat stays in its folder',
          ),
        ),
      );

      // Folder + branch only; no chevron.
      expect(find.byType(HiveIcon), findsNWidgets(2));
      expect(find.byType(HiveInteraction), findsNothing);
      final semantics = tester.getSemantics(
        find.bySemanticsLabel('A chat stays in its folder'),
      );
      expect(semantics.value, 'agentic-hive, main');
      handle.dispose();
    });

    testWidgets('hover, focus ring, and keyboard activation work', (
      tester,
    ) async {
      var pressed = 0;
      final focusNode = FocusNode();
      addTearDown(focusNode.dispose);

      final previousStrategy = FocusManager.instance.highlightStrategy;
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      addTearDown(
        () => FocusManager.instance.highlightStrategy = previousStrategy,
      );

      await tester.pumpWidget(
        hiveTestApp(
          child: HiveWorkspaceButton(
            workspaceIcon: HiveIcons.folder,
            workspaceName: 'agentic-hive',
            branch: 'main',
            semanticLabel: 'Workspace',
            tooltip: 'Choose workspace',
            focusNode: focusNode,
            onPressed: () => pressed++,
          ),
        ),
      );

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(
        location: tester.getCenter(find.byType(HiveWorkspaceButton)),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      focusNode.requestFocus();
      await tester.pumpAndSettle();
      expect(focusNode.hasFocus, isTrue);
      expect(
        tester.widget<HiveFocusRing>(find.byType(HiveFocusRing)).focused,
        isTrue,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(pressed, 1);

      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(pressed, 2);
    });

    testWidgets('cuts long path at its start with full tooltip and semantics', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      const longPath =
          '/Users/developer/very-deeply-nested/projects/organization/agentic-hive';

      await tester.binding.setSurfaceSize(const Size(420, 120));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        hiveTestApp(
          child: const SizedBox(
            width: 380,
            child: HiveWorkspaceRow(
              leading: HiveWorkspaceButton(
                workspaceIcon: HiveIcons.folder,
                workspaceName: 'agentic-hive',
                branch: 'main',
                semanticLabel: 'Workspace',
                onPressed: _noop,
              ),
              path: longPath,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final texts = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data ?? '')
          .toList();
      final renderedPath = texts.last;
      expect(renderedPath, startsWith('…'));
      expect(renderedPath, endsWith('agentic-hive'));

      final tooltips = tester
          .widgetList<HiveTooltip>(find.byType(HiveTooltip))
          .map((t) => t.message)
          .toList();
      expect(tooltips, contains(longPath));

      expect(find.bySemanticsLabel(longPath), findsOneWidget);

      // Left edge flush with row start, right edge flush with row end.
      final rowRect = tester.getRect(find.byType(HiveWorkspaceRow));
      final btnRect = tester.getRect(find.byType(HiveWorkspaceButton));
      final pathRect = tester.getRect(find.text(renderedPath));
      expect(btnRect.left, closeTo(rowRect.left, 0.5));
      expect(pathRect.right, closeTo(rowRect.right, 0.5));
      handle.dispose();
    });

    testWidgets('handles narrow width and 1.5x text scale without overflow', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(240, 120));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        hiveTestApp(
          child: const MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: SizedBox(
              width: 220,
              child: HiveWorkspaceRow(
                leading: HiveWorkspaceButton(
                  workspaceIcon: HiveIcons.folder,
                  workspaceName: 'very-long-workspace-name',
                  branch: 'feature/very-long-branch-name',
                  branchDetail: 'from development',
                  semanticLabel: 'Workspace',
                  onPressed: _noop,
                ),
                path: r'C:\Users\developer\src\very-long-workspace-name',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
