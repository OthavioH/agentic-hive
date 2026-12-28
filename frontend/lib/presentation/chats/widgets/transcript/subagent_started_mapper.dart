import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_block_mapper.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_transcript_scope.dart';
import 'package:agentic_hive_frontend/presentation/subagents/utils/subagent_l10n.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Maps a [ChatBlockSubagentStarted] into a conversation row showing the
/// subagent's name, harness, model, effort, agent, and branch when it has its
/// own worktree (ADR 0052).
final class SubagentStartedMapper
    extends ChatBlockMapper<ChatBlockSubagentStarted> {
  /// Creates a [SubagentStartedMapper].
  const new();

  @override
  HiveTranscriptBlock map(
    ChatBlockSubagentStarted block,
    ChatTranscriptScope scope,
  ) => HiveTranscriptSlot(
    id: block.id,
    child: _SubagentStartedRow(block: block),
  );
}

class _SubagentStartedRow extends StatelessWidget {
  const new({required this.block});

  final ChatBlockSubagentStarted block;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;

    return HiveInsetPanel(
      key: Key('chat_subagent_started:${block.subagentId}'),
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
                  color: colors.onSurface,
                ),
              ),
              SizedBox(width: spacing.space1),
              Expanded(
                child: Text(
                  l10n.subagentStartedTitle(block.name),
                  style: typography.label.copyWith(color: colors.onSurface),
                ),
              ),
            ],
          ),
          SizedBox(height: spacing.spaceHalf),
          Wrap(
            spacing: spacing.space2,
            runSpacing: spacing.spaceHalf,
            children: <Widget>[
              Text(
                '${l10n.subagentMetaHarness}: ${block.harnessId.displayName}',
                style: typography.bodySmall.copyWith(
                  color: colors.onSurfaceMuted,
                ),
              ),
              Text(
                '${l10n.subagentMetaModel}: '
                '${SubagentL10n.orDefault(l10n, block.model)}',
                style: typography.bodySmall.copyWith(
                  color: colors.onSurfaceMuted,
                ),
              ),
              Text(
                '${l10n.subagentMetaEffort}: '
                '${SubagentL10n.orDefault(l10n, block.effort)}',
                style: typography.bodySmall.copyWith(
                  color: colors.onSurfaceMuted,
                ),
              ),
              Text(
                '${l10n.subagentMetaAgent}: '
                '${SubagentL10n.orDefault(l10n, block.agentId)}',
                style: typography.bodySmall.copyWith(
                  color: colors.onSurfaceMuted,
                ),
              ),
              if (block.branch case final branch?)
                Text(
                  '${l10n.subagentMetaBranch}: $branch',
                  style: typography.mono.copyWith(color: colors.onSurfaceMuted),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
