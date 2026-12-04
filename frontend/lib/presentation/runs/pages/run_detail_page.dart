import 'dart:async';

import 'package:agentic_hive_frontend/core/preferences/run_detail_splitter_preference_controller.dart';
import 'package:agentic_hive_frontend/domain/runs/fan_out_progress.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/runs/controllers/fan_out_children_controller.dart';
import 'package:agentic_hive_frontend/presentation/runs/controllers/run_detail_controller.dart';
import 'package:agentic_hive_frontend/presentation/runs/utils/run_l10n.dart';
import 'package:agentic_hive_frontend/presentation/runs/widgets/fan_out_children_panel.dart';
import 'package:agentic_hive_frontend/presentation/runs/widgets/run_chat_outputs_panel.dart';
import 'package:agentic_hive_frontend/presentation/runs/widgets/run_graph_view.dart';
import 'package:agentic_hive_frontend/presentation/runs/widgets/run_inspector_tabs.dart';
import 'package:agentic_hive_frontend/presentation/runs/widgets/run_output_panel.dart';
import 'package:agentic_hive_frontend/presentation/workspace/controllers/side_rail_tree_controller.dart';
import 'package:agentic_hive_frontend/presentation/workspace/widgets/snapshots_panel.dart';
import 'package:agentic_hive_frontend/routes/app_routes.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Detail page for a single run (`/runs/:id`) showing summary metadata,
/// chronological event log, and checkpoint inspector.
class RunDetailPage extends ConsumerWidget {
  /// Creates a [RunDetailPage] for [runId].
  const new({required this.runId, super.key});

  /// ID of the run to inspect.
  final String runId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final colors = context.hiveColors;
    final stateAsync = ref.watch(runDetailControllerProvider(runId));

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface1,
        borderRadius: context.hiveRadii.panel,
        border: Border.all(
          color: colors.borderSubtle,
          width: context.hiveElevation.hairline,
        ),
      ),
      child: Padding(
        padding: EdgeInsets.all(spacing.space4),
        child: stateAsync.when(
          loading: () => Center(
            child: HiveSpinner(size: spacing.space4, color: colors.accent),
          ),
          error: (error, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _HeaderRow(
                title: l10n.navRuns,
                onBack: () => const RunsRoute().go(context),
              ),
              Expanded(
                child: HiveEmptyState(
                  icon: HiveIcons.alert,
                  title: l10n.runDetailLoadErrorTitle,
                  message: RunL10n.localizeError(l10n, error),
                  action: HiveButton(
                    label: l10n.runsRetryAction,
                    icon: HiveIcons.refresh,
                    onPressed: () => unawaited(
                      ref
                          .read(runDetailControllerProvider(runId).notifier)
                          .refresh(),
                    ),
                  ),
                ),
              ),
            ],
          ),
          data: (detailState) => _RunDetailBody(
            runId: runId,
            detailState: detailState,
            onBack: () => const RunsRoute().go(context),
          ),
        ),
      ),
    );
  }
}

class _HeaderRow extends StatelessWidget {
  const new({
    required this.title,
    required this.onBack,
    this.subtitle,
    this.actions = const <Widget>[],
  });

  final String title;
  final String? subtitle;
  final VoidCallback onBack;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        HiveIconButton(
          key: const Key('run_detail_back_button'),
          icon: HiveIcons.collapseRail,
          semanticLabel: l10n.runDetailBackTooltip,
          onPressed: onBack,
        ),
        SizedBox(width: spacing.space2),
        Expanded(
          child: HivePageHeader(
            title: title,
            subtitle: subtitle,
            actions: actions,
          ),
        ),
      ],
    );
  }
}

class _RunDetailBody extends ConsumerStatefulWidget {
  const new({
    required this.runId,
    required this.detailState,
    required this.onBack,
  });

  final String runId;
  final RunDetailState detailState;
  final VoidCallback onBack;

  @override
  ConsumerState<_RunDetailBody> createState() => _RunDetailBodyState();
}

class _RunDetailBodyState extends ConsumerState<_RunDetailBody> {
  RunInspectorTab _tab = RunInspectorTab.transcript;
  bool _isMaximized = false;
  bool _userDraggedSideBySide = false;
  bool _userDraggedStacked = false;
  int _sideBySideSplitterVersion = 0;
  int _stackedSplitterVersion = 0;
  double? _lastSideBySideFraction;
  double? _lastStackedFraction;
  final GlobalKey _inspectorKey = GlobalKey();

