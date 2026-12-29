import 'dart:async';

import 'package:agentic_hive_backend/src/domain/subagents/subagent_live_session.dart';
import 'package:agentic_hive_backend/src/logging/log_event.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';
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

  test('enqueueWrite runs the next task after a failed write without unhandled '
      'async errors (#683)', () async {
    final session = makeSession();
    final order = <String>[];
    final unhandled = <Object>[];

    await runZonedGuarded(() async {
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
    }, (error, _) => unhandled.add(error));

    expect(order, equals(['first', 'second', 'third']));
    expect(unhandled, isEmpty);
  });

  test('enqueueWrite does not log error text that may contain transcript '
      'content (#691)', () async {
    final session = makeSession();
    const secret = 'TOP_SECRET_TRANSCRIPT_TEXT';
    final records = <LogRecord>[];
    final sub = Logger('subagents').onRecord.listen(records.add);
    addTearDown(sub.cancel);

    await session.enqueueWrite(() async {
      throw StateError('SqliteException: parameters [$secret]');
    });

    final record = records.singleWhere(
      (r) => r.message == 'subagent.block_write_failed',
    );
    final event = record.object! as LogEvent;
    expect(event.fields.toString(), isNot(contains(secret)));
    expect(record.error, isNull);
    expect(event.fields['errorType'], equals('StateError'));
  });
}
