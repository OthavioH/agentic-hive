import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/hive_test_harness.dart';

void main() {
  Widget buildSection({
    required bool expanded,
    ValueChanged<bool>? onExpansionChanged,
    Widget? child,
    FocusNode? focusNode,
    WidgetStatesController? statesController,
    ThemeData? theme,
  }) {
    return hiveTestApp(
      theme: theme,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 240,
          child: HiveRailCollapsibleSection(
            icon: HiveIcons.chat,
            label: 'Chats',
            expanded: expanded,
            onExpansionChanged: onExpansionChanged,
            focusNode: focusNode,
            statesController: statesController,
            child: child ?? const Text('First chat'),
          ),
        ),
      ),
    );
  }

  group('HiveRailCollapsibleSection', () {
    testWidgets('tap toggles onExpansionChanged and updates semantics', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final changes = <bool>[];

      await tester.pumpWidget(
        buildSection(expanded: false, onExpansionChanged: changes.add),
      );

      expect(find.text('First chat'), findsNothing);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Chats')),
        matchesSemantics(
          label: 'Chats',
          isButton: true,
          hasExpandedState: true,
          hasEnabledState: true,
          isEnabled: true,
          hasTapAction: true,
        ),
      );

      await tester.tap(find.text('Chats'));
      await tester.pumpAndSettle();
      expect(changes, <bool>[true]);

      await tester.pumpWidget(
        buildSection(expanded: true, onExpansionChanged: changes.add),
      );
      await tester.pumpAndSettle();

      expect(find.text('First chat'), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Chats')),
        matchesSemantics(
          label: 'Chats',
          isButton: true,
          hasExpandedState: true,
          isExpanded: true,
          hasEnabledState: true,
          isEnabled: true,
          hasTapAction: true,
        ),
      );

      await tester.tap(find.text('Chats'));
      await tester.pumpAndSettle();
      expect(changes, <bool>[true, false]);

      handle.dispose();
    });

    testWidgets('Enter and Space toggle onExpansionChanged', (tester) async {
      final changes = <bool>[];
      final focusNode = FocusNode();
      addTearDown(focusNode.dispose);

      await tester.pumpWidget(
        buildSection(
          expanded: false,
          onExpansionChanged: changes.add,
          focusNode: focusNode,
        ),
      );

      focusNode.requestFocus();
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(changes, <bool>[true]);

      await tester.pumpWidget(
        buildSection(
          expanded: true,
          onExpansionChanged: changes.add,
          focusNode: focusNode,
        ),
      );
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(changes, <bool>[true, false]);
    });

    testWidgets('shows HiveFocusRing when focused', (tester) async {
      final focusNode = FocusNode();
      addTearDown(focusNode.dispose);

      await tester.pumpWidget(
        buildSection(
          expanded: false,
          onExpansionChanged: (_) {},
          focusNode: focusNode,
        ),
      );

      expect(
        tester.widget<HiveFocusRing>(find.byType(HiveFocusRing)).focused,
        isFalse,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();

      expect(
        tester.widget<HiveFocusRing>(find.byType(HiveFocusRing)).focused,
        isTrue,
      );
    });

    testWidgets('dims with disabledOpacity when onExpansionChanged is null', (
      tester,
    ) async {
      final theme = HiveTheme.dark();
      final colors = theme.extension<HiveColors>()!;
      await tester.pumpWidget(buildSection(expanded: false, theme: theme));

      final opacity = tester.widget<Opacity>(find.byType(Opacity).first);
      expect(opacity.opacity, colors.disabledOpacity);
    });

    testWidgets(
      'collapsed body keeps state and is excluded from focus and semantics',
      (tester) async {
        var expanded = true;
        late StateSetter setHostState;

        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              return buildSection(
                expanded: expanded,
                onExpansionChanged: (v) => setState(() => expanded = v),
                child: const HiveTextField(label: 'Draft filter'),
              );
            },
          ),
        );

        await tester.enterText(find.byType(TextField), 'kept');
        await tester.pump();

        setHostState(() => expanded = false);
        await tester.pumpAndSettle();

        expect(find.text('kept'), findsNothing);

        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();

        final focused = FocusManager.instance.primaryFocus?.context;
        expect(
          focused == null ||
              find
                  .descendant(
                    of: find.byType(HiveTextField),
                    matching: find.byWidget(focused.widget),
                  )
                  .evaluate()
                  .isEmpty,
          isTrue,
        );

        setHostState(() => expanded = true);
        await tester.pumpAndSettle();
        expect(find.text('kept'), findsOneWidget);
      },
    );

    testWidgets('honours disableAnimations for immediate expand/collapse', (
      tester,
    ) async {
      var expanded = false;
      late StateSetter setHostState;

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              return buildSection(
                expanded: expanded,
                onExpansionChanged: (v) => setState(() => expanded = v),
              );
            },
          ),
        ),
      );

      expect(find.text('First chat'), findsNothing);

      setHostState(() => expanded = true);
      await tester.pump();
      expect(find.text('First chat'), findsOneWidget);

      setHostState(() => expanded = false);
      await tester.pump();
      expect(find.text('First chat'), findsNothing);
    });

    testWidgets('header matches rail nav pill geometry without border', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildSection(expanded: false, onExpansionChanged: (_) {}),
      );

      final pill = tester.widget<AnimatedContainer>(
        find.byType(AnimatedContainer).first,
      );
      expect(pill.constraints?.minHeight, 40);
      expect(pill.decoration, isA<ShapeDecoration>());

      final icons = tester.widgetList<HiveIcon>(find.byType(HiveIcon)).toList();
      expect(icons[0].size, 24);
      expect(icons[1].size, 16);

      final label = tester.widget<Text>(find.text('Chats'));
      expect(label.maxLines, 1);
      expect(label.overflow, TextOverflow.ellipsis);
    });

    for (final entry in <String, ThemeData>{
      'dark': HiveTheme.dark(),
      'light': HiveTheme.light(),
    }.entries) {
      testWidgets('${entry.key}: header colors and focus ring meet WCAG AA', (
        tester,
      ) async {
        final theme = entry.value;
        final colors = theme.extension<HiveColors>()!;
        await tester.pumpWidget(
          buildSection(
            expanded: false,
            onExpansionChanged: (_) {},
            theme: theme,
          ),
        );

        final label = tester.widget<Text>(find.text('Chats'));
        expect(label.style?.color, colors.onSurfaceMuted);

        final icons = tester
            .widgetList<HiveIcon>(find.byType(HiveIcon))
            .toList();
        expect(icons[0].color, colors.onSurfaceMuted);
        expect(icons[1].color, colors.onSurfaceMuted);

        final railTop = Color.alphaBlend(
          colors.accentMuted.withValues(alpha: colors.pressedOpacity),
          colors.surface1,
        );
        for (final bg in <Color>[colors.surface1, railTop, colors.background]) {
          expect(
            HiveContrast.ratio(colors.onSurfaceMuted, bg),
            greaterThanOrEqualTo(HiveContrastLevel.text.minimumRatio),
          );
          expect(
            HiveContrast.ratio(colors.focusRing, bg),
            greaterThanOrEqualTo(HiveContrastLevel.ui.minimumRatio),
          );
        }
      });
    }
  });
}
