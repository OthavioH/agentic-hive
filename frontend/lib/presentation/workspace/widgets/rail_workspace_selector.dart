import 'dart:async';

import 'package:agentic_hive_frontend/core/backend/backend_connection.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/workspace/controllers/workspace_registry_controller.dart';
import 'package:agentic_hive_frontend/presentation/workspace/widgets/workspace_registry_dialog.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/rendering.dart' show SemanticsService;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

bool _isOffline(WidgetRef ref) => ref.watch(
  backendConnectionProvider.select(
    (conn) => conn.isDisconnected || (conn.sessionOrNull?.isClosed ?? false),
  ),
);

({String label, HiveIconData icon}) _currentTriggerMeta(
  AppLocalizations l10n,
  AsyncValue<WorkspaceRegistryState> asyncState,
) {
  final workspace = asyncState.asData?.value.currentWorkspace;
  if (workspace == null) {
    return (label: l10n.workspaceGlobalLabel, icon: HiveIcons.global);
  }
  return (label: workspace.name, icon: HiveIcons.folder);
}

List<Widget> _workspaceRows(
  BuildContext hostContext,
  WidgetRef ref,
  WorkspaceRegistryState state, {
  VoidCallback? onDone,
}) {
  final l10n = AppLocalizations.of(hostContext)!;
  final view = View.of(hostContext);
  final notifier = ref.read(workspaceRegistryControllerProvider.notifier);

  void announce(String label) {
    unawaited(
      SemanticsService.sendAnnouncement(view, label, TextDirection.ltr),
    );
  }

  void openDialog() {
    onDone?.call();
    unawaited(WorkspaceRegistryDialog.show(hostContext));
  }

  return <Widget>[
    HiveMenuItem(
      key: const Key('rail_ws_global'),
      label: l10n.workspaceGlobalLabel,
      icon: HiveIcons.global,
      selected: state.currentWorkspace == null,
      onPressed: () {
        unawaited(notifier.selectGlobal());
        announce(l10n.workspaceGlobalLabel);
        onDone?.call();
      },
    ),
    for (final ws in state.workspaces)
      HiveMenuItem(
        key: Key('rail_ws_${ws.id}'),
        label: ws.name,
        icon: HiveIcons.folder,
        selected: ws.id == state.currentWorkspaceId,
        onPressed: () {
          unawaited(notifier.selectWorkspace(ws.id));
          announce(ws.name);
          onDone?.call();
        },
      ),
    const HiveMenuDivider(),
    HiveMenuItem(
      key: const Key('rail_ws_add'),
      label: l10n.railWorkspaceAdd,
      icon: HiveIcons.add,
      onPressed: openDialog,
    ),
    HiveMenuItem(
      key: const Key('rail_ws_manage'),
      label: l10n.railWorkspaceManage,
      icon: HiveIcons.settings,
      onPressed: openDialog,
    ),
  ];
}

Widget _buildErrorRow(BuildContext context, WidgetRef ref) {
  final l10n = AppLocalizations.of(context)!;
  final spacing = context.hiveSpacing;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      HiveBanner(
        tone: HiveFeedbackTone.danger,
        density: HiveBannerDensity.compact,
        shrinkWrap: true,
        title: l10n.railWorkspaceLoadError,
      ),
      SizedBox(height: spacing.space1),
      HiveButton(
        label: l10n.workspaceRetryAction,
        variant: HiveButtonVariant.ghost,
        size: HiveButtonSize.small,
        onPressed: () => unawaited(
          ref.read(workspaceRegistryControllerProvider.notifier).refresh(),
        ),
      ),
    ],
  );
}

/// Workspace scope selector rendered in the expanded [HiveSideRail].
class RailWorkspaceSelector extends ConsumerWidget {
  /// Creates a [RailWorkspaceSelector].
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spacing = context.hiveSpacing;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < spacing.space8 * 2) {
          return const SizedBox.shrink();
        }
        return _buildSelector(context, ref);
      },
    );
  }

  Widget _buildSelector(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final asyncState = ref.watch(workspaceRegistryControllerProvider);
    final offline = _isOffline(ref);
    final meta = _currentTriggerMeta(l10n, asyncState);

    if (offline) {
      return HiveTooltip(
        message: l10n.railWorkspaceOffline,
        child: HiveToolChip(
          key: const Key('rail_workspace_trigger'),
          label: meta.label,
          icon: meta.icon,
          semanticLabel: l10n.railWorkspaceSemantic,
        ),
      );
    }

    return switch (asyncState) {
      AsyncLoading<WorkspaceRegistryState>() => HiveToolChip(
        key: const Key('rail_workspace_trigger'),
        label: l10n.workspaceLoading,
        semanticLabel: l10n.railWorkspaceSemantic,
      ),
      AsyncError<WorkspaceRegistryState>() => _buildErrorRow(context, ref),
      AsyncData<WorkspaceRegistryState>(:final value) => HiveMenuPanel(
        children: _workspaceRows(context, ref, value),
        builder: (ctx, open, toggle, focus) => HiveToolChip(
          key: const Key('rail_workspace_trigger'),
          label: meta.label,
          icon: meta.icon,
          semanticLabel: l10n.railWorkspaceSemantic,
          open: open,
          focusNode: focus,
          onPressed: toggle,
          tooltip: meta.label,
        ),
      ),
    };
  }
}

/// Flyout panel rendered when the collapsed [HiveSideRail] workspace trigger
/// is opened.
class RailWorkspacePanel extends ConsumerWidget {
  /// Creates a [RailWorkspacePanel].
  const new({required this.onDone, super.key});

  /// Called after a workspace or action is chosen to close the flyout.
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final asyncState = ref.watch(workspaceRegistryControllerProvider);
    final offline = _isOffline(ref);
    final meta = _currentTriggerMeta(l10n, asyncState);

    final List<Widget> children;
    if (offline) {
      children = <Widget>[
        HiveTooltip(
          message: l10n.railWorkspaceOffline,
          child: HiveToolChip(
            key: const Key('rail_workspace_trigger'),
            label: meta.label,
            icon: meta.icon,
            semanticLabel: l10n.railWorkspaceSemantic,
          ),
        ),
      ];
    } else {
      children = switch (asyncState) {
        AsyncLoading<WorkspaceRegistryState>() => <Widget>[
          HiveToolChip(
            key: const Key('rail_workspace_trigger'),
            label: l10n.workspaceLoading,
            semanticLabel: l10n.railWorkspaceSemantic,
          ),
        ],
        AsyncError<WorkspaceRegistryState>() => <Widget>[
          _buildErrorRow(context, ref),
        ],
        AsyncData<WorkspaceRegistryState>(:final value) => _workspaceRows(
          context,
          ref,
          value,
          onDone: onDone,
        ),
      };
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final minWidth = (constraints.maxWidth - spacing.space1 * 2).clamp(
          0.0,
          double.infinity,
        );
        return ListView(
          padding: EdgeInsets.all(spacing.space1),
          children: <Widget>[
            for (final child in children)
              if (child is HiveMenuDivider || asyncState.hasError)
                child
              else
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minWidth: minWidth),
                    child: child,
                  ),
                ),
          ],
        );
      },
    );
  }
}
