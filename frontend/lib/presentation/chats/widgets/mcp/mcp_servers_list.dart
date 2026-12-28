import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/harnesses/widgets/mcp_sign_in_status.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Reusable searchable list of a harness's MCP servers with status tooltips,
/// reach copy, `hive` marker, and enable/disable switches.
///
/// Used by the chat header Tools dialog and ready for `/mcp` (#605) to open
/// directly.
class McpServersList extends StatelessWidget {
  /// Creates an [McpServersList].
  const new({
    required this.response,
    required this.query,
    required this.onQueryChanged,
    required this.onToggleServer,
    this.togglingServers = const <String>{},
    this.signInStates = const <String, McpSignInState>{},
    this.signInErrors = const <String, Failure>{},
    this.onStartSignIn,
    this.onCancelSignIn,
    this.isRefreshing = false,
    this.actionError,
    this.lockedReason,
    this.autofocusSearch = true,
    super.key,
  });

  /// Latest server snapshot from the backend.
  final HarnessMcpServersResponse response;

  /// Current search query entered by the user.
  final String query;

  /// Called as the user edits the search field.
  final ValueChanged<String> onQueryChanged;

  /// Called when the user toggles a server switch.
  final void Function(String serverName, {required bool enabled})
  onToggleServer;

  /// Server names whose switch request is currently in flight.
  final Set<String> togglingServers;

  /// Active or latest completed sign-in states keyed by server name.
  final Map<String, McpSignInState> signInStates;

  /// Latest sign-in request failures keyed by server name.
  final Map<String, Failure> signInErrors;

  /// Starts browser sign-in for the given server name.
  final ValueChanged<String>? onStartSignIn;

  /// Cancels an active sign-in for the given server name.
  final ValueChanged<String>? onCancelSignIn;

  /// Whether a background refresh is in flight.
  final bool isRefreshing;

  /// Latest toggle/refresh failure shown inline above the list.
  final Failure? actionError;

  /// When non-null, disables all switches with this tooltip reason.
  final String? lockedReason;

  /// Whether the search input requests focus when mounted.
  final bool autofocusSearch;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;

    final reachText = switch (response.defaultReach) {
      McpServerReach.thisFolder => l10n.chatMcpReachThisFolder,
      McpServerReach.allFolders => l10n.chatMcpReachAllFolders,
    };

    if (!response.supported) {
      return HiveEmptyState(
        icon: HiveIcons.mcpServer,
        title: l10n.chatMcpSectionTitle,
        message:
            response.message ??
            l10n.chatMcpUnsupported(response.harnessId.displayName),
      );
    }

