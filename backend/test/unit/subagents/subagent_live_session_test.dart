import 'dart:async';

import 'package:agentic_hive_backend/src/domain/subagents/subagent_live_session.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

void main() {
  SubagentLiveSession makeSession() {
    final now = DateTime.utc(2026, 12, 28, 12);
    return SubagentLiveSession(
      subagent: Subagent(
        id: 'sub-1',
        ownerKind: SubagentOwnerKind.chat,
        chatId: 'chat-1',
        name: 'worker',
        task: 'work',
        harnessId: HarnessId.codex,
        fullPermissions: false,
        targetPath: '/tmp',
        status: SubagentStatus.running,
        createdAt: now,
        updatedAt: now,
      ),
      mode: 'parallel',
      tools: (allowed: const <String>[], denied: const <String>[]),
      ownerFolder: '/tmp',
    );
  }

  test(
    'enqueueWrite runs the next task after a failed write without unhandled '
    'async errors (#683)',
    () async {
      final session = makeSession();
      final order = <String>[];
      final unhandled = <Object>[];

      await runZonedGuarded(
        () async {
          unawaited(
            session.enqueueWrite(() async {
              order.add('first');
              throw StateError('disk full');
            }),
          );
          await session.enqueueWrite(() async {
            order.add('second');
          });
          await session.enqueueWrite(() async {
            order.add('third');
          });
        },
        (error, _) => unhandled.add(error),
      );

      expect(order, equals(['first', 'second', 'third']));
      expect(unhandled, isEmpty);
    },
  );
}
