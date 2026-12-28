import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:hive_widgetbook/src/components/input_use_cases.dart'
    show sampleAttachmentImage;
import 'package:hive_widgetbook/src/showcase.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgetbook/widgetbook.dart';

void _noop() {}

const Map<HiveNodeStatus, String> _statusLabels = <HiveNodeStatus, String>{
  HiveNodeStatus.idle: 'Idle',
  HiveNodeStatus.running: 'Running',
  HiveNodeStatus.paused: 'Paused',
  HiveNodeStatus.failed: 'Failed',
  HiveNodeStatus.succeeded: 'Succeeded',
  HiveNodeStatus.interrupted: 'Interrupted',
  HiveNodeStatus.cancelled: 'Cancelled',
  HiveNodeStatus.cancelling: 'Cancelling',
  HiveNodeStatus.cancellationUncertain: 'Cancellation uncertain',
};

const Map<String, NodeVisual> _harnessVisuals = <String, NodeVisual>{
  'Claude Code': NodeVisual(
    icon: HiveIcons.harnessClaudeCode,
    labelKey: 'nodeTypeClaudeCode',
  ),
  'Codex': NodeVisual(icon: HiveIcons.harnessCodex, labelKey: 'nodeTypeCodex'),
  'Gemini CLI': NodeVisual(
    icon: HiveIcons.harnessGeminiCli,
    labelKey: 'nodeTypeGeminiCli',
  ),
  'Antigravity': NodeVisual(
    icon: HiveIcons.harnessAntigravity,
    labelKey: 'nodeTypeAntigravity',
  ),
  'Terminal': NodeVisual(
    icon: HiveIcons.harnessTerminal,
    labelKey: 'nodeTypeTerminal',
  ),
};

/// `HiveBadge`: every tone, with and without icon, long label.
WidgetbookComponent badgeComponent() {
  const toneLabels = <HiveBadgeTone, String>{
    HiveBadgeTone.neutral: 'Draft',
    HiveBadgeTone.accentMuted: 'Running',
    HiveBadgeTone.success: 'Passed',
    HiveBadgeTone.warning: 'Waiting for approval',
    HiveBadgeTone.danger: 'Auth error',
    HiveBadgeTone.info: 'Resumed',
  };
  const toneIcons = <HiveBadgeTone, HiveIconData>{
    HiveBadgeTone.neutral: HiveIcons.edit,
    HiveBadgeTone.accentMuted: HiveIcons.play,
    HiveBadgeTone.success: HiveIcons.check,
    HiveBadgeTone.warning: HiveIcons.pause,
    HiveBadgeTone.danger: HiveIcons.alert,
    HiveBadgeTone.info: HiveIcons.refresh,
  };
  return WidgetbookComponent(
    name: 'HiveBadge',
    useCases: <WidgetbookUseCase>[
      for (final tone in HiveBadgeTone.values) ...<WidgetbookUseCase>[
        WidgetbookUseCase(
          name: '${tone.name} · Text',
          builder: (context) => UseCaseFrame(
            child: HiveBadge(label: toneLabels[tone]!, tone: tone),
          ),
        ),
        WidgetbookUseCase(
          name: '${tone.name} · Icon',
          builder: (context) => UseCaseFrame(
            child: HiveBadge(
              label: toneLabels[tone]!,
              tone: tone,
              icon: toneIcons[tone],
            ),
          ),
        ),
      ],
      WidgetbookUseCase(
        name: 'Long label',
        builder: (context) => UseCaseFrame(
          child: SizedBox(
            width: context.hiveSpacing.space8 * 2,
            child: const HiveBadge(
              label: 'Claude Code is not signed in on this machine',
              tone: HiveBadgeTone.danger,
              icon: HiveIcons.alert,
            ),
          ),
        ),
      ),
    ],
  );
}

