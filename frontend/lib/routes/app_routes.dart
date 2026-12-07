import 'dart:async';

import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/agents/pages/agents_page.dart';
import 'package:agentic_hive_frontend/presentation/chats/pages/chat_page.dart';
import 'package:agentic_hive_frontend/presentation/connecting/pages/connecting_page.dart';
import 'package:agentic_hive_frontend/presentation/harnesses/pages/harnesses_page.dart';
import 'package:agentic_hive_frontend/presentation/overview/pages/overview_page.dart';
import 'package:agentic_hive_frontend/presentation/pauses/pages/pauses_page.dart';
import 'package:agentic_hive_frontend/presentation/runs/pages/run_detail_page.dart';
import 'package:agentic_hive_frontend/presentation/runs/pages/runs_page.dart';
import 'package:agentic_hive_frontend/presentation/settings/pages/settings_page.dart';
import 'package:agentic_hive_frontend/presentation/shell/widgets/app_shell.dart';
import 'package:agentic_hive_frontend/presentation/workflows/controllers/workflow_editor_controller.dart';
import 'package:agentic_hive_frontend/presentation/workflows/pages/workflow_editor_page.dart';
import 'package:agentic_hive_frontend/presentation/workflows/pages/workflows_page.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

part 'app_routes.g.dart';

/// Shell route wrapping the desktop navigation rail and primary product areas.
@TypedShellRoute<AppShellRoute>(
  routes: <TypedRoute<RouteData>>[
    TypedGoRoute<OverviewRoute>(path: OverviewRoute.path),
    TypedGoRoute<NewChatRoute>(path: NewChatRoute.path),
    TypedGoRoute<ChatRoute>(path: ChatRoute.path),
    TypedGoRoute<WorkflowsRoute>(
      path: WorkflowsRoute.path,
      routes: <TypedRoute<RouteData>>[
        TypedGoRoute<WorkflowEditorRoute>(path: WorkflowEditorRoute.subPath),
      ],
    ),
    TypedGoRoute<RunsRoute>(
      path: RunsRoute.path,
      routes: <TypedRoute<RouteData>>[
        TypedGoRoute<RunDetailRoute>(path: RunDetailRoute.subPath),
      ],
    ),
    TypedGoRoute<PausesRoute>(path: PausesRoute.path),
    TypedGoRoute<AgentsRoute>(path: AgentsRoute.path),
    TypedGoRoute<HarnessesRoute>(path: HarnessesRoute.path),
    TypedGoRoute<SettingsRoute>(path: SettingsRoute.path),
  ],
)
class AppShellRoute extends ShellRouteData {
  /// Creates an [AppShellRoute].
  const new();

  @override
  Widget builder(BuildContext context, GoRouterState state, Widget navigator) {
    return AppShell(location: state.uri.path, child: navigator);
  }
}

/// Wraps [child] in the Hive page transition animation.
Page<void> _hivePage(BuildContext context, GoRouterState state, Widget child) {
  final motion = context.hiveMotion;
  return CustomTransitionPage<void>(
    key: state.pageKey,
    child: child,
    transitionDuration: motion.long,
    reverseTransitionDuration: motion.medium,
    transitionsBuilder: (context, animation, secondary, child) =>
        HivePageTransition(
          animation: animation,
          secondaryAnimation: secondary,
          child: child,
        ),
  );
}

/// Typed route for `/overview`.
class OverviewRoute extends GoRouteData with $OverviewRoute {
  /// Creates an [OverviewRoute].
  const new();

  /// Route path.
  static const String path = '/overview';

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      _hivePage(context, state, const OverviewPage());
}

/// Typed route for `/chats/new`.
class NewChatRoute extends GoRouteData with $NewChatRoute {
  /// Creates a [NewChatRoute].
  const new();

  /// Route path.
  static const String path = '/chats/new';

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      _hivePage(context, state, const ChatPage());
}

/// Typed route for `/chats/:id`.
class ChatRoute extends GoRouteData with $ChatRoute {
  /// Creates a [ChatRoute].
  const new({required this.id});

