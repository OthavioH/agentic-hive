import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_context_format.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Header button and popover panel showing how full the chat's context window
/// is, along with reported token counts, model, and message counts.
///
/// Any field the harness did not report (`null`) is omitted instead of being
/// estimated.
class ChatContextIndicator extends StatelessWidget {
  /// Creates a [ChatContextIndicator].
  const new({
    required this.usage,
    required this.userMessageCount,
    required this.agentMessageCount,
    required this.turnCount,
    this.compact = false,
    super.key,
  });

  /// Last context usage snapshot reported by the harness.
  final ChatContextUsage usage;

  /// Number of user messages recorded in the chat.
  final int userMessageCount;

  /// Number of agent message blocks recorded in the chat.
  final int agentMessageCount;

  /// Number of turns recorded in the chat.
  final int turnCount;

  /// Whether to render as a compact icon button instead of a labelled chip.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final locale = Localizations.localeOf(context).toLanguageTag();

    final used = usage.usedTokens;
    final limit = usage.limitTokens;
    final fraction = usage.usedFraction;
    final usedCompact = used == null ? null : formatCompactTokens(used);
    final limitCompact = limit == null ? null : formatCompactTokens(limit);
    final usedExact = used == null ? null : formatExactCount(used, locale);
    final limitExact = limit == null ? null : formatExactCount(limit, locale);
    final percentLabel = fraction == null
        ? null
        : formatContextPercentage(
            fraction,
            lessThanPointOne: l10n.chatContextPercentLessThanPointOne,
          );

    final String chipLabel;
    final String semanticSummary;
    if (usedCompact != null && percentLabel != null && limitExact != null) {
      chipLabel = l10n.chatContextCompactChipUsedAndPercent(
        usedCompact,
        percentLabel,
      );
      semanticSummary = l10n.chatContextSummaryUsedOfLimit(
        usedExact!,
        limitExact,
        percentLabel,
      );
    } else if (usedCompact != null) {
      chipLabel = usedCompact;
      semanticSummary = l10n.chatContextSummaryUsedOnly(usedExact!);
    } else {
      chipLabel = l10n.chatContextLabel;
      semanticSummary = l10n.chatContextTooltip;
    }

    final reportedModel = usage.model?.trim();
    final hasModel = reportedModel != null && reportedModel.isNotEmpty;
    final hasTokenCounts =
        usage.inputTokens != null ||
        usage.outputTokens != null ||
        usage.cachedReadTokens != null ||
        usage.cachedWriteTokens != null ||
        usage.thoughtTokens != null ||
        usage.totalTokens != null;

    final maxPanelHeight =
        (MediaQuery.sizeOf(context).height - spacing.space8 * 2).clamp(
          spacing.space8 * 4,
          spacing.space8 * 9,
        );
    final panelContent = ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxPanelHeight),
      child: SingleChildScrollView(
        primary: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            HiveMenuSectionHeader(l10n.chatContextPanelTitle),
            if (fraction != null &&
                usedCompact != null &&
                limitCompact != null &&
                percentLabel != null)
              Padding(
                padding: EdgeInsets.only(
                  left: spacing.space2,
                  right: spacing.space2,
                  bottom: spacing.space1,
                ),
                child: HiveMeter(
                  value: fraction,
                  label: l10n.chatContextUsedOfLimitRatio(
                    usedCompact,
                    limitCompact,
                  ),
                  trailing: percentLabel,
                  tone: contextUsageTone(fraction),
                  semanticLabel: semanticSummary,
                ),
              ),
            if (usedExact != null)
              _ContextStatRow(
                label: l10n.chatContextUsedLabel,
                value: usedExact,
              ),
            if (limitExact != null)
              _ContextStatRow(
                label: l10n.chatContextLimitLabel,
                value: limitExact,
              ),
            if (percentLabel != null)
              _ContextStatRow(
                label: l10n.chatContextUsagePercentLabel,
                value: percentLabel,
              ),
            if (hasModel)
              _ContextStatRow(
                label: l10n.chatContextModelLabel,
                value: reportedModel,
                numeric: false,
              ),
            if (hasTokenCounts) ...<Widget>[
              const HiveMenuDivider(),
              HiveMenuSectionHeader(l10n.chatContextTokensSection),
              if (usage.inputTokens case final count?)
                _ContextStatRow(
                  label: l10n.chatContextInputTokensLabel,
                  value: formatExactCount(count, locale),
                ),
              if (usage.outputTokens case final count?)
                _ContextStatRow(
                  label: l10n.chatContextOutputTokensLabel,
                  value: formatExactCount(count, locale),
                ),
              if (usage.cachedReadTokens case final count?)
                _ContextStatRow(
                  label: l10n.chatContextCachedReadTokensLabel,
                  value: formatExactCount(count, locale),
                ),
              if (usage.cachedWriteTokens case final count?)
                _ContextStatRow(
                  label: l10n.chatContextCachedWriteTokensLabel,
                  value: formatExactCount(count, locale),
                ),
              if (usage.thoughtTokens case final count?)
                _ContextStatRow(
                  label: l10n.chatContextThoughtTokensLabel,
                  value: formatExactCount(count, locale),
                ),
              if (usage.totalTokens case final count?)
                _ContextStatRow(
                  label: l10n.chatContextTotalTokensLabel,
                  value: formatExactCount(count, locale),
                ),
            ],
            const HiveMenuDivider(),
            HiveMenuSectionHeader(l10n.chatContextMessagesSection),
            _ContextStatRow(
              label: l10n.chatContextUserMessagesLabel,
              value: formatExactCount(userMessageCount, locale),
            ),
            _ContextStatRow(
              label: l10n.chatContextAgentMessagesLabel,
              value: formatExactCount(agentMessageCount, locale),
            ),
            _ContextStatRow(
              label: l10n.chatContextTurnsLabel,
              value: formatExactCount(turnCount, locale),
            ),
          ],
        ),
      ),
    );

    return HiveMenuPanel(
      builder: (context, open, toggle, focusNode) {
        if (compact) {
          return HiveTooltip(
            message: semanticSummary,
            child: HiveIconButton(
              key: const Key('chat_header_context'),
              icon: HiveIcons.contextUsage,
              size: HiveButtonSize.small,
              semanticLabel: semanticSummary,
              focusNode: focusNode,
              onPressed: toggle,
            ),
          );
        }
        return HiveToolChip(
          key: const Key('chat_header_context'),
          icon: HiveIcons.contextUsage,
          label: chipLabel,
          tooltip: l10n.chatContextTooltip,
          semanticLabel: semanticSummary,
          showChevron: false,
          open: open,
          focusNode: focusNode,
          onPressed: toggle,
        );
      },
      children: <Widget>[
        Semantics(
          container: true,
          label: l10n.chatContextTooltip,
          child: panelContent,
        ),
      ],
    );
  }
}

class _ContextStatRow extends StatelessWidget {
  const new({required this.label, required this.value, this.numeric = true});

  final String label;
  final String value;
  final bool numeric;

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final valueStyle = typography.bodySmall.copyWith(
      color: colors.onSurface,
      fontFeatures: numeric
          ? const <FontFeature>[FontFeature.tabularFigures()]
          : null,
    );

    return MergeSemantics(
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: spacing.space2,
          vertical: spacing.spaceHalf,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: typography.bodySmall.copyWith(
                color: colors.onSurfaceMuted,
              ),
            ),
            SizedBox(width: spacing.space2),
            Flexible(
              child: HiveTooltip(
                message: value,
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: valueStyle,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