  String get runId => widget.runId;
  RunDetailState get detailState => widget.detailState;
  VoidCallback get onBack => widget.onBack;

  void _toggleMaximize(AppLocalizations l10n) {
    final next = !_isMaximized;
    setState(() => _isMaximized = next);
    unawaited(
      SemanticsService.sendAnnouncement(
        View.of(context),
        next ? l10n.runDetailMaximizeInspector : l10n.runDetailRestoreInspector,
        Directionality.of(context),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final colors = context.hiveColors;
    final typography = context.hiveTypography;
    final controller = ref.read(runDetailControllerProvider(runId).notifier);
    final splitterPref = ref.watch(
      runDetailSplitterPreferenceControllerProvider,
    );
    final splitterController = ref.read(
      runDetailSplitterPreferenceControllerProvider.notifier,
    );
    if (!_userDraggedSideBySide &&
        _lastSideBySideFraction != null &&
        _lastSideBySideFraction != splitterPref.sideBySide) {
      _sideBySideSplitterVersion++;
    }
    _lastSideBySideFraction = splitterPref.sideBySide;
    if (!_userDraggedStacked &&
        _lastStackedFraction != null &&
        _lastStackedFraction != splitterPref.stacked) {
      _stackedSplitterVersion++;
    }
    _lastStackedFraction = splitterPref.stacked;

    final run = detailState.run;
    final statusLabel = RunL10n.localizeStatus(l10n, run.status);
    final isCancelling = run.status == RunStatus.cancelling;
    final showCancel =
        run.status == RunStatus.preparing ||
        run.status == RunStatus.running ||
        run.status == RunStatus.paused ||
        isCancelling;
    final showPreparingBody =
        run.status == RunStatus.preparing ||
        (isCancelling && detailState.isPreparationUnfinished);
    final preparationFailureMessage = detailState.preparationFailureMessage;
    final showRetryCancel = run.status == RunStatus.cancellationUncertain;
    final showResume = run.status == RunStatus.interrupted;

    final fanOutNodes = run.workflowDefinition.nodes
        .where((n) => n.type == NodeTypeId.fanOut)
        .toList(growable: false);
    final fanOutNodeIds = <String>{for (final n in fanOutNodes) n.id};
    final childrenAsync = fanOutNodes.isEmpty
        ? null
        : ref.watch(fanOutChildrenControllerProvider(runId));
    final children = childrenAsync?.asData?.value;
    final latestOutputs = detailState.checkpoints.isEmpty
        ? const <String, JsonMap>{}
        : detailState.checkpoints.last.nodeOutputs;
    final progressByNode = children == null
        ? const <String, FanOutProgress>{}
        : <String, FanOutProgress>{
            for (final n in fanOutNodes)
              n.id: FanOutProgress.of(
                nodeId: n.id,
                children: children,
                nodeOutputEntry: latestOutputs[n.id],
              ),
          };

    final graphView = RunGraphView(
      workflow: run.workflowDefinition,
      nodeStatuses: detailState.nodeStatuses,
      selectedNodeId: detailState.inspectedNodeId,
      fanOutProgress: progressByNode,
      ranOn: detailState.ranOnByNodeId,
      onSelectNode: (nodeId) => unawaited(controller.selectNode(nodeId)),
    );
    final inspector = _InspectorColumn(
      key: _inspectorKey,
      runId: runId,
      detailState: detailState,
      tab: _tab,
      onTabChanged: (tab) => setState(() => _tab = tab),
      isMaximized: _isMaximized,
      onToggleMaximize: () => _toggleMaximize(l10n),
      fanOutNodeIds: fanOutNodeIds,
      fanOutProgress: progressByNode,
      fanOutChildren: childrenAsync,
      onOpenRun: (id) => RunDetailRoute(id: id).go(context),
      onRetryFanOut: () => unawaited(
        ref.read(fanOutChildrenControllerProvider(runId).notifier).refresh(),
      ),
    );

    final headerRow = _HeaderRow(
      title: run.workflowName,
      subtitle: run.workspaceRoot,
      onBack: onBack,
      actions: <Widget>[
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            HiveStatusDot(
              status: RunL10n.nodeStatusFor(run.status),
              semanticLabel: statusLabel,
              size: spacing.space2,
            ),
            SizedBox(width: spacing.space1),
            HiveBadge(
              label: statusLabel,
              tone: RunL10n.badgeToneFor(run.status),
            ),
          ],
        ),
        if (showCancel)
          HiveButton(
            key: const Key('run_detail_cancel_button'),
            label: isCancelling
                ? l10n.runDetailCancellingAction
                : l10n.runDetailCancelAction,
            icon: HiveIcons.stop,
            variant: HiveButtonVariant.danger,
            loading: isCancelling || detailState.isActionInFlight,
            onPressed: (isCancelling || detailState.isActionInFlight)
                ? null
                : () => unawaited(controller.cancelRun()),
          ),
        if (showRetryCancel)
          HiveButton(
            key: const Key('run_detail_retry_cancel_button'),
            label: l10n.runDetailRetryCancelAction,
            icon: HiveIcons.stop,
            variant: HiveButtonVariant.danger,
            loading: detailState.isActionInFlight,
            onPressed: detailState.isActionInFlight
                ? null
                : () => unawaited(controller.cancelRun()),
          ),
        if (showResume)
          HiveButton(
            key: const Key('run_detail_resume_button'),
            label: detailState.isActionInFlight
                ? l10n.runDetailResumingAction
                : l10n.runDetailResumeAction,
            icon: HiveIcons.play,
            loading: detailState.isActionInFlight,
            onPressed: detailState.isActionInFlight
                ? null
                : () => unawaited(controller.resumeRun()),
          ),
        HiveButton(
          key: const Key('run_detail_refresh_button'),
          label: l10n.runsRefreshAction,
          icon: HiveIcons.refresh,
          variant: HiveButtonVariant.secondary,
          loading: detailState.isRefreshing,
          onPressed: () => unawaited(controller.refresh()),
        ),
      ],
    );

    final hasInputOrAttachments =
        (run.input != null && run.input!.trim().isNotEmpty) ||
        (run.attachments?.isNotEmpty ?? false);

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_isMaximized) _toggleMaximize(l10n);
        },
      },
      child: Focus(
        autofocus: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            headerRow,
            if (_isMaximized) ...<Widget>[
              SizedBox(height: spacing.space3),
              Expanded(child: inspector),
            ] else ...<Widget>[
              if (detailState.actionFailure != null) ...<Widget>[
                HiveBanner(
                  key: const Key('run_detail_action_failure_banner'),
                  tone: HiveFeedbackTone.danger,
                  title: RunL10n.localizeFailure(
                    l10n,
                    detailState.actionFailure!,
                  ),
                  onDismiss: controller.dismissActionFailure,
                  dismissSemanticLabel: l10n.snapshotsDismissTooltip,
                  liveRegion: true,
                ),
                SizedBox(height: spacing.space2),
              ],
              HiveCollapsibleSection(
                key: const Key('run_detail_metadata_section'),
                title: l10n.runDetailMetadataCardTitle,
                child: Wrap(
                  spacing: spacing.space4,
                  runSpacing: spacing.space2,
                  children: <Widget>[
                    _MetadataItem(
                      label: l10n.runDetailWorkspaceLabel,
                      value: run.workspaceRoot,
                      mono: true,
                    ),
                    _MetadataItem(
                      label: l10n.runDetailIsolationLabel,
                      value: switch (run.isolationMode) {
                        WorkspaceIsolationMode.direct =>
                          l10n.runDetailIsolationDirect,
                        WorkspaceIsolationMode.worktree =>
                          l10n.runDetailIsolationWorktree,
                      },
                    ),
                    if (run.worktreePath != null)
                      _MetadataItem(
                        key: const Key('run_detail_worktree_path'),
                        label: l10n.runDetailWorktreePathLabel,
                        value: run.worktreePath!,
                        mono: true,
                      ),
                    if (run.worktreeBranch != null)
                      _MetadataItem(
                        key: const Key('run_detail_worktree_branch'),
                        label: l10n.runDetailWorktreeBranchLabel,
                        value: run.worktreeBranch!,
                        mono: true,
                      ),
                    _MetadataItem(
                      label: l10n.runDetailStartedLabel,
                      value: RunL10n.formatTimestamp(run.startedAt),
                      mono: true,
                    ),
                    if (run.finishedAt != null)
                      _MetadataItem(
                        label: l10n.runDetailFinishedLabel,
                        value: RunL10n.formatTimestamp(run.finishedAt!),
                        mono: true,
                      ),
                    _MetadataItem(
                      label: l10n.runDetailDurationLabel,
                      value: RunL10n.formatDuration(
                        l10n,
                        run.status,
                        run.startedAt,
                        run.finishedAt,
                      ),
                      mono: true,
                    ),
                  ],
                ),
              ),
              if (hasInputOrAttachments) ...<Widget>[
                SizedBox(height: spacing.space2),
                HiveCollapsibleSection(
                  key: const Key('run_detail_input_section'),
                  title: l10n.runDetailInputLabel,
                  child: _RunInputCard(
                    input: (run.input != null && run.input!.trim().isNotEmpty)
                        ? run.input!.trim()
                        : null,
                    copyText:
                        (run.input != null && run.input!.trim().isNotEmpty)
                        ? run.input!
                        : null,
                    attachments: run.attachments ?? const <RunAttachment>[],
                    removed: const <RunStatus>{
                      RunStatus.succeeded,
                      RunStatus.failed,
                      RunStatus.cancelled,
                    }.contains(run.status),
                  ),
                ),
              ],
              if (preparationFailureMessage != null) ...<Widget>[
                SizedBox(height: spacing.space2),
                HiveBanner(
                  key: const Key('run_detail_preparation_failed_banner'),
                  tone: HiveFeedbackTone.danger,
                  title: l10n.runDetailPreparationFailedTitle,
                  liveRegion: true,
                  detail: HiveCodeBlock(
                    code: preparationFailureMessage,
                    maxHeight: spacing.space8 * 4,
                  ),
                ),
              ] else if (run.errorMessage != null &&
                  run.errorMessage!.isNotEmpty) ...<Widget>[
                SizedBox(height: spacing.space2),
                HiveCard(
                  key: const Key('run_detail_error_card'),
                  surface: HiveCardSurface.surface2,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      HiveIcon(
                        HiveIcons.alert,
                        size: spacing.space3,
                        color: colors.danger,
                      ),
                      SizedBox(width: spacing.space2),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              l10n.runDetailErrorLabel,
                              style: typography.label.copyWith(
                                color: colors.danger,
                              ),
                            ),
                            SizedBox(height: spacing.spaceHalf),
                            SelectableText(
                              run.errorMessage!,
                              style: typography.mono.copyWith(
                                color: colors.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              SizedBox(height: spacing.space3),
              Expanded(
                child: showPreparingBody
                    ? _PreparingBody(run: run)
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          if (constraints.maxWidth >= 840) {
                            return HiveSplitter(
                              key: ValueKey<String>(
                                'run_detail_splitter_horizontal_'
                                '$_sideBySideSplitterVersion',
                              ),
                              initialPosition: splitterPref.sideBySide,
                              semanticLabel: l10n.runDetailResizeWorkArea,
                              onChanged: (value) {
                                _userDraggedSideBySide = true;
                                unawaited(
                                  splitterController.setSideBySide(value),
                                );
                              },
                              first: graphView,
                              second: inspector,
                            );
                          }
                          return HiveSplitter(
                            key: ValueKey<String>(
                              'run_detail_splitter_vertical_'
                              '$_stackedSplitterVersion',
                            ),
                            axis: Axis.vertical,
                            initialPosition: splitterPref.stacked,
                            minFirst: spacing.space8 * 2,
                            minSecond: spacing.space8 * 2,
                            semanticLabel: l10n.runDetailResizeWorkArea,
                            onChanged: (value) {
                              _userDraggedStacked = true;
                              unawaited(splitterController.setStacked(value));
                            },
                            first: graphView,
                            second: inspector,
                          );
                        },
                      ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PreparingBody extends ConsumerWidget {
  const new({required this.run});

  final Run run;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final colors = context.hiveColors;
    final typography = context.hiveTypography;
    final motion = context.hiveMotion;
    final now =
        ref.watch(sideRailTreeNowProvider).value ??
        ref.read(sideRailTreeClockProvider)();
    final elapsed = now.difference(run.startedAt.toUtc());
    final worktreePath = run.worktreePath;

    return Center(
      child: SingleChildScrollView(
        child: HiveEmptyState(
          key: const Key('run_detail_preparing_body'),
          icon: HiveIcons.branch,
          title: l10n.runDetailPreparingTitle,
          message: l10n.runDetailPreparingElapsed(
            RunL10n.formatElapsedClock(elapsed),
          ),
          action: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              HiveSpinner(size: spacing.space4, color: colors.info),
              if (worktreePath != null) ...<Widget>[
                SizedBox(height: spacing.space2),
                Tooltip(
                  message: worktreePath,
                  excludeFromSemantics: true,
                  waitDuration: motion.resolve(context, motion.long),
                  exitDuration: motion.resolve(context, motion.short),
                  padding: EdgeInsets.symmetric(
                    horizontal: spacing.space1,
                    vertical: spacing.spaceHalf,
                  ),
                  decoration: ShapeDecoration(
                    color: colors.surface3,
                    shape: StadiumBorder(
                      side: BorderSide(
                        color: colors.borderSubtle,
                        width: context.hiveElevation.hairline,
                      ),
                    ),
                  ),
                  textStyle: typography.bodySmall.copyWith(
                    color: colors.onSurface,
                  ),
                  child: Text(
                    l10n.runDetailPreparingCreating(worktreePath),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: typography.mono.copyWith(
                      color: colors.onSurfaceMuted,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MetadataItem extends StatelessWidget {
  const new({
    required this.label,
    required this.value,
    this.mono = false,
    super.key,
  });

  final String label;
  final String value;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final typography = context.hiveTypography;
    final spacing = context.hiveSpacing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          label,
          style: typography.label.copyWith(color: colors.onSurfaceMuted),
        ),
        SizedBox(height: spacing.spaceHalf),
        Text(
          value,
          style: (mono ? typography.mono : typography.body).copyWith(
            color: colors.onSurface,
          ),
        ),
      ],
    );
  }
}

class _EventTimelineColumn extends ConsumerWidget {
  const new({
    required this.runId,
    required this.events,
    required this.expandedEventIds,
  });

  final String runId;
  final List<RunEvent> events;
  final Set<String> expandedEventIds;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final colors = context.hiveColors;
    final typography = context.hiveTypography;

    return HiveCard(
      surface: HiveCardSurface.surface2,
      child: events.isEmpty
          ? HiveEmptyState(
              icon: HiveIcons.terminal,
              title: l10n.runDetailEventsTitle,
              message: l10n.runDetailEventsEmpty,
            )
          : ListView.separated(
              itemCount: events.length,
              separatorBuilder: (_, _) => SizedBox(height: spacing.space2),
              itemBuilder: (context, index) {
                final event = events[index];
                final isExpanded = expandedEventIds.contains(event.id);
                final hasPayload = event.payload.isNotEmpty;
                return HiveCard(
                  key: Key('run_event_${event.id}'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Text(
                            '#${event.sequence}',
                            style: typography.mono.copyWith(
                              color: colors.onSurfaceMuted,
                            ),
                          ),
                          SizedBox(width: spacing.space2),
                          HiveBadge(
                            label: event.type.wireName,
                            tone: RunL10n.eventToneFor(event.type),
                          ),
                          SizedBox(width: spacing.space2),
                          Expanded(
                            child: Text(
                              RunL10n.formatTimestamp(event.createdAt),
                              style: typography.mono.copyWith(
                                color: colors.onSurfaceMuted,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (hasPayload)
                            HiveIconButton(
                              key: Key('run_event_toggle_${event.id}'),
                              icon: HiveIcons.chevronDown,
                              size: HiveButtonSize.small,
                              semanticLabel: isExpanded
                                  ? l10n.runDetailCollapsePayloadTooltip
                                  : l10n.runDetailExpandPayloadTooltip,
                              onPressed: () => ref
                                  .read(
                                    runDetailControllerProvider(runId).notifier,
                                  )
                                  .toggleEventExpanded(event.id),
                            ),
                        ],
                      ),
                      if (event.nodeId != null ||
                          event.edgeId != null) ...<Widget>[
                        SizedBox(height: spacing.space1),
                        Wrap(
                          spacing: spacing.space2,
                          runSpacing: spacing.spaceHalf,
                          children: <Widget>[
                            if (event.nodeId != null)
                              Text(
                                l10n.runDetailNodeLabel(event.nodeId!),
                                style: typography.mono.copyWith(
                                  color: colors.onSurfaceMuted,
                                ),
                              ),
                            if (event.edgeId != null)
                              Text(
                                l10n.runDetailEdgeLabel(event.edgeId!),
                                style: typography.mono.copyWith(
                                  color: colors.onSurfaceMuted,
                                ),
                              ),
                          ],
                        ),
                      ],
                      if (event.type == RunEventType.nodeFallback)
                        ..._buildFallbackSummary(
                          context,
                          l10n,
                          spacing,
                          typography,
                          colors,
                          event,
                        ),
                      if (event.type == RunEventType.worktreeRemoved ||
                          event.type == RunEventType.worktreeRemovalSkipped)
                        ..._buildWorktreeSummary(
                          l10n,
                          spacing,
                          typography,
                          colors,
                          event,
                        ),
                      if (isExpanded) ...<Widget>[
                        SizedBox(height: spacing.space2),
                        HiveCodeBlock(
                          key: Key('run_event_payload_${event.id}'),
                          title: l10n.runDetailEventPayloadTitle,
                          code: RunL10n.prettyJsonMap(event.payload),
                          copyLabel: l10n.runDetailCopyLabel,
                          emptyLabel: l10n.runDetailEventPayloadEmpty,
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
    );
  }

  List<Widget> _buildWorktreeSummary(
    AppLocalizations l10n,
    HiveSpacing spacing,
    HiveTypography typography,
    HiveColors colors,
    RunEvent event,
  ) {
    final summary = RunL10n.worktreeEventSummary(l10n, event);
    return <Widget>[
      SizedBox(height: spacing.space1),
      Text(
        summary,
        key: Key('run_event_worktree_summary_${event.id}'),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: typography.bodySmall.copyWith(color: colors.onSurface),
      ),
    ];
  }

  List<Widget> _buildFallbackSummary(
    BuildContext context,
    AppLocalizations l10n,
    HiveSpacing spacing,
    HiveTypography typography,
    HiveColors colors,
    RunEvent event,
  ) {
    final from = RunDetailState.parseFallbackEndpoint(event.payload['from']);
    final to = RunDetailState.parseFallbackEndpoint(event.payload['to']);
    if (from == null || to == null) return const <Widget>[];
    final rawReason = event.payload['reason'];
    final reason = rawReason is String ? rawReason : '';
    final summary = l10n.runDetailFallbackSummary(
      RunL10n.fallbackEntryLabel(context, l10n, from),
      RunL10n.fallbackEntryLabel(context, l10n, to),
      reason,
    );
    final motion = context.hiveMotion;
    final elevation = context.hiveElevation;
    return <Widget>[
      SizedBox(height: spacing.space1),
      Tooltip(
        message: summary,
        excludeFromSemantics: true,
        waitDuration: motion.resolve(context, motion.long),
        exitDuration: motion.resolve(context, motion.short),
        padding: EdgeInsets.all(spacing.space2),
        decoration: ShapeDecoration(
          color: colors.surface3,
          shape: RoundedRectangleBorder(
            borderRadius: context.hiveRadii.card,
            side: BorderSide(
              color: colors.borderSubtle,
              width: elevation.hairline,
            ),
          ),
        ),
        textStyle: typography.bodySmall.copyWith(color: colors.onSurface),
        child: Text(
          summary,
          key: Key('run_event_fallback_summary_${event.id}'),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: typography.bodySmall.copyWith(color: colors.onSurface),
        ),
      ),
    ];
  }
}

String? _lastNodeFailedMessage(List<RunEvent> events, String nodeId) {
  for (var i = events.length - 1; i >= 0; i--) {
    final event = events[i];
    if (event.type == RunEventType.nodeFailed && event.nodeId == nodeId) {
      final message = event.payload['message'];
      if (message is String && message.isNotEmpty) return message;
      return null;
    }
  }
  return null;
}

class _InspectorColumn extends StatelessWidget {
  const new({
    required this.runId,
    required this.detailState,
    required this.tab,
    required this.onTabChanged,
    required this.isMaximized,
    required this.onToggleMaximize,
    required this.fanOutNodeIds,
    required this.fanOutProgress,
    required this.fanOutChildren,
    required this.onOpenRun,
    required this.onRetryFanOut,
    super.key,
  });

  final String runId;
  final RunDetailState detailState;
  final RunInspectorTab tab;
  final ValueChanged<RunInspectorTab> onTabChanged;
  final bool isMaximized;
  final VoidCallback onToggleMaximize;
  final Set<String> fanOutNodeIds;
  final Map<String, FanOutProgress> fanOutProgress;
  final AsyncValue<List<Run>>? fanOutChildren;
  final ValueChanged<String> onOpenRun;
  final VoidCallback onRetryFanOut;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final run = detailState.run;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: RunInspectorTabs(selected: tab, onChanged: onTabChanged),
              ),
            ),
            if (isMaximized && tab != RunInspectorTab.transcript) ...<Widget>[
              SizedBox(width: spacing.space2),
              HiveIconButton(
                key: const Key('run_inspector_restore_button'),
                icon: HiveIcons.restore,
                size: HiveButtonSize.small,
                semanticLabel: l10n.runDetailRestoreInspector,
                onPressed: onToggleMaximize,
              ),
            ],
          ],
        ),
        SizedBox(height: spacing.space2),
        Expanded(
          child: switch (tab) {
            RunInspectorTab.transcript => _buildTranscriptTab(),
            RunInspectorTab.summaries => RunChatOutputsPanel(
              detailState: detailState,
            ),
            RunInspectorTab.events => _EventTimelineColumn(
              runId: runId,
              events: detailState.events,
              expandedEventIds: detailState.expandedEventIds,
            ),
            RunInspectorTab.checkpoints => _CheckpointInspectorColumn(
              runId: runId,
              checkpoints: detailState.checkpoints,
              selectedCheckpoint: detailState.selectedCheckpoint,
            ),
            RunInspectorTab.snapshots => SnapshotsPanel(
              runId: runId,
              workspaceRoot: run.workspaceRoot,
              runStatus: run.status,
              showTitle: false,
              nodeLabels: <String, String>{
                for (final node in run.workflowDefinition.nodes)
                  node.id: node.label,
              },
            ),
          },
        ),
      ],
    );
  }

  Widget _buildTranscriptTab() {
    final inspectedId = detailState.inspectedNodeId;
    if (inspectedId != null && fanOutNodeIds.contains(inspectedId)) {
      final childrenAsync = fanOutChildren;
      final progress = fanOutProgress[inspectedId];
      final isLoading =
          childrenAsync != null && childrenAsync.isLoading && progress == null;
      final loadFailed =
          childrenAsync != null && childrenAsync.hasError && progress == null;
      return FanOutChildrenPanel(
        nodeStatus:
            detailState.nodeStatuses[inspectedId] ?? HiveNodeStatus.idle,
        progress: progress,
        isLoading: isLoading,
        loadFailed: loadFailed,
        failureMessage: _lastNodeFailedMessage(detailState.events, inspectedId),
        onOpenRun: onOpenRun,
        onRetry: onRetryFanOut,
      );
    }
    return RunOutputPanel(
      runId: runId,
      detailState: detailState,
      isMaximized: isMaximized,
      onToggleMaximize: onToggleMaximize,
    );
  }
}

class _CheckpointInspectorColumn extends ConsumerWidget {
  const new({
    required this.runId,
    required this.checkpoints,
    required this.selectedCheckpoint,
  });

  final String runId;
  final List<Checkpoint> checkpoints;
  final Checkpoint? selectedCheckpoint;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;

    return HiveCard(
      surface: HiveCardSurface.surface2,
      child: checkpoints.isEmpty || selectedCheckpoint == null
          ? HiveEmptyState(
              icon: HiveIcons.branch,
              title: l10n.runDetailCheckpointsTitle,
              message: l10n.runDetailCheckpointsEmpty,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Wrap(
                  spacing: spacing.space1,
                  runSpacing: spacing.space1,
                  children: <Widget>[
                    for (final checkpoint in checkpoints)
                      HiveFilterChip(
                        key: Key('checkpoint_chip_${checkpoint.id}'),
                        label: l10n.runDetailCheckpointSequence(
                          checkpoint.sequence,
                        ),
                        selected: selectedCheckpoint!.id == checkpoint.id,
                        onSelected: (_) => ref
                            .read(runDetailControllerProvider(runId).notifier)
                            .selectCheckpoint(checkpoint.id),
                      ),
                  ],
                ),
                SizedBox(height: spacing.space3),
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        _MetadataItem(
                          label: l10n.runDetailCompletedNodeLabel,
                          value:
                              selectedCheckpoint!.completedNodeId ??
                              l10n.runDetailNone,
                          mono: true,
                        ),
                        SizedBox(height: spacing.space2),
                        _MetadataItem(
                          label: l10n.runDetailPendingNodesLabel,
                          value: selectedCheckpoint!.pendingNodeIds.isEmpty
                              ? l10n.runDetailNone
                              : selectedCheckpoint!.pendingNodeIds.join(', '),
                          mono: true,
                        ),
                        SizedBox(height: spacing.space2),
                        _MetadataItem(
                          label: l10n.runDetailAttemptsLabel,
                          value: selectedCheckpoint!.attemptsByEdge.isEmpty
                              ? l10n.runDetailNone
                              : selectedCheckpoint!.attemptsByEdge.entries
                                    .map((e) => '${e.key}: ${e.value}')
                                    .join(', '),
                          mono: true,
                        ),
                        SizedBox(height: spacing.space2),
                        _MetadataItem(
                          label: l10n.runDetailCircuitBreakerLabel,
                          value: '${selectedCheckpoint!.circuitBreakerCount}',
                          mono: true,
                        ),
                        SizedBox(height: spacing.space3),
                        HiveCodeBlock(
                          key: const Key('checkpoint_node_outputs_block'),
                          title: l10n.runDetailNodeOutputsLabel,
                          code: RunL10n.prettyJsonMap(
                            selectedCheckpoint!.nodeOutputs,
                          ),
                          copyLabel: l10n.runDetailCopyLabel,
                          emptyLabel: l10n.runDetailNoOutputs,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class _RunInputCard extends StatefulWidget {
  const new({
    this.input,
    this.copyText,
    this.attachments = const <RunAttachment>[],
    this.removed = false,
  });

  final String? input;
  final String? copyText;
  final List<RunAttachment> attachments;
  final bool removed;

  @override
  State<_RunInputCard> createState() => _RunInputCardState();
}

class _RunInputCardState extends State<_RunInputCard> {
  static const int _collapseCharThreshold = 240;
  static const int _collapseLineThreshold = 4;

  bool _expanded = false;

  bool get _isLong {
    final text = widget.input;
    if (text == null) return false;
    return text.length > _collapseCharThreshold ||
        '\n'.allMatches(text).length >= _collapseLineThreshold;
  }

  Future<void> _copyInput(BuildContext context) async {
    final l10n = AppLocalizations.of(context)!;
    final textToCopy = widget.copyText ?? widget.input;
    if (textToCopy == null) return;
    await Clipboard.setData(ClipboardData(text: textToCopy));
    if (!context.mounted) return;
    HiveToast.show(context, message: l10n.runDetailInputCopied);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final colors = context.hiveColors;
    final typography = context.hiveTypography;
    final showExpanded = _expanded || !_isLong;

    return HiveCard(
      key: const Key('run_detail_input_card'),
      surface: HiveCardSurface.surface2,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                l10n.runDetailInputLabel,
                style: typography.label.copyWith(color: colors.onSurfaceMuted),
              ),
              const Spacer(),
              if (_isLong)
                HiveButton(
                  key: const Key('run_detail_input_toggle'),
                  label: _expanded
                      ? l10n.runDetailInputShowLess
                      : l10n.runDetailInputShowMore,
                  icon: HiveIcons.chevronDown,
                  variant: HiveButtonVariant.ghost,
                  onPressed: () => setState(() => _expanded = !_expanded),
                ),
              if (_isLong && widget.input != null)
                SizedBox(width: spacing.space1),
              if (widget.input != null)
                HiveIconButton(
                  key: const Key('run_detail_input_copy'),
                  icon: HiveIcons.copy,
                  semanticLabel: l10n.runDetailCopyInput,
                  onPressed: () => unawaited(_copyInput(context)),
                ),
            ],
          ),
          if (widget.input != null) ...<Widget>[
            SizedBox(height: spacing.space1),
            if (showExpanded)
              SelectableText(
                widget.input!,
                style: typography.mono.copyWith(color: colors.onSurface),
              )
            else
              Text(
                widget.input!,
                maxLines: _collapseLineThreshold,
                overflow: TextOverflow.ellipsis,
                style: typography.mono.copyWith(color: colors.onSurface),
              ),
          ],
          if (widget.attachments.isNotEmpty) ...<Widget>[
            SizedBox(
              height: widget.input != null ? spacing.space2 : spacing.space1,
            ),
            Wrap(
              spacing: spacing.space2,
              runSpacing: spacing.space1,
              children: <Widget>[
                for (var i = 0; i < widget.attachments.length; i++)
                  _buildAttachmentChip(l10n, i, widget.attachments[i]),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAttachmentChip(
    AppLocalizations l10n,
    int index,
    RunAttachment attachment,
  ) {
    final sizeLabel = RunL10n.formatAttachmentSize(l10n, attachment.sizeBytes);
    final label = widget.removed
        ? l10n.runDetailAttachmentRemovedLabel(attachment.fileName, sizeLabel)
        : l10n.startRunAttachmentChipLabel(attachment.fileName, sizeLabel);
    final semanticLabel = widget.removed
        ? l10n.runDetailAttachmentRemovedSemantics(
            attachment.fileName,
            attachment.mimeType,
            sizeLabel,
          )
        : l10n.runDetailAttachmentSemantics(
            attachment.fileName,
            attachment.mimeType,
            sizeLabel,
          );
    return HiveChip.readOnly(
      key: Key('run_detail_attachment_$index'),
      label: label,
      removed: widget.removed,
      semanticLabel: semanticLabel,
    );
  }
}
