import 'package:design_system/design_system.dart';
import 'package:hive_widgetbook/src/showcase.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgetbook/widgetbook.dart';

void _noop() {}

const List<HiveSelectOption<String>> _harnesses = <HiveSelectOption<String>>[
  HiveSelectOption<String>(
    value: 'claude',
    label: 'Claude Code',
    icon: HiveIcons.model,
  ),
  HiveSelectOption<String>(
    value: 'codex',
    label: 'Codex',
    icon: HiveIcons.model,
  ),
  HiveSelectOption<String>(
    value: 'gemini',
    label: 'Gemini CLI',
    icon: HiveIcons.model,
  ),
];

const List<HiveSelectOption<String>> _models = <HiveSelectOption<String>>[
  HiveSelectOption<String>(value: 'opus', label: 'Opus 4.6'),
  HiveSelectOption<String>(value: 'sonnet', label: 'Sonnet 4.5'),
  HiveSelectOption<String>(value: 'gpt5', label: 'GPT 5.2'),
];

const List<HiveSelectOption<String>> _efforts = <HiveSelectOption<String>>[
  HiveSelectOption<String>(value: 'low', label: 'Low'),
  HiveSelectOption<String>(value: 'medium', label: 'Medium'),
  HiveSelectOption<String>(value: 'high', label: 'High'),
];

