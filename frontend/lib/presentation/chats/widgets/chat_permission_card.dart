import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Inline card rendering a pending [ChatEventPermissionRequested].
class ChatPermissionCard extends StatefulWidget {
  /// Creates a [ChatPermissionCard].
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
  State<ChatPermissionCard> createState() => _ChatPermissionCardState();
}

class _ChatPermissionCardState extends State<ChatPermissionCard> {
  String? _selectedOptionId;

  @override
  void didUpdateWidget(covariant ChatPermissionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.busy && oldWidget.busy) {
      _selectedOptionId = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final colors = context.hiveColors;
    final event = widget.event;

    return HiveCard(
      key: ValueKey<String>('chat_permission_card_${event.requestId}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  l10n.chatPermissionRequested,
                  style: typography.title,
                ),
              ),
              Text(
                event.toolKind,
                style: typography.label.copyWith(color: colors.onSurfaceMuted),
              ),
            ],
          ),
          SizedBox(height: spacing.space1),
          Text(
            event.toolTitle,
            style: typography.body.copyWith(color: colors.onSurfaceMuted),
          ),
          if (event.details case final details?) ...<Widget>[
            SizedBox(height: spacing.space2),
            HiveCodeBlock(code: details, maxHeight: spacing.space8 * 3),
          ],
          SizedBox(height: spacing.space2),
          Wrap(
            spacing: spacing.space2,
            runSpacing: spacing.space2,
            children: <Widget>[
              for (final option in event.options)
                HiveButton(
                  key: ValueKey<String>(
                    'chat_permission_option_'
                    '${event.requestId}_${option.optionId}',
                  ),
                  label: option.name,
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
          ),
        ],
      ),
    );
  }
}
