import 'package:design_system/src/tokens/hive_tokens_context.dart';
import 'package:material_ui/material_ui.dart';

/// The root of every page shown inside the app shell: insets [child] by
/// `space3` on all sides and draws nothing else (no background, border,
/// radius or elevation).
///
/// [child] gets the bounded height of the shell, so a page keeps a fixed
/// header with an `Expanded` scrolling body, or uses its own scroll view.
/// Adds no semantics node or focus stop.
class HivePage extends StatelessWidget {
  /// Creates a page.
  const new({required this.child, super.key});

  /// Page content, usually a header and a body.
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.all(context.hiveSpacing.space3),
    child: child,
  );
}