/// `HiveToolChip`: interactive states, open, read-only, no chevron, truncated,
/// reduced to its icon, and 1.5x text scale.
WidgetbookComponent toolChipComponent() {
  return WidgetbookComponent(
    name: 'HiveToolChip',
    useCases: <WidgetbookUseCase>[
      for (final state in const <PreviewState>[
        PreviewState.resting,
        PreviewState.hovered,
        PreviewState.focused,
        PreviewState.pressed,
      ])
        WidgetbookUseCase(
          name: 'Interactive · ${state.label}',
          builder: (context) => UseCaseFrame(
            child: StatesPreview(
              states: state.states,
              builder: (controller) => HiveToolChip(
                label: 'Claude Code · Opus 4.6 · High',
                semanticLabel: 'Model settings',
                icon: HiveIcons.model,
                statesController: controller,
                onPressed: _noop,
              ),
            ),
          ),
        ),
      WidgetbookUseCase(
        name: 'Open',
        builder: (context) => const UseCaseFrame(
          child: HiveToolChip(
            label: 'Claude Code · Opus 4.6 · High',
            semanticLabel: 'Model settings',
            icon: HiveIcons.model,
            open: true,
            onPressed: _noop,
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Read-only · With tooltip',
        builder: (context) => const UseCaseFrame(
          child: HiveToolChip(
            label: 'agentic-hive',
            semanticLabel: 'Folder',
            icon: HiveIcons.folder,
            tooltip: 'A chat stays in its folder',
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Without chevron',
        builder: (context) => const UseCaseFrame(
          child: HiveToolChip(
            label: 'Effort: High',
            semanticLabel: 'Effort',
            icon: HiveIcons.effort,
            showChevron: false,
            onPressed: _noop,
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Long label · Truncated',
        builder: (context) => const UseCaseFrame(
          child: HiveToolChip(
            label:
                'Claude Code · Opus 4.6 · High · Very long workspace or '
                'branch name that truncates at 200px',
            semanticLabel: 'Model settings',
            icon: HiveIcons.model,
            onPressed: _noop,
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Collapsible · No room',
        builder: (context) => UseCaseFrame(
          child: SizedBox(
            width: context.hiveSpacing.space8,
            child: const HiveToolbarCollapsible(
              child: HiveToolChip(
                label: 'High',
                semanticLabel: 'Effort',
                tooltip: 'Effort',
                icon: HiveIcons.effort,
                onPressed: _noop,
              ),
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: '1.5x text scale',
        builder: (context) => UseCaseFrame(
          child: MediaQuery.withClampedTextScaling(
            minScaleFactor: 1.5,
            maxScaleFactor: 1.5,
            child: const HiveToolChip(
              label: 'Claude Code · Opus 4.6 · High',
              semanticLabel: 'Model settings',
              icon: HiveIcons.model,
              onPressed: _noop,
            ),
          ),
        ),
      ),
    ],
  );
}

/// `HiveMenuPanel`: model settings, single setting, locked, submenu states,
/// workspace menu, and bottom upward flip.
WidgetbookComponent menuPanelComponent() {
  return WidgetbookComponent(
    name: 'HiveMenuPanel',
    useCases: <WidgetbookUseCase>[
      WidgetbookUseCase(
        name: 'Model settings',
        builder: (context) => const UseCaseFrame(child: _ModelSettingsDemo()),
      ),
      WidgetbookUseCase(
        name: 'Single setting',
        builder: (context) => const UseCaseFrame(child: _SingleSettingDemo()),
      ),
      WidgetbookUseCase(
        name: 'Locked',
        builder: (context) => UseCaseFrame(
          child: HiveMenuPanel(
            children: const <Widget>[
              HiveMenuSectionHeader('MODEL'),
              HiveMenuSubmenu<String>(
                label: 'Harness',
                icon: HiveIcons.model,
                value: 'Claude Code',
                disabledReason: 'Cannot change while a turn is running',
              ),
              HiveMenuSubmenu<String>(
                label: 'Model',
                value: 'Opus 4.6',
                disabledReason: 'Cannot change while a turn is running',
              ),
              HiveMenuSegmentedRow<String>(
                label: 'Effort',
                segments: <HiveSegment<String>>[
                  HiveSegment<String>(value: 'low', label: 'Low'),
                  HiveSegment<String>(value: 'med', label: 'Med'),
                  HiveSegment<String>(value: 'high', label: 'High'),
                ],
                selected: 'high',
                onChanged: null,
                disabledReason: 'Cannot change while a turn is running',
              ),
              HiveMenuDivider(),
              HiveMenuSwitchRow(
                label: 'Full permissions',
                value: false,
                onChanged: null,
                disabledReason: 'Cannot change while a turn is running',
              ),
            ],
            builder: (context, open, toggle, focusNode) => HiveToolChip(
              label: 'Claude Code · Opus 4.6 · High',
              semanticLabel: 'Model settings',
              icon: HiveIcons.model,
              open: open,
              focusNode: focusNode,
              onPressed: toggle,
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Submenu states',
        builder: (context) => UseCaseFrame(
          child: HiveMenuPanel(
            children: <Widget>[
              const HiveMenuSectionHeader('MODEL'),
              HiveMenuSubmenu<String>(
                label: 'Searchable',
                value: 'Opus 4.6',
                options: _models,
                selected: 'opus',
                searchHint: 'Search models',
                emptyLabel: 'No models match',
                onFreeText: (_) {},
                freeTextLabel: (q) => 'Use "$q"',
                onSelected: (_) {},
              ),
              const HiveMenuSubmenu<String>(
                label: 'Loading',
                loading: true,
                loadingLabel: 'Loading models…',
              ),
              HiveMenuSubmenu<String>(
                label: 'Updating',
                value: 'Opus 4.6',
                options: _models,
                selected: 'opus',
                updatingLabel: 'Updating models…',
                onSelected: (_) {},
              ),
              HiveMenuSubmenu<String>(
                label: 'Refresh failed',
                value: 'Opus 4.6',
                options: _models,
                selected: 'opus',
                errorText: 'Could not refresh catalog',
                retryLabel: 'Retry',
                onRetry: _noop,
                onSelected: (_) {},
              ),
              HiveMenuSubmenu<String>(
                label: 'Error + free text',
                errorText: 'Could not reach catalog',
                retryLabel: 'Retry',
                onRetry: _noop,
                searchHint: 'Search models',
                onFreeText: (_) {},
                freeTextLabel: (q) => 'Use "$q"',
              ),
              HiveMenuSubmenu<String>(
                label: 'Empty search',
                options: const <HiveSelectOption<String>>[],
                searchHint: 'Search models',
                emptyLabel: 'No models match',
                onSelected: (_) {},
              ),
            ],
            builder: (context, open, toggle, focusNode) => HiveToolChip(
              label: 'Submenu states',
              semanticLabel: 'Submenu states',
              icon: HiveIcons.model,
              open: open,
              focusNode: focusNode,
              onPressed: toggle,
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Workspace menu',
        builder: (context) => const UseCaseFrame(child: _WorkspaceMenuDemo()),
      ),
      WidgetbookUseCase(
        name: 'Bottom · Upward flip',
        builder: (context) => Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: EdgeInsets.all(context.hiveSpacing.space4),
            child: HiveMenuPanel(
              children: const <Widget>[
                HiveMenuSectionHeader('MODEL'),
                HiveMenuItem(
                  label: 'Harness',
                  value: 'Claude Code',
                  onPressed: _noop,
                ),
                HiveMenuItem(
                  label: 'Model',
                  value: 'Opus 4.6',
                  onPressed: _noop,
                ),
                HiveMenuItem(
                  label: 'Agent',
                  value: 'Default',
                  onPressed: _noop,
                ),
              ],
              builder: (context, open, toggle, focusNode) => HiveToolChip(
                label: 'Claude Code · Opus 4.6 · High',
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
    ],
  );
}

class _ModelSettingsDemo extends StatefulWidget {
  const new();

  @override
  State<_ModelSettingsDemo> createState() => _ModelSettingsDemoState();
}

class _ModelSettingsDemoState extends State<_ModelSettingsDemo> {
  String _harness = 'claude';
  String _model = 'opus';
  bool _fullPermissions = false;

  @override
  Widget build(BuildContext context) {
    return HiveMenuPanel(
      children: <Widget>[
        const HiveMenuSectionHeader('MODEL'),
        HiveMenuSubmenu<String>(
          label: 'Harness',
          icon: HiveIcons.model,
          value: _harnesses.firstWhere((o) => o.value == _harness).label,
          options: _harnesses,
          selected: _harness,
          closeOnActivate: false,
          onSelected: (v) => setState(() => _harness = v),
        ),
        HiveMenuSubmenu<String>(
          label: 'Model',
          value: _models.firstWhere((o) => o.value == _model).label,
          options: _models,
          selected: _model,
          closeOnActivate: false,
          searchHint: 'Search models',
          emptyLabel: 'No models match',
          onSelected: (v) => setState(() => _model = v),
        ),
        const HiveMenuDivider(),
        HiveMenuSwitchRow(
          label: 'Full permissions',
          value: _fullPermissions,
          onChanged: (v) => setState(() => _fullPermissions = v),
        ),
      ],
      builder: (context, open, toggle, focusNode) => HiveToolChip(
        label: _models.firstWhere((o) => o.value == _model).label,
        semanticLabel: 'Model settings',
        icon: HiveIcons.model,
        open: open,
        focusNode: focusNode,
        onPressed: toggle,
      ),
    );
  }
}

class _SingleSettingDemo extends StatefulWidget {
  const new();

  @override
  State<_SingleSettingDemo> createState() => _SingleSettingDemoState();
}

class _SingleSettingDemoState extends State<_SingleSettingDemo> {
  String _effort = 'high';

  @override
  Widget build(BuildContext context) {
    return HiveMenuPanel(
      children: <Widget>[
        HiveMenuOptions<String>(
          options: _efforts,
          selected: _effort,
          onSelected: (v) => setState(() => _effort = v),
        ),
      ],
      builder: (context, open, toggle, focusNode) => HiveToolChip(
        label: _efforts.firstWhere((o) => o.value == _effort).label,
        semanticLabel: 'Effort',
        tooltip: 'Effort',
        icon: HiveIcons.effort,
        open: open,
        focusNode: focusNode,
        onPressed: toggle,
      ),
    );
  }
}

/// `HiveCommandMenu`: grouped commands, loading, empty, narrow width, and
/// anchored above `HiveChatComposer`.
WidgetbookComponent commandMenuComponent() {
  const sampleGroups = <HiveCommandGroup>[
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
          id: 'hive:agent',
          label: '/agent',
          description: 'Change agent',
          icon: HiveIcons.agents,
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
          id: 'harness:compact',
          label: '/compact',
          description: 'Summarize conversation history',
          icon: HiveIcons.terminal,
        ),
        HiveCommandItem(
          id: 'harness:review',
          label: '/review',
          inputHint: '<PR or focus>',
          description: 'Review code changes',
          icon: HiveIcons.terminal,
        ),
      ],
    ),
  ];

  return WidgetbookComponent(
    name: 'HiveCommandMenu',
    useCases: <WidgetbookUseCase>[
      WidgetbookUseCase(
        name: 'Grouped',
        builder: (context) => UseCaseFrame(
          child: SizedBox(
            width: context.hiveSpacing.space8 * 9,
            child: HiveCommandMenu(
              groups: sampleGroups,
              selectedIndex: 0,
              semanticLabel: 'Slash commands',
              onSelected: (_) {},
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Loading',
        builder: (context) => UseCaseFrame(
          child: SizedBox(
            width: context.hiveSpacing.space8 * 9,
            child: HiveCommandMenu(
              groups: <HiveCommandGroup>[sampleGroups.first],
              selectedIndex: 0,
              loading: true,
              loadingLabel: 'Loading commands…',
              semanticLabel: 'Slash commands',
              onSelected: (_) {},
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Empty',
        builder: (context) => UseCaseFrame(
          child: SizedBox(
            width: context.hiveSpacing.space8 * 9,
            child: HiveCommandMenu(
              groups: const <HiveCommandGroup>[],
              selectedIndex: 0,
              emptyLabel: 'No matching commands',
              semanticLabel: 'Slash commands',
              onSelected: (_) {},
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Above composer',
        builder: (context) =>
            const UseCaseFrame(child: _CommandMenuAboveComposerDemo()),
      ),
    ],
  );
}

class _CommandMenuAboveComposerDemo extends StatefulWidget {
  const new();

  @override
  State<_CommandMenuAboveComposerDemo> createState() =>
      _CommandMenuAboveComposerDemoState();
}

class _CommandMenuAboveComposerDemoState
    extends State<_CommandMenuAboveComposerDemo> {
  final TextEditingController _controller = TextEditingController(text: '/');
  int _selected = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final spacing = context.hiveSpacing;
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: EdgeInsets.all(spacing.space3),
        child: HiveChatComposer(
          controller: _controller,
          semanticLabel: 'Message',
          hintText: 'Ask anything… Type / for commands',
          overlay: HiveCommandMenu(
            groups: const <HiveCommandGroup>[
              HiveCommandGroup(
                label: 'HIVE',
                items: <HiveCommandItem>[
                  HiveCommandItem(
                    id: 'model',
                    label: '/model',
                    description: 'Change harness or model',
                    icon: HiveIcons.model,
                  ),
                  HiveCommandItem(
                    id: 'new',
                    label: '/new',
                    description: 'Start a new chat',
                    icon: HiveIcons.add,
                  ),
                ],
              ),
              HiveCommandGroup(
                label: 'CLAUDE CODE',
                items: <HiveCommandItem>[
                  HiveCommandItem(
                    id: 'compact',
                    label: '/compact',
                    description: 'Compact context',
                    icon: HiveIcons.terminal,
                  ),
                ],
              ),
            ],
            selectedIndex: _selected,
            semanticLabel: 'Slash commands',
            onHighlightChanged: (i) => setState(() => _selected = i),
            onSelected: (_) {},
          ),
          action: const HiveChatComposerSend(
            semanticLabel: 'Send',
            tooltip: 'Send message',
            onPressed: _noop,
          ),
        ),
      ),
    );
  }
}

class _WorkspaceMenuDemo extends StatefulWidget {
  const new();

  @override
  State<_WorkspaceMenuDemo> createState() => _WorkspaceMenuDemoState();
}

class _WorkspaceMenuDemoState extends State<_WorkspaceMenuDemo> {
  String _workspace = 'local';
  String _target = 'main';

  @override
  Widget build(BuildContext context) {
    return HiveMenuPanel(
      children: <Widget>[
        const HiveMenuSectionHeader('WORKSPACE'),
        HiveMenuItem(
          label: 'Local folder',
          icon: HiveIcons.folder,
          selected: _workspace == 'local',
          closeOnActivate: false,
          onPressed: () => setState(() => _workspace = 'local'),
        ),
        HiveMenuItem(
          label: 'New worktree',
          icon: HiveIcons.worktreeExisting,
          selected: _workspace == 'new',
          closeOnActivate: false,
          onPressed: () => setState(() => _workspace = 'new'),
        ),
        const HiveMenuItem(
          label: 'Existing worktree',
          icon: HiveIcons.worktreeExisting,
          disabledReason: 'None available',
        ),
        const HiveMenuDivider(),
        const HiveMenuSectionHeader('TARGET'),
        HiveMenuItem(
          label: 'main',
          selected: _target == 'main',
          closeOnActivate: false,
          onPressed: () => setState(() => _target = 'main'),
        ),
        HiveMenuItem(
          label: 'spec/520',
          selected: _target == 'spec',
          closeOnActivate: false,
          onPressed: () => setState(() => _target = 'spec'),
        ),
      ],
      builder: (context, open, toggle, focusNode) => HiveToolChip(
        label: 'Local · main',
        semanticLabel: 'Workspace settings',
        icon: HiveIcons.folder,
        open: open,
        focusNode: focusNode,
        onPressed: toggle,
      ),
    );
  }
}