  /// Route path.
  static const String path = '/chats/:id';

  /// Chat identifier.
  final String id;

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) => _hivePage(
    context,
    state,
    ChatPage(key: ValueKey<String>(id), chatId: id),
  );
}

/// Typed route for `/workflows`.
class WorkflowsRoute extends GoRouteData with $WorkflowsRoute {
  /// Creates a [WorkflowsRoute].
  const new();

  /// Route path.
  static const String path = '/workflows';

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      _hivePage(context, state, const WorkflowsPage());
}

/// Typed route for `/workflows/:id`.
class WorkflowEditorRoute extends GoRouteData with $WorkflowEditorRoute {
  /// Creates a [WorkflowEditorRoute].
  const new({required this.id, this.workspaceId});

  /// Sub-path relative to [WorkflowsRoute].
  static const String subPath = ':id';

  /// Workflow identifier.
  final String id;

  /// Workspace that owns the workflow; `null` for a global workflow.
  final String? workspaceId;

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) => _hivePage(
    context,
    state,
    WorkflowEditorPage(workflowId: id, workspaceId: workspaceId),
  );

  @override
  FutureOr<bool> onExit(BuildContext context, GoRouterState state) {
    final container = ProviderScope.containerOf(context, listen: false);
    final editorState = container
        .read(
          workflowEditorControllerProvider(
            id,
            scope: DefinitionScope.ofWorkspaceId(workspaceId),
          ),
        )
        .asData
        ?.value;
    if (editorState == null || !editorState.isDirty) {
      return true;
    }
    final l10n = AppLocalizations.of(context)!;
    return HiveDialog.confirm(
      context: context,
      title: l10n.editorUnsavedDialogTitle,
      message: l10n.editorUnsavedDialogMessage,
      confirmLabel: l10n.editorDiscardAction,
      cancelLabel: l10n.editorKeepEditingAction,
      destructive: true,
    );
  }
}

/// Typed route for `/runs`.
class RunsRoute extends GoRouteData with $RunsRoute {
  /// Creates a [RunsRoute].
  const new();

  /// Route path.
  static const String path = '/runs';

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      _hivePage(context, state, const RunsPage());
}

/// Typed route for `/runs/:id`.
class RunDetailRoute extends GoRouteData with $RunDetailRoute {
  /// Creates a [RunDetailRoute].
  const new({required this.id});

  /// Sub-path relative to [RunsRoute].
  static const String subPath = ':id';

  /// Run identifier.
  final String id;

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      _hivePage(context, state, RunDetailPage(runId: id));
}

/// Typed route for `/pauses`.
class PausesRoute extends GoRouteData with $PausesRoute {
  /// Creates a [PausesRoute].
  const new();

  /// Route path.
  static const String path = '/pauses';

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      _hivePage(context, state, const PausesPage());
}

/// Typed route for `/agents`.
class AgentsRoute extends GoRouteData with $AgentsRoute {
  /// Creates an [AgentsRoute].
  const new();

  /// Route path.
  static const String path = '/agents';

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      _hivePage(context, state, const AgentsPage());
}

/// Typed route for `/harnesses`.
class HarnessesRoute extends GoRouteData with $HarnessesRoute {
  /// Creates a [HarnessesRoute].
  const new();

  /// Route path.
  static const String path = '/harnesses';

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      _hivePage(context, state, const HarnessesPage());
}

/// Typed route for `/settings`.
class SettingsRoute extends GoRouteData with $SettingsRoute {
  /// Creates a [SettingsRoute].
  const new();

  /// Route path.
  static const String path = '/settings';

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      _hivePage(context, state, const SettingsPage());
}

/// Typed route for `/connecting`, shown outside the shell.
@TypedGoRoute<ConnectingRoute>(path: ConnectingRoute.path)
class ConnectingRoute extends GoRouteData with $ConnectingRoute {
  /// Creates a [ConnectingRoute].
  const new();

  /// Route path.
  static const String path = '/connecting';

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const ConnectingPage();
}
