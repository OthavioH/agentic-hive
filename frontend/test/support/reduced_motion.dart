import 'package:flutter_test/flutter_test.dart';

/// Asks for reduced motion during one test, so `pumpAndSettle` can finish while
/// a running turn shows its spinner.
void reduceMotion(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}
