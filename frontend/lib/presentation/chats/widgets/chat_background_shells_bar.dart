import 'dart:async';

import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_background_shell_dialog.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Pill above the chat composer counting running background shells and
/// expanding to a list with elapsed time, output dialog trigger, and Stop.
class ChatBackgroundShellsBar extends StatefulWidget {
  /// Creates a [ChatBackgroundShellsBar].
  const new({
    required this.chatId,
    required this.shells,
    required this.stoppingShellIds,
    required this.offline,
    required this.onStopShell,
    super.key,
  });

  /// Identifier of the open chat.
  final String chatId;

  /// Running background shells to display.
  final List<ChatBackgroundShell> shells;

  /// Shell ids whose stop request is currently in flight.
  final Set<String> stoppingShellIds;

  /// Whether the backend connection is offline.
  final bool offline;

  /// Called when the user clicks Stop for a shell.
  final ValueChanged<String> onStopShell;

  @override
  State<ChatBackgroundShellsBar> createState() =>
      _ChatBackgroundShellsBarState();
}

class _ChatBackgroundShellsBarState extends State<ChatBackgroundShellsBar> {
  static const int _tickSeconds = 1;
  static const Duration _tickInterval = Duration(seconds: _tickSeconds);

  bool _expanded = false;
  Timer? _tickTimer;

  @override
  void didUpdateWidget(ChatBackgroundShellsBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.shells.isEmpty && _expanded) {
      _expanded = false;
      _stopTimer();
    }
  }

  @override
  void dispose() {
    _stopTimer();
    super.dispose();
  }

  void _toggle() {
    setState(() {
      _expanded = !_expanded;
      if (_expanded) {
        _tickTimer ??= Timer.periodic(_tickInterval, (_) {
          if (mounted) setState(() {});
        });
      } else {
        _stopTimer();
      }
    });
  }

  void _stopTimer() {
    _tickTimer?.cancel();
    _tickTimer = null;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.shells.isEmpty) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final colors = context.hiveColors;
    final typography = context.hiveTypography;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: HiveToolChip(
            key: const Key('chat_background_shells_pill'),
            icon: HiveIcons.terminal,
            label: l10n.chatBackgroundShellsPillLabel(widget.shells.length),
            semanticLabel: l10n.chatBackgroundShellsPillSemantic,
            capped: false,
            open: _expanded,
            onPressed: _toggle,
          ),
        ),
        if (_expanded) ...<Widget>[
          SizedBox(height: spacing.space1),
          HiveInsetPanel(
            key: const Key('chat_background_shells_list'),
            padding: HiveInsetPadding.tight,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (var i = 0; i < widget.shells.length; i++) ...<Widget>[
                  if (i > 0) SizedBox(height: spacing.spaceHalf),
                  _BackgroundShellRow(
                    shell: widget.shells[i],
                    isStopping: widget.stoppingShellIds.contains(
                      widget.shells[i].id,
                    ),
                    offline: widget.offline,
                    colors: colors,
                    spacing: spacing,
                    typography: typography,
                    onOpen: () => unawaited(
                      showChatBackgroundShellDialog(
                        context,
                        chatId: widget.chatId,
                        shellId: widget.shells[i].id,
                        offline: widget.offline,
                      ),
                    ),
                    onStop: () => widget.onStopShell(widget.shells[i].id),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _BackgroundShellRow extends StatelessWidget {
  const new({
    required this.shell,
    required this.isStopping,
    required this.offline,
    required this.colors,
    required this.spacing,
    required this.typography,
    required this.onOpen,
    required this.onStop,
  });

  final ChatBackgroundShell shell;
  final bool isStopping;
  final bool offline;
  final HiveColors colors;
  final HiveSpacing spacing;
  final HiveTypography typography;
  final VoidCallback onOpen;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final elapsed = formatBackgroundShellElapsed(
      shell.startedAt,
      finishedAt: shell.finishedAt,
    );
    final displayName = shell.name.isNotEmpty ? shell.name : shell.command;
    final shape = RoundedRectangleBorder(
      borderRadius: context.hiveRadii.control,
    );

    return Row(
      children: <Widget>[
        Expanded(
          child: HiveInteraction(
            key: Key('chat_background_shell_row:${shell.id}'),
            semanticLabel: l10n.chatBackgroundShellOpenSemantic(
              displayName,
              elapsed,
            ),
            onPressed: onOpen,
            builder: (context, states) {
              final background = hiveStateLayer(
                base: colors.surface2,
                foreground: colors.onSurface,
                states: states,
                colors: colors,
              );
              return HiveFocusRing(
                focused: states.contains(WidgetState.focused),
                shape: shape,
                child: DecoratedBox(
                  decoration: ShapeDecoration(color: background, shape: shape),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: spacing.space1,
                      vertical: spacing.space1,
                    ),
                    child: Row(
                      children: <Widget>[
                        ExcludeSemantics(
                          child: HiveStatusDot(
                            status: HiveNodeStatus.running,
                            semanticLabel:
                                l10n.chatBackgroundShellStatusRunning,
                          ),
                        ),
                        SizedBox(width: spacing.space1),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Text(
                                displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: typography.label.copyWith(
                                  color: colors.onSurface,
                                ),
                              ),
                              if (shell.command.isNotEmpty &&
                                  shell.command != displayName)
                                Text(
                                  shell.command,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: typography.mono.copyWith(
                                    color: colors.onSurfaceMuted,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        SizedBox(width: spacing.space1),
                        Text(
                          elapsed,
                          style: typography.mono.copyWith(
                            color: colors.onSurfaceMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        if (shell.canStop) ...<Widget>[
          SizedBox(width: spacing.space1),
          HiveButton(
            key: Key('chat_background_shell_stop:${shell.id}'),
            label: l10n.chatBackgroundShellStop,
            semanticLabel: l10n.chatBackgroundShellStopSemantic(displayName),
            icon: HiveIcons.stop,
            variant: HiveButtonVariant.secondary,
            size: HiveButtonSize.small,
            loading: isStopping,
            onPressed: offline || isStopping ? null : onStop,
          ),
        ],
      ],
    );
  }
}
