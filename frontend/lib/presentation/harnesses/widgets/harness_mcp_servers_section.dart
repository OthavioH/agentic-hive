import 'dart:async';

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/harnesses/controllers/harness_mcp_servers_controller.dart';
import 'package:agentic_hive_frontend/presentation/harnesses/controllers/mcp_sign_in_controller.dart';
import 'package:agentic_hive_frontend/presentation/harnesses/widgets/harness_mcp_server_dialog.dart';
import 'package:agentic_hive_frontend/presentation/harnesses/widgets/mcp_sign_in_status.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Displays and manages user-level MCP servers inside a harness card
/// (ADR 0047).
///
/// Renders nothing when the backend reports that [harness] does not support
/// MCP server management (no hardcoded harness switch). Each row exposes
/// secret-masked summary details plus Edit and Remove actions, leaving clean
/// space for MCP sign-in (#610) next to Edit/Remove.
class HarnessMcpServersSection extends ConsumerWidget {
  /// Creates a [HarnessMcpServersSection].
  const new({
    required this.harness,
    this.isCardBusy = false,
    this.onHiveServerChanged,
    super.key,
  });

  /// Harness whose user-level MCP servers are managed.
  final HarnessInfo harness;

  /// Whether the surrounding harness card is currently refreshing.
  final bool isCardBusy;

  /// Optional callback fired when the `hive` server is added, edited, or
  /// removed so the card's Hive MCP badge refreshes too.
  final VoidCallback? onHiveServerChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncState = ref.watch(
      harnessMcpServersControllerProvider(harness.id),
    );
    final signInState =
        ref.watch(mcpSignInControllerProvider(harness.id)).asData?.value ??
        const McpSignInViewState();
    final l10n = AppLocalizations.of(context)!;

    ref.listen<AsyncValue<McpSignInViewState>>(
      mcpSignInControllerProvider(harness.id),
      (previous, next) {
        final prevStates =
            previous?.asData?.value.states ?? const <String, McpSignInState>{};
        final nextStates = next.asData?.value.states;
        if (nextStates == null) return;
        for (final entry in nextStates.entries) {
          final prev = prevStates[entry.key];
          if (entry.value.status == McpSignInStatus.succeeded &&
              prev?.status.isActive == true) {
            HiveToast.show(
              context,
              message: l10n.mcpSignInSucceeded(entry.key),
              tone: HiveToastTone.success,
            );
          }
        }
      },
    );
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final wire = harness.id.wireName;

