import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Compact explanation shown when a harness CLI has no MCP sign-in command.
class McpSignInUnsupportedNote extends StatelessWidget {
  /// Creates a [McpSignInUnsupportedNote].
  const new({
    required this.harnessName,
    this.instructions,
    this.widgetKey,
    super.key,
  });

  /// Display name of the harness used for the localized fallback copy.
  final String harnessName;

  /// Non-secret backend guidance describing how to sign in in this harness.
  final String? instructions;

  /// Optional key placed on the root row.
  final Key? widgetKey;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final text = (instructions?.trim().isNotEmpty ?? false)
        ? instructions!.trim()
        : l10n.mcpSignInUnsupportedFallback(harnessName);

    return Row(
      key: widgetKey,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        HiveIcon(
          HiveIcons.info,
          size: spacing.space2,
          color: colors.onSurfaceMuted,
        ),
        SizedBox(width: spacing.space1),
        Expanded(
          child: Text(
            text,
            style: typography.bodySmall.copyWith(color: colors.onSurfaceMuted),
          ),
        ),
      ],
    );
  }
}

/// Renders live MCP sign-in progress, Cancel, success, failure, and
/// cancellation-uncertain states using design-system tokens only.
class McpSignInStatusStrip extends StatelessWidget {
  /// Creates an [McpSignInStatusStrip].
  const new({
    required this.keyPrefix,
    required this.serverName,
    this.signInState,
    this.actionError,
    this.showSignInButton = false,
    this.disabledReason,
    this.onStart,
    this.onCancel,
    super.key,
  });

  /// Prefix for deterministic test keys (for example `chat_mcp` or
  /// `harness_mcp_claude_code`).
  final String keyPrefix;

  /// Target MCP server name.
  final String serverName;

  /// Current sign-in session state, if any.
  final McpSignInState? signInState;

  /// Latest start/cancel failure returned by the backend, if any.
  final Failure? actionError;

  /// Whether to show an inline **Sign in** button when not active.
  final bool showSignInButton;

  /// Tooltip explaining why **Sign in** is currently disabled.
  final String? disabledReason;

  /// Starts browser sign-in when pressed.
  final VoidCallback? onStart;

  /// Cancels an active sign-in when pressed.
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final state = signInState;
    final children = <Widget>[];

    if (state != null) {
      switch (state.status) {
        case McpSignInStatus.inProgress:
          children.add(
            Row(
              key: ValueKey<String>('${keyPrefix}_sign_in_active_$serverName'),
              children: <Widget>[
                Semantics(
                  label: l10n.mcpSignInWaiting,
                  child: HiveSpinner(
                    size: spacing.space2,
                    color: colors.onSurfaceMuted,
                  ),
                ),
                SizedBox(width: spacing.space1),
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      l10n.mcpSignInWaiting,
                      style: typography.bodySmall.copyWith(
                        color: colors.onSurfaceMuted,
                      ),
                    ),
                  ),
                ),
                SizedBox(width: spacing.space1),
                HiveButton(
                  key: ValueKey<String>(
                    '${keyPrefix}_sign_in_cancel_$serverName',
                  ),
                  label: l10n.mcpSignInCancelButton,
                  variant: HiveButtonVariant.secondary,
                  size: HiveButtonSize.small,
                  onPressed: onCancel,
                ),
              ],
            ),
          );
        case McpSignInStatus.cancelling:
          children.add(
            Row(
              key: ValueKey<String>(
                '${keyPrefix}_sign_in_cancelling_$serverName',
              ),
              children: <Widget>[
                Semantics(
                  label: l10n.mcpSignInCancelling,
                  child: HiveSpinner(
                    size: spacing.space2,
                    color: colors.onSurfaceMuted,
                  ),
                ),
                SizedBox(width: spacing.space1),
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      l10n.mcpSignInCancelling,
                      style: typography.bodySmall.copyWith(
                        color: colors.onSurfaceMuted,
                      ),
                    ),
                  ),
                ),
                SizedBox(width: spacing.space1),
                HiveButton(
                  key: ValueKey<String>(
                    '${keyPrefix}_sign_in_cancel_$serverName',
                  ),
                  label: l10n.mcpSignInCancelButton,
                  variant: HiveButtonVariant.secondary,
                  size: HiveButtonSize.small,
                  loading: true,
                  onPressed: null,
                ),
              ],
            ),
          );
        case McpSignInStatus.succeeded:
          children.add(
            HiveBanner(
              key: ValueKey<String>(
                '${keyPrefix}_sign_in_succeeded_$serverName',
              ),
              tone: HiveFeedbackTone.success,
              density: HiveBannerDensity.compact,
              liveRegion: true,
              title: l10n.mcpSignInSucceeded(serverName),
            ),
          );
        case McpSignInStatus.failed:
          children.add(
            HiveBanner(
              key: ValueKey<String>('${keyPrefix}_sign_in_failed_$serverName'),
              tone: HiveFeedbackTone.danger,
              density: HiveBannerDensity.compact,
              liveRegion: true,
              title: (state.message?.trim().isNotEmpty ?? false)
                  ? state.message!.trim()
                  : l10n.mcpSignInFailedFallback,
            ),
          );
        case McpSignInStatus.cancelled:
          children.add(
            Text(
              l10n.mcpSignInCancelled,
              key: ValueKey<String>(
                '${keyPrefix}_sign_in_cancelled_$serverName',
              ),
              style: typography.bodySmall.copyWith(
                color: colors.onSurfaceMuted,
              ),
            ),
          );
        case McpSignInStatus.cancelUncertain:
          children.add(
            HiveBanner(
              key: ValueKey<String>(
                '${keyPrefix}_sign_in_uncertain_$serverName',
              ),
              tone: HiveFeedbackTone.warning,
              density: HiveBannerDensity.compact,
              liveRegion: true,
              title: (state.message?.trim().isNotEmpty ?? false)
                  ? state.message!.trim()
                  : l10n.mcpSignInCancelUncertain,
            ),
          );
      }
    }

    if (actionError case final error?) {
      if (children.isNotEmpty) {
        children.add(SizedBox(height: spacing.space1));
      }
      children.add(
        HiveBanner(
          key: ValueKey<String>('${keyPrefix}_sign_in_error_$serverName'),
          tone: HiveFeedbackTone.danger,
          density: HiveBannerDensity.compact,
          liveRegion: true,
          title: error.message.trim().isNotEmpty
              ? error.message
              : l10n.mcpSignInFailedFallback,
        ),
      );
    }

    if (showSignInButton) {
      if (children.isNotEmpty) {
        children.add(SizedBox(height: spacing.space1));
      }
      final button = HiveButton(
        key: ValueKey<String>('${keyPrefix}_sign_in_$serverName'),
        label: l10n.mcpSignInButton,
        variant: HiveButtonVariant.secondary,
        size: HiveButtonSize.small,
        onPressed: disabledReason == null ? onStart : null,
      );
      children.add(
        Align(
          alignment: Alignment.centerLeft,
          child: disabledReason != null
              ? HiveTooltip(message: disabledReason!, child: button)
              : button,
        ),
      );
    }

    if (children.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
  }
}
