import 'dart:io';

import 'package:design_system/design_system.dart';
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
  });
}