    return switch (asyncState) {
      AsyncData<HarnessMcpServersState>(:final value)
          when !value.response.supported =>
        const SizedBox.shrink(),
      AsyncLoading<HarnessMcpServersState>() => HiveInsetPanel(
        key: ValueKey<String>('harness_mcp_servers_loading_$wire'),
        child: Row(
          children: <Widget>[
            Semantics(
              label: l10n.harnessesMcpServersLoading,
              child: HiveSpinner(
                size: spacing.space2,
                color: colors.onSurfaceMuted,
              ),
            ),
            SizedBox(width: spacing.space1),
            Text(
              l10n.harnessesMcpServersLoading,
              style: typography.bodySmall.copyWith(
                color: colors.onSurfaceMuted,
              ),
            ),
          ],
        ),
      ),
      AsyncError<HarnessMcpServersState>(:final error) => HiveInsetPanel(
        key: ValueKey<String>('harness_mcp_servers_error_$wire'),
        child: HiveBanner(
          tone: HiveFeedbackTone.danger,
          density: HiveBannerDensity.compact,
          title: l10n.harnessesMcpServersErrorTitle,
          message: error is Failure && error.message.trim().isNotEmpty
              ? error.message
              : l10n.harnessesMcpActionErrorFallback,
          actions: <Widget>[
            HiveButton(
              label: l10n.harnessesMcpServersRetry,
              variant: HiveButtonVariant.secondary,
              size: HiveButtonSize.small,
              onPressed: () => ref.invalidate(
                harnessMcpServersControllerProvider(harness.id),
              ),
            ),
          ],
        ),
      ),
      AsyncData<HarnessMcpServersState>(:final value) => _LoadedSection(
        harness: harness,
        state: value,
        signInView: signInState,
        isCardBusy: isCardBusy,
        onRefresh: () => unawaited(
          ref
              .read(harnessMcpServersControllerProvider(harness.id).notifier)
              .refresh(),
        ),
        onAdd: () => _openAddDialog(context, ref, value.response, l10n),
        onEdit: (server) =>
            _openEditDialog(context, ref, value.response, server, l10n),
        onRemove: (server) => _confirmAndRemove(context, ref, server, l10n),
        onStartSignIn: (server) => unawaited(
          ref
              .read(mcpSignInControllerProvider(harness.id).notifier)
              .startSignIn(server.name),
        ),
        onCancelSignIn: (server) => unawaited(
          ref
              .read(mcpSignInControllerProvider(harness.id).notifier)
              .cancelSignIn(server.name),
        ),
      ),
    };
  }

  Future<void> _openAddDialog(
    BuildContext context,
    WidgetRef ref,
    HarnessMcpConfigListResponse response,
    AppLocalizations l10n,
  ) async {
    var addedName = '';
    final saved = await showHarnessMcpServerDialog(
      context,
      harnessName: harness.displayName,
      supportedTransports: response.supportedTransports,
      onSubmit: (request) {
        addedName = request.name?.trim() ?? '';
        return ref
            .read(harnessMcpServersControllerProvider(harness.id).notifier)
            .addServer(request);
      },
    );
    if (!saved || !context.mounted) return;
    if (addedName == 'hive') onHiveServerChanged?.call();
    HiveToast.show(
      context,
      message: l10n.harnessesMcpAddSuccess(addedName, harness.displayName),
      tone: HiveToastTone.success,
    );
  }

  Future<void> _openEditDialog(
    BuildContext context,
    WidgetRef ref,
    HarnessMcpConfigListResponse response,
    McpServerConfig server,
    AppLocalizations l10n,
  ) async {
    final saved = await showHarnessMcpServerDialog(
      context,
      harnessName: harness.displayName,
      supportedTransports: response.supportedTransports,
      existing: server,
      onSubmit: (request) => ref
          .read(harnessMcpServersControllerProvider(harness.id).notifier)
          .updateServer(server.name, request),
    );
    if (!saved || !context.mounted) return;
    if (server.isHive) onHiveServerChanged?.call();
    HiveToast.show(
      context,
      message: l10n.harnessesMcpUpdateSuccess(server.name, harness.displayName),
      tone: HiveToastTone.success,
    );
  }

  Future<void> _confirmAndRemove(
    BuildContext context,
    WidgetRef ref,
    McpServerConfig server,
    AppLocalizations l10n,
  ) async {
    final choice = await showHiveConfirmDialog(
      context,
      title: l10n.harnessesMcpRemoveTitle(server.name),
      message: server.isHive
          ? l10n.harnessesMcpRemoveHiveMessage(server.name, harness.displayName)
          : l10n.harnessesMcpRemoveMessage(server.name, harness.displayName),
      confirmLabel: l10n.harnessesMcpRemoveConfirm,
      cancelLabel: l10n.harnessesMcpDialogCancel,
      tone: HiveConfirmTone.destructive,
      icon: HiveIcons.alert,
    );
    if (choice != HiveConfirmChoice.confirm || !context.mounted) return;
    final result = await ref
        .read(harnessMcpServersControllerProvider(harness.id).notifier)
        .removeServer(server.name);
    if (!context.mounted) return;
    switch (result) {
      case Success<void>():
        if (server.isHive) onHiveServerChanged?.call();
        HiveToast.show(
          context,
          message: l10n.harnessesMcpRemoveSuccess(
            server.name,
            harness.displayName,
          ),
          tone: HiveToastTone.success,
        );
      case FailureResult<void>(:final failure):
        HiveToast.show(
          context,
          message: failure.message.trim().isNotEmpty
              ? failure.message
              : l10n.harnessesMcpActionErrorFallback,
          tone: HiveToastTone.danger,
        );
    }
  }
}

class _LoadedSection extends StatelessWidget {
  const new({
    required this.harness,
    required this.state,
    required this.signInView,
    required this.isCardBusy,
    required this.onRefresh,
    required this.onAdd,
    required this.onEdit,
    required this.onRemove,
    required this.onStartSignIn,
    required this.onCancelSignIn,
  });

  final HarnessInfo harness;
  final HarnessMcpServersState state;
  final McpSignInViewState signInView;
  final bool isCardBusy;
  final VoidCallback onRefresh;
  final VoidCallback onAdd;
  final ValueChanged<McpServerConfig> onEdit;
  final ValueChanged<McpServerConfig> onRemove;
  final ValueChanged<McpServerConfig> onStartSignIn;
  final ValueChanged<McpServerConfig> onCancelSignIn;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final wire = harness.id.wireName;
    final response = state.response;
    final controlsDisabled = isCardBusy || state.isRefreshing;

