// Not bundled by very_good test: bundling drops the golden tag, and goldens
// run on Ubuntu CI only.
@Tags(<String>['golden', 'skip_very_good_optimization'])
library;

import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/hive_test_harness.dart';
import '../helpers/sample_image.dart';

List<Widget> _composerToolbar() => <Widget>[
  HiveIconButton(
    icon: HiveIcons.add,
    semanticLabel: 'Attach files',
    variant: HiveButtonVariant.secondary,
    size: HiveButtonSize.small,
    onPressed: () {},
  ),
  HiveToolChip(
    label: 'Opus 4.6',
    semanticLabel: 'Model settings',
    icon: HiveIcons.harnessClaudeCode,
    capped: false,
    onPressed: () {},
  ),
  HiveToolbarCollapsible(
    child: HiveToolChip(
      label: 'High',
      semanticLabel: 'Effort',
      tooltip: 'Effort',
      icon: HiveIcons.effort,
      onPressed: () {},
    ),
  ),
  HiveToolbarCollapsible(
    child: HiveToolChip(
      label: 'Agent',
      semanticLabel: 'Agent',
      tooltip: 'Agent',
      icon: HiveIcons.agents,
      onPressed: () {},
    ),
  ),
  HiveToolChip(
    label: 'agentic-hive',
    semanticLabel: 'Workspace',
    icon: HiveIcons.folder,
    onPressed: () {},
  ),
];

