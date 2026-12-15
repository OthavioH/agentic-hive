import 'package:agentic_hive_frontend/presentation/shared/widgets/area_placeholder_page.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/shell_page_asserts.dart';

void main() {
  testWidgets('AreaPlaceholderPage wraps in HivePage with space3 inset', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: HiveTheme.dark(),
        home: const Scaffold(
          body: AreaPlaceholderPage(
            title: 'Placeholder',
            icon: HiveIcons.workflows,
            emptyTitle: 'Nothing here',
            emptyDescription: 'Coming soon.',
          ),
        ),
      ),
    );

    expectHivePageInset(tester, find.byType(HivePageHeader));
  });
}
