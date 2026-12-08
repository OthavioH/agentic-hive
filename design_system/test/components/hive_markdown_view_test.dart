import 'dart:io';

import 'package:design_system/design_system.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/hive_test_harness.dart';

class _RecordingHttpClient implements HttpClient {
  bool requested = false;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    requested = true;
    throw StateError('Unexpected HTTP call: ${invocation.memberName}');
  }
}

void main() {
  group('HiveMarkdownView', () {
    testWidgets('renders images as muted alt or src text without fetching', (
      tester,
    ) async {
      final client = _RecordingHttpClient();
      await HttpOverrides.runZoned(() async {
        await tester.pumpWidget(
          hiveTestApp(
            child: const HiveMarkdownView(
              data:
                  '![diagram](https://example.com/a.png)\n\n'
                  '![](https://example.com/b.png)\n\n'
                  '<img src="https://example.com/c.png">',
            ),
          ),
        );
      }, createHttpClient: (_) => client);

      expect(find.byType(Image), findsNothing);
      expect(find.text('diagram', findRichText: true), findsOneWidget);
      expect(
        find.text('https://example.com/b.png', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          '<img src="https://example.com/c.png">',
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(client.requested, isFalse);
    });

    for (final entry in <String, ThemeData>{
      'dark': HiveTheme.dark(),
      'light': HiveTheme.light(),
    }.entries) {
      testWidgets('renders inline code as pill chip (${entry.key})', (
        tester,
      ) async {
        final colors = entry.value.extension<HiveColors>()!;
        final radii = entry.value.extension<HiveRadii>()!;
        final typography = entry.value.extension<HiveTypography>()!;

        final handle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            hiveTestApp(
              theme: entry.value,
              child: const HiveMarkdownView(data: 'Run `flutter test` now.'),
            ),
          );

          final codeTextFinder = find.text('flutter test');
          expect(codeTextFinder, findsOneWidget);
          final codeText = tester.widget<Text>(codeTextFinder);
          expect(codeText.style?.fontFamily, typography.mono.fontFamily);

          final containerFinder = find.ancestor(
            of: codeTextFinder,
            matching: find.byType(Container),
          );
          expect(containerFinder, findsOneWidget);
          final container = tester.widget<Container>(containerFinder);
          final decoration = container.decoration! as BoxDecoration;
          expect(decoration.color, colors.surface3);
          expect(decoration.borderRadius, radii.pill);
          expect(decoration.border?.top.color, colors.borderSubtle);

          await expectLater(tester, meetsGuideline(textContrastGuideline));
        } finally {
          handle.dispose();
        }
      });
    }

    testWidgets('inline code is not double-scaled at 1.5x text scale', (
      tester,
    ) async {
      final theme = HiveTheme.dark();
      final typography = theme.extension<HiveTypography>()!;
      await tester.pumpWidget(
        hiveTestApp(
          theme: theme,
          child: const MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: HiveMarkdownView(data: 'a `code` b'),
          ),
        ),
      );

      final codeRender = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text('code'), matching: find.byType(RichText)),
      );
      final bodyHeight =
          (typography.body.height ?? 1.5) *
          (typography.body.fontSize ?? 16) *
          1.5;
      final hairline = theme.extension<HiveElevation>()!.hairline;
      expect(codeRender.textScaler, const TextScaler.linear(1.5));
      expect(codeRender.size.height, closeTo(bodyHeight, 0.5));
      expect(
        codeRender.size.height,
        lessThanOrEqualTo(bodyHeight + 2 * hairline + 0.5),
      );
    });
  });
}