void main() {
  setUpAll(loadHiveFonts);

  final themes = <String, ThemeData>{
    'dark': HiveTheme.dark(),
    'light': HiveTheme.light(),
  };

  for (final themeEntry in themes.entries) {
    final themeName = themeEntry.key;
    final theme = themeEntry.value;

    group('Catalog goldens ($themeName)', () {
      Future<void> pumpAndMatch(
        WidgetTester tester,
        String name,
        Widget child, {
        Size size = const Size(480, 240),
        Finder? matchFinder,
      }) async {
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          hiveTestApp(
            theme: theme,
            child: Center(child: child),
          ),
        );
        // Images decode outside the fake clock.
        await tester.runAsync(() async {
          for (final image in find.byType(Image).evaluate()) {
            await precacheImage((image.widget as Image).image, image);
          }
        });
        await tester.pumpAndSettle();

        await expectLater(
          matchFinder ?? find.byType(HiveSurface),
          matchesGoldenFile('goldens/${name}_$themeName.png'),
        );
      }

      testWidgets('HiveSideRail', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_side_rail',
          SizedBox(
            height: 400,
            child: HiveSideRail(
              destinations: const <HiveRailDestination>[
                HiveRailDestination(
                  icon: HiveIcons.overview,
                  label: 'Overview',
                ),
                HiveRailDestination(
                  icon: HiveIcons.workflows,
                  label: 'Workflows',
                ),
              ],
              selectedIndex: 0,
              onSelected: (_) {},
              markLabel: 'Agentic Hive',
              expandLabel: 'Expand',
              collapseLabel: 'Collapse',
            ),
          ),
          size: const Size(320, 440),
        );
      });

      testWidgets('HiveSideRail footer collapsed', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_side_rail_footer_collapsed',
          SizedBox(
            height: 400,
            child: HiveSideRail(
              destinations: const <HiveRailDestination>[
                HiveRailDestination(
                  icon: HiveIcons.overview,
                  label: 'Overview',
                ),
                HiveRailDestination(
                  icon: HiveIcons.workflows,
                  label: 'Workflows',
                ),
              ],
              footerDestinations: const <HiveRailDestination>[
                HiveRailDestination(
                  icon: HiveIcons.settings,
                  label: 'Settings',
                ),
              ],
              selectedIndex: 2,
              onSelected: (_) {},
              markLabel: 'Agentic Hive',
              expandLabel: 'Expand',
              collapseLabel: 'Collapse',
            ),
          ),
          size: const Size(320, 440),
        );
      });

      testWidgets('HiveSideRail footer expanded', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_side_rail_footer_expanded',
          SizedBox(
            height: 400,
            child: HiveSideRail(
              destinations: const <HiveRailDestination>[
                HiveRailDestination(
                  icon: HiveIcons.overview,
                  label: 'Overview',
                ),
                HiveRailDestination(
                  icon: HiveIcons.workflows,
                  label: 'Workflows',
                ),
              ],
              footerDestinations: const <HiveRailDestination>[
                HiveRailDestination(
                  icon: HiveIcons.settings,
                  label: 'Settings',
                ),
              ],
              selectedIndex: 2,
              onSelected: (_) {},
              initiallyExpanded: true,
              markLabel: 'Agentic Hive',
              expandLabel: 'Expand',
              collapseLabel: 'Collapse',
            ),
          ),
          size: const Size(320, 440),
        );
      });

      testWidgets('HiveSideRail section collapsed', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_side_rail_section_collapsed',
          SizedBox(
            height: 440,
            child: HiveSideRail(
              destinations: const <HiveRailDestination>[
                HiveRailDestination(
                  icon: HiveIcons.overview,
                  label: 'Overview',
                ),
                HiveRailDestination(
                  icon: HiveIcons.workflows,
                  label: 'Workflows',
                ),
              ],
              selectedIndex: 0,
              onSelected: (_) {},
              markLabel: 'Agentic Hive',
              expandLabel: 'Expand',
              collapseLabel: 'Collapse',
              section: const HiveRailSection(
                icon: HiveIcons.folder,
                label: 'Workspaces',
                title: 'Workspaces',
                badgeCount: 2,
                semanticLabel: 'Workspaces, 2 active runs',
                child: SizedBox.shrink(),
              ),
            ),
          ),
          size: const Size(320, 480),
        );
      });

      testWidgets('HiveSideRail section expanded', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_side_rail_section_expanded',
          SizedBox(
            height: 440,
            child: HiveSideRail(
              destinations: const <HiveRailDestination>[
                HiveRailDestination(
                  icon: HiveIcons.overview,
                  label: 'Overview',
                ),
                HiveRailDestination(
                  icon: HiveIcons.workflows,
                  label: 'Workflows',
                ),
              ],
              selectedIndex: 0,
              onSelected: (_) {},
              initiallyExpanded: true,
              markLabel: 'Agentic Hive',
              expandLabel: 'Expand',
              collapseLabel: 'Collapse',
              section: const HiveRailSection(
                icon: HiveIcons.folder,
                label: 'Workspaces',
                title: 'Workspaces',
                badgeCount: 2,
                semanticLabel: 'Workspaces, 2 active runs',
                child: SizedBox.shrink(),
              ),
            ),
          ),
          size: const Size(360, 480),
        );
      });

      testWidgets('HiveSideRail section pinned', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_side_rail_section_pinned',
          SizedBox(
            height: 440,
            child: HiveSideRail(
              destinations: const <HiveRailDestination>[
                HiveRailDestination(
                  icon: HiveIcons.overview,
                  label: 'Overview',
                ),
                HiveRailDestination(
                  icon: HiveIcons.workflows,
                  label: 'Workflows',
                ),
              ],
              selectedIndex: 0,
              onSelected: (_) {},
              markLabel: 'Agentic Hive',
              expandLabel: 'Expand',
              collapseLabel: 'Collapse',
              section: HiveRailSection(
                icon: HiveIcons.folder,
                label: 'Workspaces',
                title: 'Workspaces',
                badgeCount: 2,
                semanticLabel: 'Workspaces, 2 active runs',
                pinned: true,
                onPinnedChanged: (_) {},
                trailing: HiveIconButton(
                  icon: HiveIcons.refresh,
                  semanticLabel: 'Refresh workspaces',
                  size: HiveButtonSize.small,
                  onPressed: () {},
                ),
                child: ListView(
                  children: <Widget>[
                    HiveTreeItem(
                      label: 'agentic-hive',
                      leading: const HiveIcon(HiveIcons.folder),
                      expanded: true,
                      onPressed: () {},
                    ),
                    HiveTreeItem(
                      label: 'main',
                      indentLevel: 1,
                      leading: const HiveIcon(HiveIcons.branch),
                      onPressed: () {},
                    ),
                  ],
                ),
              ),
            ),
          ),
          size: const Size(520, 480),
        );
      });

      testWidgets('HiveSideRail workspace expanded', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_side_rail_workspace_expanded',
          SizedBox(
            height: 520,
            child: HiveSideRail(
              destinations: const <HiveRailDestination>[
                HiveRailDestination(
                  icon: HiveIcons.overview,
                  label: 'Overview',
                ),
                HiveRailDestination(
                  icon: HiveIcons.workflows,
                  label: 'Workflows',
                ),
              ],
              footerDestinations: const <HiveRailDestination>[
                HiveRailDestination(
                  icon: HiveIcons.settings,
                  label: 'Settings',
                ),
              ],
              selectedIndex: 0,
              onSelected: (_) {},
              initiallyExpanded: true,
              markLabel: 'Agentic Hive',
              expandLabel: 'Expand',
              collapseLabel: 'Collapse',
              workspaceSelector: HiveRailWorkspaceSelector(
                selector: HiveTreeItem(
                  label: 'Global',
                  leading: const HiveIcon(HiveIcons.global),
                  onPressed: () {},
                ),
                icon: HiveIcons.global,
                semanticLabel: 'Global',
                panel: const SizedBox.shrink(),
              ),
              collapsibleSection: HiveCollapsibleSection(
                title: 'Chats',
                initiallyExpanded: true,
                child: Column(
                  children: <Widget>[
                    HiveTreeItem(label: 'Refactor side rail', onPressed: () {}),
                    HiveTreeItem(label: 'Fix golden tests', onPressed: () {}),
                  ],
                ),
              ),
            ),
          ),
          size: const Size(360, 560),
        );
      });

      testWidgets('HiveSideRail workspace flyout open', (tester) async {
        await tester.binding.setSurfaceSize(const Size(720, 520));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          hiveTestApp(
            theme: theme,
            child: Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: SizedBox(
                  height: 488,
                  child: HiveSideRail(
                    destinations: const <HiveRailDestination>[
                      HiveRailDestination(
                        icon: HiveIcons.overview,
                        label: 'Overview',
                      ),
                      HiveRailDestination(
                        icon: HiveIcons.workflows,
                        label: 'Workflows',
                      ),
                    ],
                    footerDestinations: const <HiveRailDestination>[
                      HiveRailDestination(
                        icon: HiveIcons.settings,
                        label: 'Settings',
                      ),
                    ],
                    selectedIndex: 0,
                    onSelected: (_) {},
                    markLabel: 'Agentic Hive',
                    expandLabel: 'Expand',
                    collapseLabel: 'Collapse',
                    workspaceSelector: HiveRailWorkspaceSelector(
                      selector: HiveTreeItem(
                        label: 'Global',
                        leading: const HiveIcon(HiveIcons.global),
                        onPressed: () {},
                      ),
                      icon: HiveIcons.global,
                      semanticLabel: 'Global',
                      panel: ListView(
                        padding: const EdgeInsets.all(8),
                        children: <Widget>[
                          HiveTreeItem(
                            label: 'Global',
                            leading: const HiveIcon(HiveIcons.global),
                            selected: true,
                            onPressed: () {},
                          ),
                          HiveTreeItem(
                            label: 'agentic-hive',
                            leading: const HiveIcon(HiveIcons.folder),
                            onPressed: () {},
                          ),
                          HiveTreeItem(
                            label: 'docs-site',
                            leading: const HiveIcon(HiveIcons.folder),
                            onPressed: () {},
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.bySemanticsLabel('Global'));
        await tester.pumpAndSettle();

        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile(
            'goldens/hive_side_rail_workspace_flyout_open_$themeName.png',
          ),
        );
      });

      testWidgets('HiveRailItem', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_rail_item',
          HiveRailItem(
            icon: HiveIcons.workflows,
            label: 'Workflows',
            selected: true,
            expanded: true,
            onPressed: () {},
          ),
        );
      });

      testWidgets('HiveRailCollapsibleSection collapsed', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_rail_collapsible_section_collapsed',
          SizedBox(
            width: 240,
            child: HiveRailCollapsibleSection(
              icon: HiveIcons.chat,
              label: 'Chats',
              expanded: false,
              onExpansionChanged: (_) {},
              child: HiveTreeItem(
                label: 'Refactor side rail',
                onPressed: () {},
              ),
            ),
          ),
        );
      });

      testWidgets('HiveRailCollapsibleSection expanded', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_rail_collapsible_section_expanded',
          SizedBox(
            width: 240,
            child: HiveRailCollapsibleSection(
              icon: HiveIcons.chat,
              label: 'Chats',
              expanded: true,
              onExpansionChanged: (_) {},
              child: HiveTreeItem(
                label: 'Refactor side rail',
                onPressed: () {},
              ),
            ),
          ),
        );
      });

      testWidgets('HivePageHeader', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_page_header',
          const HivePageHeader(
            title: 'Workflows',
            subtitle: 'Automate multi-agent runs',
          ),
          size: const Size(720, 160),
        );
      });

      testWidgets('HiveEmptyState', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_empty_state',
          HiveEmptyState(
            icon: HiveIcons.workflows,
            title: 'No workflows yet',
            message: 'Create your first workflow to orchestrate agents.',
            action: HiveButton(label: 'New workflow', onPressed: () {}),
          ),
          size: const Size(520, 320),
        );
      });

      testWidgets('HiveEmptyState compact', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_empty_state_compact',
          HiveEmptyState(
            icon: HiveIcons.harnesses,
            title: 'Fallback harnesses',
            message: 'No fallback. The node fails on a rate limit.',
            compact: true,
            action: HiveButton(
              label: 'Add fallback',
              icon: HiveIcons.add,
              variant: HiveButtonVariant.secondary,
              onPressed: () {},
            ),
          ),
          size: const Size(360, 200),
        );
      });

      testWidgets('HiveButton', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_button',
          HiveButton(
            label: 'Run workflow',
            icon: HiveIcons.runs,
            onPressed: () {},
          ),
        );
      });

      testWidgets('HiveIconButton', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_icon_button',
          HiveIconButton(
            icon: HiveIcons.settings,
            semanticLabel: 'Settings',
            variant: HiveButtonVariant.secondary,
            onPressed: () {},
          ),
        );
      });

      testWidgets('HiveIconButton dangerHover', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_icon_button_danger_hover',
          HiveIconButton.dangerHover(
            icon: HiveIcons.close,
            semanticLabel: 'Close',
            onPressed: () {},
          ),
        );
      });

      testWidgets('HiveIconButton round accent', (tester) async {
        final hovered = WidgetStatesController(<WidgetState>{
          WidgetState.hovered,
        });
        final focused = WidgetStatesController(<WidgetState>{
          WidgetState.focused,
        });
        addTearDown(() {
          hovered.dispose();
          focused.dispose();
        });

        await pumpAndMatch(
          tester,
          'hive_icon_button_round_accent',
          Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: context.hiveSpacing.space1,
                children: <Widget>[
                  HiveIconButton(
                    icon: HiveIcons.send,
                    semanticLabel: 'Send',
                    variant: HiveButtonVariant.primary,
                    onPressed: () {},
                  ),
                  const HiveIconButton(
                    icon: HiveIcons.send,
                    semanticLabel: 'Send disabled',
                    variant: HiveButtonVariant.primary,
                    onPressed: null,
                  ),
                  HiveIconButton(
                    icon: HiveIcons.send,
                    semanticLabel: 'Send hovered',
                    variant: HiveButtonVariant.primary,
                    statesController: hovered,
                    onPressed: () {},
                  ),
                  HiveIconButton(
                    icon: HiveIcons.send,
                    semanticLabel: 'Send focused',
                    variant: HiveButtonVariant.primary,
                    statesController: focused,
                    onPressed: () {},
                  ),
                  HiveIconButton(
                    icon: HiveIcons.send,
                    semanticLabel: 'Sending',
                    variant: HiveButtonVariant.primary,
                    loading: true,
                    onPressed: () {},
                  ),
                  HiveIconButton(
                    icon: HiveIcons.stop,
                    semanticLabel: 'Stop',
                    variant: HiveButtonVariant.primary,
                    onPressed: () {},
                  ),
                ],
              ),
            ),
          ),
        );
      });

      testWidgets('HiveIcons chat', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_icons_chat',
          Builder(
            builder: (context) => Row(
              mainAxisSize: MainAxisSize.min,
              spacing: context.hiveSpacing.space2,
              children: const <Widget>[
                HiveIcon(HiveIcons.global, semanticLabel: 'Global'),
                HiveIcon(HiveIcons.model, semanticLabel: 'Model'),
                HiveIcon(HiveIcons.effort, semanticLabel: 'Effort'),
                HiveIcon(
                  HiveIcons.worktreeExisting,
                  semanticLabel: 'Existing worktree',
                ),
                HiveIcon(HiveIcons.send, semanticLabel: 'Send'),
              ],
            ),
          ),
        );
      });

      testWidgets('Window caption icons', (tester) async {
        await pumpAndMatch(
          tester,
          'window_caption_icons',
          const Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 16,
            children: <Widget>[
              HiveIcon(HiveIcons.minimize, semanticLabel: 'Minimize'),
              HiveIcon(HiveIcons.maximize, semanticLabel: 'Maximize'),
              HiveIcon(HiveIcons.restore, semanticLabel: 'Restore'),
            ],
          ),
        );
      });

      testWidgets('HiveCard', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_card',
          const SizedBox(
            width: 320,
            child: HiveCard(child: Text('Workflow summary')),
          ),
        );
      });

      testWidgets('HiveBadge', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_badge',
          const HiveBadge(label: 'Running', tone: HiveBadgeTone.success),
        );
      });

      testWidgets('HiveInsetPanel', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_inset_panel',
          SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: <Widget>[
                HiveInsetPanel(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[
                      const HiveBadge(label: 'Not installed'),
                      HiveButton(
                        label: 'Install',
                        size: HiveButtonSize.small,
                        variant: HiveButtonVariant.secondary,
                        onPressed: () {},
                      ),
                    ],
                  ),
                ),
                const HiveInsetPanel(
                  padding: HiveInsetPadding.comfortable,
                  child: Text(
                    'Run claude login in a terminal before using this harness.',
                  ),
                ),
              ],
            ),
          ),
          size: const Size(480, 260),
        );
      });

      testWidgets('HiveBanner compact', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_banner_compact',
          SizedBox(
            width: 400,
            child: HiveBanner(
              tone: HiveFeedbackTone.danger,
              density: HiveBannerDensity.compact,
              title: 'Could not install skill',
              message: 'Permission denied writing to ~/.claude/skills.',
              actions: <Widget>[
                HiveButton(
                  label: 'Retry',
                  size: HiveButtonSize.small,
                  variant: HiveButtonVariant.secondary,
                  onPressed: () {},
                ),
              ],
            ),
          ),
          size: const Size(480, 220),
        );
      });

      testWidgets('HiveBanner compact shrinkWrap', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_banner_compact_shrink_wrap',
          const SizedBox(
            width: 320,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: HiveBanner(
                tone: HiveFeedbackTone.danger,
                density: HiveBannerDensity.compact,
                shrinkWrap: true,
                title: "Couldn't load chats",
              ),
            ),
          ),
          size: const Size(400, 120),
        );
      });

      testWidgets('HiveSwitch with helper', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_switch_helper',
          SizedBox(
            width: 400,
            child: HiveSwitch(
              label: 'Install the skill automatically',
              helperText:
                  'Installs the agentic-hive skill when a new harness is '
                  'found.',
              value: true,
              onChanged: (_) {},
            ),
          ),
        );
      });

      testWidgets('HiveStatusDot', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_status_dot',
          const HiveStatusDot(
            status: HiveNodeStatus.running,
            semanticLabel: 'Running',
          ),
        );
      });

      testWidgets('HiveAgentAvatar', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_agent_avatar',
          const HiveAgentAvatar(
            visual: NodeVisual.fallback,
            semanticLabel: 'Agent',
            status: HiveNodeStatus.succeeded,
            statusLabel: 'Succeeded',
          ),
        );
      });

      testWidgets('HiveConnectionIndicator', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_connection_indicator',
          const HiveConnectionIndicator(
            state: HiveConnectionState.connected,
            label: 'Connected',
          ),
        );
      });

      testWidgets('HiveHexMark', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_hex_mark',
          const HiveHexMark(semanticLabel: 'Agentic Hive'),
        );
      });

      testWidgets('HiveTitleBar restored', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_title_bar_restored',
          Align(
            alignment: Alignment.topCenter,
            child: HiveTitleBar(
              isMaximized: false,
              labels: const HiveTitleBarLabels(
                minimize: 'Minimize',
                maximize: 'Maximize',
                restore: 'Restore',
                close: 'Close to tray',
              ),
              onMinimize: () {},
              onToggleMaximize: () {},
              onClose: () {},
            ),
          ),
          size: const Size(720, 80),
        );
      });

      testWidgets('HiveTitleBar maximized', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_title_bar_maximized',
          Align(
            alignment: Alignment.topCenter,
            child: HiveTitleBar(
              isMaximized: true,
              labels: const HiveTitleBarLabels(
                minimize: 'Minimize',
                maximize: 'Maximize',
                restore: 'Restore',
                close: 'Close to tray',
              ),
              onMinimize: () {},
              onToggleMaximize: () {},
              onClose: () {},
            ),
          ),
          size: const Size(720, 80),
        );
      });

      testWidgets('HiveTitleBar caption button states', (tester) async {
        Widget row(Set<WidgetState> states) {
          WidgetStatesController seeded() {
            final controller = WidgetStatesController(states);
            addTearDown(controller.dispose);
            return controller;
          }

          return Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: <Widget>[
              HiveIconButton(
                icon: HiveIcons.minimize,
                semanticLabel: 'Minimize',
                size: HiveButtonSize.small,
                statesController: seeded(),
                onPressed: () {},
              ),
              HiveIconButton(
                icon: HiveIcons.maximize,
                semanticLabel: 'Maximize',
                size: HiveButtonSize.small,
                statesController: seeded(),
                onPressed: () {},
              ),
              HiveIconButton.dangerHover(
                icon: HiveIcons.close,
                semanticLabel: 'Close to tray',
                size: HiveButtonSize.small,
                statesController: seeded(),
                onPressed: () {},
              ),
            ],
          );
        }

        await pumpAndMatch(
          tester,
          'hive_title_bar_caption_states',
          Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 16,
            children: <Widget>[
              row(<WidgetState>{WidgetState.hovered}),
              row(<WidgetState>{WidgetState.focused}),
              row(<WidgetState>{WidgetState.pressed}),
            ],
          ),
          size: const Size(240, 200),
        );
      });

      testWidgets('HiveSplitter horizontal', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_splitter_horizontal',
          const SizedBox(
            width: 600,
            height: 280,
            child: HiveSplitter(
              initialPosition: 0.6,
              semanticLabel: 'Resize graph and inspector',
              first: HiveInsetPanel(child: Text('Graph')),
              second: HiveInsetPanel(child: Text('Inspector')),
            ),
          ),
          size: const Size(640, 320),
        );
      });

      testWidgets('HiveSplitter vertical', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_splitter_vertical',
          const SizedBox(
            width: 600,
            height: 280,
            child: HiveSplitter(
              axis: Axis.vertical,
              initialPosition: 0.5,
              semanticLabel: 'Resize graph and inspector',
              first: HiveInsetPanel(child: Text('Graph')),
              second: HiveInsetPanel(child: Text('Inspector')),
            ),
          ),
          size: const Size(640, 320),
        );
      });

      testWidgets('HiveSplitter states', (tester) async {
        Widget stateSample(Set<WidgetState> states) {
          final controller = WidgetStatesController(states);
          addTearDown(controller.dispose);
          return SizedBox(
            width: 190,
            height: 200,
            child: HiveSplitter(
              initialPosition: 0.5,
              minFirst: HiveSpacing.standard.space6,
              minSecond: HiveSpacing.standard.space6,
              statesController: controller,
              semanticLabel: 'Resize graph and inspector',
              first: const HiveInsetPanel(child: Text('Graph')),
              second: const HiveInsetPanel(child: Text('Inspector')),
            ),
          );
        }

        await pumpAndMatch(
          tester,
          'hive_splitter_states',
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 16,
            children: <Widget>[
              stateSample(<WidgetState>{WidgetState.hovered}),
              stateSample(<WidgetState>{WidgetState.focused}),
              stateSample(<WidgetState>{WidgetState.pressed}),
            ],
          ),
          size: const Size(640, 320),
        );
      });

      testWidgets('HiveTranscriptView collapsed', (tester) async {
        String showAll(int lines) => 'Show all ($lines lines)';
        final labels = HiveTranscriptLabels(
          semanticLabel: 'Transcript',
          jumpToBottom: 'Jump to bottom',
          thinking: 'Thinking',
          toolResult: 'Tool result',
          error: 'Error',
          stderr: 'Error',
          showLess: 'Show less',
          showAll: showAll,
          emptyLabel: 'No transcript entries yet.',
        );
        final controller = HiveTranscriptController(
          initialBlocks: const <HiveTranscriptBlock>[
            HiveTranscriptMessage(
              id: 'm1',
              markdown: 'Checked `scheduler.dart` and its tests.',
            ),
            HiveTranscriptThinking(
              id: 'th',
              text: 'Reviewing edge cases around process-tree cancellation.',
            ),
            HiveTranscriptToolCall(
              id: 'tc',
              name: 'read_file',
              input: 'lib/src/engine/scheduler.dart\nlines: 1..120',
            ),
            HiveTranscriptToolResult(
              id: 'tr',
              text: '120 lines read without errors.',
            ),
            HiveTranscriptError(
              id: 'err',
              message: 'Lint check timed out after 30s.',
            ),
            HiveTranscriptFinalResult(
              id: 'fin',
              statusLabel: 'Succeeded',
              tone: HiveFeedbackTone.success,
              metrics: <HiveTranscriptMetric>[
                HiveTranscriptMetric(label: 'Duration', value: '14s'),
                HiveTranscriptMetric(label: 'Cost', value: r'$0.03'),
              ],
            ),
            HiveTranscriptPlainText(
              id: 'pt',
              text: '00:03 +41: All tests passed!',
            ),
          ],
        );
        addTearDown(controller.dispose);
        await pumpAndMatch(
          tester,
          'hive_transcript_view_collapsed',
          SizedBox(
            width: 560,
            height: 480,
            child: HiveTranscriptView(controller: controller, labels: labels),
          ),
          size: const Size(600, 520),
        );
      });

      testWidgets('HiveTranscriptView expanded', (tester) async {
        String showAll(int lines) => 'Show all ($lines lines)';
        final labels = HiveTranscriptLabels(
          semanticLabel: 'Transcript',
          jumpToBottom: 'Jump to bottom',
          thinking: 'Thinking',
          toolResult: 'Tool result',
          error: 'Error',
          stderr: 'Error',
          showLess: 'Show less',
          showAll: showAll,
          emptyLabel: 'No transcript entries yet.',
        );
        final controller = HiveTranscriptController(
          initialBlocks: const <HiveTranscriptBlock>[
            HiveTranscriptMessage(
              id: 'm1',
              markdown: 'Checked `scheduler.dart` and its tests.',
            ),
            HiveTranscriptThinking(
              id: 'th',
              text: 'Reviewing edge cases around process-tree cancellation.',
            ),
            HiveTranscriptToolCall(
              id: 'tc',
              name: 'read_file',
              input: 'lib/src/engine/scheduler.dart\nlines: 1..120',
            ),
            HiveTranscriptToolResult(
              id: 'tr',
              text: '120 lines read without errors.',
            ),
            HiveTranscriptError(
              id: 'err',
              message: 'Lint check timed out after 30s.',
            ),
            HiveTranscriptFinalResult(
              id: 'fin',
              statusLabel: 'Succeeded',
              tone: HiveFeedbackTone.success,
              metrics: <HiveTranscriptMetric>[
                HiveTranscriptMetric(label: 'Duration', value: '14s'),
              ],
            ),
            HiveTranscriptPlainText(
              id: 'pt',
              text: 'warning: unused import',
              stream: HiveLogStream.stderr,
            ),
          ],
        );
        addTearDown(controller.dispose);
        await tester.binding.setSurfaceSize(const Size(600, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          hiveTestApp(
            theme: theme,
            child: Center(
              child: SizedBox(
                width: 560,
                height: 760,
                child: HiveTranscriptView(
                  controller: controller,
                  labels: labels,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        tester.state<HiveTranscriptViewState>(find.byType(HiveTranscriptView))
          ..setBlockExpanded('th', expanded: true)
          ..setBlockExpanded('tc', expanded: true)
          ..setBlockExpanded('tr', expanded: true);
        await tester.pumpAndSettle();

        expect(find.text('Jump to bottom'), findsNothing);
        expect(find.text('warning: unused import'), findsOneWidget);

        await expectLater(
          find.byType(HiveSurface),
          matchesGoldenFile(
            'goldens/hive_transcript_view_expanded_$themeName.png',
          ),
        );
      });

      testWidgets('HiveTranscriptView cut', (tester) async {
        String showAll(int lines) => 'Show all ($lines lines)';
        final labels = HiveTranscriptLabels(
          semanticLabel: 'Transcript',
          jumpToBottom: 'Jump to bottom',
          thinking: 'Thinking',
          toolResult: 'Tool result',
          error: 'Error',
          stderr: 'Error',
          showLess: 'Show less',
          showAll: showAll,
        );
        final longLines = <String>[
          for (var i = 1; i <= 250; i++) 'line $i: scheduler checkpoint ok',
        ].join('\n');
        final controller = HiveTranscriptController(
          initialBlocks: <HiveTranscriptBlock>[
            HiveTranscriptPlainText(id: 'big', text: longLines),
          ],
        );
        addTearDown(controller.dispose);
        await pumpAndMatch(
          tester,
          'hive_transcript_view_cut',
          SizedBox(
            width: 560,
            height: 360,
            child: HiveTranscriptView(controller: controller, labels: labels),
          ),
          size: const Size(600, 400),
        );
      });

      testWidgets('HiveTranscriptView chat blocks', (tester) async {
        String showAll(int lines) => 'Show all ($lines lines)';
        final labels = HiveTranscriptLabels(
          semanticLabel: 'Transcript',
          jumpToBottom: 'Jump to bottom',
          thinking: 'Thinking',
          toolResult: 'Tool result',
          error: 'Error',
          stderr: 'Error',
          showLess: 'Show less',
          showAll: showAll,
        );
        final controller = HiveTranscriptController(
          initialBlocks: <HiveTranscriptBlock>[
            HiveTranscriptUserMessage(
              id: 'u1',
              text: 'Check the failing scheduler test and patch it.',
              attachments: <HiveAttachmentCard>[
                HiveAttachmentCard.image(
                  fileName: 'login-mockup.png',
                  image: sampleImage,
                ),
                const HiveAttachmentCard.file(fileName: 'failure.log'),
              ],
            ),
            HiveTranscriptUserMessage(
              id: 'u2',
              attachments: const <HiveAttachmentCard>[
                HiveAttachmentCard.video(fileName: 'login-bug.mp4'),
              ],
            ),
            const HiveTranscriptPlan(
              id: 'plan',
              title: 'Plan',
              items: <HiveTranscriptPlanItem>[
                HiveTranscriptPlanItem(
                  text: 'Inspect scheduler',
                  status: HiveTranscriptPlanStatus.completed,
                  statusLabel: 'Completed',
                ),
                HiveTranscriptPlanItem(
                  text: 'Patch cancellation',
                  status: HiveTranscriptPlanStatus.inProgress,
                  statusLabel: 'In progress',
                ),
                HiveTranscriptPlanItem(
                  text: 'Run tests',
                  status: HiveTranscriptPlanStatus.pending,
                  statusLabel: 'Pending',
                ),
              ],
            ),
            const HiveTranscriptEditedFiles(
              id: 'ef',
              title: 'Edited files',
              paths: <String>['lib/src/engine/scheduler.dart'],
            ),
            const HiveTranscriptDivider(
              id: 'div',
              label: 'Harness changed to Codex',
            ),
            HiveTranscriptPermissionRequest(
              id: 'perm',
              title: 'Claude Code wants to run a command',
              command: 'flutter test --tags golden',
              statusLabel: 'Waiting for your approval',
              actions: <Widget>[
                HiveButton(
                  label: 'Allow once',
                  variant: HiveButtonVariant.secondary,
                  size: HiveButtonSize.small,
                  onPressed: () {},
                ),
                HiveButton(
                  label: 'Reject',
                  variant: HiveButtonVariant.ghost,
                  size: HiveButtonSize.small,
                  onPressed: () {},
                ),
              ],
            ),
          ],
        );
        addTearDown(controller.dispose);
        await pumpAndMatch(
          tester,
          'hive_transcript_view_chat_blocks',
          SizedBox(
            width: 560,
            height: 800,
            child: HiveTranscriptView(controller: controller, labels: labels),
          ),
          size: const Size(600, 840),
        );
      });

      testWidgets('HiveTranscriptView turn status', (tester) async {
        String showAll(int lines) => 'Show all ($lines lines)';
        final labels = HiveTranscriptLabels(
          semanticLabel: 'Transcript',
          jumpToBottom: 'Jump to bottom',
          thinking: 'Thinking',
          toolResult: 'Tool result',
          error: 'Error',
          stderr: 'Error',
          showLess: 'Show less',
          showAll: showAll,
        );
        final controller = HiveTranscriptController(
          initialBlocks: const <HiveTranscriptBlock>[
            HiveTranscriptThinking(
              id: 'untimed',
              text: 'Old',
              title: 'Thought',
            ),
            HiveTranscriptThinking(
              id: 'timed',
              text: 'Done',
              title: 'Thought',
              detail: '7s',
            ),
            HiveTranscriptThinking(
              id: 'thinking',
              text: 'Now',
              title: 'Thinking',
              detail: 'Reading the test history',
              running: true,
            ),
            HiveTranscriptWorking(id: 'working', label: 'Working'),
          ],
        );
        addTearDown(controller.dispose);
        await pumpAndMatch(
          tester,
          'hive_transcript_view_turn_status',
          MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: SizedBox(
              width: 560,
              height: 200,
              child: HiveTranscriptView(
                controller: controller,
                labels: labels,
                framed: false,
              ),
            ),
          ),
          size: const Size(600, 240),
        );
      });

      testWidgets('HiveTranscriptView chat mode', (tester) async {
        String showAll(int lines) => 'Show all ($lines lines)';
        final labels = HiveTranscriptLabels(
          semanticLabel: 'Transcript',
          jumpToBottom: 'Jump to bottom',
          thinking: 'Thinking',
          toolResult: 'Tool result',
          error: 'Error',
          stderr: 'Error',
          showLess: 'Show less',
          showAll: showAll,
        );
        const claudeVisual = NodeVisual(
          icon: HiveIcons.harnessClaudeCode,
          labelKey: 'claude',
        );
        final controller = HiveTranscriptController(
          initialBlocks: <HiveTranscriptBlock>[
            HiveTranscriptUserMessage(
              id: 'u1',
              text: 'Run the golden tests and summarize.',
              meta: HiveTranscriptMessageMeta(
                time: '2:34 PM',
                fullDateTime: 'Tuesday, December 8, 2026 at 2:34 PM',
                copyLabel: 'Copy message',
                onCopy: () {},
              ),
            ),
            const HiveTranscriptTurnAuthor(
              id: 'a1',
              visual: claudeVisual,
              harnessName: 'Claude Code',
              settingsLabel: 'Claude Code · claude-opus-5-5 · High',
            ),
            const HiveTranscriptMessage(
              id: 'm1',
              markdown: 'Running `flutter test --tags golden` now.',
            ),
            HiveTranscriptTurnMeta(
              id: 'tm1',
              meta: HiveTranscriptMessageMeta(
                time: '2:35 PM',
                fullDateTime: 'Tuesday, December 8, 2026 at 2:35 PM',
                copyLabel: 'Copy reply',
                onCopy: () {},
              ),
            ),
            const HiveTranscriptTurnAuthor(
              id: 'a2',
              visual: claudeVisual,
              harnessName: 'Claude Code',
            ),
            const HiveTranscriptMessage(
              id: 'm2',
              markdown: 'Legacy turn without settings label.',
            ),
            HiveTranscriptPermissionRequest(
              id: 'perm',
              title: 'Claude Code wants to run a command',
              command: 'flutter test --tags golden',
              statusLabel: 'Waiting for your approval',
              actions: <Widget>[
                HiveButton(
                  label: 'Allow once',
                  variant: HiveButtonVariant.secondary,
                  size: HiveButtonSize.small,
                  onPressed: () {},
                ),
                HiveButton(
                  label: 'Reject',
                  variant: HiveButtonVariant.ghost,
                  size: HiveButtonSize.small,
                  onPressed: () {},
                ),
              ],
            ),
          ],
        );
        addTearDown(controller.dispose);
        await pumpAndMatch(
          tester,
          'hive_transcript_view_chat_mode',
          ColoredBox(
            color: theme.extension<HiveColors>()!.background,
            child: SizedBox(
              width: 800,
              height: 760,
              child: HiveTranscriptView(
                controller: controller,
                labels: labels,
                framed: false,
              ),
            ),
          ),
          size: const Size(840, 800),
        );
      });

      testWidgets('HiveMarkdownView inline code', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_markdown_view_inline_code',
          const SizedBox(
            width: 520,
            child: HiveMarkdownView(
              data:
                  '### Running `flutter test`\n\n'
                  'Use `dart analyze --fatal-infos` before committing.\n\n'
                  '- Run `dart format` on changed files.',
            ),
          ),
          size: const Size(560, 220),
        );
      });

      testWidgets('HiveMarkdownView mermaid diagram', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_markdown_view_mermaid',
          const SizedBox(
            width: 520,
            child: HiveMarkdownView(
              copyCodeLabel: 'Copy code',
              mermaidLabels: HiveMermaidLabels(
                diagram: 'Diagram',
                showSource: 'Show source',
                showDiagram: 'Show diagram',
              ),
              data:
                  '```mermaid\n'
                  'flowchart TD\n'
                  '  A[Start] --> B{Works?}\n'
                  '  B -->|yes| C[Ship it]\n'
                  '  B -->|no| D[Fix]\n'
                  '  D --> A\n'
                  '```\n\n'
                  '```mermaid\nflowchart TD\n  A -->\n```',
            ),
          ),
          size: const Size(560, 760),
        );
      });

      testWidgets('HiveMarkdownView code and tables', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_markdown_view_code_and_tables',
          const SizedBox(
            width: 520,
            child: HiveMarkdownView(
              copyCodeLabel: 'Copy code',
              data:
                  '```dart\n'
                  '/// Counts finished nodes.\n'
                  'int finished(List<Node> nodes) {\n'
                  "  return nodes.where((n) => n.status == 'done').length;\n"
                  '}\n'
                  '```\n\n'
                  '```mystery\nplain text, no colors\n```\n\n'
                  '| Node | Status | Started | Finished | Duration | '
                  'Harness |\n'
                  '| --- | --- | --- | --- | --- | --- |\n'
                  '| checkout | done | 10:02:11 | 10:02:19 | 8 s | '
                  'Claude Code |',
            ),
          ),
          size: const Size(560, 420),
        );
      });

      testWidgets('HiveTranscriptView tool group expanded', (tester) async {
        final controller = HiveTranscriptController(
          initialBlocks: const <HiveTranscriptBlock>[
            HiveTranscriptToolGroup(
              id: 'group',
              title: 'Edited 1 file · Ran 2 commands · Used 1 other tool',
              statusLabel: '1 failed',
              calls: <HiveTranscriptToolCall>[
                HiveTranscriptToolCall(
                  id: 'edit',
                  icon: HiveIcons.edit,
                  name: 'Edit',
                  target: 'scheduler.dart',
                  input: '',
                  diffs: <HiveTranscriptDiff>[
                    HiveTranscriptDiff(
                      path: '/src/lib/engine/scheduler.dart',
                      diff:
                          '- await process.kill();\n'
                          '+ await process.killAndWait();',
                    ),
                  ],
                ),
                HiveTranscriptToolCall(
                  id: 'failed',
                  icon: HiveIcons.terminal,
                  name: 'Run',
                  target: 'dart test backend/test/engine',
                  input: 'dart test backend/test/engine',
                  status: HiveTranscriptToolStatus.failed,
                  statusLabel: 'Failed · exit code 1',
                  statusBadge: 'Exit 1',
                  resultNote: 'This is the end of the output.',
                  result:
                      '00:03 +41 -1: stops the tree [E]\n'
                      '  Expected: true\n'
                      '    Actual: false',
                ),
                HiveTranscriptToolCall(
                  id: 'agent',
                  name: 'Agent',
                  target: 'Check the callers',
                  input: 'Check the callers',
                ),
                HiveTranscriptToolCall(
                  id: 'nested',
                  icon: HiveIcons.terminal,
                  name: 'Run',
                  target: 'git grep killTree',
                  input: 'git grep killTree',
                  resultNote: 'Output not recorded',
                  depth: 1,
                  nestedLabel: 'Called by a subagent',
                ),
              ],
            ),
          ],
        );
        addTearDown(controller.dispose);
        await tester.binding.setSurfaceSize(const Size(600, 480));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          hiveTestApp(
            theme: theme,
            child: Center(
              child: SizedBox(
                width: 560,
                height: 440,
                child: HiveTranscriptView(
                  controller: controller,
                  framed: false,
                  labels: HiveTranscriptLabels(
                    semanticLabel: 'Transcript',
                    jumpToBottom: 'Jump to bottom',
                    thinking: 'Thinking',
                    toolResult: 'Tool result',
                    error: 'Error',
                    stderr: 'Error',
                    showLess: 'Show less',
                    showAll: (lines) => 'Show all ($lines lines)',
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final view = tester.state<HiveTranscriptViewState>(
          find.byType(HiveTranscriptView),
        );
        for (final id in const <String>['group', 'edit', 'failed', 'nested']) {
          view.setBlockExpanded(id, expanded: true);
        }
        await tester.pumpAndSettle();

        await expectLater(
          find.byType(HiveSurface),
          matchesGoldenFile(
            'goldens/hive_transcript_view_tool_group_$themeName.png',
          ),
        );
      });

      testWidgets('HiveTranscriptView command output', (tester) async {
        final longOutput = <String>[
          for (var i = 1; i <= 24; i++)
            '00:${i.toString().padLeft(2, '0')} +$i: running check $i',
          'Expected: <0>',
          '  Actual: <1>',
        ].join('\n');
        final controller = HiveTranscriptController(
          initialBlocks: <HiveTranscriptBlock>[
            const HiveTranscriptToolCall(
              id: 'cmd-ok',
              icon: HiveIcons.terminal,
              name: 'Run',
              target: 'git status --short',
              input: 'git status --short',
              result: 'M frontend/lib/app.dart',
            ),
            const HiveTranscriptToolCall(
              id: 'cmd-fail-closed',
              icon: HiveIcons.terminal,
              name: 'Run',
              target: 'dart analyze --fatal-infos',
              input: 'dart analyze --fatal-infos',
              status: HiveTranscriptToolStatus.failed,
              statusLabel: 'Failed · exit code 2',
              statusBadge: 'Exit 2',
              result: 'info - Unused import.',
            ),
            HiveTranscriptToolCall(
              id: 'cmd-fail-open',
              icon: HiveIcons.terminal,
              name: 'Run',
              target: 'dart test backend',
              input: 'dart test backend',
              status: HiveTranscriptToolStatus.failed,
              statusLabel: 'Failed · exit code 1',
              statusBadge: 'Exit 1',
              result: longOutput,
            ),
          ],
        );
        addTearDown(controller.dispose);
        await tester.binding.setSurfaceSize(const Size(600, 480));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          hiveTestApp(
            theme: theme,
            child: Center(
              child: SizedBox(
                width: 560,
                height: 440,
                child: HiveTranscriptView(
                  controller: controller,
                  framed: false,
                  labels: HiveTranscriptLabels(
                    semanticLabel: 'Transcript',
                    jumpToBottom: 'Jump to bottom',
                    thinking: 'Thinking',
                    toolResult: 'Tool result',
                    error: 'Error',
                    stderr: 'Error',
                    showLess: 'Show less',
                    showAll: (lines) => 'Show all ($lines lines)',
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        tester
            .state<HiveTranscriptViewState>(find.byType(HiveTranscriptView))
            .setBlockExpanded('cmd-fail-open', expanded: true);
        await tester.pumpAndSettle();

        await expectLater(
          find.byType(HiveSurface),
          matchesGoldenFile(
            'goldens/hive_transcript_view_command_output_$themeName.png',
          ),
        );
      });

      testWidgets('HiveTranscriptView thin tool call expanded', (tester) async {
        const longPath =
            'packages/very_long_feature_module/lib/src/presentation/'
            'nested/deeply/transcript_entry_mapper.dart';
        String showAll(int lines) => 'Show all ($lines lines)';
        final labels = HiveTranscriptLabels(
          semanticLabel: 'Transcript',
          jumpToBottom: 'Jump to bottom',
          thinking: 'Thinking',
          toolResult: 'Tool result',
          error: 'Error',
          stderr: 'Error',
          showLess: 'Show less',
          showAll: showAll,
        );
        final controller = HiveTranscriptController(
          initialBlocks: const <HiveTranscriptBlock>[
            HiveTranscriptToolCall(
              id: 'tc',
              name: 'edit_file',
              input: 'target: lib/src/engine/scheduler.dart',
              paths: <String>['lib/src/engine/scheduler.dart', longPath],
              diffs: <HiveTranscriptDiff>[
                HiveTranscriptDiff(
                  path: 'lib/src/engine/scheduler.dart',
                  diff:
                      '--- a/lib/src/engine/scheduler.dart\n'
                      '+++ b/lib/src/engine/scheduler.dart\n'
                      '-await process.kill();\n'
                      '+await process.killAndWait();',
                ),
              ],
            ),
          ],
        );
        addTearDown(controller.dispose);
        await tester.binding.setSurfaceSize(const Size(600, 480));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          hiveTestApp(
            theme: theme,
            child: Center(
              child: SizedBox(
                width: 560,
                height: 440,
                child: HiveTranscriptView(
                  controller: controller,
                  labels: labels,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        tester
            .state<HiveTranscriptViewState>(find.byType(HiveTranscriptView))
            .setBlockExpanded('tc', expanded: true);
        await tester.pumpAndSettle();

        await expectLater(
          find.byType(HiveSurface),
          matchesGoldenFile(
            'goldens/hive_transcript_view_thin_tool_call_$themeName.png',
          ),
        );
      });

      testWidgets('HiveMeter', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_meter',
          Builder(
            builder: (context) => SizedBox(
              width: 320,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: context.hiveSpacing.space2,
                children: const <Widget>[
                  HiveMeter(
                    value: 0.42,
                    label: '5-hour',
                    trailing: '42% · resets in 2 h',
                    semanticLabel: '5-hour: 42% used, resets in 2 h',
                  ),
                  HiveMeter(
                    value: 0.72,
                    label: 'Weekly',
                    trailing: '72% · resets in 4 d',
                    semanticLabel: 'Weekly: 72% used, resets in 4 d',
                    tone: HiveFeedbackTone.warning,
                  ),
                  HiveMeter(
                    value: 0.93,
                    label: '30-day',
                    trailing: '93% · resets in 9 d',
                    semanticLabel: '30-day: 93% used, resets in 9 d',
                    tone: HiveFeedbackTone.danger,
                  ),
                  HiveMeter(
                    value: 1,
                    label: '5-hour',
                    trailing: '100% · limit reached',
                    semanticLabel: '5-hour: 100% used, limit reached',
                    tone: HiveFeedbackTone.danger,
                  ),
                  HiveMeter(
                    value: 0.3,
                    label: '5-hour',
                    trailing: 'Disabled by plan',
                    semanticLabel: '5-hour: 30% used',
                    tone: HiveFeedbackTone.warning,
                    disabled: true,
                  ),
                ],
              ),
            ),
          ),
          size: const Size(400, 360),
        );
      });

      testWidgets('HiveToolChip', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_tool_chip',
          Builder(
            builder: (context) => Wrap(
              spacing: context.hiveSpacing.space2,
              runSpacing: context.hiveSpacing.space2,
              children: <Widget>[
                HiveToolChip(
                  label: 'Opus 4.6',
                  semanticLabel: 'Model',
                  icon: HiveIcons.model,
                  onPressed: () {},
                ),
                HiveToolChip(
                  label: 'Opus 4.6',
                  semanticLabel: 'Model',
                  icon: HiveIcons.model,
                  open: true,
                  onPressed: () {},
                ),
                const HiveToolChip(
                  label: 'my-repo',
                  semanticLabel: 'Folder',
                  icon: HiveIcons.folder,
                  tooltip: 'A chat stays in its folder',
                ),
                HiveToolChip(
                  label: 'Effort: High',
                  semanticLabel: 'Effort',
                  icon: HiveIcons.effort,
                  showChevron: false,
                  onPressed: () {},
                ),
                HiveToolChip(
                  label: 'Claude Code · Opus 4.6 · High · Extra Long Name',
                  semanticLabel: 'Model settings',
                  icon: HiveIcons.model,
                  onPressed: () {},
                ),
              ],
            ),
          ),
          size: const Size(480, 160),
        );
      });

      testWidgets('HiveMenuPanel open', (tester) async {
        await tester.binding.setSurfaceSize(const Size(720, 480));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          hiveTestApp(
            theme: theme,
            child: Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: HiveMenuPanel(
                  children: <Widget>[
                    const HiveMenuSectionHeader('MODEL'),
                    HiveMenuSubmenu<String>(
                      label: 'Harness',
                      icon: HiveIcons.model,
                      value: 'Claude Code',
                      options: const <HiveSelectOption<String>>[
                        HiveSelectOption<String>(
                          value: 'claude',
                          label: 'Claude Code',
                        ),
                      ],
                      selected: 'claude',
                      onSelected: (_) {},
                    ),
                    HiveMenuSegmentedRow<String>(
                      label: 'Effort',
                      segments: const <HiveSegment<String>>[
                        HiveSegment<String>(value: 'low', label: 'Low'),
                        HiveSegment<String>(value: 'med', label: 'Med'),
                        HiveSegment<String>(value: 'high', label: 'High'),
                      ],
                      selected: 'high',
                      onChanged: (_) {},
                    ),
                    const HiveMenuDivider(),
                    HiveMenuSwitchRow(
                      label: 'Full permissions',
                      value: true,
                      onChanged: (_) {},
                    ),
                  ],
                  builder: (context, open, toggle, focusNode) => HiveToolChip(
                    label: 'Claude Code · Opus 4.6',
                    semanticLabel: 'Model settings',
                    icon: HiveIcons.model,
                    open: open,
                    focusNode: focusNode,
                    onPressed: toggle,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byType(HiveToolChip));
        await tester.pumpAndSettle();

        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/hive_menu_panel_open_$themeName.png'),
        );
      });

      testWidgets('HiveMenuPanel options', (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 280));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          hiveTestApp(
            theme: theme,
            child: Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: HiveMenuPanel(
                  children: <Widget>[
                    HiveMenuOptions<String>(
                      options: const <HiveSelectOption<String>>[
                        HiveSelectOption<String>(value: 'low', label: 'Low'),
                        HiveSelectOption<String>(value: 'med', label: 'Medium'),
                        HiveSelectOption<String>(value: 'high', label: 'High'),
                      ],
                      selected: 'high',
                      onSelected: (_) {},
                    ),
                  ],
                  builder: (context, open, toggle, focusNode) => HiveToolChip(
                    label: 'High',
                    semanticLabel: 'Effort',
                    tooltip: 'Effort',
                    icon: HiveIcons.effort,
                    open: open,
                    focusNode: focusNode,
                    onPressed: toggle,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byType(HiveToolChip));
        await tester.pumpAndSettle();

        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/hive_menu_panel_options_$themeName.png'),
        );
      });

      testWidgets('HiveMenuPanel submenu search', (tester) async {
        await tester.binding.setSurfaceSize(const Size(720, 480));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          hiveTestApp(
            theme: theme,
            child: Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: HiveMenuPanel(
                  children: <Widget>[
                    HiveMenuSubmenu<String>(
                      label: 'Model',
                      value: 'Opus 4.6',
                      searchHint: 'Search models',
                      emptyLabel: 'No models match',
                      options: const <HiveSelectOption<String>>[
                        HiveSelectOption<String>(
                          value: 'opus',
                          label: 'Opus 4.6',
                        ),
                        HiveSelectOption<String>(
                          value: 'sonnet',
                          label: 'Sonnet 4.5',
                        ),
                      ],
                      selected: 'opus',
                      onSelected: (_) {},
                    ),
                  ],
                  builder: (context, open, toggle, focusNode) => HiveToolChip(
                    label: 'Opus 4.6',
                    semanticLabel: 'Model settings',
                    open: open,
                    focusNode: focusNode,
                    onPressed: toggle,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byType(HiveToolChip));
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'op');
        await tester.pumpAndSettle();

        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile(
            'goldens/hive_menu_panel_submenu_search_$themeName.png',
          ),
        );
      });

      testWidgets('HiveMenuPanel submenu loading', (tester) async {
        await tester.binding.setSurfaceSize(const Size(720, 480));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          hiveTestApp(
            theme: theme,
            child: Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: HiveMenuPanel(
                  children: const <Widget>[
                    HiveMenuSubmenu<String>(
                      label: 'Model',
                      loading: true,
                      loadingLabel: 'Loading models…',
                    ),
                  ],
                  builder: (context, open, toggle, focusNode) => HiveToolChip(
                    label: 'Opus 4.6',
                    semanticLabel: 'Model settings',
                    open: open,
                    focusNode: focusNode,
                    onPressed: toggle,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byType(HiveToolChip));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile(
            'goldens/hive_menu_panel_submenu_loading_$themeName.png',
          ),
        );
      });

      testWidgets('HiveMenuPanel submenu error', (tester) async {
        await tester.binding.setSurfaceSize(const Size(720, 480));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          hiveTestApp(
            theme: theme,
            child: Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: HiveMenuPanel(
                  children: <Widget>[
                    HiveMenuSubmenu<String>(
                      label: 'Model',
                      errorText: 'Could not reach catalog',
                      retryLabel: 'Retry',
                      onRetry: () {},
                    ),
                  ],
                  builder: (context, open, toggle, focusNode) => HiveToolChip(
                    label: 'Opus 4.6',
                    semanticLabel: 'Model settings',
                    open: open,
                    focusNode: focusNode,
                    onPressed: toggle,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byType(HiveToolChip));
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();

        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile(
            'goldens/hive_menu_panel_submenu_error_$themeName.png',
          ),
        );
      });

      testWidgets('HiveMenuPanel submenu updating', (tester) async {
        await tester.binding.setSurfaceSize(const Size(720, 480));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          hiveTestApp(
            theme: theme,
            child: Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: HiveMenuPanel(
                  children: <Widget>[
                    HiveMenuSubmenu<String>(
                      label: 'Model',
                      value: 'Opus 4.6',
                      options: const <HiveSelectOption<String>>[
                        HiveSelectOption<String>(
                          value: 'opus',
                          label: 'Opus 4.6',
                        ),
                        HiveSelectOption<String>(
                          value: 'sonnet',
                          label: 'Sonnet 4.5',
                        ),
                      ],
                      selected: 'opus',
                      updatingLabel: 'Updating models…',
                      onSelected: (_) {},
                    ),
                  ],
                  builder: (context, open, toggle, focusNode) => HiveToolChip(
                    label: 'Opus 4.6',
                    semanticLabel: 'Model settings',
                    open: open,
                    focusNode: focusNode,
                    onPressed: toggle,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byType(HiveToolChip));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile(
            'goldens/hive_menu_panel_submenu_updating_$themeName.png',
          ),
        );
      });

      testWidgets('HiveMenuPanel submenu refresh error', (tester) async {
        await tester.binding.setSurfaceSize(const Size(720, 480));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          hiveTestApp(
            theme: theme,
            child: Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: HiveMenuPanel(
                  children: <Widget>[
                    HiveMenuSubmenu<String>(
                      label: 'Model',
                      value: 'Opus 4.6',
                      options: const <HiveSelectOption<String>>[
                        HiveSelectOption<String>(
                          value: 'opus',
                          label: 'Opus 4.6',
                        ),
                        HiveSelectOption<String>(
                          value: 'sonnet',
                          label: 'Sonnet 4.5',
                        ),
                      ],
                      selected: 'opus',
                      errorText: 'Could not refresh catalog',
                      retryLabel: 'Retry',
                      onRetry: () {},
                      onSelected: (_) {},
                    ),
                  ],
                  builder: (context, open, toggle, focusNode) => HiveToolChip(
                    label: 'Opus 4.6',
                    semanticLabel: 'Model settings',
                    open: open,
                    focusNode: focusNode,
                    onPressed: toggle,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byType(HiveToolChip));
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();

        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile(
            'goldens/hive_menu_panel_submenu_refresh_error_$themeName.png',
          ),
        );
      });

      testWidgets('HiveMenuPanel submenu empty search', (tester) async {
        await tester.binding.setSurfaceSize(const Size(720, 480));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          hiveTestApp(
            theme: theme,
            child: Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: HiveMenuPanel(
                  children: <Widget>[
                    HiveMenuSubmenu<String>(
                      label: 'Model',
                      searchHint: 'Search models',
                      emptyLabel: 'No models match',
                      options: const <HiveSelectOption<String>>[
                        HiveSelectOption<String>(
                          value: 'opus',
                          label: 'Opus 4.6',
                        ),
                      ],
                      onSelected: (_) {},
                    ),
                  ],
                  builder: (context, open, toggle, focusNode) => HiveToolChip(
                    label: 'Opus 4.6',
                    semanticLabel: 'Model settings',
                    open: open,
                    focusNode: focusNode,
                    onPressed: toggle,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byType(HiveToolChip));
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'zzz');
        await tester.pumpAndSettle();

        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile(
            'goldens/hive_menu_panel_submenu_empty_$themeName.png',
          ),
        );
      });

      testWidgets('HiveChatComposer empty', (tester) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        await pumpAndMatch(
          tester,
          'hive_chat_composer_empty',
          Padding(
            padding: const EdgeInsets.all(24),
            child: HiveChatComposer(
              controller: controller,
              semanticLabel: 'Message input',
              hintText: 'Ask anything…',
              toolbar: _composerToolbar(),
              action: const HiveChatComposerSend(
                semanticLabel: 'Send',
                tooltip: 'Send message',
                disabledReason: 'Type a message to send',
              ),
            ),
          ),
          size: const Size(960, 320),
        );
      });

      testWidgets('HiveChatComposer narrow', (tester) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        await pumpAndMatch(
          tester,
          'hive_chat_composer_narrow',
          Padding(
            padding: const EdgeInsets.all(24),
            child: HiveChatComposer(
              controller: controller,
              semanticLabel: 'Message input',
              hintText: 'Ask anything…',
              toolbar: _composerToolbar(),
              action: HiveChatComposerSend(
                semanticLabel: 'Send',
                tooltip: 'Send message',
                onPressed: () {},
              ),
            ),
          ),
          size: const Size(440, 240),
        );
      });

      testWidgets('HiveChatComposer attachments', (tester) async {
        final controller = TextEditingController(
          text: 'Review the login flow against the spec and mockup.',
        );
        addTearDown(controller.dispose);
        await pumpAndMatch(
          tester,
          'hive_chat_composer_attachments',
          Padding(
            padding: const EdgeInsets.all(24),
            child: HiveChatComposer(
              controller: controller,
              semanticLabel: 'Message input',
              hintText: 'Reply…',
              attachments: <HiveAttachmentCard>[
                HiveAttachmentCard.image(
                  fileName: 'login-mockup.png',
                  image: sampleImage,
                  removeSemanticLabel: 'Remove login-mockup.png',
                  onRemoved: () {},
                ),
                HiveAttachmentCard.video(
                  fileName: 'login-bug.mp4',
                  removeSemanticLabel: 'Remove login-bug.mp4',
                  onRemoved: () {},
                ),
                HiveAttachmentCard.file(
                  fileName: 'release-readiness-checklist-2026-12.pdf',
                  removeSemanticLabel:
                      'Remove release-readiness-checklist-2026-12.pdf',
                  onRemoved: () {},
                ),
              ],
              toolbar: _composerToolbar(),
              action: HiveChatComposerSend(
                semanticLabel: 'Send',
                tooltip: 'Send message',
                onPressed: () {},
              ),
            ),
          ),
          size: const Size(960, 400),
        );
      });

      testWidgets('HiveChatComposer sending', (tester) async {
        final controller = TextEditingController(
          text: 'Summarize the changes in this branch.',
        );
        addTearDown(controller.dispose);
        await tester.binding.setSurfaceSize(const Size(960, 320));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          hiveTestApp(
            theme: theme,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: HiveChatComposer(
                  controller: controller,
                  semanticLabel: 'Message input',
                  enabled: false,
                  toolbar: _composerToolbar(),
                  action: HiveChatComposerSend(
                    semanticLabel: 'Send',
                    tooltip: 'Send message',
                    onPressed: () {},
                    busy: true,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));

        await expectLater(
          find.byType(HiveSurface),
          matchesGoldenFile(
            'goldens/hive_chat_composer_sending_$themeName.png',
          ),
        );
      });

      testWidgets('HiveChatComposer stop', (tester) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        await pumpAndMatch(
          tester,
          'hive_chat_composer_stop',
          Padding(
            padding: const EdgeInsets.all(24),
            child: HiveChatComposer(
              controller: controller,
              semanticLabel: 'Message input',
              hintText: 'Reply…',
              toolbar: _composerToolbar(),
              action: HiveChatComposerStop(
                semanticLabel: 'Stop',
                tooltip: 'Stop response',
                onPressed: () {},
              ),
            ),
          ),
          size: const Size(960, 320),
        );
      });

      testWidgets('HiveChatComposer footer', (tester) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        await pumpAndMatch(
          tester,
          'hive_chat_composer_footer',
          Padding(
            padding: const EdgeInsets.all(24),
            child: HiveChatComposer(
              controller: controller,
              semanticLabel: 'Message input',
              hintText: 'Ask anything…',
              toolbar: _composerToolbar().take(4).toList(),
              footer: HiveWorkspaceRow(
                leading: HiveWorkspaceButton(
                  workspaceIcon: HiveIcons.folder,
                  workspaceName: 'agentic-hive',
                  branch: 'feat/composer',
                  branchDetail: 'from main',
                  semanticLabel: 'Workspace',
                  onPressed: () {},
                ),
                path: '/Users/developer/src/agentic-hive',
              ),
              action: HiveChatComposerSend(
                semanticLabel: 'Send',
                tooltip: 'Send message',
                onPressed: () {},
              ),
            ),
          ),
          size: const Size(960, 320),
        );
      });

      testWidgets('HiveWorkspaceRow states', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_workspace_row_states',
          Padding(
            padding: const EdgeInsets.all(24),
            child: SizedBox(
              width: 720,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 16,
                children: <Widget>[
                  HiveWorkspaceRow(
                    leading: HiveWorkspaceButton(
                      workspaceIcon: HiveIcons.folder,
                      workspaceName: 'agentic-hive',
                      branch: 'main',
                      semanticLabel: 'Workspace',
                      onPressed: () {},
                    ),
                    path: '/Users/developer/src/agentic-hive',
                  ),
                  HiveWorkspaceRow(
                    leading: HiveWorkspaceButton(
                      workspaceIcon: HiveIcons.folder,
                      workspaceName: 'agentic-hive',
                      branch: 'feat/workspace-row',
                      branchDetail: 'from main',
                      semanticLabel: 'Workspace',
                      onPressed: () {},
                    ),
                    path:
                        '/Users/developer/work/organizations/acme/projects/'
                        'agentic-hive',
                  ),
                  HiveWorkspaceRow(
                    leading: HiveWorkspaceButton(
                      workspaceIcon: HiveIcons.folder,
                      workspaceName: 'notes',
                      semanticLabel: 'Workspace',
                      onPressed: () {},
                    ),
                    path: '/Users/developer/Documents/notes',
                  ),
                  HiveWorkspaceRow(
                    leading: HiveWorkspaceButton(
                      workspaceIcon: HiveIcons.global,
                      workspaceName: 'Global',
                      semanticLabel: 'Workspace',
                      onPressed: () {},
                    ),
                    path: 'No repository',
                  ),
                  const HiveWorkspaceRow(
                    leading: HiveWorkspaceButton(
                      workspaceIcon: HiveIcons.folder,
                      workspaceName: 'agentic-hive',
                      branch: 'main',
                      semanticLabel: 'A chat stays in its folder',
                    ),
                    path:
                        '/Users/developer/work/organizations/acme/projects/'
                        'agentic-hive',
                  ),
                ],
              ),
            ),
          ),
          size: const Size(820, 320),
        );
      });

      testWidgets('HiveDiffView', (tester) async {
        final doc = HiveDiffDocument.fromTexts(
          oldText:
              "import 'package:design_system/design_system.dart';\n\n"
              'class Greeter {\n'
              "  String greet(String name) => 'Hello, \$name';\n"
              '  int count = 1;\n'
              '}\n',
          newText:
              "import 'package:design_system/design_system.dart';\n\n"
              'class Greeter {\n'
              "  String greet(String name) => 'Welcome, \$name!';\n"
              '  int count = 2;\n'
              '  bool active = true;\n'
              '}\n',
        );
        await pumpAndMatch(
          tester,
          'hive_diff_view',
          Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: 680,
              child: HiveDiffView(
                document: doc,
                path: 'lib/greeter.dart',
                framed: true,
                maxHeight: 320,
                labels: HiveDiffLabels(
                  semanticLabel: 'Diff',
                  addedLine: 'Added',
                  removedLine: 'Removed',
                  empty: 'No changes',
                  truncated: (shown, total) =>
                      'Showing first $shown of $total lines',
                ),
              ),
            ),
          ),
          size: const Size(760, 320),
        );
      });

      testWidgets('HiveTranscriptView edited files diff', (tester) async {
        final diffLabels = HiveDiffLabels(
          semanticLabel: 'Diff',
          addedLine: 'Added',
          removedLine: 'Removed',
          empty: 'No changes',
          truncated: (shown, total) => 'Showing first $shown of $total lines',
        );
        final controller = HiveTranscriptController(
          initialBlocks: <HiveTranscriptBlock>[
            HiveTranscriptEditedFiles(
              id: 'ef-1',
              title: 'Edited files',
              labels: HiveTranscriptEditedFilesLabels(
                created: 'Created',
                deleted: 'Deleted',
                lineCounts: (added, removed) =>
                    '$added added, $removed removed',
                diff: diffLabels,
              ),
              files: <HiveTranscriptEditedFile>[
                HiveTranscriptEditedFile(
                  path: 'lib/greeter.dart',
                  diff: HiveDiffDocument.fromTexts(
                    oldText:
                        "String greet(String name) => 'Hello, \$name';\n"
                        'final retries = 2;\n',
                    newText:
                        "String greet(String name) => 'Welcome, \$name!';\n"
                        'final retries = 2;\n'
                        'final enabled = true;\n',
                  ),
                ),
                HiveTranscriptEditedFile(
                  path: 'lib/new_helper.dart',
                  status: HiveDiffFileStatus.created,
                  diff: HiveDiffDocument.fromTexts(
                    oldText: null,
                    newText: 'bool isReady() => true;\n',
                  ),
                ),
                HiveTranscriptEditedFile(
                  path: 'lib/legacy_helper.dart',
                  status: HiveDiffFileStatus.deleted,
                  diff: HiveDiffDocument.fromTexts(
                    oldText: 'void unused() {}\n',
                    newText: '',
                  ),
                ),
              ],
            ),
          ],
        );
        addTearDown(controller.dispose);
        await tester.binding.setSurfaceSize(const Size(760, 420));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          hiveTestApp(
            theme: theme,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: HiveTranscriptView(
                controller: controller,
                labels: HiveTranscriptLabels(
                  semanticLabel: 'Transcript',
                  jumpToBottom: 'Jump to bottom',
                  thinking: 'Thinking',
                  toolResult: 'Tool result',
                  error: 'Error',
                  stderr: 'Error',
                  showLess: 'Show less',
                  showAll: (lines) => 'Show all ($lines lines)',
                ),
              ),
            ),
          ),
        );
        tester
            .state<HiveTranscriptViewState>(find.byType(HiveTranscriptView))
            .setBlockExpanded('ef-1#file0', expanded: true);
        await tester.pumpAndSettle();
        await expectLater(
          find.byType(HiveSurface),
          matchesGoldenFile(
            'goldens/hive_transcript_view_edited_files_diff_$themeName.png',
          ),
        );
      });

      testWidgets('HiveMessageQueue', (tester) async {
        const labels = HiveQueuedMessageLabels(
          edit: 'Edit message',
          moveUp: 'Move message up',
          moveDown: 'Move message down',
          remove: 'Remove message',
        );
        await pumpAndMatch(
          tester,
          'hive_message_queue',
          SizedBox(
            width: 560,
            child: HiveMessageQueue(
              title: '2 queued messages',
              notice: 'Paused because you stopped the turn.',
              action: HiveButton(
                label: 'Resume',
                icon: HiveIcons.play,
                variant: HiveButtonVariant.secondary,
                size: HiveButtonSize.small,
                onPressed: () {},
              ),
              children: <Widget>[
                HiveQueuedMessage(
                  position: 1,
                  text: 'Then run the affected tests and fix what fails.',
                  labels: labels,
                  onEdit: () {},
                  onMoveDown: () {},
                  onRemove: () {},
                ),
                HiveQueuedMessage(
                  position: 2,
                  text:
                      'Compare the result with the mockup, and list every '
                      'difference in spacing, color and type before you '
                      'change any of the widgets.',
                  attachments: 'login-mockup.png, spec.md',
                  labels: labels,
                  onEdit: () {},
                  onMoveUp: () {},
                  onRemove: () {},
                ),
              ],
            ),
          ),
          size: const Size(640, 240),
        );
      });

      testWidgets('HiveCommandMenu', (tester) async {
        await pumpAndMatch(
          tester,
          'hive_command_menu',
          SizedBox(
            width: 560,
            child: HiveCommandMenu(
              groups: const <HiveCommandGroup>[
                HiveCommandGroup(
                  label: 'HIVE',
                  items: <HiveCommandItem>[
                    HiveCommandItem(
                      id: 'hive:model',
                      label: '/model',
                      description: 'Change harness or model',
                      icon: HiveIcons.model,
                    ),
                    HiveCommandItem(
                      id: 'hive:effort',
                      label: '/effort',
                      description: 'Change reasoning effort',
                      icon: HiveIcons.effort,
                    ),
                    HiveCommandItem(
                      id: 'hive:new',
                      label: '/new',
                      description: 'Start a new chat',
                      icon: HiveIcons.add,
                    ),
                  ],
                ),
                HiveCommandGroup(
                  label: 'SKILLS',
                  items: <HiveCommandItem>[
                    HiveCommandItem(
                      id: 'skill:tdd',
                      label: '/tdd',
                      description: 'Test-driven development workflow',
                      icon: HiveIcons.tool,
                    ),
                  ],
                ),
                HiveCommandGroup(
                  label: 'CLAUDE CODE',
                  items: <HiveCommandItem>[
                    HiveCommandItem(
                      id: 'harness:review',
                      label: '/review',
                      inputHint: '<PR>',
                      description: 'Review code changes',
                      icon: HiveIcons.terminal,
                    ),
                  ],
                ),
              ],
              selectedIndex: 0,
              semanticLabel: 'Slash commands',
              onSelected: (_) {},
            ),
          ),
          size: const Size(640, 380),
        );
      });

      testWidgets('HiveTaskList', (tester) async {
        const items = <HiveTaskItem>[
          HiveTaskItem(
            text: 'Inspect scheduler loop and exit path',
            status: HiveTaskStatus.completed,
            statusLabel: 'Completed',
          ),
          HiveTaskItem(
            text: 'Patch cancellation handling in scheduler',
            status: HiveTaskStatus.inProgress,
            statusLabel: 'In progress',
          ),
          HiveTaskItem(
            text: 'Run scheduler and cancellation tests',
            status: HiveTaskStatus.pending,
            statusLabel: 'Pending',
          ),
        ];
        await pumpAndMatch(
          tester,
          'hive_task_list',
          const SizedBox(
            width: 560,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                HiveTaskList(
                  currentTask: 'Patch cancellation handling in scheduler',
                  currentStatus: HiveTaskStatus.inProgress,
                  progress: '1/3',
                  items: items,
                ),
                SizedBox(height: 16),
                HiveTaskList(
                  currentTask: 'Patch cancellation handling in scheduler',
                  currentStatus: HiveTaskStatus.inProgress,
                  progress: '1/3',
                  items: items,
                  initiallyExpanded: true,
                ),
              ],
            ),
          ),
          size: const Size(640, 300),
        );
      });
    });
  }
}
