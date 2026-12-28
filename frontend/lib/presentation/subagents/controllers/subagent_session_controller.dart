import 'dart:async';

import 'package:agentic_hive_frontend/core/di/use_case_providers.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'subagent_session_controller.g.dart';

/// Immutable UI state for one open read-only hive subagent session.
@immutable
final class SubagentSessionState {
  /// Creates a [SubagentSessionState].
  const new({
    required this.detail,
    this.isStopping = false,
    this.answeringIds = const <String>{},
    this.actionError,
  });

  /// Loaded subagent metadata, transcript blocks, and pending permissions.
  final SubagentDetail detail;

  /// Whether a stop request is currently in flight.
  final bool isStopping;

  /// Permission request IDs whose answer call is in flight.
  final Set<String> answeringIds;

  /// Latest stop/permission error, if any.
  final Failure? actionError;

  /// Returns a copy with updated fields.
  SubagentSessionState copyWith({
    SubagentDetail? detail,
    bool? isStopping,
    Set<String>? answeringIds,
    Failure? Function()? actionError,
  }) => SubagentSessionState(
    detail: detail ?? this.detail,
    isStopping: isStopping ?? this.isStopping,
    answeringIds: answeringIds ?? this.answeringIds,
    actionError: actionError != null ? actionError() : this.actionError,
  );
}

/// Manages one live read-only hive subagent session (ADR 0052).
@riverpod
class SubagentSessionController extends _$SubagentSessionController {
  @override
  Future<SubagentSessionState> build(String subagentId) async {
    final watchEvents = ref.watch(watchSubagentEventsProvider);
    final getSubagent = ref.watch(getSubagentProvider);

    final sub = watchEvents().listen(_onEvent);
    ref.onDispose(() => unawaited(sub.cancel()));

    final res = await getSubagent(subagentId);
    return switch (res) {
      Success<SubagentDetail>(:final value) => SubagentSessionState(
        detail: value,
      ),
      FailureResult<SubagentDetail>(:final failure) => throw StateError(
        failure.message,
      ),
    };
  }

  /// Requests stopping this subagent.
  Future<void> stop() async {
    final current = state.asData?.value;
    if (current == null ||
        current.isStopping ||
        !current.detail.subagent.status.isRunning) {
      return;
    }
    state = AsyncData<SubagentSessionState>(
      current.copyWith(isStopping: true, actionError: () => null),
    );
    final res = await ref.read(stopSubagentProvider)(subagentId);
    if (!ref.mounted) return;
    final latest = state.asData?.value;
    if (latest == null) return;
    switch (res) {
      case Success<Subagent>(:final value):
        state = AsyncData<SubagentSessionState>(
          latest.copyWith(
            detail: latest.detail.copyWith(subagent: value),
            isStopping: false,
          ),
        );
      case FailureResult<Subagent>(:final failure):
        state = AsyncData<SubagentSessionState>(
          latest.copyWith(isStopping: false, actionError: () => failure),
        );
    }
  }

  /// Answers a pending permission request on this subagent.
  Future<void> answerPermission(String requestId, String optionId) async {
    final current = state.asData?.value;
    if (current == null || current.answeringIds.contains(requestId)) return;
    state = AsyncData<SubagentSessionState>(
      current.copyWith(
        answeringIds: <String>{...current.answeringIds, requestId},
        actionError: () => null,
      ),
    );
    final res = await ref.read(answerSubagentPermissionProvider)(
      subagentId,
      requestId,
      optionId,
    );
    if (!ref.mounted) return;
    final latest = state.asData?.value;
    if (latest == null) return;
    final nextAnswering = Set<String>.of(latest.answeringIds)
      ..remove(requestId);
    switch (res) {
      case Success<void>():
        state = AsyncData<SubagentSessionState>(
          latest.copyWith(
            answeringIds: nextAnswering,
            detail: latest.detail.copyWith(
              pendingPermissions: [
                for (final p in latest.detail.pendingPermissions)
                  if (p.requestId != requestId) p,
              ],
            ),
          ),
        );
      case FailureResult<void>(:final failure):
        state = AsyncData<SubagentSessionState>(
          latest.copyWith(
            answeringIds: nextAnswering,
            actionError: () => failure,
          ),
        );
    }
  }

