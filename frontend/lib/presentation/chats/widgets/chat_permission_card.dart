import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Inline card rendering a pending [ChatEventPermissionRequested].
class ChatPermissionCard extends StatelessWidget {
  /// Creates a [ChatPermissionCard].
  const new({required this.event, super.key});

  /// Permission request payload from the harness.
  final ChatEventPermissionRequested event;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final colors = context.hiveColors;

    return HiveCard(
      key: ValueKey<String>('chat_permission_card_${event.requestId}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(l10n.chatPermissionRequested, style: typography.title),
          SizedBox(height: spacing.space1),
          Text(
            event.toolTitle,
            style: typography.body.copyWith(color: colors.onSurfaceMuted),
          ),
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
                  // shortcut: answer endpoints land in #506
                  onPressed: null,
                ),
            ],
          ),
        ],
      ),
    );
  }
}
