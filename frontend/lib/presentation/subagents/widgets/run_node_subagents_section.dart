import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/subagents/utils/subagent_l10n.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Displays the **Subagents** section for a selected harness node in a workflow
/// run (ADR 0052). Renders nothing when [subagents] is empty.
class RunNodeSubagentsSection extends StatelessWidget {
  /// Creates a [RunNodeSubagentsSection].
  const new({required this.subagents, required this.onSelect, super.key});

  /// Subagents started by the selected node.
  final List<Subagent> subagents;

  /// Called when the user clicks a subagent row to open its read-only session.
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    if (subagents.isEmpty) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;

    return HiveInsetPanel(
      key: const Key('run_node_subagents_section'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              ExcludeSemantics(
                child: HiveIcon(
                  HiveIcons.robot,
                  size: spacing.space2,
                  color: colors.onSurfaceMuted,
                ),
              ),
              SizedBox(width: spacing.space1),
              Text(
                l10n.runDetailSubagentsTitle,
                style: typography.label.copyWith(color: colors.onSurface),
              ),
            ],
          ),
          SizedBox(height: spacing.space1),
          for (var i = 0; i < subagents.length; i++) ...<Widget>[
            if (i > 0) SizedBox(height: spacing.spaceHalf),
            _RunSubagentRow(
              subagent: subagents[i],
              onPressed: () => onSelect(subagents[i].id),
            ),
          ],
        ],
      ),
    );
  }
}

class _RunSubagentRow extends StatelessWidget {
  const new({required this.subagent, required this.onPressed});

  final Subagent subagent;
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
      side: BorderSide(color: colors.borderSubtle, width: hairline),
    );

    return HiveInteraction(
      key: Key('run_node_subagent_row:${subagent.id}'),
      semanticLabel: l10n.runDetailSubagentOpenSemantic(
        subagent.name,
        statusText,
      ),
      onPressed: onPressed,
      builder: (context, states) {
        final bg = hiveStateLayer(
          base: colors.surface1,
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
                horizontal: spacing.space2,
                vertical: spacing.space1,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      ExcludeSemantics(
                        child: HiveStatusDot(
                          status: SubagentL10n.nodeStatus(subagent.status),
                          semanticLabel: statusText,
                        ),
                      ),
                      SizedBox(width: spacing.space1),
                      Expanded(
                        child: Text(
                          subagent.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: typography.label.copyWith(
                            color: colors.onSurface,
                          ),
                        ),
                      ),
                      SizedBox(width: spacing.space1),
                      HiveBadge(
                        label: statusText,
                        tone: SubagentL10n.badgeTone(subagent.status),
                      ),
                    ],
                  ),
                  SizedBox(height: spacing.spaceHalf),
                  Wrap(
                    spacing: spacing.space2,
                    runSpacing: spacing.spaceHalf,
                    children: <Widget>[
                      Text(
                        '${l10n.subagentMetaHarness}: '
                        '${subagent.harnessId.displayName}',
                        style: typography.bodySmall.copyWith(
                          color: colors.onSurfaceMuted,
                        ),
                      ),
                      Text(
                        '${l10n.subagentMetaModel}: '
                        '${SubagentL10n.orDefault(l10n, subagent.model)}',
                        style: typography.bodySmall.copyWith(
                          color: colors.onSurfaceMuted,
                        ),
                      ),
                      Text(
                        '${l10n.subagentMetaEffort}: '
                        '${SubagentL10n.orDefault(l10n, subagent.effort)}',
                        style: typography.bodySmall.copyWith(
                          color: colors.onSurfaceMuted,
                        ),
                      ),
                      Text(
                        '${l10n.subagentMetaAgent}: '
                        '${SubagentL10n.orDefault(l10n, subagent.agentId)}',
                        style: typography.bodySmall.copyWith(
                          color: colors.onSurfaceMuted,
                        ),
                      ),
                      if (subagent.worktreeBranch case final branch?)
                        Text(
                          '${l10n.subagentMetaBranch}: $branch',
                          style: typography.mono.copyWith(
                            color: colors.onSurfaceMuted,
                          ),
                        ),
                    ],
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
