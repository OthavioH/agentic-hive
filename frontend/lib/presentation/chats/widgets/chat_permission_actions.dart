import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Action buttons for a pending [ChatEventPermissionRequested].
class ChatPermissionActions extends StatefulWidget {
  /// Creates [ChatPermissionActions].
  const new({
    required this.event,
    this.onSelected,
    this.busy = false,
    super.key,
  });

  /// Permission request payload from the harness.
  final ChatEventPermissionRequested event;

  /// Called with the selected `optionId` when an option button is tapped.
  final ValueChanged<String>? onSelected;

  /// Whether an answer submission is currently in flight.
  final bool busy;

  @override
  State<ChatPermissionActions> createState() => _ChatPermissionActionsState();
}

class _ChatPermissionActionsState extends State<ChatPermissionActions> {
  String? _selectedOptionId;

  @override
  void didUpdateWidget(covariant ChatPermissionActions oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.busy && oldWidget.busy) {
      _selectedOptionId = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final spacing = context.hiveSpacing;
    final event = widget.event;

    return Wrap(
      spacing: spacing.space1,
      runSpacing: spacing.space1,
      children: <Widget>[
        for (final option in event.options)
          HiveButton(
            key: ValueKey<String>(
              'chat_permission_option_'
              '${event.requestId}_${option.optionId}',
            ),
            label: option.name,
            size: HiveButtonSize.small,
            variant: HiveButtonVariant.secondary,
            loading: widget.busy && _selectedOptionId == option.optionId,
            onPressed: widget.busy || widget.onSelected == null
                ? null
                : () {
                    setState(() {
                      _selectedOptionId = option.optionId;
                    });
                    widget.onSelected!(option.optionId);
                  },
          ),
      ],
    );
  }
}