    final trimmed = query.trim().toLowerCase();
    final filtered = trimmed.isEmpty
        ? response.servers
        : response.servers
              .where((server) => _matchesQuery(server, trimmed, l10n))
              .toList(growable: false);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        HiveInsetPanel(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              HiveIcon(
                HiveIcons.info,
                size: spacing.space2,
                color: colors.onSurfaceMuted,
              ),
              SizedBox(width: spacing.space1),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      reachText,
                      style: typography.label.copyWith(color: colors.onSurface),
                    ),
                    SizedBox(height: spacing.spaceHalf),
                    Text(
                      l10n.chatMcpNextMessageNote,
                      style: typography.bodySmall.copyWith(
                        color: colors.onSurfaceMuted,
                      ),
                    ),
                  ],
                ),
              ),
              if (isRefreshing) ...<Widget>[
                SizedBox(width: spacing.space1),
                Semantics(
                  label: l10n.chatMcpLoading,
                  child: HiveSpinner(
                    size: spacing.space2,
                    color: colors.onSurfaceMuted,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (response.message case final note?) ...<Widget>[
          SizedBox(height: spacing.space1),
          HiveBanner(
            tone: HiveFeedbackTone.warning,
            density: HiveBannerDensity.compact,
            title: note,
          ),
        ],
        if (actionError case final failure?) ...<Widget>[
          SizedBox(height: spacing.space1),
          HiveBanner(
            key: const Key('chat_mcp_action_error'),
            tone: HiveFeedbackTone.danger,
            density: HiveBannerDensity.compact,
            title: failure.message,
          ),
        ],
        if (lockedReason case final reason?) ...<Widget>[
          SizedBox(height: spacing.space1),
          HiveBanner(
            key: const Key('chat_mcp_locked_banner'),
            tone: HiveFeedbackTone.warning,
            density: HiveBannerDensity.compact,
            title: reason,
          ),
        ],
        SizedBox(height: spacing.space2),
        HiveTextField(
          key: const Key('chat_mcp_search_field'),
          hint: l10n.chatMcpSearchHint,
          semanticLabel: l10n.chatMcpSearchHint,
          showLabel: false,
          leadingIcon: HiveIcons.search,
          autofocus: autofocusSearch,
          onChanged: onQueryChanged,
        ),
        SizedBox(height: spacing.space2),
        if (response.servers.isEmpty)
          Padding(
            padding: EdgeInsets.symmetric(vertical: spacing.space2),
            child: Text(
              l10n.chatMcpEmpty(response.harnessId.displayName),
              style: typography.body.copyWith(color: colors.onSurfaceMuted),
            ),
          )
        else if (filtered.isEmpty)
          Padding(
            padding: EdgeInsets.symmetric(vertical: spacing.space2),
            child: Text(
              l10n.chatMcpSearchEmpty(query.trim()),
              style: typography.body.copyWith(color: colors.onSurfaceMuted),
            ),
          )
        else
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: filtered.length,
              separatorBuilder: (_, _) => SizedBox(height: spacing.space1),
              itemBuilder: (context, index) {
                final server = filtered[index];
                return _McpServerRow(
                  harnessName: response.harnessId.displayName,
                  supportsSignIn: response.supportsSignIn,
                  signInInstructions: response.signInInstructions,
                  server: server,
                  signInState: signInStates[server.name],
                  signInError: signInErrors[server.name],
                  toggling: togglingServers.contains(server.name),
                  lockedReason: lockedReason,
                  onToggle: (next) =>
                      onToggleServer(server.name, enabled: next),
                  onStartSignIn: onStartSignIn == null
                      ? null
                      : () => onStartSignIn!(server.name),
                  onCancelSignIn: onCancelSignIn == null
                      ? null
                      : () => onCancelSignIn!(server.name),
                );
              },
            ),
          ),
      ],
    );
  }

  static bool _matchesQuery(
    McpServerInfo server,
    String query,
    AppLocalizations l10n,
  ) {
    final statusLabel = _statusLabel(server.status, l10n).toLowerCase();
    final reason = server.reason?.toLowerCase() ?? '';
    final host = server.host?.toLowerCase() ?? '';
    return server.name.toLowerCase().contains(query) ||
        statusLabel.contains(query) ||
        reason.contains(query) ||
        host.contains(query) ||
        (server.isHive && 'hive'.contains(query));
  }
}

class _McpServerRow extends StatelessWidget {
  const new({
    required this.harnessName,
    required this.supportsSignIn,
    required this.signInInstructions,
    required this.server,
    required this.signInState,
    required this.signInError,
    required this.toggling,
    required this.lockedReason,
    required this.onToggle,
    required this.onStartSignIn,
    required this.onCancelSignIn,
  });

  final String harnessName;
  final bool supportsSignIn;
  final String? signInInstructions;
  final McpServerInfo server;
  final McpSignInState? signInState;
  final Failure? signInError;
  final bool toggling;
  final String? lockedReason;
  final ValueChanged<bool> onToggle;
  final VoidCallback? onStartSignIn;
  final VoidCallback? onCancelSignIn;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;

    final statusLabel = _statusLabel(server.status, l10n);
    final reason = server.reason?.trim() ?? '';
    final disabledReason =
        lockedReason ??
        (server.canToggle ? null : l10n.chatMcpToggleUnsupported);
    final switchEnabled = !toggling && disabledReason == null;
    final transportLabel = switch (server.transport) {
      McpServerTransport.stdio => l10n.chatMcpTransportStdio,
      McpServerTransport.http => l10n.chatMcpTransportHttp,
      McpServerTransport.sse => l10n.chatMcpTransportSse,
      McpServerTransport.unknown => null,
    };

    final toggle = HiveSwitch(
      key: Key('chat_mcp_switch_${server.name}'),
      value: server.enabled,
      semanticLabel: l10n.chatMcpToggleLabel(server.name),
      onChanged: switchEnabled ? onToggle : null,
    );

