import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/subagents/utils/subagent_l10n.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Wrapping row of subagent chips displayed above the chat composer (ADR 0052).
///
/// Each chip displays the flat Hive robot icon, the subagent's name, and its
/// current status (running, finished, failed, or cancelled). Clicking a chip
/// opens the subagent's live read-only session in the right-hand panel.
class ChatSubagentsBar extends StatelessWidget {
  /// Creates a [ChatSubagentsBar].
  const new({
    required this.subagents,
    required this.selectedSubagentId,
    required this.onSelect,
    super.key,
  });

  /// Subagents started in this chat.
  final List<Subagent> subagents;

  /// Currently opened subagent ID, or `null` when none is open.
  final String? selectedSubagentId;

  /// Called when a subagent chip is activated.
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    if (subagents.isEmpty) return const SizedBox.shrink();
    final spacing = context.hiveSpacing;
    return Wrap(
      key: const Key('chat_subagents_wrap'),
      spacing: spacing.space1,
      runSpacing: spacing.space1,
      children: <Widget>[
        for (final subagent in subagents)
          _SubagentChip(
            subagent: subagent,
            selected: subagent.id == selectedSubagentId,
            onPressed: () => onSelect(subagent.id),
          ),
      ],
    );
  }
}

class _SubagentChip extends StatelessWidget {
  const new({
    required this.subagent,
    required this.selected,
    required this.onPressed,
  });

  final Subagent subagent;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final radii = context.hiveRadii;
    final hairline = context.hiveElevation.hairline;
    final statusText = SubagentL10n.statusLabel(l10n, subagent.status);
    final shape = RoundedRectangleBorder(
      borderRadius: radii.control,
      side: BorderSide(
        color: selected ? colors.accent : colors.borderSubtle,
        width: hairline,
      ),
    );

    return HiveInteraction(
      key: Key('chat_subagent_chip:${subagent.id}'),
      semanticLabel: l10n.subagentChipSemantic(subagent.name, statusText),
      selected: selected,
      onPressed: onPressed,
      builder: (context, states) {
        final base = selected ? colors.surface3 : colors.surface2;
        final bg = hiveStateLayer(
          base: base,
          foreground: colors.onSurface,
          states: states,
          colors: colors,
        );
        return HiveFocusRing(
          focused: states.contains(WidgetState.focused),
          shape: shape,
          child: DecoratedBox(
            decoration: ShapeDecoration(color: bg, shape: shape),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: spacing.space1,
                vertical: spacing.spaceHalf,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  ExcludeSemantics(
                    child: HiveIcon(
                      HiveIcons.robot,
                      size: spacing.space2,
                      color: colors.onSurface,
                    ),
                  ),
                  SizedBox(width: spacing.spaceHalf),
                  Flexible(
                    child: Text(
                      subagent.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: typography.label.copyWith(color: colors.onSurface),
                    ),
                  ),
                  SizedBox(width: spacing.space1),
                  ExcludeSemantics(
                    child: HiveStatusDot(
                      status: SubagentL10n.nodeStatus(subagent.status),
                      semanticLabel: statusText,
                    ),
                  ),
                  SizedBox(width: spacing.spaceHalf),
                  Text(
                    statusText,
                    style: typography.bodySmall.copyWith(
                      color: colors.onSurfaceMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