    return HiveInsetPanel(
      key: ValueKey<String>('harness_mcp_servers_$wire'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              HiveIcon(
                HiveIcons.mcpServer,
                size: spacing.space2,
                color: colors.onSurfaceMuted,
              ),
              SizedBox(width: spacing.space1),
              Expanded(
                child: Wrap(
                  spacing: spacing.space1,
                  runSpacing: spacing.spaceHalf,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Text(
                      l10n.harnessesMcpServersTitle,
                      style: typography.label.copyWith(color: colors.onSurface),
                    ),
                    HiveBadge(label: l10n.harnessesMcpServersReachAllFolders),
                  ],
                ),
              ),
              HiveIconButton(
                key: ValueKey<String>('harness_mcp_refresh_$wire'),
                icon: HiveIcons.refresh,
                semanticLabel: l10n.harnessesMcpServersRefreshTooltip(
                  harness.displayName,
                ),
                size: HiveButtonSize.small,
                loading: state.isRefreshing,
                onPressed: isCardBusy ? null : onRefresh,
              ),
              SizedBox(width: spacing.spaceHalf),
              HiveButton(
                key: ValueKey<String>('harness_mcp_add_$wire'),
                label: l10n.harnessesMcpServersAdd,
                icon: HiveIcons.add,
                variant: HiveButtonVariant.secondary,
                size: HiveButtonSize.small,
                onPressed:
                    controlsDisabled || response.supportedTransports.isEmpty
                    ? null
                    : onAdd,
              ),
            ],
          ),
          if (response.message case final note?) ...<Widget>[
            SizedBox(height: spacing.space1),
            HiveBanner(
              tone: HiveFeedbackTone.warning,
              density: HiveBannerDensity.compact,
              title: note,
            ),
          ],
          if (state.actionError case final error?) ...<Widget>[
            SizedBox(height: spacing.space1),
            HiveBanner(
              key: ValueKey<String>('harness_mcp_servers_action_error_$wire'),
              tone: HiveFeedbackTone.danger,
              density: HiveBannerDensity.compact,
              liveRegion: true,
              title: error.message.trim().isNotEmpty
                  ? error.message
                  : l10n.harnessesMcpActionErrorFallback,
            ),
          ],
          SizedBox(height: spacing.space1),
          if (response.servers.isEmpty)
            Text(
              l10n.harnessesMcpServersEmpty,
              style: typography.bodySmall.copyWith(
                color: colors.onSurfaceMuted,
              ),
            )
          else
            for (final (index, server) in response.servers.indexed) ...<Widget>[
              if (index > 0) SizedBox(height: spacing.space1),
              _McpServerConfigRow(
                harnessWireName: wire,
                harnessInstalled: harness.status != HarnessStatus.notInstalled,
                supportsSignIn: response.supportsSignIn,
                server: server,
                signInState: signInView.states[server.name],
                signInError: signInView.errors[server.name],
                busy: state.busyServers.contains(server.name),
                disabled: controlsDisabled,
                onEdit: () => onEdit(server),
                onRemove: () => onRemove(server),
                onStartSignIn: () => onStartSignIn(server),
                onCancelSignIn: () => onCancelSignIn(server),
              ),
            ],
          if (!response.supportsSignIn &&
              (response.signInInstructions?.trim().isNotEmpty ??
                  false)) ...<Widget>[
            SizedBox(height: spacing.space1),
            McpSignInUnsupportedNote(
              widgetKey: ValueKey<String>(
                'harness_mcp_sign_in_unsupported_$wire',
              ),
              harnessName: harness.displayName,
              instructions: response.signInInstructions,
            ),
          ],
        ],
      ),
    );
  }
}

class _McpServerConfigRow extends StatelessWidget {
  const new({
    required this.harnessWireName,
    required this.harnessInstalled,
    required this.supportsSignIn,
    required this.server,
    required this.signInState,
    required this.signInError,
    required this.busy,
    required this.disabled,
    required this.onEdit,
    required this.onRemove,
    required this.onStartSignIn,
    required this.onCancelSignIn,
  });

  final String harnessWireName;
  final bool harnessInstalled;
  final bool supportsSignIn;
  final McpServerConfig server;
  final McpSignInState? signInState;
  final Failure? signInError;
  final bool busy;
  final bool disabled;
  final VoidCallback onEdit;
  final VoidCallback onRemove;
  final VoidCallback onStartSignIn;
  final VoidCallback onCancelSignIn;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;

