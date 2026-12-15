@Tags(<String>['skip_very_good_optimization'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:design_system/design_system.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/hive_test_harness.dart';

Future<void> _loadFonts() async {
  await loadHiveFonts();
  const fonts = <String, String>{
    'BricolageGrotesque':
        'assets/fonts/bricolage_grotesque/BricolageGrotesque-Variable.ttf',
    'Geist': 'assets/fonts/geist/Geist-Variable.ttf',
    'GeistMono': 'assets/fonts/geist_mono/GeistMono-Variable.ttf',
  };
  for (final entry in fonts.entries) {
    final candidates = <String>[entry.value, 'design_system/${entry.value}'];
    for (final path in candidates) {
      final file = File(path);
      if (!file.existsSync()) continue;
      final bytes = await file.readAsBytes();
      final loader = FontLoader('packages/design_system/${entry.key}')
        ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
      await loader.load();
      break;
    }
  }
}

const String _longLabel =
    'Keep the legacy question/options shape as a one-question call so '
    'existing prompts and skills keep working, and reject calls that send '
    'both shapes.';

String _galleryPath(String fileName) {
  final inDesignSystem = Directory('test/components').existsSync();
  final dir = inDesignSystem
      ? 'test/gallery/hive_suggestion_button'
      : 'design_system/test/gallery/hive_suggestion_button';
  Directory(dir).createSync(recursive: true);
  return '$dir/$fileName';
}

void _noop() {}

void main() {
  setUpAll(_loadFonts);

  testWidgets('captures HiveSuggestionButton states in dark and light themes', (
    tester,
  ) async {
    final themes = <String, ThemeData>{
      'dark': HiveTheme.dark(),
      'light': HiveTheme.light(),
    };

    for (final themeEntry in themes.entries) {
      final themeName = themeEntry.key;
      final theme = themeEntry.value;
      final capturedHashes = <String, List<int>>{};

      Future<void> capture(
        String caseName,
        Widget Function(BuildContext context) builder, {
        double textScale = 1,
      }) async {
        final boundaryKey = GlobalKey();
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
            child: hiveTestApp(
              theme: theme,
              child: Center(
                child: RepaintBoundary(
                  key: boundaryKey,
                  child: HiveSurface(
                    child: Builder(
                      builder: (context) {
                        final spacing = context.hiveSpacing;
                        return Padding(
                          padding: EdgeInsets.all(spacing.space2),
                          child: builder(context),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        late Uint8List bytes;
        await tester.runAsync(() async {
          final boundary =
              boundaryKey.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 2);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          bytes = data!.buffer.asUint8List();
          File(_galleryPath('${caseName}_$themeName.png'))
              .writeAsBytesSync(bytes);
        });

        expect(bytes, isNotEmpty);
        for (final prev in capturedHashes.entries) {
          expect(
            bytes,
            isNot(equals(prev.value)),
            reason: '$caseName ($themeName) must differ from ${prev.key}',
          );
        }
        capturedHashes[caseName] = bytes;
      }

      final hoverController = WidgetStatesController(<WidgetState>{
        WidgetState.hovered,
      });
      final focusController = WidgetStatesController(<WidgetState>{
        WidgetState.focused,
      });
      final pressController = WidgetStatesController(<WidgetState>{
        WidgetState.pressed,
      });
      addTearDown(() {
        hoverController.dispose();
        focusController.dispose();
        pressController.dispose();
      });

      await capture(
        '01_short_default',
        (_) =>
            const HiveSuggestionButton(label: 'Yes, ship it', onPressed: _noop),
      );
      await capture(
        '02_short_hovered',
        (_) => HiveSuggestionButton(
          label: 'Yes, ship it',
          statesController: hoverController,
          onPressed: _noop,
        ),
      );
      await capture(
        '03_short_focused',
        (_) => HiveSuggestionButton(
          label: 'Yes, ship it',
          statesController: focusController,
          onPressed: _noop,
        ),
      );
      await capture(
        '04_short_pressed',
        (_) => HiveSuggestionButton(
          label: 'Yes, ship it',
          statesController: pressController,
          onPressed: _noop,
        ),
      );
      await capture(
        '05_short_disabled',
        (_) =>
            const HiveSuggestionButton(label: 'Yes, ship it', onPressed: null),
      );
      await capture(
        '06_long_multiline',
        (context) => SizedBox(
          width: context.hiveSpacing.space8 * 5,
          child: const HiveSuggestionButton(
            label: _longLabel,
            onPressed: _noop,
          ),
        ),
      );
      await capture(
        '07_long_200pct',
        (context) => SizedBox(
          width: context.hiveSpacing.space8 * 5,
          child: const HiveSuggestionButton(
            label: _longLabel,
            onPressed: _noop,
          ),
        ),
        textScale: 2,
      );
      await capture('08_suggestion_row', (context) {
        final spacing = context.hiveSpacing;
        return SizedBox(
          width: spacing.space8 * 5,
          child: Wrap(
            spacing: spacing.space1,
            runSpacing: spacing.space1,
            children: const <Widget>[
              HiveSuggestionButton(
                label: 'Keep legacy single-question shape',
                onPressed: _noop,
              ),
              HiveSuggestionButton(label: _longLabel, onPressed: _noop),
            ],
          ),
        );
      });
    }
  });
}