    return HiveInsetPanel(
      key: Key('chat_mcp_row_${server.name}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Wrap(
                      spacing: spacing.space1,
                      runSpacing: spacing.spaceHalf,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(
                          server.name,
                          style: typography.label.copyWith(
                            color: colors.onSurface,
                          ),
                        ),
                        if (server.isHive)
                          HiveBadge(
                            key: const Key('chat_mcp_hive_badge'),
                            label: l10n.chatMcpHiveBadge,
                            tone: HiveBadgeTone.warning,
                            icon: HiveIcons.alert,
                          ),
                        if (transportLabel != null)
                          HiveBadge(label: transportLabel),
                      ],
                    ),
                    SizedBox(height: spacing.spaceHalf),
                    Wrap(
                      spacing: spacing.space1,
                      runSpacing: spacing.spaceHalf,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Row(
                          key: Key('chat_mcp_status_${server.name}'),
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            HiveStatusDot(
                              status: _statusDot(server.status),
                              semanticLabel: reason.isEmpty
                                  ? statusLabel
                                  : '$statusLabel: $reason',
                            ),
                            SizedBox(width: spacing.spaceHalf),
                            Text(
                              statusLabel,
                              style: typography.bodySmall.copyWith(
                                color: colors.onSurfaceMuted,
                              ),
                            ),
                          ],
                        ),
                        if (server.host case final host?)
                          Text(
                            host,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: typography.mono.copyWith(
                              color: colors.onSurfaceMuted,
                            ),
                          ),
                      ],
                    ),
                    if (reason.isNotEmpty) ...<Widget>[
                      SizedBox(height: spacing.spaceHalf),
                      Text(
                        reason,
                        style: typography.bodySmall.copyWith(
                          color: colors.onSurfaceMuted,
                        ),
                      ),
                    ],
                    if (server.isHive) ...<Widget>[
                      SizedBox(height: spacing.spaceHalf),
                      Text(
                        l10n.chatMcpHiveWarning,
                        style: typography.bodySmall.copyWith(
                          color: colors.onSurfaceMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              SizedBox(width: spacing.space2),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (toggling) ...<Widget>[
                    Semantics(
                      label: l10n.chatMcpLoading,
                      child: HiveSpinner(
                        size: spacing.space2,
                        color: colors.onSurfaceMuted,
                      ),
                    ),
                    SizedBox(width: spacing.space1),
                  ],
                  if (!switchEnabled && disabledReason != null)
                    HiveTooltip(message: disabledReason, child: toggle)
                  else
                    toggle,
                ],
              ),
            ],
          ),
          if (server.status == McpServerStatus.waitingForSignIn &&
              !supportsSignIn) ...<Widget>[
            SizedBox(height: spacing.space1),
            McpSignInUnsupportedNote(
              widgetKey: Key('chat_mcp_sign_in_unsupported_${server.name}'),
              harnessName: harnessName,
              instructions: signInInstructions,
            ),
          ] else if (supportsSignIn &&
              (server.status == McpServerStatus.waitingForSignIn ||
                  signInState != null ||
                  signInError != null)) ...<Widget>[
            SizedBox(height: spacing.space1),
            McpSignInStatusStrip(
              keyPrefix: 'chat_mcp',
              serverName: server.name,
              signInState: signInState,
              actionError: signInError,
              showSignInButton:
                  server.status == McpServerStatus.waitingForSignIn &&
                  (signInState == null ||
                      signInState!.status == McpSignInStatus.failed ||
                      signInState!.status == McpSignInStatus.cancelled),
              disabledReason: lockedReason,
              onStart: onStartSignIn,
              onCancel: onCancelSignIn,
            ),
          ],
        ],
      ),
    );
  }
}

HiveNodeStatus _statusDot(McpServerStatus status) => switch (status) {
  McpServerStatus.connected => HiveNodeStatus.succeeded,
  McpServerStatus.failed => HiveNodeStatus.failed,
  McpServerStatus.waitingForSignIn => HiveNodeStatus.paused,
  McpServerStatus.off => HiveNodeStatus.cancelled,
  McpServerStatus.unknown => HiveNodeStatus.idle,
};

String _statusLabel(McpServerStatus status, AppLocalizations l10n) =>
    switch (status) {
      McpServerStatus.connected => l10n.chatMcpStatusConnected,
      McpServerStatus.failed => l10n.chatMcpStatusFailed,
      McpServerStatus.waitingForSignIn => l10n.chatMcpStatusWaitingForSignIn,
      McpServerStatus.off => l10n.chatMcpStatusOff,
      McpServerStatus.unknown => l10n.chatMcpStatusUnknown,
    };
