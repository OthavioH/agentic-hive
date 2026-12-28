import 'dart:async';

import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/active_chat_controller.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Formats the elapsed duration of a background shell (e.g. `12s`, `1m 05s`).
String formatBackgroundShellElapsed(
  DateTime startedAt, {
  DateTime? finishedAt,
  DateTime? now,
}) {
  final end = finishedAt ?? now ?? DateTime.now().toUtc();
  final raw = end.difference(startedAt);
  final totalSeconds = raw.isNegative ? 0 : raw.inSeconds;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  if (hours > 0) {
    final mm = minutes.toString().padLeft(2, '0');
    final ss = seconds.toString().padLeft(2, '0');
    return '${hours}h ${mm}m ${ss}s';
  }
  if (minutes > 0) {
    final ss = seconds.toString().padLeft(2, '0');
    return '${minutes}m ${ss}s';
  }
  return '${seconds}s';
}

/// Opens a modal dialog showing [shellId]'s full command, live output, elapsed
/// time, and Stop control.
Future<void> showChatBackgroundShellDialog(
  BuildContext context, {
  required String chatId,
  required String shellId,
  required bool offline,
}) {
  final l10n = AppLocalizations.of(context)!;
  return showHiveDialog<void>(
    context: context,
    barrierLabel: l10n.chatBackgroundShellClose,
    builder: (dialogContext) => _ChatBackgroundShellDialog(
      chatId: chatId,
      shellId: shellId,
      offline: offline,
    ),
  );
}

class _ChatBackgroundShellDialog extends ConsumerStatefulWidget {
  const new({
    required this.chatId,
    required this.shellId,
    required this.offline,
  });

  final String chatId;
  final String shellId;
  final bool offline;

  @override
  ConsumerState<_ChatBackgroundShellDialog> createState() =>
      _ChatBackgroundShellDialogState();
}