  void _onEvent(SubagentEventPayload event) {
    final current = state.asData?.value;
    if (current == null) return;
    switch (event) {
      case SubagentEventUpserted(:final subagent)
          when subagent.id == subagentId:
        state = AsyncData<SubagentSessionState>(
          current.copyWith(
            detail: current.detail.copyWith(subagent: subagent),
            isStopping: subagent.status.isRunning && current.isStopping,
          ),
        );
      case SubagentEventBlockUpserted(subagentId: final id, :final block)
          when id == subagentId:
        final blocks = List<ChatBlock>.of(current.detail.blocks);
        final idx = blocks.indexWhere((b) => b.id == block.id);
        if (idx >= 0) {
          blocks[idx] = block;
        } else {
          blocks
            ..add(block)
            ..sort((a, b) => a.sequence.compareTo(b.sequence));
        }
        state = AsyncData<SubagentSessionState>(
          current.copyWith(detail: current.detail.copyWith(blocks: blocks)),
        );
      case SubagentEventMarkdownDelta(
            subagentId: final id,
            :final blockId,
            :final text,
          )
          when id == subagentId:
        final blocks = List<ChatBlock>.of(current.detail.blocks);
        final idx = blocks.indexWhere((b) => b.id == blockId);
        if (idx >= 0 && blocks[idx] is ChatBlockAgentMessage) {
          final existing = blocks[idx] as ChatBlockAgentMessage;
          blocks[idx] = existing.copyWith(
            markdown: '${existing.markdown}$text',
          );
          state = AsyncData<SubagentSessionState>(
            current.copyWith(detail: current.detail.copyWith(blocks: blocks)),
          );
        }
      case SubagentEventThinkingDelta(
            subagentId: final id,
            :final blockId,
            :final text,
          )
          when id == subagentId:
        final blocks = List<ChatBlock>.of(current.detail.blocks);
        final idx = blocks.indexWhere((b) => b.id == blockId);
        if (idx >= 0 && blocks[idx] is ChatBlockThought) {
          final existing = blocks[idx] as ChatBlockThought;
          blocks[idx] = existing.copyWith(text: '${existing.text}$text');
          state = AsyncData<SubagentSessionState>(
            current.copyWith(detail: current.detail.copyWith(blocks: blocks)),
          );
        }
      case SubagentEventPermissionRequested(
            subagentId: final id,
            :final requestId,
            :final toolTitle,
            :final toolKind,
            :final details,
            :final options,
            :final subagentName,
          )
          when id == subagentId:
        final next =
            List<ChatEventPermissionRequested>.of(
                current.detail.pendingPermissions,
              )
              ..removeWhere((p) => p.requestId == requestId)
              ..add(
                ChatEventPermissionRequested(
                  chatId: current.detail.subagent.chatId ?? '',
                  turnId: 'subagent:$subagentId',
                  requestId: requestId,
                  toolTitle: toolTitle,
                  toolKind: toolKind,
                  details: details,
                  options: options,
                  subagentId: subagentId,
                  subagentName: subagentName ?? current.detail.subagent.name,
                ),
              );
        state = AsyncData<SubagentSessionState>(
          current.copyWith(
            detail: current.detail.copyWith(pendingPermissions: next),
          ),
        );
      case SubagentEventPermissionResolved(
            subagentId: final id,
            :final requestId,
          )
          when id == subagentId:
        state = AsyncData<SubagentSessionState>(
          current.copyWith(
            detail: current.detail.copyWith(
              pendingPermissions: [
                for (final p in current.detail.pendingPermissions)
                  if (p.requestId != requestId) p,
              ],
            ),
          ),
        );
      default:
        break;
    }
  }
}
