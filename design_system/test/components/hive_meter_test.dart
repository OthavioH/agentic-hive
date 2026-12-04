import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/hive_test_harness.dart';

void main() {
  group('HiveMeter', () {
    testWidgets('fill fraction matches value', (tester) async {
      await tester.pumpWidget(
        hiveTestApp(
          child: const Center(
            child: SizedBox(
              width: 200,
              child: HiveMeter(
                value: 0.25,
                label: '5-hour',
                trailing: '25%',
                semanticLabel: '5-hour: 25% used',
              ),
            ),
          ),
        ),
      );

      final box = tester.widget<FractionallySizedBox>(
        find.descendant(
          of: find.byType(HiveMeter),
          matching: find.byType(FractionallySizedBox),
        ),
      );
      expect(box.widthFactor, 0.25);

      final fillFinder = find.descendant(
        of: find.byType(FractionallySizedBox),
        matching: find.byType(DecoratedBox),
      );
      expect(tester.getSize(fillFinder).width, 50);
    });

    testWidgets('clamps above 1.0 to full', (tester) async {
      await tester.pumpWidget(
        hiveTestApp(
          child: const HiveMeter(
            value: 1.7,
            label: '5-hour',
            semanticLabel: '5-hour: 100% used',
          ),
        ),
      );

      final box = tester.widget<FractionallySizedBox>(
        find.descendant(
          of: find.byType(HiveMeter),
          matching: find.byType(FractionallySizedBox),
        ),
      );
      expect(box.widthFactor, 1.0);
    });

    testWidgets('clamps negative to empty', (tester) async {
      await tester.pumpWidget(
        hiveTestApp(
          child: const HiveMeter(
            value: -0.3,
            label: '5-hour',
            semanticLabel: '5-hour: 0% used',
          ),
        ),
      );

      final box = tester.widget<FractionallySizedBox>(
        find.descendant(
          of: find.byType(HiveMeter),
          matching: find.byType(FractionallySizedBox),
        ),
      );
      expect(box.widthFactor, 0.0);
    });

    testWidgets('NaN draws empty without throwing', (tester) async {
      await tester.pumpWidget(
        hiveTestApp(
          child: const HiveMeter(
            value: double.nan,
            label: '5-hour',
            semanticLabel: '5-hour: 0% used',
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      final box = tester.widget<FractionallySizedBox>(
        find.descendant(
          of: find.byType(HiveMeter),
          matching: find.byType(FractionallySizedBox),
        ),
      );
      expect(box.widthFactor, 0.0);
    });

    for (final themeEntry in <String, ThemeData>{
      'dark': HiveTheme.dark(),
      'light': HiveTheme.light(),
    }.entries) {
      for (final tone in <HiveFeedbackTone?>[
        null,
        HiveFeedbackTone.warning,
        HiveFeedbackTone.danger,
      ]) {
        testWidgets('${themeEntry.key} ${tone?.name ?? 'neutral'}: '
            'fill, track, icon, and text colors', (tester) async {
          await tester.pumpWidget(
            hiveTestApp(
              theme: themeEntry.value,
              child: HiveMeter(
                value: 0.72,
                label: '5-hour',
                trailing: '72% · resets in 2 h',
                semanticLabel: '5-hour: 72% used, resets in 2 h',
                tone: tone,
              ),
            ),
          );

          final colors = tester.element(find.byType(HiveMeter)).hiveColors;

          final trackBox = tester.widget<DecoratedBox>(
            find
                .descendant(
                  of: find.byType(ClipRRect),
                  matching: find.byType(DecoratedBox),
                )
                .first,
          );
          final trackDecoration = trackBox.decoration as BoxDecoration;
          expect(trackDecoration.color, colors.surface3);

          final fillBox = tester.widget<DecoratedBox>(
            find.descendant(
              of: find.byType(FractionallySizedBox),
              matching: find.byType(DecoratedBox),
            ),
          );
          final fillDecoration = fillBox.decoration as BoxDecoration;
          expect(
            fillDecoration.color,
            tone?.color(colors) ?? colors.accentMuted,
          );

          final iconFinder = find.descendant(
            of: find.byType(HiveMeter),
            matching: find.byType(HiveIcon),
          );
          if (tone == null) {
            expect(iconFinder, findsNothing);
          } else {
            expect(iconFinder, findsOneWidget);
            final icon = tester.widget<HiveIcon>(iconFinder);
            expect(icon.icon, tone.icon);
            expect(icon.color, tone.color(colors));
          }

          expect(
            tester.widget<Text>(find.text('5-hour')).style?.color,
            colors.onSurface,
          );
          expect(
            tester.widget<Text>(find.text('72% · resets in 2 h')).style?.color,
            colors.onSurfaceMuted,
          );
        });
      }

      test('${themeEntry.key}: fill vs surface3 and tone icons >= 3:1', () {
        final colors = themeEntry.value.extension<HiveColors>()!;
        for (final fill in <Color>[
          colors.accentMuted,
          colors.warning,
          colors.danger,
          colors.borderStrong,
        ]) {
          expect(
            HiveContrast.ratio(fill, colors.surface3),
            greaterThanOrEqualTo(HiveContrastLevel.ui.minimumRatio),
          );
        }
        for (final surface in <Color>[colors.surface1, colors.surface2]) {
          for (final tone in HiveFeedbackTone.values) {
            expect(
              HiveContrast.ratio(tone.color(colors), surface),
              greaterThanOrEqualTo(HiveContrastLevel.ui.minimumRatio),
              reason: '${tone.name} on $surface',
            );
          }
        }
      });
    }

    testWidgets('disabled grays fill, mutes icon, dims, and labels semantics', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        hiveTestApp(
          child: const HiveMeter(
            value: 0.3,
            label: '5-hour',
            trailing: 'Disabled by plan',
            semanticLabel: '5-hour: 30% used',
            tone: HiveFeedbackTone.warning,
            disabled: true,
          ),
        ),
      );

      final colors = tester.element(find.byType(HiveMeter)).hiveColors;
      final opacity = tester.widget<Opacity>(
        find.descendant(
          of: find.byType(HiveMeter),
          matching: find.byType(Opacity),
        ),
      );
      expect(opacity.opacity, colors.disabledOpacity);

      final fillBox = tester.widget<DecoratedBox>(
        find.descendant(
          of: find.byType(FractionallySizedBox),
          matching: find.byType(DecoratedBox),
        ),
      );
      expect((fillBox.decoration as BoxDecoration).color, colors.borderStrong);

      final icon = tester.widget<HiveIcon>(
        find.descendant(
          of: find.byType(HiveMeter),
          matching: find.byType(HiveIcon),
        ),
      );
      expect(icon.color, colors.onSurfaceMuted);

      expect(
        find.bySemanticsLabel('5-hour: 30% used, disabled'),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('semantics merges into one node', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        hiveTestApp(
          child: const HiveMeter(
            value: 0.42,
            label: '5-hour',
            trailing: '42% · resets in 2 h',
            semanticLabel: '5-hour: 42% used, resets in 2 h',
          ),
        ),
      );

      expect(
        find.bySemanticsLabel('5-hour: 42% used, resets in 2 h'),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('5-hour'), findsNothing);
      handle.dispose();
    });

    testWidgets('text scales without clipping', (tester) async {
      const longLabel = 'Claude and GPT models · Weekly';
      const longTrailing = '100% · resets in 6 d';

      await tester.pumpWidget(
        hiveTestApp(
          child: Builder(
            builder: (context) => SizedBox(
              width: context.hiveSpacing.space8 * 4,
              child: const HiveMeter(
                value: 1,
                label: longLabel,
                trailing: longTrailing,
                semanticLabel: 'Weekly: 100% used, resets in 6 d',
                tone: HiveFeedbackTone.danger,
              ),
            ),
          ),
        ),
      );
      final heightAt1 = tester.getSize(find.text(longLabel)).height;

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: hiveTestApp(
            child: Builder(
              builder: (context) => SizedBox(
                width: context.hiveSpacing.space8 * 4,
                child: const HiveMeter(
                  value: 1,
                  label: longLabel,
                  trailing: longTrailing,
                  semanticLabel: 'Weekly: 100% used, resets in 6 d',
                  tone: HiveFeedbackTone.danger,
                ),
              ),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      final labelText = tester.widget<Text>(find.text(longLabel));
      final trailingText = tester.widget<Text>(find.text(longTrailing));
      expect(labelText.maxLines, isNull);
      expect(labelText.overflow, isNot(TextOverflow.ellipsis));
      expect(trailingText.maxLines, isNull);
      expect(trailingText.overflow, isNot(TextOverflow.ellipsis));

      final heightAt2 = tester.getSize(find.text(longLabel)).height;
      expect(heightAt2, greaterThan(heightAt1));
    });
  });
}
