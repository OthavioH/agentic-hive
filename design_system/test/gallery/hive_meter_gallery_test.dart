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

String _galleryPath(String fileName) {
  final inDesignSystem = Directory('test/components').existsSync();
  final dir = inDesignSystem
      ? 'test/gallery/hive_meter'
      : 'design_system/test/gallery/hive_meter';
  Directory(dir).createSync(recursive: true);
  return '$dir/$fileName';
}

void main() {
  setUpAll(_loadFonts);

  testWidgets('captures HiveMeter states in dark and light themes', (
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

      await capture(
        '01_neutral',
        (context) => SizedBox(
          width: context.hiveSpacing.space8 * 5,
          child: const HiveMeter(
            value: 0.42,
            label: '5-hour',
            trailing: '42% · resets in 2 h',
            semanticLabel: '5-hour: 42% used, resets in 2 h',
          ),
        ),
      );
      await capture(
        '02_warning',
        (context) => SizedBox(
          width: context.hiveSpacing.space8 * 5,
          child: const HiveMeter(
            value: 0.72,
            label: 'Weekly',
            trailing: '72% · resets in 4 d',
            semanticLabel: 'Weekly: 72% used, resets in 4 d',
            tone: HiveFeedbackTone.warning,
          ),
        ),
      );
      await capture(
        '03_danger',
        (context) => SizedBox(
          width: context.hiveSpacing.space8 * 5,
          child: const HiveMeter(
            value: 0.93,
            label: '30-day',
            trailing: '93% · resets in 9 d',
            semanticLabel: '30-day: 93% used, resets in 9 d',
            tone: HiveFeedbackTone.danger,
          ),
        ),
      );
      await capture(
        '04_full',
        (context) => SizedBox(
          width: context.hiveSpacing.space8 * 5,
          child: const HiveMeter(
            value: 1,
            label: '5-hour',
            trailing: '100% · limit reached',
            semanticLabel: '5-hour: 100% used, limit reached',
            tone: HiveFeedbackTone.danger,
          ),
        ),
      );
      await capture(
        '05_disabled',
        (context) => SizedBox(
          width: context.hiveSpacing.space8 * 5,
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
      await capture(
        '06_long_200pct',
        (context) => SizedBox(
          width: context.hiveSpacing.space8 * 4,
          child: const HiveMeter(
            value: 1,
            label: 'Claude and GPT models · Weekly',
            trailing: '100% · resets in 6 d',
            semanticLabel:
                'Claude and GPT models, Weekly: 100% used, resets in 6 d',
            tone: HiveFeedbackTone.danger,
          ),
        ),
        textScale: 2,
      );
    }
  });
}
