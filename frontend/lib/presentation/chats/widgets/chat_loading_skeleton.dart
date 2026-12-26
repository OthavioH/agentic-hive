import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Placeholder shown while a chat loads.
class ChatLoadingSkeleton extends StatelessWidget {
  /// Creates a [ChatLoadingSkeleton].
  const new({required this.label, super.key});

  /// Localized title and semantics label.
  final String label;

  @override
  Widget build(BuildContext context) {
    final spacing = context.hiveSpacing;
    return Semantics(
      label: label,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          HivePageHeader(title: label),
          HiveInsetPanel(
            child: SizedBox(height: spacing.space8, width: double.infinity),
          ),
          SizedBox(height: spacing.space2),
          HiveInsetPanel(
            child: SizedBox(height: spacing.space8 * 2, width: double.infinity),
          ),
        ],
      ),
    );
  }
}
