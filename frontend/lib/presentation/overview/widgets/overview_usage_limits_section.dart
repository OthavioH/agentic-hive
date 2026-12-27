import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/harnesses/utils/harness_logo.dart';
import 'package:agentic_hive_frontend/presentation/overview/utils/usage_limits_l10n.dart';
import 'package:agentic_hive_frontend/presentation/overview/widgets/overview_section_header.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Displays per-harness usage limit meters below the Overview metrics section.
class OverviewUsageLimitsSection extends StatelessWidget {
  /// Creates an [OverviewUsageLimitsSection].
  const new({
    required this.report,
    required this.now,
    required this.isOnline,
    required this.onRefreshHarness,
    super.key,
  });

  /// Current async usage report state.
  final AsyncValue<HarnessUsageReport> report;

  /// Reference UTC/local clock used to compute relative reset and update times.
  final DateTime now;

  /// Whether the backend connection is currently online.
  final bool isOnline;

  /// Called when the user triggers a per-card refresh.
  final ValueChanged<HarnessId> onRefreshHarness;

  Widget _loadingColumn(
    AppLocalizations l10n,
    HiveSpacing spacing,
    HiveColors colors,
  ) => Column(
    key: const Key('overview_usage_limits_section'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      OverviewSectionHeader(title: l10n.overviewSectionUsageLimits),
      HiveCard(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: spacing.space2),
          child: Center(
            child: HiveSpinner(size: spacing.space4, color: colors.accent),
          ),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final colors = context.hiveColors;

    return report.when(
      loading: () => _loadingColumn(l10n, spacing, colors),
      error: (_, _) => const SizedBox.shrink(),
      data: (data) {
        if (data.harnesses.isEmpty) {
          return data.anyRefreshing
              ? _loadingColumn(l10n, spacing, colors)
              : const SizedBox.shrink();
        }
        return Column(
          key: const Key('overview_usage_limits_section'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            OverviewSectionHeader(title: l10n.overviewSectionUsageLimits),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: spacing.space2,
              children: <Widget>[
                for (final harness in data.harnesses)
                  _HarnessUsageCard(
                    harness: harness,
                    now: now,
                    isOnline: isOnline,
                    onRefreshHarness: onRefreshHarness,
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _HarnessUsageCard extends StatelessWidget {
  const new({
    required this.harness,
    required this.now,
    required this.isOnline,
    required this.onRefreshHarness,
  });

  final HarnessUsage harness;
  final DateTime now;
  final bool isOnline;
  final ValueChanged<HarnessId> onRefreshHarness;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final colors = context.hiveColors;
    final typography = context.hiveTypography;
    final harnessName = harness.harnessId.displayName;
    final ageText = UsageLimitsL10n.updatedRelative(
      l10n,
      harness.checkedAt,
      now,
    );
    final ageTooltip = l10n.usageLimitUpdatedTooltip(
      UsageLimitsL10n.updatedAbsolute(harness.checkedAt),
    );
    final refreshActionLabel = l10n.usageLimitRefreshHarnessAction(harnessName);

    return HiveCard(
      key: Key('usage_limits_card_${harness.harnessId.wireName}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: spacing.space3,
        children: <Widget>[
          Wrap(
            spacing: spacing.space1,
            runSpacing: spacing.space1,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Semantics(
                header: true,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: spacing.space1,
                  children: <Widget>[
                    HiveIcon(
                      harnessLogo(harness.harnessId),
                      size: spacing.space3,
                      color: colors.onSurface,
                    ),
                    Flexible(
                      child: Text(
                        harnessName,
                        style: typography.labelLarge.copyWith(
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              HiveTooltip(
                message: ageTooltip,
                child: Text(
                  ageText,
                  style: typography.bodySmall.copyWith(
                    color: colors.onSurfaceMuted,
                  ),
                ),
              ),
              if (harness.isStale)
                HiveTooltip(
                  message: l10n.usageLimitStaleTooltip,
                  child: HiveBadge(
                    label: l10n.usageLimitStaleBadge,
                    tone: HiveBadgeTone.warning,
                    icon: HiveIcons.alert,
                    semanticLabel: l10n.usageLimitStaleSemantic,
                  ),
                ),
              HiveTooltip(
                message: refreshActionLabel,
                child: HiveIconButton(
                  key: Key(
                    'usage_limits_refresh_${harness.harnessId.wireName}',
                  ),
                  icon: HiveIcons.refresh,
                  size: HiveButtonSize.small,
                  loading: harness.isRefreshing,
                  semanticLabel: harness.isRefreshing
                      ? l10n.usageLimitRefreshingHarnessStatus(harnessName)
                      : refreshActionLabel,
                  onPressed: isOnline
                      ? () => onRefreshHarness(harness.harnessId)
                      : null,
                  disabledReason: isOnline
                      ? null
                      : l10n.usageLimitRefreshOfflineReason,
                ),
              ),
            ],
          ),
          for (final group in harness.groups)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: spacing.space1,
              children: <Widget>[
                if (group.name case final groupName?)
                  Text(
                    groupName,
                    style: typography.label.copyWith(
                      color: colors.onSurfaceMuted,
                    ),
                  ),
                for (final window in group.windows)
                  _WindowRow(
                    harnessId: harness.harnessId,
                    window: window,
                    now: now,
                    l10n: l10n,
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _WindowRow extends StatelessWidget {
  const new({
    required this.harnessId,
    required this.window,
    required this.now,
    required this.l10n,
  });

  final HarnessId harnessId;
  final UsageLimitWindow window;
  final DateTime now;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final spacing = context.hiveSpacing;
    final windowLabel = UsageLimitsL10n.windowLabel(
      l10n,
      window.durationMinutes,
    );
    final percent = UsageLimitsL10n.percentUsed(window.usedFraction);
    final percentText = l10n.usageLimitPercentUsed(percent);
    final tone = UsageLimitsL10n.toneFor(window.usedFraction);

    final resetsAt = window.resetsAt;
    final rawResetText = window.resetText;
    final String? resetClause;
    if (resetsAt != null) {
      resetClause = UsageLimitsL10n.resetRelative(l10n, resetsAt, now);
    } else if (rawResetText != null) {
      resetClause = l10n.usageLimitResetsRaw(rawResetText);
    } else {
      resetClause = null;
    }

    final trailing = resetClause != null
        ? l10n.usageLimitTrailing(percentText, resetClause)
        : percentText;
    final semanticLabel = resetClause != null
        ? l10n.usageLimitSemanticWithReset(
            harnessId.displayName,
            windowLabel,
            percent,
            resetClause,
          )
        : l10n.usageLimitSemantic(harnessId.displayName, windowLabel, percent);

    final Widget meter = HiveMeter(
      key: Key('usage_limits_meter_${harnessId.wireName}_${window.id}'),
      value: window.usedFraction,
      label: windowLabel,
      trailing: trailing,
      tone: tone,
      disabled: window.disabled,
      semanticLabel: semanticLabel,
    );

    final meterWithTooltip = resetsAt != null
        ? _FocusableMeter(
            child: HiveTooltip(
              message: UsageLimitsL10n.resetAbsolute(resetsAt),
              child: meter,
            ),
          )
        : meter;

    if (!window.disabled) {
      return meterWithTooltip;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: spacing.spaceHalf,
      children: <Widget>[
        meterWithTooltip,
        Text(
          l10n.usageLimitDisabledNote,
          style: context.hiveTypography.bodySmall.copyWith(
            color: context.hiveColors.onSurfaceMuted,
          ),
        ),
      ],
    );
  }
}

class _FocusableMeter extends StatefulWidget {
  const new({required this.child});

  final Widget child;

  @override
  State<_FocusableMeter> createState() => _FocusableMeterState();
}

class _FocusableMeterState extends State<_FocusableMeter> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final spacing = context.hiveSpacing;
    final horizontalPad = spacing.space1;
    final verticalPad = spacing.spaceHalf;
    final ring = HiveFocusRing(
      focused: _focused,
      shape: RoundedRectangleBorder(borderRadius: context.hiveRadii.control),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: horizontalPad,
          vertical: verticalPad,
        ),
        child: widget.child,
      ),
    );

    return FocusableActionDetector(
      onShowFocusHighlight: (focused) => setState(() => _focused = focused),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final ringWidth =
              constraints.maxWidth + horizontalPad + horizontalPad;
          return SizedBox(
            width: constraints.maxWidth,
            child: OverflowBox(
              fit: OverflowBoxFit.deferToChild,
              minWidth: ringWidth,
              maxWidth: ringWidth,
              child: ring,
            ),
          );
        },
      ),
    );
  }
}
