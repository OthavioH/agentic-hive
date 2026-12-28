import 'dart:async';

import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_active_turn.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_timeline.dart';
import 'package:agentic_hive_backend/src/domain/nodes/acp_permission_policy.dart'
    as policy;
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Asks the user for permissions during a turn and delivers the answers.
final class ChatPermissionRequests {
  /// Creates the permission requests of a chat session.
  const new(this._timeline);

  final ChatTimeline _timeline;

  /// Shows [request] to the user and completes with the reply for the agent.
  Future<Map<String, Object?>> request(
    String chatId,
    ChatActiveTurn? activeTurn,
    HarnessId harness,
    AcpPermissionRequest request,
  ) {
    if (activeTurn == null || activeTurn.stopRequested) {
      return Future<Map<String, Object?>>.value(
        AcpPermissionRequest.cancelled(),
      );
    }
    final perm = policy.toPermissionRequest(request, harness: harness);
    final requestId = _timeline.generateId();
    final event = ChatEventPermissionRequested(
      chatId: chatId,
      turnId: activeTurn.turn.id,
      requestId: requestId,
      toolTitle: perm.toolTitle,
      toolKind: perm.toolKind,
      details: perm.details,
      options: [
        for (final o in perm.options)
          ChatPermissionOption(optionId: o.id, name: o.label, kind: o.kind),
      ],
    );
    final completer = Completer<Map<String, Object?>>();
    activeTurn.permissions[requestId] = (event: event, reply: completer);
    _timeline.emit(event);
    return completer.future;
  }

  /// Answers a pending permission request [requestId] with [optionId].
  Result<void> answer(
    String chatId,
    ChatActiveTurn? turn,
    String requestId,
    String optionId,
  ) {
    final pending = turn?.permissions[requestId];
    if (pending == null) {
      return FailureResult(
        NotFoundFailure('Permission request "$requestId" is not pending.'),
      );
    }
    final validOption = pending.event.options.any(
      (o) => o.optionId == optionId,
    );
    if (!validOption) {
      return FailureResult(
        ValidationFailure(
          'Option "$optionId" is not offered for permission request '
          '"$requestId".',
        ),
      );
    }
    turn!.permissions.remove(requestId);
    if (!pending.reply.isCompleted) {
      pending.reply.complete(AcpPermissionRequest.selected(optionId));
    }
    _timeline.emit(
      ChatEventPayload.permissionResolved(
        chatId: chatId,
        requestId: requestId,
        optionId: optionId,
      ),
    );
    return const Success<void>(null);
  }

  /// Cancels every pending permission request of [activeTurn].
  void cancelPending(String chatId, ChatActiveTurn activeTurn) {
    if (activeTurn.permissions.isNotEmpty) {
      final entries = activeTurn.permissions.entries.toList();
      activeTurn.permissions.clear();
      for (final entry in entries) {
        if (!entry.value.reply.isCompleted) {
          entry.value.reply.complete(AcpPermissionRequest.cancelled());
        }
        _timeline.emit(
          ChatEventPayload.permissionResolved(
            chatId: chatId,
            requestId: entry.key,
          ),
        );
      }
    }
  }
}
