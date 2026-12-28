import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Longest error shown without opening its details.
const int _maxShortError = 160;

/// The part of [error] worth reading at a glance: its first line, without the
/// JSON data that agents append.
String _shortError(String error) {
  final line = error.trim().split('\n').first.split(RegExp(r'\s[{\[]"')).first;
  return line.length <= _maxShortError
      ? line
      : '${line.substring(0, _maxShortError).trimRight()}…';
}

/// Builds the banner of a [turn] that failed, was cancelled or was
/// interrupted, or null when there is nothing to report.
///
/// Only the latest turn offers Retry, which a null [onRetry] disables. An
/// interrupted turn with a [hasPendingQuestion] can still be continued.
HiveTranscriptSlot? chatTurnOutcomeBlock(
  AppLocalizations l10n,
  ChatTurn turn, {
  required bool isLatest,
  required bool isRetrying,
  required bool hasPendingQuestion,
  required VoidCallback? onRetry,
}) {
  if (turn.status == ChatTurnStatus.failed) {
    final error = turn.errorMessage?.trim() ?? '';
    final short = _shortError(error);
    return HiveTranscriptSlot(
      id: 'slot_failed_${turn.id}',
      child: HiveBanner(
        key: ValueKey<String>('chat_turn_failed_${turn.id}'),
        tone: HiveFeedbackTone.danger,
        liveRegion: isLatest,
        title: l10n.chatTurnFailed,
        message: short.isEmpty ? null : short,
        detail: short == error
            ? null
            : HiveCollapsibleSection(
                title: l10n.chatTurnFailedDetails,
                child: Builder(
                  builder: (context) => Text(
                    error,
                    style: context.hiveTypography.mono.copyWith(
                      color: context.hiveColors.onSurfaceMuted,
                    ),
                  ),
                ),
              ),
        actions: isLatest
            ? <Widget>[
                HiveButton(
                  key: const Key('chat_turn_retry_button'),
                  label: l10n.chatRetry,
                  variant: HiveButtonVariant.secondary,
                  loading: isRetrying,
                  onPressed: onRetry,
                ),
              ]
            : const <Widget>[],
      ),
    );
  }
  if (turn.status == ChatTurnStatus.cancelled) {
    return HiveTranscriptSlot(
      id: 'slot_cancelled_${turn.id}',
      child: HiveBanner(
        key: ValueKey<String>('chat_turn_cancelled_${turn.id}'),
        tone: HiveFeedbackTone.info,
        title: l10n.chatTurnCancelled,
      ),
    );
  }
  if (turn.status == ChatTurnStatus.interrupted) {
    return HiveTranscriptSlot(
      id: 'slot_interrupted_${turn.id}',
      child: HiveBanner(
        key: ValueKey<String>('chat_turn_interrupted_${turn.id}'),
        tone: hasPendingQuestion
            ? HiveFeedbackTone.info
            : HiveFeedbackTone.warning,
        title: hasPendingQuestion
            ? l10n.chatTurnInterruptedWithQuestion
            : l10n.chatTurnInterrupted,
      ),
    );
  }
  return null;
}
