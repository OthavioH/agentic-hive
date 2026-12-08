import 'package:design_system/design_system.dart';
import 'package:hive_widgetbook/src/showcase.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgetbook/widgetbook.dart';

void _noop() {}

String _variantName(HiveButtonVariant variant) =>
    '${variant.name[0].toUpperCase()}${variant.name.substring(1)}';

/// `HiveButton`: every variant in every state, sizes, icon and playground.
WidgetbookComponent buttonComponent() {
  return WidgetbookComponent(
    name: 'HiveButton',
    useCases: <WidgetbookUseCase>[
      for (final variant in HiveButtonVariant.values) ...<WidgetbookUseCase>[
        for (final state in PreviewState.values)
          WidgetbookUseCase(
            name: '${_variantName(variant)} · ${state.label}',
            builder: (context) => UseCaseFrame(
              child: StatesPreview(
                states: state.states,
                builder: (controller) => HiveButton(
                  label: 'Run workflow',
                  icon: HiveIcons.play,
                  variant: variant,
                  statesController: controller,
                  onPressed: state.isDisabled ? null : _noop,
                ),
              ),
            ),
          ),
        WidgetbookUseCase(
          name: '${_variantName(variant)} · Loading',
          builder: (context) => UseCaseFrame(
            child: HiveButton(
              label: 'Starting run',
              variant: variant,
              loading: true,
              onPressed: _noop,
            ),
          ),
        ),
      ],
      WidgetbookUseCase(
        name: 'Sizes',
        builder: (context) => UseCaseFrame(
          child: ShowcaseSection(
            title: 'Sizes',
            children: <Widget>[
              for (final size in HiveButtonSize.values)
                Labeled(
                  label: size.name,
                  child: HiveButton(
                    label: 'Run workflow',
                    icon: HiveIcons.play,
                    size: size,
                    onPressed: _noop,
                  ),
                ),
            ],
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Long label',
        builder: (context) => UseCaseFrame(
          child: SizedBox(
            width: context.hiveSpacing.space8 * 3,
            child: const HiveButton(
              label: 'Approve and continue the release checklist workflow',
              variant: HiveButtonVariant.secondary,
              onPressed: _noop,
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Playground',
        builder: (context) => UseCaseFrame(
          child: HiveButton(
            label: context.knobs.string(
              label: 'Label',
              initialValue: 'Run workflow',
            ),
            variant: context.knobs.object.dropdown<HiveButtonVariant>(
              label: 'Variant',
              options: HiveButtonVariant.values,
              labelBuilder: (v) => v.name,
            ),
            size: context.knobs.object.dropdown<HiveButtonSize>(
              label: 'Size',
              options: HiveButtonSize.values,
              initialOption: HiveButtonSize.medium,
              labelBuilder: (v) => v.name,
            ),
            icon: context.knobs.boolean(label: 'Icon', initialValue: true)
                ? HiveIcons.play
                : null,
            loading: context.knobs.boolean(label: 'Loading'),
            onPressed:
                context.knobs.boolean(label: 'Enabled', initialValue: true)
                ? _noop
                : null,
          ),
        ),
      ),
    ],
  );
}

/// `HiveIconButton`: every variant in every state, loading, sizes and
/// playground.
WidgetbookComponent iconButtonComponent() {
  return WidgetbookComponent(
    name: 'HiveIconButton',
    useCases: <WidgetbookUseCase>[
      for (final variant in HiveButtonVariant.values) ...<WidgetbookUseCase>[
        for (final state in PreviewState.values)
          WidgetbookUseCase(
            name: '${_variantName(variant)} · ${state.label}',
            builder: (context) => UseCaseFrame(
              child: StatesPreview(
                states: state.states,
                builder: (controller) => HiveIconButton(
                  icon: HiveIcons.more,
                  semanticLabel: 'More actions',
                  variant: variant,
                  statesController: controller,
                  onPressed: state.isDisabled ? null : _noop,
                ),
              ),
            ),
          ),
        WidgetbookUseCase(
          name: '${_variantName(variant)} · Loading',
          builder: (context) => UseCaseFrame(
            child: HiveIconButton(
              icon: HiveIcons.refresh,
              semanticLabel: 'Re-checking Claude Code',
              variant: variant,
              loading: true,
              onPressed: _noop,
            ),
          ),
        ),
      ],
      for (final state in PreviewState.values)
        WidgetbookUseCase(
          name: 'Danger hover · ${state.label}',
          builder: (context) => UseCaseFrame(
            child: StatesPreview(
              states: state.states,
              builder: (controller) => HiveIconButton.dangerHover(
                icon: HiveIcons.close,
                semanticLabel: 'Close to tray',
                statesController: controller,
                onPressed: state.isDisabled ? null : _noop,
              ),
            ),
          ),
        ),
      for (final state in PreviewState.values)
        WidgetbookUseCase(
          name: 'Round accent · Send · ${state.label}',
          builder: (context) => UseCaseFrame(
            child: StatesPreview(
              states: state.states,
              builder: (controller) => HiveIconButton(
                icon: HiveIcons.send,
                semanticLabel: 'Send',
                variant: HiveButtonVariant.primary,
                statesController: controller,
                onPressed: state.isDisabled ? null : _noop,
              ),
            ),
          ),
        ),
      WidgetbookUseCase(
        name: 'Round accent · Sending (loading)',
        builder: (context) => const UseCaseFrame(
          child: HiveIconButton(
            icon: HiveIcons.send,
            semanticLabel: 'Send',
            variant: HiveButtonVariant.primary,
            loading: true,
            onPressed: _noop,
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Round accent · Stop',
        builder: (context) => const UseCaseFrame(
          child: HiveIconButton(
            icon: HiveIcons.stop,
            semanticLabel: 'Stop',
            variant: HiveButtonVariant.primary,
            onPressed: _noop,
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Round accent · Disabled with reason',
        builder: (context) => const UseCaseFrame(
          child: HiveIconButton(
            icon: HiveIcons.send,
            semanticLabel: 'Send',
            variant: HiveButtonVariant.primary,
            onPressed: null,
            disabledReason: 'Type a message or attach a file to send.',
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Disabled · With reason',
        builder: (context) => const UseCaseFrame(
          child: HiveIconButton(
            icon: HiveIcons.copy,
            semanticLabel: 'Duplicate workflow',
            onPressed: null,
            disabledReason: 'Unavailable while the workflow is being deleted.',
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Disabled · With reason (secondary)',
        builder: (context) => const UseCaseFrame(
          child: HiveIconButton(
            icon: HiveIcons.copy,
            semanticLabel: 'Duplicate workflow',
            variant: HiveButtonVariant.secondary,
            onPressed: null,
            disabledReason: 'Unavailable while the workflow is being deleted.',
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Sizes',
        builder: (context) => UseCaseFrame(
          child: ShowcaseSection(
            title: 'Sizes',
            children: <Widget>[
              for (final size in HiveButtonSize.values)
                Labeled(
                  label: size.name,
                  child: HiveIconButton(
                    icon: HiveIcons.add,
                    semanticLabel: 'New workflow',
                    variant: HiveButtonVariant.secondary,
                    size: size,
                    onPressed: _noop,
                  ),
                ),
            ],
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Loading sizes',
        builder: (context) => UseCaseFrame(
          child: ShowcaseSection(
            title: 'Loading sizes',
            children: <Widget>[
              for (final size in HiveButtonSize.values)
                Labeled(
                  label: size.name,
                  child: HiveIconButton(
                    icon: HiveIcons.refresh,
                    semanticLabel: 'Re-checking Codex',
                    variant: HiveButtonVariant.secondary,
                    size: size,
                    loading: true,
                    onPressed: _noop,
                  ),
                ),
            ],
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Re-check flow',
        builder: (context) => const UseCaseFrame(child: _RecheckDemo()),
      ),
      WidgetbookUseCase(
        name: 'Playground',
        builder: (context) {
          final semanticLabel = context.knobs.string(
            label: 'Semantic label',
            initialValue: 'Re-check Gemini CLI',
          );
          final variant = context.knobs.object.dropdown<HiveButtonVariant>(
            label: 'Variant',
            options: HiveButtonVariant.values,
            initialOption: HiveButtonVariant.secondary,
            labelBuilder: (v) => v.name,
          );
          final size = context.knobs.object.dropdown<HiveButtonSize>(
            label: 'Size',
            options: HiveButtonSize.values,
            initialOption: HiveButtonSize.medium,
            labelBuilder: (v) => v.name,
          );
          final dangerHover = context.knobs.boolean(label: 'Danger hover');
          final loading = context.knobs.boolean(label: 'Loading');
          final disabledReason = context.knobs.string(
            label: 'Disabled reason',
            initialValue: 'Unavailable while the workflow is being deleted.',
          );
          final onPressed =
              context.knobs.boolean(label: 'Enabled', initialValue: true)
              ? _noop
              : null;

          return UseCaseFrame(
            child: dangerHover
                ? HiveIconButton.dangerHover(
                    icon: HiveIcons.refresh,
                    semanticLabel: semanticLabel,
                    size: size,
                    loading: loading,
                    disabledReason: disabledReason,
                    onPressed: onPressed,
                  )
                : HiveIconButton(
                    icon: HiveIcons.refresh,
                    semanticLabel: semanticLabel,
                    variant: variant,
                    size: size,
                    loading: loading,
                    disabledReason: disabledReason,
                    onPressed: onPressed,
                  ),
          );
        },
      ),
    ],
  );
}

/// A harness card's re-check button: loads for two `long` periods, then
/// confirms with a toast.
class _RecheckDemo extends StatefulWidget {
  const new();

  @override
  State<_RecheckDemo> createState() => _RecheckDemoState();
}

class _RecheckDemoState extends State<_RecheckDemo> {
  bool _loading = false;

  Future<void> _recheck() async {
    setState(() => _loading = true);
    await Future<void>.delayed(context.hiveMotion.long * 2);
    if (!mounted) return;
    setState(() => _loading = false);
    HiveToast.show(
      context,
      message: 'Claude Code is ready',
      tone: HiveToastTone.success,
    );
  }

  @override
  Widget build(BuildContext context) {
    return HiveIconButton(
      icon: HiveIcons.refresh,
      semanticLabel: 'Re-check Claude Code',
      variant: HiveButtonVariant.secondary,
      loading: _loading,
      onPressed: _recheck,
    );
  }
}

/// `HiveCard`: surfaces, interactive states and realistic content.
WidgetbookComponent cardComponent() {
  Widget metric(BuildContext context) {
    final colors = context.hiveColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          'Active runs',
          style: context.hiveTypography.label.copyWith(
            color: colors.onSurfaceMuted,
          ),
        ),
        Text(
          '3',
          style: context.hiveTypography.number.copyWith(
            color: colors.onSurface,
          ),
        ),
        Text(
          '2 waiting for approval',
          style: context.hiveTypography.bodySmall.copyWith(
            color: colors.onSurfaceMuted,
          ),
        ),
      ],
    );
  }

  Widget sized(BuildContext context, Widget child) =>
      SizedBox(width: context.hiveSpacing.space8 * 4, child: child);

  return WidgetbookComponent(
    name: 'HiveCard',
    useCases: <WidgetbookUseCase>[
      for (final surface in HiveCardSurface.values)
        WidgetbookUseCase(
          name: 'Static · ${surface.name}',
          builder: (context) => UseCaseFrame(
            child: sized(
              context,
              HiveCard(surface: surface, child: metric(context)),
            ),
          ),
        ),
      for (final state in PreviewState.values)
        if (!state.isDisabled)
          WidgetbookUseCase(
            name: 'Interactive · ${state.label}',
            builder: (context) => UseCaseFrame(
              child: sized(
                context,
                StatesPreview(
                  states: state.states,
                  builder: (controller) => HiveCard(
                    semanticLabel: 'Active runs: 3',
                    statesController: controller,
                    onPressed: _noop,
                    child: metric(context),
                  ),
                ),
              ),
            ),
          ),
      WidgetbookUseCase(
        name: 'Busy · Deleting',
        builder: (context) => UseCaseFrame(
          child: sized(
            context,
            HiveCard(
              busy: true,
              semanticLabel: 'Open Release checklist',
              statusLabel: 'Deleting…',
              surface: HiveCardSurface.surface2,
              child: _busyRowContent(context, 'Deleting…'),
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Busy · Stopping runs',
        builder: (context) => UseCaseFrame(
          child: sized(
            context,
            HiveCard(
              busy: true,
              semanticLabel: 'Open Release checklist',
              statusLabel: 'Deleting… (stopping 2 of 3 runs)',
              surface: HiveCardSurface.surface2,
              child: _busyRowContent(
                context,
                'Deleting… (stopping 2 of 3 runs)',
              ),
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Busy · with disabled actions',
        builder: (context) {
          final spacing = context.hiveSpacing;
          const reason = 'Unavailable while the workflow is being deleted.';
          return UseCaseFrame(
            child: sized(
              context,
              HiveCard(
                busy: true,
                semanticLabel: 'Open Release checklist',
                statusLabel: 'Deleting…',
                surface: HiveCardSurface.surface2,
                child: Row(
                  children: <Widget>[
                    Expanded(child: _busyRowContent(context, 'Deleting…')),
                    SizedBox(width: spacing.space2),
                    const HiveIconButton(
                      icon: HiveIcons.play,
                      semanticLabel: 'Run workflow',
                      onPressed: null,
                      disabledReason: reason,
                    ),
                    SizedBox(width: spacing.space1),
                    const HiveIconButton(
                      icon: HiveIcons.copy,
                      semanticLabel: 'Duplicate workflow',
                      onPressed: null,
                      disabledReason: reason,
                    ),
                    SizedBox(width: spacing.space1),
                    const HiveIconButton(
                      icon: HiveIcons.delete,
                      semanticLabel: 'Delete workflow',
                      onPressed: null,
                      disabledReason: reason,
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ],
  );
}

Widget _busyRowContent(BuildContext context, String statusLabel) {
  final colors = context.hiveColors;
  final spacing = context.hiveSpacing;
  final typography = context.hiveTypography;
  return Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: <Widget>[
      Text(
        'Release checklist',
        style: typography.titleSmall.copyWith(color: colors.onSurface),
      ),
      SizedBox(height: spacing.spaceHalf),
      ExcludeSemantics(
        child: HiveBadge(label: statusLabel, tone: HiveBadgeTone.warning),
      ),
      SizedBox(height: spacing.spaceHalf),
      Text(
        '4 nodes · 3 edges',
        style: typography.bodySmall.copyWith(color: colors.onSurfaceMuted),
      ),
    ],
  );
}

/// `HiveRailItem`: collapsed and expanded, active and inactive, every state.
WidgetbookComponent railItemComponent() {
  return WidgetbookComponent(
    name: 'HiveRailItem',
    useCases: <WidgetbookUseCase>[
      for (final expanded in <bool>[false, true])
        for (final selected in <bool>[false, true])
          for (final state in PreviewState.values)
            WidgetbookUseCase(
              name:
                  '${expanded ? 'Expanded' : 'Collapsed'} · '
                  '${selected ? 'Active' : 'Inactive'} · ${state.label}',
              builder: (context) => UseCaseFrame(
                child: SizedBox(
                  width: expanded ? context.hiveSpacing.space8 * 4 : null,
                  child: StatesPreview(
                    states: state.states,
                    builder: (controller) => HiveRailItem(
                      icon: HiveIcons.workflows,
                      label: 'Workflows',
                      selected: selected,
                      expanded: expanded,
                      statesController: controller,
                      onPressed: state.isDisabled ? null : _noop,
                    ),
                  ),
                ),
              ),
            ),
      for (final expanded in <bool>[false, true])
        for (final selected in <bool>[false, true])
          for (final count in <int>[3, 128])
            WidgetbookUseCase(
              name:
                  '${expanded ? 'Expanded' : 'Collapsed'} · '
                  '${selected ? 'Active' : 'Inactive'} · Badge '
                  '${HiveRailItem.badgeText(count)}',
              builder: (context) => UseCaseFrame(
                child: SizedBox(
                  width: expanded ? context.hiveSpacing.space8 * 4 : null,
                  child: HiveRailItem(
                    icon: HiveIcons.pauses,
                    label: 'Pauses',
                    semanticLabel: 'Pauses, $count pending',
                    badgeCount: count,
                    selected: selected,
                    expanded: expanded,
                    onPressed: _noop,
                  ),
                ),
              ),
            ),
      WidgetbookUseCase(
        name: 'Expanded · Long label · Badge 99+',
        builder: (context) => UseCaseFrame(
          child: SizedBox(
            width: context.hiveSpacing.space8 * 4,
            child: const HiveRailItem(
              icon: HiveIcons.pauses,
              label: 'Pauses waiting for a human answer across every workflow',
              semanticLabel: 'Pauses, 128 pending',
              badgeCount: 128,
              expanded: true,
              onPressed: _noop,
            ),
          ),
        ),
      ),
    ],
  );
}

/// `HiveRailCollapsibleSection`: collapsed, expanded, hovered, and focused.
WidgetbookComponent railCollapsibleSectionComponent() {
  Widget inRail(
    BuildContext context, {
    required bool expanded,
    Set<WidgetState> states = const <WidgetState>{},
  }) {
    return UseCaseFrame(
      child: SizedBox(
        height: context.hiveSpacing.space8 * 6,
        child: HiveSideRail(
          destinations: railDestinations,
          selectedIndex: 0,
          onSelected: (_) {},
          initiallyExpanded: true,
          markLabel: 'Agentic Hive',
          expandLabel: 'Expand navigation',
          collapseLabel: 'Collapse navigation',
          collapsibleSection: StatesPreview(
            states: states,
            builder: (controller) => HiveRailCollapsibleSection(
              icon: HiveIcons.chat,
              label: 'Chats',
              expanded: expanded,
              onExpansionChanged: (_) {},
              statesController: controller,
              child: const Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  HiveTreeItem(label: 'Refactor side rail', onPressed: _noop),
                  HiveTreeItem(
                    label: 'Fix Windows socket',
                    selected: true,
                    onPressed: _noop,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  return WidgetbookComponent(
    name: 'HiveRailCollapsibleSection',
    useCases: <WidgetbookUseCase>[
      WidgetbookUseCase(
        name: 'Rail section · Collapsed',
        builder: (context) => inRail(context, expanded: false),
      ),
      WidgetbookUseCase(
        name: 'Rail section · Expanded',
        builder: (context) => inRail(context, expanded: true),
      ),
      WidgetbookUseCase(
        name: 'Rail section · Hovered',
        builder: (context) => inRail(
          context,
          expanded: false,
          states: const <WidgetState>{WidgetState.hovered},
        ),
      ),
      WidgetbookUseCase(
        name: 'Rail section · Focused',
        builder: (context) => inRail(
          context,
          expanded: false,
          states: const <WidgetState>{WidgetState.focused},
        ),
      ),
    ],
  );
}

/// The shell destinations used by the rail use cases.
const List<HiveRailDestination> railDestinations = <HiveRailDestination>[
  HiveRailDestination(icon: HiveIcons.overview, label: 'Overview'),
  HiveRailDestination(icon: HiveIcons.workflows, label: 'Workflows'),
  HiveRailDestination(icon: HiveIcons.runs, label: 'Runs'),
  HiveRailDestination(icon: HiveIcons.pauses, label: 'Pauses'),
  HiveRailDestination(icon: HiveIcons.agents, label: 'Agents'),
  HiveRailDestination(icon: HiveIcons.harnesses, label: 'Harnesses'),
];

/// Footer destinations pinned below the rail hairline (Settings, index 6).
const List<HiveRailDestination> railFooterDestinations = <HiveRailDestination>[
  HiveRailDestination(icon: HiveIcons.settings, label: 'Settings'),
];

/// [railDestinations] with three pending pauses on the Pauses destination.
const List<HiveRailDestination> railDestinationsWithBadge =
    <HiveRailDestination>[
      HiveRailDestination(icon: HiveIcons.overview, label: 'Overview'),
      HiveRailDestination(icon: HiveIcons.workflows, label: 'Workflows'),
      HiveRailDestination(icon: HiveIcons.runs, label: 'Runs'),
      HiveRailDestination(
        icon: HiveIcons.pauses,
        label: 'Pauses',
        badgeCount: 3,
        semanticLabel: 'Pauses, 3 pending',
      ),
      HiveRailDestination(icon: HiveIcons.agents, label: 'Agents'),
      HiveRailDestination(icon: HiveIcons.harnesses, label: 'Harnesses'),
    ];

/// [railDestinations] with an overlong Harnesses label for truncation checks.
const List<HiveRailDestination> railDestinationsWithLongLabels =
    <HiveRailDestination>[
      HiveRailDestination(icon: HiveIcons.overview, label: 'Overview'),
      HiveRailDestination(icon: HiveIcons.workflows, label: 'Workflows'),
      HiveRailDestination(icon: HiveIcons.runs, label: 'Runs'),
      HiveRailDestination(icon: HiveIcons.pauses, label: 'Pauses'),
      HiveRailDestination(icon: HiveIcons.agents, label: 'Agents'),
      HiveRailDestination(
        icon: HiveIcons.harnesses,
        label: 'Harnesses and every configured command-line harness',
      ),
    ];

/// [railFooterDestinations] with an overlong Settings label for truncation
/// checks.
const List<HiveRailDestination> railFooterDestinationsWithLongLabel =
    <HiveRailDestination>[
      HiveRailDestination(
        icon: HiveIcons.settings,
        label: 'Settings and application preferences',
      ),
    ];

/// `HiveSideRail`: collapsed, expanded and an interactive shell.
WidgetbookComponent sideRailComponent() {
  Widget rail(
    BuildContext context, {
    required bool expanded,
    List<HiveRailDestination> destinations = railDestinations,
    List<HiveRailDestination> footerDestinations = railFooterDestinations,
    int selectedIndex = 1,
    HiveRailSection? section,
    HiveRailWorkspaceSelector? workspaceSelector,
    Widget? collapsibleSection,
  }) {
    return Padding(
      padding: EdgeInsets.all(context.hiveSpacing.space2),
      child: SizedBox(
        height: context.hiveSpacing.space8 * 10,
        child: HiveSideRail(
          destinations: destinations,
          footerDestinations: footerDestinations,
          selectedIndex: selectedIndex,
          onSelected: (_) {},
          initiallyExpanded: expanded,
          markLabel: 'Agentic Hive',
          expandLabel: 'Expand navigation',
          collapseLabel: 'Collapse navigation',
          workspaceSelector: workspaceSelector,
          section: section,
          collapsibleSection: collapsibleSection,
        ),
      ),
    );
  }

  HiveRailWorkspaceSelector staticWorkspaceSelector({
    HiveRailSectionController? controller,
  }) {
    return HiveRailWorkspaceSelector(
      selector: const HiveTreeItem(
        label: 'Global',
        leading: HiveIcon(HiveIcons.global),
        onPressed: _noop,
      ),
      icon: HiveIcons.global,
      semanticLabel: 'Global',
      controller: controller,
      panel: Builder(
        builder: (context) {
          final spacing = context.hiveSpacing;
          return ListView(
            padding: EdgeInsets.all(spacing.space1),
            children: <Widget>[
              const HiveTreeItem(
                label: 'Global',
                leading: HiveIcon(HiveIcons.global),
                selected: true,
                onPressed: _noop,
              ),
              SizedBox(height: spacing.spaceHalf),
              const HiveTreeItem(
                label: 'agentic-hive',
                leading: HiveIcon(HiveIcons.folder),
                onPressed: _noop,
              ),
              SizedBox(height: spacing.spaceHalf),
              const HiveTreeItem(
                label: 'docs-site',
                leading: HiveIcon(HiveIcons.folder),
                onPressed: _noop,
              ),
            ],
          );
        },
      ),
    );
  }

  Widget staticChatsSection() {
    return const HiveCollapsibleSection(
      title: 'Chats',
      initiallyExpanded: true,
      child: Column(
        children: <Widget>[
          HiveTreeItem(label: 'Refactor side rail', onPressed: _noop),
          HiveTreeItem(label: 'Fix golden tests', onPressed: _noop),
        ],
      ),
    );
  }

  HiveRailSection staticSection({
    int? badgeCount,
    bool pinned = false,
    bool longContent = false,
  }) {
    return HiveRailSection(
      icon: HiveIcons.folder,
      label: 'Workspaces',
      title: 'Workspaces',
      badgeCount: badgeCount,
      semanticLabel: badgeCount != null && badgeCount > 0
          ? 'Workspaces, $badgeCount active runs'
          : null,
      pinned: pinned,
      onPinnedChanged: pinned ? (_) {} : null,
      trailing: pinned
          ? const HiveIconButton(
              icon: HiveIcons.refresh,
              semanticLabel: 'Refresh workspaces',
              size: HiveButtonSize.small,
              onPressed: _noop,
            )
          : null,
      child: longContent
          ? Builder(
              builder: (context) {
                final spacing = context.hiveSpacing;
                return ListView.builder(
                  padding: EdgeInsets.all(spacing.space1),
                  itemCount: 24,
                  itemBuilder: (context, index) => Padding(
                    padding: EdgeInsets.only(bottom: spacing.spaceHalf),
                    child: HiveTreeItem(
                      label: 'workspace-$index',
                      leading: const HiveIcon(HiveIcons.folder),
                      onPressed: _noop,
                    ),
                  ),
                );
              },
            )
          : const SizedBox.shrink(),
    );
  }

  return WidgetbookComponent(
    name: 'HiveSideRail',
    useCases: <WidgetbookUseCase>[
      WidgetbookUseCase(
        name: 'Collapsed (default)',
        builder: (context) => Align(
          alignment: Alignment.centerLeft,
          child: rail(context, expanded: false),
        ),
      ),
      WidgetbookUseCase(
        name: 'Expanded',
        builder: (context) => Align(
          alignment: Alignment.centerLeft,
          child: rail(context, expanded: true),
        ),
      ),
      WidgetbookUseCase(
        name: 'Collapsed · Badges 3 and 99+',
        builder: (context) => Align(
          alignment: Alignment.centerLeft,
          child: rail(
            context,
            expanded: false,
            destinations: railDestinationsWithBadge,
            section: staticSection(badgeCount: 128),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Expanded · Badges 3 and 99+',
        builder: (context) => Align(
          alignment: Alignment.centerLeft,
          child: rail(
            context,
            expanded: true,
            destinations: railDestinationsWithBadge,
            section: staticSection(badgeCount: 128),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Collapsed · Footer active',
        builder: (context) => Align(
          alignment: Alignment.centerLeft,
          child: rail(
            context,
            expanded: false,
            selectedIndex: railDestinations.length,
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Expanded · Footer active',
        builder: (context) => Align(
          alignment: Alignment.centerLeft,
          child: rail(
            context,
            expanded: true,
            selectedIndex: railDestinations.length,
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Expanded · Long labels',
        builder: (context) => Align(
          alignment: Alignment.centerLeft,
          child: rail(
            context,
            expanded: true,
            destinations: railDestinationsWithLongLabels,
            footerDestinations: railFooterDestinationsWithLongLabel,
            section: staticSection(),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Interactive shell',
        builder: (context) => const _RailShell(),
      ),
      WidgetbookUseCase(
        name: 'With section · Collapsed',
        builder: (context) => Align(
          alignment: Alignment.centerLeft,
          child: rail(context, expanded: false, section: staticSection()),
        ),
      ),
      WidgetbookUseCase(
        name: 'With section · Collapsed · Badge',
        builder: (context) => Align(
          alignment: Alignment.centerLeft,
          child: rail(
            context,
            expanded: false,
            section: staticSection(badgeCount: 2),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'With section · Expanded · Badge',
        builder: (context) => Align(
          alignment: Alignment.centerLeft,
          child: rail(
            context,
            expanded: true,
            section: staticSection(badgeCount: 2),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'With section · Pinned · Long content',
        builder: (context) => Align(
          alignment: Alignment.centerLeft,
          child: rail(
            context,
            expanded: false,
            section: staticSection(
              badgeCount: 2,
              pinned: true,
              longContent: true,
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'With section · Interactive',
        builder: (context) => const _RailSectionShowcase(),
      ),
      WidgetbookUseCase(
        name: 'Expanded · Workspace selector + Chats section',
        builder: (context) => Align(
          alignment: Alignment.centerLeft,
          child: rail(
            context,
            expanded: true,
            workspaceSelector: staticWorkspaceSelector(),
            collapsibleSection: staticChatsSection(),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Collapsed · Workspace selector',
        builder: (context) => Align(
          alignment: Alignment.centerLeft,
          child: rail(
            context,
            expanded: false,
            workspaceSelector: staticWorkspaceSelector(),
            collapsibleSection: staticChatsSection(),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Collapsed · Workspace flyout open',
        builder: (context) => _RailWorkspaceFlyoutShowcase(
          buildRail: (controller) => Align(
            alignment: Alignment.centerLeft,
            child: rail(
              context,
              expanded: false,
              workspaceSelector: staticWorkspaceSelector(
                controller: controller,
              ),
              collapsibleSection: staticChatsSection(),
            ),
          ),
        ),
      ),
    ],
  );
}

class _RailWorkspaceFlyoutShowcase extends StatefulWidget {
  const new({required this.buildRail});

  final Widget Function(HiveRailSectionController controller) buildRail;

  @override
  State<_RailWorkspaceFlyoutShowcase> createState() =>
      _RailWorkspaceFlyoutShowcaseState();
}

class _RailWorkspaceFlyoutShowcaseState
    extends State<_RailWorkspaceFlyoutShowcase> {
  final HiveRailSectionController _controller = HiveRailSectionController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _controller.open();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.buildRail(_controller);
}

class _RailShell extends StatefulWidget {
  const new();

  @override
  State<_RailShell> createState() => _RailShellState();
}

/// `HiveTitleBar`: restored and maximized states.
WidgetbookComponent titleBarComponent() {
  const labels = HiveTitleBarLabels(
    minimize: 'Minimize',
    maximize: 'Maximize',
    restore: 'Restore',
    close: 'Close to tray',
  );

  Widget frame({required bool isMaximized}) {
    return UseCaseFrame(
      child: SizedBox(
        width: 720,
        child: HiveTitleBar(
          isMaximized: isMaximized,
          labels: labels,
          onMinimize: _noop,
          onToggleMaximize: _noop,
          onClose: _noop,
        ),
      ),
    );
  }

  return WidgetbookComponent(
    name: 'HiveTitleBar',
    useCases: <WidgetbookUseCase>[
      WidgetbookUseCase(
        name: 'Title bar · Restored',
        builder: (context) => frame(isMaximized: false),
      ),
      WidgetbookUseCase(
        name: 'Title bar · Maximized',
        builder: (context) => frame(isMaximized: true),
      ),
      for (final state in <PreviewState>[
        PreviewState.hovered,
        PreviewState.focused,
        PreviewState.pressed,
      ])
        WidgetbookUseCase(
          name: 'Caption buttons · ${state.label}',
          builder: (context) =>
              UseCaseFrame(child: _CaptionButtonsPreview(state: state)),
        ),
    ],
  );
}

/// The three caption buttons on the strip `background`, all seeded with the
/// same [state] so hover, focus and pressed (and close on `danger`) can be
/// reviewed side by side.
class _CaptionButtonsPreview extends StatelessWidget {
  const new({required this.state});

  final PreviewState state;

  @override
  Widget build(BuildContext context) {
    final spacing = context.hiveSpacing;
    Widget button({
      required HiveIconData icon,
      required String label,
      bool dangerHover = false,
    }) => StatesPreview(
      states: state.states,
      builder: (controller) => dangerHover
          ? HiveIconButton.dangerHover(
              icon: icon,
              semanticLabel: label,
              size: HiveButtonSize.small,
              statesController: controller,
              onPressed: _noop,
            )
          : HiveIconButton(
              icon: icon,
              semanticLabel: label,
              size: HiveButtonSize.small,
              statesController: controller,
              onPressed: _noop,
            ),
    );

    return ColoredBox(
      color: context.hiveColors.background,
      child: Padding(
        padding: EdgeInsets.all(spacing.space1),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: spacing.spaceHalf,
          children: <Widget>[
            button(icon: HiveIcons.minimize, label: 'Minimize'),
            button(icon: HiveIcons.maximize, label: 'Maximize'),
            button(
              icon: HiveIcons.close,
              label: 'Close to tray',
              dangerHover: true,
            ),
          ],
        ),
      ),
    );
  }
}

class _RailShellState extends State<_RailShell> {
  int _selected = 0;

  @override
  Widget build(BuildContext context) {
    final spacing = context.hiveSpacing;
    final destination = <HiveRailDestination>[
      ...railDestinations,
      ...railFooterDestinations,
    ][_selected];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: EdgeInsets.all(spacing.space2),
          child: HiveSideRail(
            destinations: railDestinations,
            footerDestinations: railFooterDestinations,
            selectedIndex: _selected,
            onSelected: (i) => setState(() => _selected = i),
            markLabel: 'Agentic Hive',
            expandLabel: 'Expand navigation',
            collapseLabel: 'Collapse navigation',
          ),
        ),
        Expanded(
          child: Padding(
            padding: EdgeInsets.all(spacing.space4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                HivePageHeader(title: destination.label),
                Expanded(
                  child: HiveEmptyState(
                    icon: destination.icon,
                    title: 'Nothing in ${destination.label} yet',
                    message:
                        'This area is a placeholder until its feature '
                        'lands.',
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _RailSectionShowcase extends StatefulWidget {
  const new();

  @override
  State<_RailSectionShowcase> createState() => _RailSectionShowcaseState();
}

class _RailSectionShowcaseState extends State<_RailSectionShowcase> {
  int _selected = 0;
  bool _pinned = false;
  final HiveRailSectionController _controller = HiveRailSectionController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final spacing = context.hiveSpacing;
    final colors = context.hiveColors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: EdgeInsets.all(spacing.space2),
          child: HiveSideRail(
            destinations: const <HiveRailDestination>[
              HiveRailDestination(icon: HiveIcons.overview, label: 'Overview'),
              HiveRailDestination(
                icon: HiveIcons.workflows,
                label: 'Workflows',
              ),
              HiveRailDestination(icon: HiveIcons.runs, label: 'Runs'),
            ],
            footerDestinations: railFooterDestinations,
            selectedIndex: _selected,
            onSelected: (i) => setState(() => _selected = i),
            markLabel: 'Agentic Hive',
            expandLabel: 'Expand navigation',
            collapseLabel: 'Collapse navigation',
            section: HiveRailSection(
              icon: HiveIcons.folder,
              label: 'Workspaces',
              title: 'Workspaces',
              badgeCount: 2,
              semanticLabel: 'Workspaces, 2 active runs',
              pinned: _pinned,
              onPinnedChanged: (value) => setState(() => _pinned = value),
              controller: _controller,
              trailing: HiveIconButton(
                icon: HiveIcons.refresh,
                semanticLabel: 'Refresh workspaces',
                onPressed: () {},
              ),
              child: ListView.builder(
                padding: EdgeInsets.all(spacing.space1),
                itemCount: 24,
                itemBuilder: (context, index) => Padding(
                  padding: EdgeInsets.only(bottom: spacing.spaceHalf),
                  child: HiveTreeItem(
                    label: 'workspace-$index',
                    leading: const HiveIcon(HiveIcons.folder),
                    onPressed: _controller.close,
                  ),
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: Center(
            child: Text(
              'Hover, click, or pin the Workspaces section.',
              style: context.hiveTypography.body.copyWith(
                color: colors.onSurfaceMuted,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// `HiveTreeItem`: every state, indent levels, expand/collapse, highlighted
/// pending pause, and an interactive tree.
WidgetbookComponent treeItemComponent() {
  Widget frame(BuildContext context, Widget child) => UseCaseFrame(
    child: SizedBox(width: context.hiveSpacing.space8 * 4.5, child: child),
  );

  return WidgetbookComponent(
    name: 'HiveTreeItem',
    useCases: <WidgetbookUseCase>[
      for (final state in PreviewState.values)
        WidgetbookUseCase(
          name: state.label,
          builder: (context) => frame(
            context,
            StatesPreview(
              states: state.states,
              builder: (controller) => HiveTreeItem(
                label: 'agentic-hive',
                subtitle: 'feature/workspaces',
                leading: const HiveStatusDot(
                  status: HiveNodeStatus.running,
                  semanticLabel: 'Running',
                ),
                trailing: const HiveBadge(label: 'primary'),
                expanded: true,
                onToggleExpand: state.isDisabled ? null : _noop,
                statesController: controller,
                onPressed: state.isDisabled ? null : _noop,
              ),
            ),
          ),
        ),
      WidgetbookUseCase(
        name: 'Selected',
        builder: (context) => frame(
          context,
          const HiveTreeItem(
            label: 'Build & test',
            subtitle: '1m 12s',
            indentLevel: 2,
            leading: HiveStatusDot(
              status: HiveNodeStatus.running,
              semanticLabel: 'Running',
            ),
            selected: true,
            onPressed: _noop,
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Highlighted (pending pause)',
        builder: (context) => frame(
          context,
          const HiveTreeItem(
            label: 'Deploy preview',
            subtitle: '3m 45s',
            indentLevel: 2,
            leading: HiveStatusDot(
              status: HiveNodeStatus.paused,
              semanticLabel: 'Paused',
            ),
            trailing: HiveBadge(label: 'pause', tone: HiveBadgeTone.warning),
            highlighted: true,
            onPressed: _noop,
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Selected · Highlighted',
        builder: (context) => frame(
          context,
          const HiveTreeItem(
            label: 'Deploy preview',
            subtitle: '3m 45s',
            indentLevel: 2,
            leading: HiveStatusDot(
              status: HiveNodeStatus.paused,
              semanticLabel: 'Paused',
            ),
            trailing: HiveBadge(label: 'pause', tone: HiveBadgeTone.warning),
            selected: true,
            highlighted: true,
            onPressed: _noop,
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Collapsed',
        builder: (context) => frame(
          context,
          HiveTreeItem(
            label: 'agentic-hive',
            leading: HiveIcon(
              HiveIcons.folder,
              size: context.hiveSpacing.space2,
              color: context.hiveColors.onSurfaceMuted,
            ),
            trailing: const HiveBadge(label: '2', tone: HiveBadgeTone.warning),
            expanded: false,
            onToggleExpand: _noop,
            onPressed: _noop,
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Tree hierarchy',
        builder: (context) => frame(context, const _TreeDemo()),
      ),
      WidgetbookUseCase(
        name: 'Long label',
        builder: (context) => frame(
          context,
          const HiveTreeItem(
            label: 'implement-workspaces-and-live-side-rail-tree-workflow',
            subtitle: 'feature/workspaces-with-long-branch-name',
            indentLevel: 1,
            leading: HiveStatusDot(
              status: HiveNodeStatus.succeeded,
              semanticLabel: 'Succeeded',
            ),
            trailing: HiveBadge(label: 'primary'),
            onPressed: _noop,
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Playground',
        builder: (context) => frame(
          context,
          HiveTreeItem(
            label: context.knobs.string(
              label: 'Label',
              initialValue: 'Build & test',
            ),
            subtitle:
                context.knobs.boolean(
                  label: 'Show subtitle',
                  initialValue: true,
                )
                ? context.knobs.string(
                    label: 'Subtitle',
                    initialValue: '2m 14s',
                  )
                : null,
            indentLevel: context.knobs.int.slider(
              label: 'Indent level',
              max: 3,
              initialValue: 1,
            ),
            leading: const HiveStatusDot(
              status: HiveNodeStatus.running,
              semanticLabel: 'Running',
            ),
            trailing:
                context.knobs.boolean(label: 'Show badge', initialValue: true)
                ? const HiveBadge(label: 'primary')
                : null,
            expanded:
                context.knobs.boolean(label: 'Expandable', initialValue: true)
                ? context.knobs.boolean(label: 'Expanded', initialValue: true)
                : null,
            onToggleExpand: _noop,
            selected: context.knobs.boolean(label: 'Selected'),
            highlighted: context.knobs.boolean(label: 'Highlighted'),
            onPressed:
                context.knobs.boolean(label: 'Enabled', initialValue: true)
                ? _noop
                : null,
          ),
        ),
      ),
    ],
  );
}

class _TreeDemo extends StatefulWidget {
  const new();

  @override
  State<_TreeDemo> createState() => _TreeDemoState();
}

class _TreeDemoState extends State<_TreeDemo> {
  bool _workspaceExpanded = true;
  bool _primaryExpanded = true;
  String _selectedId = 'run-2';

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        HiveTreeItem(
          label: 'agentic-hive',
          leading: HiveIcon(
            HiveIcons.folder,
            size: spacing.space2,
            color: colors.onSurfaceMuted,
          ),
          trailing: const HiveBadge(label: '2', tone: HiveBadgeTone.warning),
          expanded: _workspaceExpanded,
          selected: _selectedId == 'ws',
          onToggleExpand: () =>
              setState(() => _workspaceExpanded = !_workspaceExpanded),
          onPressed: () => setState(() => _selectedId = 'ws'),
        ),
        if (_workspaceExpanded) ...<Widget>[
          HiveTreeItem(
            label: 'Primary checkout',
            subtitle: 'feature/workspaces',
            indentLevel: 1,
            leading: HiveIcon(
              HiveIcons.branch,
              size: spacing.space2,
              color: colors.onSurfaceMuted,
            ),
            trailing: const HiveBadge(label: 'primary'),
            expanded: _primaryExpanded,
            selected: _selectedId == 'wt-1',
            onToggleExpand: () =>
                setState(() => _primaryExpanded = !_primaryExpanded),
            onPressed: () => setState(() => _selectedId = 'wt-1'),
          ),
          if (_primaryExpanded) ...<Widget>[
            HiveTreeItem(
              label: 'Deploy preview',
              subtitle: '3m 45s',
              indentLevel: 2,
              leading: const HiveStatusDot(
                status: HiveNodeStatus.paused,
                semanticLabel: 'Paused',
              ),
              trailing: const HiveBadge(
                label: 'pause',
                tone: HiveBadgeTone.warning,
              ),
              highlighted: true,
              selected: _selectedId == 'run-1',
              onPressed: () => setState(() => _selectedId = 'run-1'),
            ),
            HiveTreeItem(
              label: 'Unit tests',
              subtitle: '48s',
              indentLevel: 2,
              leading: const HiveStatusDot(
                status: HiveNodeStatus.running,
                semanticLabel: 'Running',
              ),
              selected: _selectedId == 'run-2',
              onPressed: () => setState(() => _selectedId = 'run-2'),
            ),
          ],
          HiveTreeItem(
            label: 'hive-tree-item',
            subtitle: 'feature/hive-tree-item',
            indentLevel: 1,
            leading: HiveIcon(
              HiveIcons.branch,
              size: spacing.space2,
              color: colors.onSurfaceMuted,
            ),
            expanded: false,
            selected: _selectedId == 'wt-2',
            onToggleExpand: _noop,
            onPressed: () => setState(() => _selectedId = 'wt-2'),
          ),
        ],
      ],
    );
  }
}