class _ChatBackgroundShellDialogState
    extends ConsumerState<_ChatBackgroundShellDialog> {
  static const int _tickSeconds = 1;
  static const Duration _tickInterval = Duration(seconds: _tickSeconds);

  final HiveLogStreamController _logController = HiveLogStreamController();
  String _syncedOutput = '';
  ChatBackgroundShell? _lastShell;
  Timer? _tickTimer;

  @override
  void initState() {
    super.initState();
    final initialState = ref
        .read(activeChatControllerProvider(widget.chatId))
        .asData
        ?.value;
    final initialShell = _findShell(initialState);
    if (initialShell != null) {
      _lastShell = initialShell;
      _syncOutput(initialShell.output);
    }
    _tickTimer = Timer.periodic(_tickInterval, (_) {
      if (mounted && (_lastShell?.status.isRunning ?? false)) {
        setState(() {});
      }
    });
  }

  ChatBackgroundShell? _findShell(ActiveChatState? activeState) {
    if (activeState == null) return null;
    for (final item in activeState.detail.backgroundShells) {
      if (item.id == widget.shellId) return item;
    }
    return null;
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    _logController.dispose();
    super.dispose();
  }

  void _syncOutput(String output) {
    if (output == _syncedOutput) return;
    if (output.startsWith(_syncedOutput)) {
      final delta = output.substring(_syncedOutput.length);
      _logController.append(delta);
    } else {
      _logController
        ..clear()
        ..append(output);
    }
    _syncedOutput = output;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final colors = context.hiveColors;
    final typography = context.hiveTypography;

    ref.listen<AsyncValue<ActiveChatState>>(
      activeChatControllerProvider(widget.chatId),
      (_, next) {
        final updated = _findShell(next.asData?.value);
        if (updated != null) {
          _lastShell = updated;
          _syncOutput(updated.output);
        }
      },
    );

    final activeState = ref
        .watch(activeChatControllerProvider(widget.chatId))
        .asData
        ?.value;
    final shell = _findShell(activeState) ?? _lastShell;
    if (shell == null) {
      return HiveDialog(
        title: l10n.chatBackgroundShellsPillSemantic,
        actions: <Widget>[
          HiveButton(
            label: l10n.chatBackgroundShellClose,
            variant: HiveButtonVariant.secondary,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      );
    }
    _lastShell = shell;

    final isStopping =
        activeState?.stoppingShellIds.contains(shell.id) ?? false;
    final elapsed = formatBackgroundShellElapsed(
      shell.startedAt,
      finishedAt: shell.finishedAt,
    );
    final (statusLabel, statusTone) = switch (shell.status) {
      ChatBackgroundShellStatus.running => (
        l10n.chatBackgroundShellStatusRunning,
        HiveBadgeTone.info,
      ),
      ChatBackgroundShellStatus.completed => (
        l10n.chatBackgroundShellStatusCompleted,
        HiveBadgeTone.success,
      ),
      ChatBackgroundShellStatus.stopped => (
        l10n.chatBackgroundShellStatusStopped,
        HiveBadgeTone.neutral,
      ),
      ChatBackgroundShellStatus.failed => (
        l10n.chatBackgroundShellStatusFailed,
        HiveBadgeTone.danger,
      ),
    };

    return HiveDialog(
      key: Key('chat_background_shell_dialog:${shell.id}'),
      title: shell.name.isNotEmpty ? shell.name : shell.command,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            spacing: spacing.space1,
            runSpacing: spacing.space1,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              HiveBadge(label: statusLabel, tone: statusTone),
              if (shell.exitCode case final code?)
                HiveBadge(
                  label: l10n.chatBackgroundShellExitCode(code),
                  tone: code == 0
                      ? HiveBadgeTone.neutral
                      : HiveBadgeTone.danger,
                ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  HiveIcon(
                    HiveIcons.clock,
                    size: spacing.space2,
                    color: colors.onSurfaceMuted,
                  ),
                  SizedBox(width: spacing.spaceHalf),
                  Text(
                    elapsed,
                    style: typography.mono.copyWith(
                      color: colors.onSurfaceMuted,
                    ),
                  ),
                ],
              ),
            ],
          ),
          SizedBox(height: spacing.space2),
          HiveCodeBlock(
            key: Key('chat_background_shell_command:${shell.id}'),
            title: l10n.chatBackgroundShellCommandLabel,
            code: shell.command,
            copyLabel: l10n.runDetailCopy,
            maxHeight: spacing.space8 * 2,
          ),
          SizedBox(height: spacing.space2),
          SizedBox(
            height: spacing.space8 * 4,
            child: HiveLogStreamViewer(
              key: Key('chat_background_shell_output:${shell.id}'),
              controller: _logController,
              semanticLabel: l10n.chatBackgroundShellOutputSemantic,
              jumpToBottomLabel: l10n.chatBackgroundShellJumpToBottom,
              stderrSemanticLabel: l10n.chatBackgroundShellStderrLabel,
              emptyLabel: l10n.chatBackgroundShellOutputEmpty,
            ),
          ),
          if (shell.outputTruncated) ...<Widget>[
            SizedBox(height: spacing.space1),
            Text(
              l10n.chatBackgroundShellOutputTruncated,
              style: typography.bodySmall.copyWith(
                color: colors.onSurfaceMuted,
              ),
            ),
          ],
        ],
      ),
      actions: <Widget>[
        if (shell.status.isRunning && shell.canStop)
          HiveButton(
            key: Key('chat_background_shell_dialog_stop:${shell.id}'),
            label: l10n.chatBackgroundShellStop,
            icon: HiveIcons.stop,
            variant: HiveButtonVariant.secondary,
            loading: isStopping,
            onPressed: widget.offline || isStopping
                ? null
                : () => unawaited(
                    ref
                        .read(
                          activeChatControllerProvider(widget.chatId).notifier,
                        )
                        .stopBackgroundShell(shell.id),
                  ),
          ),
        HiveButton(
          label: l10n.chatBackgroundShellClose,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}
