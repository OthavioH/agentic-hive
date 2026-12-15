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
      ? 'test/gallery/hive_page'
      : 'design_system/test/gallery/hive_page';
  Directory(dir).createSync(recursive: true);
  return '$dir/$fileName';
}

void _noop() {}

const List<String> _workflowNames = <String>[
  'Release checklist',
  'Nightly dependency audit',
  'Spec to tickets',
  'Code review',
  'Goal Creation',
  'Docs refresh',
];

void main() {
  setUpAll(_loadFonts);

  testWidgets('captures HivePage in dark and light themes', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final themes = <String, ThemeData>{
      'dark': HiveTheme.dark(),
      'light': HiveTheme.light(),
    };
    final capturedByTheme = <String, List<int>>{};

    for (final themeEntry in themes.entries) {
      final themeName = themeEntry.key;
      final theme = themeEntry.value;
      final boundaryKey = GlobalKey();

      await tester.pumpWidget(
        hiveTestApp(
          theme: theme,
          child: RepaintBoundary(
            key: boundaryKey,
            child: SizedBox(
              width: 1280,
              height: 800,
              child: HiveSurface(
                child: Builder(
                  builder: (context) {
                    final spacing = context.hiveSpacing;
                    final typography = context.hiveTypography;
                    return HivePage(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          const HivePageHeader(
                            title: 'Workflows',
                            subtitle: 'Reusable graphs of agents and steps.',
                            actions: <Widget>[
                              HiveButton(
                                label: 'New workflow',
                                icon: HiveIcons.add,
                                onPressed: _noop,
                              ),
                            ],
                          ),
                          SizedBox(height: spacing.space3),
                          Expanded(
                            child: ListView.separated(
                              itemCount: _workflowNames.length,
                              separatorBuilder: (_, _) =>
                                  SizedBox(height: spacing.space2),
                              itemBuilder: (_, i) => HiveCard(
                                child: Text(
                                  _workflowNames[i],
                                  style: typography.labelLarge,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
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
        File(_galleryPath('01_fixed_header_list_$themeName.png'))
            .writeAsBytesSync(bytes);
      });

      expect(bytes, isNotEmpty);
      capturedByTheme[themeName] = bytes;
    }

    expect(
      capturedByTheme['dark'],
      isNot(equals(capturedByTheme['light'])),
      reason: 'dark and light captures must differ',
    );
  });
}