    final transportLabel = switch (server.transport) {
      McpServerTransport.stdio => l10n.harnessesMcpServersTransportStdio,
      McpServerTransport.http => l10n.harnessesMcpServersTransportHttp,
      McpServerTransport.sse => l10n.harnessesMcpServersTransportSse,
      McpServerTransport.unknown => null,
    };
    final summary = server.transport == McpServerTransport.stdio
        ? server.command
        : server.host;
    final secretSummary = <String>[
      if (server.envKeys.isNotEmpty)
        l10n.harnessesMcpServersMaskedEnvCount(server.envKeys.length),
      if (server.headerKeys.isNotEmpty)
        l10n.harnessesMcpServersMaskedHeaderCount(server.headerKeys.length),
    ].join(' · ');
    final isRemote =
        server.transport == McpServerTransport.http ||
        server.transport == McpServerTransport.sse;
    final signInActive = signInState?.status.isActive ?? false;
    final signInUncertain =
        signInState?.status == McpSignInStatus.cancelUncertain;
    final showSignInAction =
        supportsSignIn &&
        isRemote &&
        server.enabled &&
        !signInActive &&
        !signInUncertain;
    final signInDisabledReason = !harnessInstalled
        ? l10n.mcpSignInCliNotInstalled
        : null;
    final rowBusy = busy || signInActive;

    return DecoratedBox(
      key: ValueKey<String>(
        'harness_mcp_server_row_${harnessWireName}_${server.name}',
      ),
      decoration: BoxDecoration(
        color: colors.surface1,
        borderRadius: context.hiveRadii.control,
        border: Border.all(
          color: colors.borderSubtle,
          width: context.hiveElevation.hairline,
        ),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: spacing.space1,
          vertical: spacing.space1,
        ),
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
                              label: l10n.harnessesMcpServersHiveBadge,
                              tone: HiveBadgeTone.warning,
                              icon: HiveIcons.alert,
                            ),
                          if (transportLabel != null)
                            HiveBadge(label: transportLabel),
                          if (!server.enabled)
                            HiveBadge(label: l10n.harnessesMcpServersOffBadge),
                        ],
                      ),
                      if (summary != null && summary.isNotEmpty) ...<Widget>[
                        SizedBox(height: spacing.spaceHalf),
                        Text(
                          summary,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: typography.mono.copyWith(
                            color: colors.onSurfaceMuted,
                          ),
                        ),
                      ],
                      if (secretSummary.isNotEmpty) ...<Widget>[
                        SizedBox(height: spacing.spaceHalf),
                        Text(
                          secretSummary,
                          style: typography.bodySmall.copyWith(
                            color: colors.onSurfaceMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                SizedBox(width: spacing.space1),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    if (busy) ...<Widget>[
                      Semantics(
                        label: l10n.harnessesMcpServersLoading,
                        child: HiveSpinner(
                          size: spacing.space2,
                          color: colors.onSurfaceMuted,
                        ),
                      ),
                      SizedBox(width: spacing.spaceHalf),
                    ],
                    if (showSignInAction) ...<Widget>[
                      _buildSignInButton(
                        l10n,
                        disabled: disabled || busy || !harnessInstalled,
                        disabledReason: signInDisabledReason,
                      ),
                      SizedBox(width: spacing.spaceHalf),
                    ],
                    HiveIconButton(
                      key: ValueKey<String>(
                        'harness_mcp_edit_${harnessWireName}_${server.name}',
                      ),
                      icon: HiveIcons.edit,
                      semanticLabel: l10n.harnessesMcpServersEditTooltip(
                        server.name,
                      ),
                      disabledReason: !server.canEdit
                          ? server.readOnlyReason
                          : null,
                      size: HiveButtonSize.small,
                      onPressed: disabled || rowBusy || !server.canEdit
                          ? null
                          : onEdit,
                    ),
                    SizedBox(width: spacing.spaceHalf),
                    HiveIconButton(
                      key: ValueKey<String>(
                        'harness_mcp_remove_${harnessWireName}_${server.name}',
                      ),
                      icon: HiveIcons.delete,
                      semanticLabel: l10n.harnessesMcpServersRemoveTooltip(
                        server.name,
                      ),
                      disabledReason: !server.canRemove
                          ? server.readOnlyReason
                          : null,
                      size: HiveButtonSize.small,
                      onPressed: disabled || rowBusy || !server.canRemove
                          ? null
                          : onRemove,
                    ),
                  ],
                ),
              ],
            ),
            if (signInState != null || signInError != null) ...<Widget>[
              SizedBox(height: spacing.space1),
              McpSignInStatusStrip(
                keyPrefix: 'harness_mcp_$harnessWireName',
                serverName: server.name,
                signInState: signInState,
                actionError: signInError,
                onCancel: disabled ? null : onCancelSignIn,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSignInButton(
    AppLocalizations l10n, {
    required bool disabled,
    required String? disabledReason,
  }) {
    final button = HiveButton(
      key: ValueKey<String>(
        'harness_mcp_sign_in_${harnessWireName}_${server.name}',
      ),
      label: l10n.mcpSignInButton,
      variant: HiveButtonVariant.secondary,
      size: HiveButtonSize.small,
      onPressed: disabled ? null : onStartSignIn,
    );
    return disabledReason != null
        ? HiveTooltip(message: disabledReason, child: button)
        : button;
  }
}