/// `HiveMetricTile`: both sizes, every tone, both surfaces, long text and an
/// Overview-style row with one focal number.
WidgetbookComponent metricTileComponent() {
  WidgetbookUseCase useCase(String name, HiveMetricTile tile) {
    return WidgetbookUseCase(
      name: name,
      builder: (context) => UseCaseFrame(child: tile),
    );
  }

  return WidgetbookComponent(
    name: 'HiveMetricTile',
    useCases: <WidgetbookUseCase>[
      useCase(
        'Focal',
        const HiveMetricTile(
          value: '12',
          label: 'Active runs',
          size: HiveMetricTileSize.focal,
        ),
      ),
      useCase(
        'Compact',
        const HiveMetricTile(value: '48', label: 'Runs this week'),
      ),
      for (final tone in HiveFeedbackTone.values) ...<WidgetbookUseCase>[
        useCase(
          'Focal, ${tone.name} tone',
          HiveMetricTile(
            value: '3',
            label: 'Pending pauses',
            size: HiveMetricTileSize.focal,
            tone: tone,
          ),
        ),
        useCase(
          'Compact, ${tone.name} tone',
          HiveMetricTile(value: '3', label: 'Pending pauses', tone: tone),
        ),
      ],
      WidgetbookUseCase(
        name: 'On surface2',
        builder: (context) => const UseCaseFrame(
          child: HiveCard(
            child: HiveMetricTile(
              value: '7',
              label: 'Failed runs',
              tone: HiveFeedbackTone.danger,
              surface: HiveCardSurface.surface2,
              semanticLabel: 'Failed runs: 7, needs attention',
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Long value and label',
        builder: (context) => UseCaseFrame(
          child: SizedBox(
            width: context.hiveSpacing.space8 * 3,
            child: const HiveMetricTile(
              value: '1,284,356',
              label: 'Harness output lines streamed in the last seven days',
              size: HiveMetricTileSize.focal,
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Overview row',
        builder: (context) {
          final spacing = context.hiveSpacing;
          return UseCaseFrame(
            child: IntrinsicHeight(
              child: Row(
                spacing: spacing.space2,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: const <Widget>[
                  Expanded(
                    flex: 2,
                    child: HiveMetricTile(
                      value: '12',
                      label: 'Active runs',
                      size: HiveMetricTileSize.focal,
                    ),
                  ),
                  Expanded(
                    child: HiveMetricTile(
                      value: '3',
                      label: 'Pending pauses',
                      tone: HiveFeedbackTone.warning,
                    ),
                  ),
                  Expanded(
                    child: HiveMetricTile(
                      value: '1',
                      label: 'Failed today',
                      tone: HiveFeedbackTone.danger,
                    ),
                  ),
                  Expanded(
                    child: HiveMetricTile(
                      value: '41',
                      label: 'Succeeded today',
                      tone: HiveFeedbackTone.success,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ],
  );
}

/// `HiveMeter`: neutral, warning, danger, full, disabled, and long-label
/// states.
WidgetbookComponent meterComponent() {
  WidgetbookUseCase useCase(String name, HiveMeter meter) {
    return WidgetbookUseCase(
      name: name,
      builder: (context) => UseCaseFrame(
        child: SizedBox(width: context.hiveSpacing.space8 * 5, child: meter),
      ),
    );
  }

  return WidgetbookComponent(
    name: 'HiveMeter',
    useCases: <WidgetbookUseCase>[
      useCase(
        'Meter · Neutral',
        const HiveMeter(
          value: 0.42,
          label: '5-hour',
          trailing: '42% · resets in 2 h',
          semanticLabel: '5-hour: 42% used, resets in 2 h',
        ),
      ),
      useCase(
        'Meter · Warning',
        const HiveMeter(
          value: 0.72,
          label: '5-hour',
          trailing: '72% · resets in 2 h',
          semanticLabel: '5-hour: 72% used, resets in 2 h',
          tone: HiveFeedbackTone.warning,
        ),
      ),
      useCase(
        'Meter · Danger',
        const HiveMeter(
          value: 0.93,
          label: 'Weekly',
          trailing: '93% · resets in 4 d',
          semanticLabel: 'Weekly: 93% used, resets in 4 d',
          tone: HiveFeedbackTone.danger,
        ),
      ),
      useCase(
        'Meter · Full (100%)',
        const HiveMeter(
          value: 1,
          label: '30-day',
          trailing: '100% · limit reached',
          semanticLabel: '30-day: 100% used, limit reached',
          tone: HiveFeedbackTone.danger,
        ),
      ),
      useCase(
        'Meter · Disabled',
        const HiveMeter(
          value: 0.3,
          label: '5-hour',
          trailing: 'Disabled by plan',
          semanticLabel: '5-hour: 30% used',
          tone: HiveFeedbackTone.warning,
          disabled: true,
        ),
      ),
      useCase(
        'Meter · Long label',
        const HiveMeter(
          value: 0.85,
          label: 'Claude and GPT models · Weekly',
          trailing: '85% · resets in 6 d',
          semanticLabel:
              'Claude and GPT models, Weekly: 85% used, resets in 6 d',
          tone: HiveFeedbackTone.warning,
        ),
      ),
    ],
  );
}

/// `HiveDiffStat`: typical, zero counts, only one kind, large counts.
WidgetbookComponent diffStatComponent() {
  WidgetbookUseCase useCase(String name, HiveDiffStat stat) {
    return WidgetbookUseCase(
      name: name,
      builder: (context) => UseCaseFrame(child: stat),
    );
  }

  return WidgetbookComponent(
    name: 'HiveDiffStat',
    useCases: <WidgetbookUseCase>[
      useCase(
        'Mixed changes',
        const HiveDiffStat(added: 12, modified: 3, deleted: 1),
      ),
      useCase(
        'No changes',
        const HiveDiffStat(added: 0, modified: 0, deleted: 0),
      ),
      useCase(
        'Only added',
        const HiveDiffStat(added: 7, modified: 0, deleted: 0),
      ),
      useCase(
        'Only modified',
        const HiveDiffStat(added: 0, modified: 4, deleted: 0),
      ),
      useCase(
        'Only deleted',
        const HiveDiffStat(added: 0, modified: 0, deleted: 9),
      ),
      useCase(
        'Large counts',
        const HiveDiffStat(added: 1284, modified: 356, deleted: 1027),
      ),
    ],
  );
}

/// `HiveStatusDot`: every status and the full legend.
WidgetbookComponent statusDotComponent() {
  return WidgetbookComponent(
    name: 'HiveStatusDot',
    useCases: <WidgetbookUseCase>[
      for (final status in HiveNodeStatus.values)
        WidgetbookUseCase(
          name: _statusLabels[status]!,
          builder: (context) => UseCaseFrame(
            child: HiveStatusDot(
              status: status,
              semanticLabel: _statusLabels[status]!,
              size: context.hiveSpacing.space4,
            ),
          ),
        ),
      WidgetbookUseCase(
        name: 'Legend',
        builder: (context) => UseCaseFrame(
          child: ShowcaseSection(
            title: 'Shape plus color per status',
            children: <Widget>[
              for (final status in HiveNodeStatus.values)
                Labeled(
                  label: _statusLabels[status]!,
                  child: HiveStatusDot(
                    status: status,
                    semanticLabel: _statusLabels[status]!,
                  ),
                ),
            ],
          ),
        ),
      ),
    ],
  );
}

/// `HiveAgentAvatar`: every harness face, every status and size.
WidgetbookComponent agentAvatarComponent() {
  return WidgetbookComponent(
    name: 'HiveAgentAvatar',
    useCases: <WidgetbookUseCase>[
      for (final e in _harnessVisuals.entries)
        WidgetbookUseCase(
          name: '${e.key} · No status',
          builder: (context) => UseCaseFrame(
            child: HiveAgentAvatar(visual: e.value, semanticLabel: e.key),
          ),
        ),
      for (final status in HiveNodeStatus.values)
        WidgetbookUseCase(
          name: 'Claude Code · ${_statusLabels[status]}',
          builder: (context) => UseCaseFrame(
            child: HiveAgentAvatar(
              visual: _harnessVisuals['Claude Code']!,
              semanticLabel: 'Claude Code',
              status: status,
              statusLabel: _statusLabels[status],
            ),
          ),
        ),
      WidgetbookUseCase(
        name: 'Sizes',
        builder: (context) => UseCaseFrame(
          child: ShowcaseSection(
            title: 'Sizes',
            children: <Widget>[
              for (final size in HiveAvatarSize.values)
                Labeled(
                  label: size.name,
                  child: HiveAgentAvatar(
                    visual: _harnessVisuals['Codex']!,
                    semanticLabel: 'Codex',
                    status: HiveNodeStatus.running,
                    statusLabel: 'Running',
                    size: size,
                  ),
                ),
            ],
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Agent card composition',
        builder: (context) => UseCaseFrame(
          child: SizedBox(
            width: context.hiveSpacing.space8 * 5,
            child: HiveCard(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  HiveAgentAvatar(
                    visual: _harnessVisuals['Gemini CLI']!,
                    semanticLabel: 'Gemini CLI',
                    status: HiveNodeStatus.paused,
                    statusLabel: 'Paused',
                  ),
                  SizedBox(width: context.hiveSpacing.space2),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          'Review pull request',
                          style: context.hiveTypography.labelLarge,
                        ),
                        Text(
                          'Gemini CLI · asking a question',
                          style: context.hiveTypography.bodySmall.copyWith(
                            color: context.hiveColors.onSurfaceMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(width: context.hiveSpacing.space1),
                  const HiveBadge(label: 'Paused', tone: HiveBadgeTone.warning),
                ],
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

/// `HiveConnectionIndicator`: every state.
WidgetbookComponent connectionIndicatorComponent() {
  const labels = <HiveConnectionState, String>{
    HiveConnectionState.connected: 'Connected to backend',
    HiveConnectionState.connecting: 'Connecting to backend',
    HiveConnectionState.disconnected: 'Backend not responding',
  };
  return WidgetbookComponent(
    name: 'HiveConnectionIndicator',
    useCases: <WidgetbookUseCase>[
      for (final state in HiveConnectionState.values)
        WidgetbookUseCase(
          name: state.name,
          builder: (context) => UseCaseFrame(
            child: HiveConnectionIndicator(state: state, label: labels[state]!),
          ),
        ),
    ],
  );
}

/// `HiveHexMark`: sizes.
WidgetbookComponent hexMarkComponent() {
  return WidgetbookComponent(
    name: 'HiveHexMark',
    useCases: <WidgetbookUseCase>[
      WidgetbookUseCase(
        name: 'Default',
        builder: (context) => const UseCaseFrame(
          child: HiveHexMark(semanticLabel: 'Agentic Hive'),
        ),
      ),
      WidgetbookUseCase(
        name: 'Sizes',
        builder: (context) {
          final spacing = context.hiveSpacing;
          return UseCaseFrame(
            child: ShowcaseSection(
              title: 'Sizes',
              children: <Widget>[
                for (final e in <String, double>{
                  'space3': spacing.space3,
                  'space5': spacing.space5,
                  'space8': spacing.space8,
                }.entries)
                  Labeled(
                    label: e.key,
                    child: HiveHexMark(
                      semanticLabel: 'Agentic Hive',
                      size: e.value,
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    ],
  );
}

/// `HivePage`: fixed header over a scrolling list of `surface1` cards.
WidgetbookComponent pageComponent() {
  const names = <String>[
    'Release checklist',
    'Nightly dependency audit',
    'Spec to tickets',
    'Code review',
    'Goal Creation',
    'Docs refresh',
  ];
  return WidgetbookComponent(
    name: 'HivePage',
    useCases: <WidgetbookUseCase>[
      WidgetbookUseCase(
        name: 'Fixed header · Scrolling list',
        builder: (context) {
          final spacing = context.hiveSpacing;
          final typography = context.hiveTypography;
          return HivePage(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const HivePageHeader(
                  title: 'Workflows',
                  subtitle: 'Reusable graphs of agents and steps.',
                  actions: <Widget>[
                    HiveButton(
                      label: 'New workflow',
                      icon: HiveIcons.add,
                      onPressed: _noop,
                    ),
                  ],
                ),
                SizedBox(height: spacing.space3),
                Expanded(
                  child: ListView.separated(
                    itemCount: names.length,
                    separatorBuilder: (_, _) =>
                        SizedBox(height: spacing.space2),
                    itemBuilder: (_, i) => HiveCard(
                      child: Text(names[i], style: typography.labelLarge),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    ],
  );
}

/// `HivePageHeader`: title, subtitle, actions, long title.
WidgetbookComponent pageHeaderComponent() {
  Widget frame(BuildContext context, Widget child) => Padding(
    padding: EdgeInsets.all(context.hiveSpacing.space4),
    child: Align(alignment: Alignment.topLeft, child: child),
  );
  return WidgetbookComponent(
    name: 'HivePageHeader',
    useCases: <WidgetbookUseCase>[
      WidgetbookUseCase(
        name: 'Title only',
        builder: (context) =>
            frame(context, const HivePageHeader(title: 'Workflows')),
      ),
      WidgetbookUseCase(
        name: 'With subtitle',
        builder: (context) => frame(
          context,
          const HivePageHeader(
            title: 'Runs',
            subtitle: 'Runs keep going when the window is closed.',
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'With actions',
        builder: (context) => frame(
          context,
          const HivePageHeader(
            title: 'Workflows',
            subtitle: '4 workflows',
            actions: <Widget>[
              HiveIconButton(
                icon: HiveIcons.search,
                semanticLabel: 'Search workflows',
                onPressed: _noop,
              ),
              HiveButton(
                label: 'New workflow',
                icon: HiveIcons.add,
                onPressed: _noop,
              ),
            ],
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Long title',
        builder: (context) => frame(
          context,
          SizedBox(
            width: context.hiveSpacing.space8 * 6,
            child: const HivePageHeader(
              title:
                  'Release checklist for the desktop app with signed '
                  'installers on Windows, Linux and macOS',
              subtitle:
                  'Created from the release template; edits apply to new '
                  'runs only.',
            ),
          ),
        ),
      ),
    ],
  );
}

/// `HiveEmptyState`: with and without action, long message.
WidgetbookComponent emptyStateComponent() {
  return WidgetbookComponent(
    name: 'HiveEmptyState',
    useCases: <WidgetbookUseCase>[
      WidgetbookUseCase(
        name: 'With action',
        builder: (context) => const HiveEmptyState(
          icon: HiveIcons.workflows,
          title: 'No workflows yet',
          message: 'Create a workflow to chain agents, commands and checks.',
          action: HiveButton(
            label: 'New workflow',
            icon: HiveIcons.add,
            onPressed: _noop,
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Without action',
        builder: (context) => const HiveEmptyState(
          icon: HiveIcons.inbox,
          title: 'No pauses',
          message: 'Approvals and agent questions show up here.',
        ),
      ),
      WidgetbookUseCase(
        name: 'Title only',
        builder: (context) =>
            const HiveEmptyState(icon: HiveIcons.runs, title: 'No active runs'),
      ),
      WidgetbookUseCase(
        name: 'Long message',
        builder: (context) => const HiveEmptyState(
          icon: HiveIcons.harnesses,
          title: 'No harnesses detected',
          message:
              'Install Claude Code, Codex, Gemini CLI or Antigravity and sign '
              'in from your terminal. Agentic Hive never stores harness '
              'credentials; it only checks whether each CLI is on your PATH '
              'and signed in.',
          action: HiveButton(
            label: 'Check again',
            icon: HiveIcons.refresh,
            variant: HiveButtonVariant.secondary,
            onPressed: _noop,
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Compact',
        builder: (context) => const HiveEmptyState(
          icon: HiveIcons.harnesses,
          title: 'Fallback harnesses',
          message: 'No fallback. The node fails on a rate limit.',
          compact: true,
          action: HiveButton(
            label: 'Add fallback',
            icon: HiveIcons.add,
            variant: HiveButtonVariant.secondary,
            onPressed: _noop,
          ),
        ),
      ),
    ],
  );
}

const String _checkpointPayload = '''
{
  "runId": "run_01JD7Q8M4K",
  "nodeId": "review_pull_request",
  "sequence": 42,
  "status": "interrupted",
  "reason": "The backend restarted while Claude Code was running.",
  "outputs": {
    "summary": "Reviewed 12 of 14 changed files before the restart; resume continues from src/engine/scheduler.dart.",
    "filesReviewed": ["src/engine/run.dart", "src/engine/scheduler.dart"]
  }
}''';

/// `HiveCodeBlock`: titled with copy, plain, capped height, empty payload.
WidgetbookComponent codeBlockComponent() {
  String entry(int i) =>
      '  {"sequence": $i, "type": "node.output", "nodeId": "run_tests", '
      '"line": "test/engine/scheduler_test.dart: resumes from checkpoint '
      '$i of 40 without re-running completed nodes"},';
  final longPayload = <String>[
    '[',
    for (var i = 1; i <= 40; i++) entry(i),
    ']',
  ].join('\n');
  Widget frame(BuildContext context, Widget child) => UseCaseFrame(
    child: SizedBox(width: context.hiveSpacing.space8 * 8, child: child),
  );
  return WidgetbookComponent(
    name: 'HiveCodeBlock',
    useCases: <WidgetbookUseCase>[
      WidgetbookUseCase(
        name: 'Title and copy',
        builder: (context) => frame(
          context,
          const HiveCodeBlock(
            code: _checkpointPayload,
            title: 'Checkpoint 42 · state',
            copyLabel: 'Copy checkpoint state',
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Plain',
        builder: (context) =>
            frame(context, const HiveCodeBlock(code: _checkpointPayload)),
      ),
      WidgetbookUseCase(
        name: 'Max height · Scrolls both ways',
        builder: (context) => frame(
          context,
          HiveCodeBlock(
            code: longPayload,
            title: 'Event log · run_tests',
            copyLabel: 'Copy event log',
            maxHeight: context.hiveSpacing.space8 * 4,
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Empty payload',
        builder: (context) => frame(
          context,
          const HiveCodeBlock(
            code: '',
            title: 'Event payload',
            emptyLabel: 'This event has no payload.',
          ),
        ),
      ),
    ],
  );
}

const List<HiveLogLine> _harnessOutput = <HiveLogLine>[
  HiveLogLine(r'$ claude --print --output-format stream-json < prompt.md'),
  HiveLogLine('Reading workspace: 214 files, 3 ignored by .gitignore'),
  HiveLogLine('Planning: review src/engine/scheduler.dart and its tests'),
  HiveLogLine(
    'warning: CLAUDE.md not found in workspace root',
    stream: HiveLogStream.stderr,
  ),
  HiveLogLine('Running: dart test test/engine/scheduler_test.dart'),
  HiveLogLine('00:03 +41: All tests passed!'),
  HiveLogLine(
    'Error: tool call "Bash" timed out after 120000 ms '
    '(dart analyze --fatal-infos lib/src/engine/scheduler.dart)',
    stream: HiveLogStream.stderr,
  ),
  HiveLogLine('Retrying with a 600000 ms timeout'),
  HiveLogLine('Analyzing lib/src/engine... No issues found!'),
  HiveLogLine('report_result: succeeded (12 files reviewed, 2 comments)'),
];

const List<(String, HiveLogStream)> _liveChunks = <(String, HiveLogStream)>[
  ('Resolving dependencies', HiveLogStream.stdout),
  ('...\nDownloading packages: 37 of 112\n', HiveLogStream.stdout),
  ('Downloading packages: 112 of 112\n', HiveLogStream.stdout),
  ('Compiling test/engine/', HiveLogStream.stdout),
  ('scheduler_test.dart\n', HiveLogStream.stdout),
  ('00:01 +12: resumes from checkpoint\n', HiveLogStream.stdout),
  (
    'Deprecated: --reporter=compact, use --reporter=expanded\n',
    HiveLogStream.stderr,
  ),
  ('00:02 +27: cancels the process tree\n', HiveLogStream.stdout),
  ('00:03 +41: All tests passed!\n', HiveLogStream.stdout),
];

/// `HiveLogStreamViewer`: mixed streams, live output with auto-scroll and
/// Jump to bottom, stderr only, long lines, and empty.
WidgetbookComponent logStreamViewerComponent() {
  Widget frame(BuildContext context, Widget child) => UseCaseFrame(
    child: SizedBox(
      width: context.hiveSpacing.space8 * 8,
      height: context.hiveSpacing.space8 * 5,
      child: child,
    ),
  );
  Widget viewer(HiveLogStreamController controller) => HiveLogStreamViewer(
    controller: controller,
    semanticLabel: 'Harness output',
    jumpToBottomLabel: 'Jump to bottom',
    stderrSemanticLabel: 'Error',
    emptyLabel: 'No output yet. The harness has not written anything.',
  );
  return WidgetbookComponent(
    name: 'HiveLogStreamViewer',
    useCases: <WidgetbookUseCase>[
      WidgetbookUseCase(
        name: 'Mixed stdout and stderr',
        builder: (context) => frame(
          context,
          _ControllerHost(
            seed: (c) => c.appendLines(_harnessOutput),
            builder: viewer,
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Live · Scroll up to pause',
        builder: (context) => frame(
          context,
          _ControllerHost(
            seed: (c) => c.appendLines(<HiveLogLine>[
              for (var i = 0; i < 4; i++) ..._harnessOutput,
            ]),
            live: true,
            builder: viewer,
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Only stderr',
        builder: (context) => frame(
          context,
          _ControllerHost(
            seed: (c) => c
              ..append(
                'Error: Claude Code is not signed in on this machine.\n',
                stream: HiveLogStream.stderr,
              )
              ..append(
                'Run `claude login` in a terminal, then retry the run.\n',
                stream: HiveLogStream.stderr,
              ),
            builder: viewer,
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Long lines wrap',
        builder: (context) => frame(
          context,
          _ControllerHost(
            seed: (c) => c
              ..append(
                'test/engine/scheduler_test.dart: resumes from checkpoint 42 '
                'of 40 without re-running completed nodes, then cancels the '
                'process tree and waits for every child process to exit\n',
              )
              ..append(
                'Unhandled exception: ProcessException: The system cannot '
                'find the file specified. Command: '
                r'C:\Users\dev\AppData\Local\Programs\claude\claude.exe '
                '--print --output-format stream-json\n',
                stream: HiveLogStream.stderr,
              ),
            builder: viewer,
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Empty',
        builder: (context) =>
            frame(context, _ControllerHost(seed: (_) {}, builder: viewer)),
      ),
    ],
  );
}

/// Owns a [HiveLogStreamController] for a use case; with [live] it appends
/// [_liveChunks] (split mid-line) on a timer, forever.
class _ControllerHost extends StatefulWidget {
  const new({required this.seed, required this.builder, this.live = false});

  final void Function(HiveLogStreamController controller) seed;
  final Widget Function(HiveLogStreamController controller) builder;
  final bool live;

  @override
  State<_ControllerHost> createState() => _ControllerHostState();
}

class _ControllerHostState extends State<_ControllerHost> {
  late final HiveLogStreamController _controller = HiveLogStreamController(
    maxLines: 2000,
  );
  Timer? _timer;
  var _next = 0;

  @override
  void initState() {
    super.initState();
    widget.seed(_controller);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.live) {
      _timer ??= Timer.periodic(context.hiveMotion.long * 2, (_) {
        final (chunk, stream) = _liveChunks[_next % _liveChunks.length];
        _next++;
        _controller.append(chunk, stream: stream);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_controller);
}

String _transcriptShowAll(int lines) => 'Show all ($lines lines)';

const HiveTranscriptLabels _transcriptLabels = HiveTranscriptLabels(
  semanticLabel: 'Run transcript',
  jumpToBottom: 'Jump to bottom',
  thinking: 'Thinking',
  toolResult: 'Tool result',
  error: 'Error',
  stderr: 'Error',
  showLess: 'Show less',
  showAll: _transcriptShowAll,
  emptyLabel: 'No transcript entries yet.',
);

const List<HiveTranscriptBlock> _sampleTranscriptBlocks = <HiveTranscriptBlock>[
  HiveTranscriptMessage(
    id: 'msg-1',
    markdown:
        'Inspected `scheduler.dart` and confirmed the checkpoint recovery '
        'path skips completed nodes.',
  ),
  HiveTranscriptThinking(
    id: 'think-1',
    text:
        'Check whether cancelled child processes are waited on before '
        'reporting the node as cancelled.',
  ),
  HiveTranscriptToolCall(
    id: 'tool-1',
    name: 'read_file',
    input: 'path: backend/lib/src/engine/scheduler.dart\nstartLine: 1\nendLine: 120',
  ),
  HiveTranscriptToolResult(
    id: 'result-1',
    text: '120 lines read from backend/lib/src/engine/scheduler.dart.',
  ),
  HiveTranscriptError(
    id: 'err-1',
    message: 'dart analyze timed out after 30s; retrying with 60s limit.',
  ),
  HiveTranscriptPlainText(id: 'plain-1', text: '00:03 +41: All tests passed!'),
  HiveTranscriptFinalResult(
    id: 'final-1',
    statusLabel: 'Succeeded',
    tone: HiveFeedbackTone.success,
    metrics: <HiveTranscriptMetric>[
      HiveTranscriptMetric(label: 'Duration', value: '14s'),
      HiveTranscriptMetric(label: 'Tokens', value: '3,420'),
      HiveTranscriptMetric(label: 'Cost', value: r'$0.03'),
    ],
  ),
];

const List<HiveTranscriptBlock> _sampleToolGroup = <HiveTranscriptBlock>[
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
];

const List<HiveTranscriptBlock> _sampleThoughtBlocks = <HiveTranscriptBlock>[
  HiveTranscriptThinking(
    id: 'thought-untimed',
    text: 'A thought from a chat that never recorded its end.',
    title: 'Thought',
  ),
  HiveTranscriptThinking(
    id: 'thought-timed',
    text: 'The runner reports success before the process tree exits.',
    title: 'Thought',
    detail: '7s',
  ),
  HiveTranscriptThinking(
    id: 'thinking-no-subject',
    text: '',
    title: 'Thinking',
    running: true,
  ),
  HiveTranscriptThinking(
    id: 'thinking',
    text: '**Reading the test history**',
    title: 'Thinking',
    detail: 'Reading the test history',
    running: true,
  ),
];

const String _longTranscriptPath =
    'packages/very_long_feature_module/lib/src/presentation/'
    'nested/deeply/transcript_entry_mapper.dart';

final List<HiveTranscriptBlock> _sampleChatBlocks = <HiveTranscriptBlock>[
  HiveTranscriptUserMessage(
    id: 'chat-user-1',
    text: 'Check why cancellation leaves a child process alive.',
    attachments: const <HiveAttachmentCard>[
      HiveAttachmentCard.file(fileName: 'failure.log'),
      HiveAttachmentCard.file(fileName: 'process_tree.txt'),
    ],
  ),
  const HiveTranscriptPlan(
    id: 'chat-plan-1',
    title: 'Investigation plan',
    items: <HiveTranscriptPlanItem>[
      HiveTranscriptPlanItem(
        text: 'Inspect scheduler cancellation path',
        status: HiveTranscriptPlanStatus.completed,
        statusLabel: 'Completed',
      ),
      HiveTranscriptPlanItem(
        text: 'Patch process tree wait',
        status: HiveTranscriptPlanStatus.inProgress,
        statusLabel: 'In progress',
      ),
      HiveTranscriptPlanItem(
        text: 'Run backend suite',
        status: HiveTranscriptPlanStatus.pending,
        statusLabel: 'Pending',
      ),
    ],
  ),
  const HiveTranscriptToolCall(
    id: 'chat-tool-1',
    name: 'edit_file',
    input: 'target: backend/lib/src/engine/scheduler.dart',
    paths: <String>['backend/lib/src/engine/scheduler.dart'],
    diffs: <HiveTranscriptDiff>[
      HiveTranscriptDiff(
        path: 'backend/lib/src/engine/scheduler.dart',
        diff:
            '--- a/backend/lib/src/engine/scheduler.dart\n'
            '+++ b/backend/lib/src/engine/scheduler.dart\n'
            '-await process.kill();\n'
            '+await process.killAndWait();',
      ),
    ],
  ),
  const HiveTranscriptEditedFiles(
    id: 'chat-edited-1',
    title: 'Edited files',
    paths: <String>['backend/lib/src/engine/scheduler.dart'],
  ),
  const HiveTranscriptDivider(
    id: 'chat-div-1',
    label: 'Harness changed to Codex',
  ),
  const HiveTranscriptPermissionRequest(
    id: 'chat-perm-1',
    title: 'Claude Code wants to run a command',
    command: 'flutter test --tags golden',
    statusLabel: 'Waiting for your approval',
    actions: <Widget>[
      HiveButton(
        label: 'Allow once',
        variant: HiveButtonVariant.secondary,
        size: HiveButtonSize.small,
        onPressed: _noop,
      ),
      HiveButton(
        label: 'Reject',
        variant: HiveButtonVariant.ghost,
        size: HiveButtonSize.small,
        onPressed: _noop,
      ),
    ],
  ),
];

Widget _permissionSlotCard() {
  return Builder(
    builder: (context) {
      final colors = context.hiveColors;
      final spacing = context.hiveSpacing;
      final typography = context.hiveTypography;
      return HiveCard(
        surface: HiveCardSurface.surface2,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              'Permission requested',
              style: typography.labelLarge.copyWith(color: colors.onSurface),
            ),
            SizedBox(height: spacing.spaceHalf),
            Text(
              'run_command: dart test test/engine/scheduler_test.dart',
              style: typography.bodySmall.copyWith(
                color: colors.onSurfaceMuted,
              ),
            ),
            SizedBox(height: spacing.space1),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                HiveButton(
                  label: 'Reject',
                  variant: HiveButtonVariant.secondary,
                  size: HiveButtonSize.small,
                  onPressed: () {},
                ),
                SizedBox(width: spacing.space1),
                HiveButton(
                  label: 'Allow once',
                  size: HiveButtonSize.small,
                  onPressed: () {},
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
}

Widget _askHumanSlotCard() {
  return Builder(
    builder: (context) {
      final colors = context.hiveColors;
      final spacing = context.hiveSpacing;
      final typography = context.hiveTypography;
      return HiveCard(
        surface: HiveCardSurface.surface2,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              'Question from agent',
              style: typography.labelLarge.copyWith(color: colors.onSurface),
            ),
            SizedBox(height: spacing.space1),
            HiveSuggestionButton(
              label: 'Retry with 60s timeout',
              onPressed: () {},
            ),
            SizedBox(height: spacing.spaceHalf),
            HiveSuggestionButton(
              label: 'Abort and keep partial diff',
              onPressed: () {},
            ),
            SizedBox(height: spacing.space1),
            const HiveTextArea(
              semanticLabel: 'Custom answer',
              hintText: 'Or type an answer...',
              minLines: 2,
            ),
            SizedBox(height: spacing.space1),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: HiveButton(
                label: 'Submit',
                size: HiveButtonSize.small,
                onPressed: () {},
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// `HiveTranscriptView`: collapsed, expanded, 200-line cut, stderr, final
/// result variants, live streaming, and empty.
WidgetbookComponent transcriptViewComponent() {
  Widget frame(BuildContext context, Widget child) => UseCaseFrame(
    child: SizedBox(
      width: context.hiveSpacing.space8 * 8,
      height: context.hiveSpacing.space8 * 6,
      child: child,
    ),
  );
  return WidgetbookComponent(
    name: 'HiveTranscriptView',
    useCases: <WidgetbookUseCase>[
      WidgetbookUseCase(
        name: 'Every kind · Collapsed',
        builder: (context) => frame(
          context,
          const _TranscriptHost(initialBlocks: _sampleTranscriptBlocks),
        ),
      ),
      WidgetbookUseCase(
        name: 'Every kind · Expanded',
        builder: (context) => frame(
          context,
          const _TranscriptHost(
            initialBlocks: _sampleTranscriptBlocks,
            expandIds: <String>['think-1', 'tool-1', 'result-1'],
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Turn status · Working',
        builder: (context) => frame(
          context,
          const _TranscriptHost(
            framed: false,
            initialBlocks: <HiveTranscriptBlock>[
              HiveTranscriptWorking(id: 'working', label: 'Working'),
            ],
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Turn status · Thinking and Thought',
        builder: (context) => frame(
          context,
          const _TranscriptHost(
            framed: false,
            initialBlocks: _sampleThoughtBlocks,
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Turn status · Thought expanded',
        builder: (context) => frame(
          context,
          const _TranscriptHost(
            framed: false,
            initialBlocks: _sampleThoughtBlocks,
            expandIds: <String>['thought-timed'],
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Tool call · Thin collapsed',
        builder: (context) => frame(
          context,
          const _TranscriptHost(
            initialBlocks: <HiveTranscriptBlock>[
              HiveTranscriptToolCall(
                id: 'thin-1',
                name: 'read_file',
                input: 'path: backend/lib/src/engine/scheduler.dart',
              ),
              HiveTranscriptToolCall(
                id: 'thin-2',
                name: 'edit_file',
                input: 'target: backend/lib/src/engine/scheduler.dart',
                paths: <String>['backend/lib/src/engine/scheduler.dart'],
                diffs: <HiveTranscriptDiff>[
                  HiveTranscriptDiff(
                    path: 'backend/lib/src/engine/scheduler.dart',
                    diff: '-old\n+new',
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Tool call · Expanded paths and diff',
        builder: (context) => frame(
          context,
          const _TranscriptHost(
            initialBlocks: <HiveTranscriptBlock>[
              HiveTranscriptToolCall(
                id: 'thin-exp',
                name: 'edit_file',
                input: 'target: backend/lib/src/engine/scheduler.dart',
                paths: <String>[
                  'backend/lib/src/engine/scheduler.dart',
                  'backend/test/engine/scheduler_test.dart',
                ],
                diffs: <HiveTranscriptDiff>[
                  HiveTranscriptDiff(
                    path: 'backend/lib/src/engine/scheduler.dart',
                    diff:
                        '--- a/backend/lib/src/engine/scheduler.dart\n'
                        '+++ b/backend/lib/src/engine/scheduler.dart\n'
                        '-await process.kill();\n'
                        '+await process.killAndWait();',
                  ),
                ],
              ),
            ],
            expandIds: <String>['thin-exp'],
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Tool call · Long path truncation',
        builder: (context) => frame(
          context,
          const _TranscriptHost(
            initialBlocks: <HiveTranscriptBlock>[
              HiveTranscriptToolCall(
                id: 'thin-long',
                name: 'read_file',
                input: 'path: $_longTranscriptPath',
                paths: <String>[_longTranscriptPath],
              ),
            ],
            expandIds: <String>['thin-long'],
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Tool group · Collapsed',
        builder: (context) => frame(
          context,
          const _TranscriptHost(framed: false, initialBlocks: _sampleToolGroup),
        ),
      ),
      WidgetbookUseCase(
        name: 'Tool group · Expanded',
        builder: (context) => frame(
          context,
          const _TranscriptHost(
            framed: false,
            initialBlocks: _sampleToolGroup,
            expandIds: <String>['group', 'edit', 'failed', 'nested'],
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Tool group · Running',
        builder: (context) => frame(
          context,
          const _TranscriptHost(
            framed: false,
            initialBlocks: <HiveTranscriptBlock>[
              HiveTranscriptToolGroup(
                id: 'running-group',
                title: 'Ran 2 commands',
                running: true,
                statusLabel: 'Running',
                calls: <HiveTranscriptToolCall>[
                  HiveTranscriptToolCall(
                    id: 'done',
                    icon: HiveIcons.terminal,
                    name: 'Run',
                    target: 'flutter pub get',
                    input: 'flutter pub get',
                  ),
                  HiveTranscriptToolCall(
                    id: 'running',
                    icon: HiveIcons.terminal,
                    name: 'Run',
                    target: 'flutter test',
                    input: 'flutter test',
                    status: HiveTranscriptToolStatus.running,
                    statusLabel: 'Running',
                  ),
                ],
              ),
            ],
            expandIds: <String>['running-group'],
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Tool call · MCP and empty result',
        builder: (context) => frame(
          context,
          const _TranscriptHost(
            framed: false,
            initialBlocks: <HiveTranscriptBlock>[
              HiveTranscriptToolCall(
                id: 'mcp',
                icon: HiveIcons.mcpServer,
                name: 'MCP tool',
                target: 'context7 · query-docs',
                input: '',
                argumentsLabel: 'Input',
                arguments:
                    'libraryId: /rrousselgit/riverpod\n'
                    'query: migrate StateNotifier to Notifier',
                result: 'Riverpod 3 replaces StateNotifier with Notifier.',
              ),
              HiveTranscriptToolCall(
                id: 'empty',
                icon: HiveIcons.terminal,
                name: 'Run',
                target: 'mkdir build',
                input: 'mkdir build',
                resultNote: 'No output',
              ),
            ],
            expandIds: <String>['mcp', 'empty'],
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Tool call · Command output',
        builder: (context) => frame(
          context,
          _TranscriptHost(
            framed: false,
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
                result: <String>[
                  for (var i = 1; i <= 24; i++)
                    '00:${i.toString().padLeft(2, '0')} +$i: running check $i',
                  'Expected: <0>',
                  '  Actual: <1>',
                ].join('\n'),
              ),
            ],
            expandIds: const <String>['cmd-fail-open'],
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'User message · Text',
        builder: (context) => frame(
          context,
          _TranscriptHost(
            initialBlocks: <HiveTranscriptBlock>[
              HiveTranscriptUserMessage(
                id: 'user-text',
                text: 'Run the analyzer and fix any failing tests.',
              ),
            ],
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'User message · Text + attachments',
        builder: (context) => frame(
          context,
          _TranscriptHost(
            initialBlocks: <HiveTranscriptBlock>[
              HiveTranscriptUserMessage(
                id: 'user-both',
                text: 'Here is the failure output from CI.',
                attachments: const <HiveAttachmentCard>[
                  HiveAttachmentCard.file(fileName: 'ci_output.log'),
                  HiveAttachmentCard.file(fileName: 'diff.patch'),
                ],
              ),
            ],
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'User message · Attachments only',
        builder: (context) => frame(
          context,
          _TranscriptHost(
            initialBlocks: <HiveTranscriptBlock>[
              HiveTranscriptUserMessage(
                id: 'user-att',
                attachments: <HiveAttachmentCard>[
                  HiveAttachmentCard.image(
                    fileName: 'screenshot.png',
                    image: sampleAttachmentImage,
                  ),
                  const HiveAttachmentCard.video(fileName: 'login-bug.mp4'),
                  const HiveAttachmentCard.file(fileName: 'trace.json'),
                ],
              ),
            ],
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Plan checklist',
        builder: (context) => frame(
          context,
          const _TranscriptHost(
            initialBlocks: <HiveTranscriptBlock>[
              HiveTranscriptPlan(
                id: 'plan-1',
                title: 'Implementation plan',
                items: <HiveTranscriptPlanItem>[
                  HiveTranscriptPlanItem(
                    text: 'Write failing test',
                    status: HiveTranscriptPlanStatus.completed,
                    statusLabel: 'Completed',
                  ),
                  HiveTranscriptPlanItem(
                    text: 'Implement fix',
                    status: HiveTranscriptPlanStatus.inProgress,
                    statusLabel: 'In progress',
                  ),
                  HiveTranscriptPlanItem(
                    text: 'Run validation suite',
                    status: HiveTranscriptPlanStatus.pending,
                    statusLabel: 'Pending',
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Edited files',
        builder: (context) => frame(
          context,
          const _TranscriptHost(
            initialBlocks: <HiveTranscriptBlock>[
              HiveTranscriptEditedFiles(
                id: 'edited-1',
                title: 'Edited files',
                paths: <String>[
                  'design_system/lib/src/components/hive_transcript_view.dart',
                  _longTranscriptPath,
                ],
              ),
            ],
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Edited files · Diffs',
        builder: (context) => frame(
          context,
          _TranscriptHost(
            expandIds: const <String>['edited-diffs-1#file0'],
            initialBlocks: <HiveTranscriptBlock>[
              HiveTranscriptEditedFiles(
                id: 'edited-diffs-1',
                title: 'Edited files',
                labels: HiveTranscriptEditedFilesLabels(
                  created: 'Created',
                  deleted: 'Deleted',
                  lineCounts: (added, removed) =>
                      '$added added, $removed removed',
                  diff: _diffLabels,
                ),
                files: <HiveTranscriptEditedFile>[
                  HiveTranscriptEditedFile(
                    path: 'lib/greeter.dart',
                    diff: HiveDiffDocument.fromTexts(
                      oldText:
                          "import 'dart:core';\n\n"
                          'class Greeter {\n'
                          "  String greet(String name) => 'Hello, \$name';\n"
                          '  int retries = 2;\n'
                          '}\n',
                      newText:
                          "import 'dart:core';\n\n"
                          'class Greeter {\n'
                          "  String greet(String name) => 'Welcome, \$name!';\n"
                          '  int retries = 2;\n'
                          '  bool enabled = true;\n'
                          '}\n',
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
                  const HiveTranscriptEditedFile(path: 'lib/no_diff.dart'),
                ],
              ),
            ],
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Dividers',
        builder: (context) => frame(
          context,
          const _TranscriptHost(
            initialBlocks: <HiveTranscriptBlock>[
              HiveTranscriptDivider(
                id: 'div-1',
                label: 'Harness changed to Codex',
              ),
              HiveTranscriptDivider(id: 'div-2', label: 'Session restored'),
              HiveTranscriptDivider(
                id: 'div-3',
                label: 'Compacting',
                running: true,
              ),
              HiveTranscriptDivider(
                id: 'div-4',
                label: 'Compacted',
                markdown: '**Goal:** fix the scheduler.\n\n- Tests pass',
              ),
            ],
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Inline slot · Permission card',
        builder: (context) => frame(
          context,
          _TranscriptHost(
            initialBlocks: <HiveTranscriptBlock>[
              HiveTranscriptSlot(id: 'slot-perm', child: _permissionSlotCard()),
            ],
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Inline slot · ask_human card',
        builder: (context) => frame(
          context,
          _TranscriptHost(
            initialBlocks: <HiveTranscriptBlock>[
              HiveTranscriptSlot(id: 'slot-ask', child: _askHumanSlotCard()),
            ],
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Chat transcript · Every new kind',
        builder: (context) => frame(
          context,
          _TranscriptHost(
            initialBlocks: _sampleChatBlocks,
            expandIds: const <String>['chat-tool-1'],
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Chat (metadata enabled)',
        builder: (context) {
          final colors = context.hiveColors;
          final spacing = context.hiveSpacing;
          const claudeVisual = NodeVisual(
            icon: HiveIcons.harnessClaudeCode,
            labelKey: 'claude',
          );
          return frame(
            context,
            ColoredBox(
              color: colors.background,
              child: SizedBox(
                width: spacing.space8 * 12 + spacing.space4,
                child: _TranscriptHost(
                  framed: false,
                  initialBlocks: <HiveTranscriptBlock>[
                    HiveTranscriptUserMessage(
                      id: 'meta-u1',
                      text: 'Run the golden tests and summarize.',
                      meta: const HiveTranscriptMessageMeta(
                        time: '2:34 PM',
                        fullDateTime: 'Tuesday, December 8, 2026 at 2:34 PM',
                        copyLabel: 'Copy message',
                        onCopy: _noop,
                      ),
                    ),
                    const HiveTranscriptTurnAuthor(
                      id: 'meta-a1',
                      visual: claudeVisual,
                      harnessName: 'Claude Code',
                      settingsLabel: 'Claude Code · claude-opus-5-5 · High',
                    ),
                    const HiveTranscriptMessage(
                      id: 'meta-m1',
                      markdown: 'Running `flutter test --tags golden` now.',
                    ),
                    const HiveTranscriptTurnMeta(
                      id: 'meta-tm1',
                      meta: HiveTranscriptMessageMeta(
                        time: '2:35 PM',
                        fullDateTime: 'Tuesday, December 8, 2026 at 2:35 PM',
                        copyLabel: 'Copy reply',
                        onCopy: _noop,
                      ),
                    ),
                    const HiveTranscriptTurnAuthor(
                      id: 'meta-a2',
                      visual: claudeVisual,
                      harnessName: 'Claude Code',
                    ),
                    const HiveTranscriptMessage(
                      id: 'meta-m2',
                      markdown: 'Legacy turn without settings label.',
                    ),
                    const HiveTranscriptPermissionRequest(
                      id: 'meta-perm-1',
                      title: 'Claude Code wants to run a command',
                      command: 'flutter test --tags golden',
                      statusLabel: 'Waiting for your approval',
                      actions: <Widget>[
                        HiveButton(
                          label: 'Allow once',
                          variant: HiveButtonVariant.secondary,
                          size: HiveButtonSize.small,
                          onPressed: _noop,
                        ),
                        HiveButton(
                          label: 'Reject',
                          variant: HiveButtonVariant.ghost,
                          size: HiveButtonSize.small,
                          onPressed: _noop,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
      WidgetbookUseCase(
        name: 'Long tool result · 200-line cut',
        builder: (context) {
          final lines = <String>[
            for (var i = 1; i <= 250; i++)
              'line $i: test/engine/scheduler_test.dart passed',
          ].join('\n');
          return frame(
            context,
            _TranscriptHost(
              initialBlocks: <HiveTranscriptBlock>[
                HiveTranscriptToolResult(id: 'big-result', text: lines),
              ],
              expandIds: const <String>['big-result'],
            ),
          );
        },
      ),
      WidgetbookUseCase(
        name: 'Stderr plain text',
        builder: (context) => frame(
          context,
          const _TranscriptHost(
            initialBlocks: <HiveTranscriptBlock>[
              HiveTranscriptPlainText(
                id: 'stdout-1',
                text: 'Running dart analyze --fatal-infos...',
              ),
              HiveTranscriptPlainText(
                id: 'stderr-1',
                text: 'Error: Claude Code is not signed in on this machine.',
                stream: HiveLogStream.stderr,
              ),
            ],
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Final result · With and without metrics',
        builder: (context) => frame(
          context,
          const _TranscriptHost(
            initialBlocks: <HiveTranscriptBlock>[
              HiveTranscriptFinalResult(
                id: 'fin-metrics',
                statusLabel: 'Succeeded',
                tone: HiveFeedbackTone.success,
                metrics: <HiveTranscriptMetric>[
                  HiveTranscriptMetric(label: 'Duration', value: '18s'),
                  HiveTranscriptMetric(label: 'Tokens', value: '4,110'),
                  HiveTranscriptMetric(label: 'Cost', value: r'$0.04'),
                ],
              ),
              HiveTranscriptFinalResult(
                id: 'fin-none',
                statusLabel: 'Failed',
                tone: HiveFeedbackTone.danger,
              ),
            ],
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Live · Streaming message',
        builder: (context) => frame(
          context,
          const _TranscriptHost(
            initialBlocks: <HiveTranscriptBlock>[
              ..._sampleTranscriptBlocks,
              HiveTranscriptPlainText(
                id: 'live-seed-1',
                text: 'Running backend test suite...',
              ),
              HiveTranscriptPlainText(
                id: 'live-seed-2',
                text: '00:04 +68: scheduler cancellation tests passed',
              ),
            ],
            live: true,
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Empty',
        builder: (context) => frame(context, const _TranscriptHost()),
      ),
    ],
  );
}

class _TranscriptHost extends StatefulWidget {
  const new({
    this.initialBlocks = const <HiveTranscriptBlock>[],
    this.expandIds = const <String>[],
    this.live = false,
    this.framed = true,
  });

  final List<HiveTranscriptBlock> initialBlocks;
  final List<String> expandIds;
  final bool live;
  final bool framed;

  @override
  State<_TranscriptHost> createState() => _TranscriptHostState();
}

class _TranscriptHostState extends State<_TranscriptHost> {
  late final HiveTranscriptController _controller = HiveTranscriptController(
    initialBlocks: widget.initialBlocks,
  );
  final GlobalKey<HiveTranscriptViewState> _viewKey =
      GlobalKey<HiveTranscriptViewState>();
  Timer? _timer;
  var _step = 0;
  final StringBuffer _streamedMarkdown = StringBuffer(
    'Streaming response started:',
  );

  @override
  void initState() {
    super.initState();
    if (widget.expandIds.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final state = _viewKey.currentState;
        if (state == null) return;
        for (final id in widget.expandIds) {
          state.setBlockExpanded(id, expanded: true);
        }
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.live) {
      _timer ??= Timer.periodic(context.hiveMotion.long * 2, (_) {
        _step++;
        _streamedMarkdown.write(
          '\n\nChunk $_step: verified process tree exit before reporting '
          'cancellation.',
        );
        _controller.upsertAll(<HiveTranscriptBlock>[
          HiveTranscriptPlainText(
            id: 'live-tick-$_step',
            text: '00:0$_step +$_step: heartbeat event',
          ),
          HiveTranscriptMessage(
            id: 'live-msg',
            markdown: _streamedMarkdown.toString(),
            streaming: true,
          ),
        ]);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return HiveTranscriptView(
      key: _viewKey,
      controller: _controller,
      labels: _transcriptLabels,
      framed: widget.framed,
    );
  }
}

final HiveDiffLabels _diffLabels = HiveDiffLabels(
  semanticLabel: 'Diff',
  addedLine: 'Added',
  removedLine: 'Removed',
  empty: 'No changes',
  truncated: (shown, total) => 'Showing first $shown of $total lines',
);

/// `HiveDiffView`: modified, created, deleted, unified patch, large, empty.
WidgetbookComponent diffViewComponent() {
  Widget frame(BuildContext context, Widget child) => Padding(
    padding: EdgeInsets.all(context.hiveSpacing.space3),
    child: SizedBox(width: 720, child: child),
  );

  return WidgetbookComponent(
    name: 'HiveDiffView',
    useCases: <WidgetbookUseCase>[
      WidgetbookUseCase(
        name: 'Diff · Modified (Dart)',
        builder: (context) => frame(
          context,
          HiveDiffView(
            framed: true,
            maxHeight: 360,
            path: 'lib/greeter.dart',
            labels: _diffLabels,
            document: HiveDiffDocument.fromTexts(
              oldText:
                  "import 'dart:core';\n\n"
                  'class Greeter {\n'
                  "  String greet(String name) => 'Hello, \$name';\n"
                  '  int count = 1;\n'
                  '}\n',
              newText:
                  "import 'dart:core';\n\n"
                  'class Greeter {\n'
                  "  String greet(String name) => 'Welcome, \$name!';\n"
                  '  int count = 2;\n'
                  '  bool active = true;\n'
                  '}\n',
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Diff · Created',
        builder: (context) => frame(
          context,
          HiveDiffView(
            framed: true,
            maxHeight: 240,
            path: 'lib/helper.dart',
            labels: _diffLabels,
            document: HiveDiffDocument.fromTexts(
              oldText: null,
              newText: 'bool isReady() => true;\nint version() => 1;\n',
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Diff · Deleted',
        builder: (context) => frame(
          context,
          HiveDiffView(
            framed: true,
            maxHeight: 240,
            path: 'lib/old.dart',
            labels: _diffLabels,
            document: HiveDiffDocument.fromTexts(
              oldText: 'void unused() {}\n',
              newText: '',
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Diff · Unified patch',
        builder: (context) => frame(
          context,
          HiveDiffView(
            framed: true,
            maxHeight: 360,
            path: 'lib/main.dart',
            labels: _diffLabels,
            document: HiveDiffDocument.fromUnifiedDiff('''
diff --git a/lib/main.dart b/lib/main.dart
index 1111111..2222222 100644
--- a/lib/main.dart
+++ b/lib/main.dart
@@ -10,3 +10,3 @@ void main() {
   final a = 1;
-  final b = 'old';
+  final b = 'new';
   print(a);
@@ -30,2 +30,3 @@ void helper() {
   final x = 0;
+  final y = 1;
   return;
'''),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Diff · Large (5,000+ lines)',
        builder: (context) => frame(
          context,
          HiveDiffView(
            framed: true,
            maxHeight: 360,
            path: 'lib/generated.dart',
            labels: _diffLabels,
            document: HiveDiffDocument.fromTexts(
              oldText: null,
              newText: <String>[
                for (var i = 1; i <= 6000; i++) 'final value$i = $i;',
              ].join('\n'),
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Diff · Side-by-side (Dart)',
        builder: (context) => Padding(
          padding: EdgeInsets.all(context.hiveSpacing.space3),
          child: SizedBox(
            width: 920,
            child: HiveDiffView(
              framed: true,
              maxHeight: 360,
              layout: HiveDiffLayout.sideBySide,
              path: 'lib/greeter.dart',
              labels: _diffLabels,
              document: HiveDiffDocument.fromTexts(
                oldText:
                    "import 'dart:core';\n\n"
                    'class Greeter {\n'
                    "  String greet(String name) => 'Hello, \$name';\n"
                    '  int count = 1;\n'
                    '}\n',
                newText:
                    "import 'dart:core';\n\n"
                    'class Greeter {\n'
                    "  String greet(String name) => 'Welcome, \$name!';\n"
                    '  int count = 2;\n'
                    '  bool active = true;\n'
                    '}\n',
              ),
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Diff · Empty',
        builder: (context) => frame(
          context,
          HiveDiffView(
            framed: true,
            labels: _diffLabels,
            document: const HiveDiffDocument(
              hunks: <HiveDiffHunk>[],
              addedCount: 0,
              removedCount: 0,
            ),
          ),
        ),
      ),
    ],
  );
}

/// `HiveFileViewer`: syntax-highlighted file with highlighted line and empty
/// state.
WidgetbookComponent fileViewerComponent() {
  Widget frame(BuildContext context, Widget child) => Padding(
    padding: EdgeInsets.all(context.hiveSpacing.space3),
    child: SizedBox(width: 720, height: 320, child: child),
  );

  return WidgetbookComponent(
    name: 'HiveFileViewer',
    useCases: <WidgetbookUseCase>[
      WidgetbookUseCase(
        name: 'File · Dart with highlighted line',
        builder: (context) => frame(
          context,
          const HiveFileViewer(
            framed: true,
            path: 'lib/greeter.dart',
            semanticLabel: 'File content',
            highlightedLine: 4,
            content:
                "import 'dart:core';\n\n"
                'class Greeter {\n'
                "  String greet(String name) => 'Welcome, \$name!';\n"
                '  int count = 2;\n'
                '}\n',
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'File · Empty',
        builder: (context) => frame(
          context,
          const HiveFileViewer(
            framed: true,
            path: 'README.md',
            semanticLabel: 'File content',
            emptyLabel: 'File is empty.',
            content: '',
          ),
        ),
      ),
    ],
  );
}
