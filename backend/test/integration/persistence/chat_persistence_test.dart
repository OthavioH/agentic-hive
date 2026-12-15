import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/data/chats/drift_chat_repository.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_title.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:drift/native.dart';
import 'package:test/test.dart';

void main() {
  late AppDatabase db;
  late DriftChatRepository repo;

  final t0 = DateTime.utc(2026, 12, 6, 10);
  final t1 = DateTime.utc(2026, 12, 6, 11);
  final t2 = DateTime.utc(2026, 12, 6, 12);
  final t3 = DateTime.utc(2026, 12, 6, 13);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repo = DriftChatRepository(db);
    await db
        .into(db.workspaces)
        .insert(
          WorkspacesCompanion.insert(
            id: 'ws-1',
            name: 'WS 1',
            rootPath: '/tmp/ws-1',
            isGit: false,
            createdAt: t0.toIso8601String(),
            updatedAt: t0.toIso8601String(),
          ),
        );
  });

  tearDown(() async {
    await db.close();
  });

  Chat makeChat(
    String id, {
    String? workspaceId,
    DateTime? lastUsedAt,
    String title = '',
  }) => Chat(
    id: id,
    title: title,
    workspaceId: workspaceId,
    targetKind: workspaceId == null
        ? ChatTargetKind.scratch
        : ChatTargetKind.primaryCheckout,
    targetPath: workspaceId == null ? '/tmp/chats/$id/scratch' : '/tmp/ws-1',
    harnessId: HarnessId.claudeCode,
    model: 'sonnet',
    effort: 'medium',
    agentId: 'reviewer',
    fullPermissions: false,
    createdAt: t0,
    updatedAt: t0,
    lastUsedAt: lastUsedAt ?? t0,
  );

  test('chatTitleFromMessage trims, collapses whitespace, and caps 60 '
      'runes', () {
    expect(chatTitleFromMessage('   hello \n\n  world   '), 'hello world');
    expect(chatTitleFromMessage('   \n\t  '), '');

    final eighty = '   ${'a' * 80}   ';
    expect(chatTitleFromMessage(eighty), 'a' * 60);

    // Emoji at the 60-rune boundary (59 'a' + 1 emoji = 60 runes) is not split.
    final withEmoji = '${'a' * 59}🚀extra';
    expect(chatTitleFromMessage(withEmoji), '${'a' * 59}🚀');
  });

  test('CRUD, list ordering, workspace filter, rename, and settings', () async {
    expect((await repo.mostRecentlyUsed()).valueOrNull, isNull);

    await repo.create(makeChat('c-1', lastUsedAt: t0));
    await repo.create(makeChat('c-2', workspaceId: 'ws-1', lastUsedAt: t2));
    await repo.create(makeChat('c-3', workspaceId: 'ws-1', lastUsedAt: t1));

    final all = (await repo.list()).valueOrNull!;
    expect(all.map((c) => c.id), ['c-2', 'c-3', 'c-1']);

    final wsOnly = (await repo.list(workspaceId: 'ws-1')).valueOrNull!;
    expect(wsOnly.map((c) => c.id), ['c-2', 'c-3']);

    expect(
      (await repo.listIdsForWorkspace('ws-1')).valueOrNull,
      unorderedEquals(['c-2', 'c-3']),
    );
    expect((await repo.mostRecentlyUsed()).valueOrNull?.id, 'c-2');

    // Rename updates updatedAt only, not lastUsedAt.
    final renamed = (await repo.rename(
      'c-1',
      title: 'Renamed',
      updatedAt: t3,
    )).valueOrNull!;
    expect(renamed.title, 'Renamed');
    expect(renamed.updatedAt, t3);
    expect(renamed.lastUsedAt, t0);
    expect((await repo.mostRecentlyUsed()).valueOrNull?.id, 'c-2');

    // updateSettings updates settings, updatedAt, and lastUsedAt.
    final updated = (await repo.updateSettings(
      'c-1',
      harnessId: HarnessId.codex,
      model: 'gpt-5',
      effort: null,
      agentId: null,
      fullPermissions: true,
      now: t3,
    )).valueOrNull!;
    expect(updated.harnessId, HarnessId.codex);
    expect(updated.model, 'gpt-5');
    expect(updated.effort, isNull);
    expect(updated.agentId, isNull);
    expect(updated.fullPermissions, isTrue);
    expect(updated.updatedAt, t3);
    expect(updated.lastUsedAt, t3);
    expect((await repo.mostRecentlyUsed()).valueOrNull?.id, 'c-1');

    // Delete & NotFound.
    expect((await repo.delete('c-1')).isSuccess, isTrue);
    expect((await repo.getById('c-1')).failureOrNull, isA<NotFoundFailure>());
    expect((await repo.delete('c-1')).failureOrNull, isA<NotFoundFailure>());
  });

  test(
    'startTurn, title derivation, upsertBlock, attachments, and getDetail',
    () async {
      await repo.create(makeChat('c-1'));

      // Attachment-only first turn leaves title empty.
      await repo.startTurn(
        'c-1',
        turn: ChatTurn(
          id: 't-1',
          chatId: 'c-1',
          sequence: 1,
          status: ChatTurnStatus.running,
          startedAt: t1,
        ),
        userMessage: ChatBlockUserMessage(
          id: 'b-1',
          sequence: 1,
          turnId: 't-1',
          createdAt: t1,
          text: '   ',
          attachmentIds: const ['att-1'],
        ),
        now: t1,
      );
      expect((await repo.getById('c-1')).valueOrNull!.title, '');
      expect(
        (await repo.getById('c-1')).valueOrNull!.latestTurnStatus,
        ChatTurnStatus.running,
      );
      expect((await repo.hasActiveTurn('c-1')).valueOrNull, isTrue);

      await repo.finishTurn('t-1', ChatTurnStatus.completed, finishedAt: t2);
      expect((await repo.hasActiveTurn('c-1')).valueOrNull, isFalse);

      // Second turn with text sets the title since it was still empty.
      await repo.startTurn(
        'c-1',
        turn: ChatTurn(
          id: 't-2',
          chatId: 'c-1',
          sequence: 2,
          status: ChatTurnStatus.running,
          startedAt: t2,
        ),
        userMessage: ChatBlockUserMessage(
          id: 'b-2',
          sequence: 2,
          turnId: 't-2',
          createdAt: t2,
          text: '   ${'x' * 80}   ',
        ),
        now: t2,
      );
      expect((await repo.getById('c-1')).valueOrNull!.title, 'x' * 60);

      // Third turn does not overwrite title.
      await repo.finishTurn('t-2', ChatTurnStatus.completed, finishedAt: t2);
      await repo.startTurn(
        'c-1',
        turn: ChatTurn(
          id: 't-3',
          chatId: 'c-1',
          sequence: 3,
          status: ChatTurnStatus.completed,
          startedAt: t3,
          finishedAt: t3,
        ),
        userMessage: ChatBlockUserMessage(
          id: 'b-3',
          sequence: 3,
          turnId: 't-3',
          createdAt: t3,
          text: 'Should not replace title',
        ),
        now: t3,
      );
      expect((await repo.getById('c-1')).valueOrNull!.title, 'x' * 60);

      // Upsert block twice with same id replaces it.
      await repo.upsertBlock(
        'c-1',
        ChatBlock.agentMessage(
          id: 'b-4',
          sequence: 4,
          turnId: 't-3',
          createdAt: t3,
          markdown: 'partial',
        ),
        now: t3,
      );
      await repo.upsertBlock(
        'c-1',
        ChatBlock.agentMessage(
          id: 'b-4',
          sequence: 4,
          turnId: 't-3',
          createdAt: t3,
          markdown: 'final',
        ),
        now: t3,
      );

      final att = ChatAttachment(
        id: 'att-1',
        chatId: 'c-1',
        blockId: 'b-1',
        fileName: 'doc.pdf',
        mimeType: 'application/pdf',
        sizeBytes: 42,
        kind: ChatAttachmentKind.document,
        createdAt: t1,
      );
      await repo.addAttachments([(att, 'stored-doc.pdf')]);

      final detail = (await repo.getDetail('c-1')).valueOrNull!;
      expect(detail.turns.map((t) => t.sequence), [1, 2, 3]);
      expect(detail.blocks.length, 4);
      expect((detail.blocks.last as ChatBlockAgentMessage).markdown, 'final');
      expect(detail.attachments, [att]);
    },
  );

  test('markActiveTurnsInterrupted marks running and waiting only', () async {
    expect((await repo.markActiveTurnsInterrupted(now: t3)).valueOrNull, 0);

    await repo.create(makeChat('c-1'));
    await repo.startTurn(
      'c-1',
      turn: ChatTurn(
        id: 't-run',
        chatId: 'c-1',
        sequence: 1,
        status: ChatTurnStatus.running,
        startedAt: t0,
      ),
      userMessage: ChatBlockUserMessage(
        id: 'b-1',
        sequence: 1,
        turnId: 't-run',
        createdAt: t0,
        text: 'a',
      ),
      now: t0,
    );
    await repo.startTurn(
      'c-1',
      turn: ChatTurn(
        id: 't-wait',
        chatId: 'c-1',
        sequence: 2,
        status: ChatTurnStatus.waiting,
        startedAt: t1,
      ),
      userMessage: ChatBlockUserMessage(
        id: 'b-2',
        sequence: 2,
        turnId: 't-wait',
        createdAt: t1,
        text: 'b',
      ),
      now: t1,
    );
    await repo.startTurn(
      'c-1',
      turn: ChatTurn(
        id: 't-done',
        chatId: 'c-1',
        sequence: 3,
        status: ChatTurnStatus.completed,
        startedAt: t2,
        finishedAt: t2,
      ),
      userMessage: ChatBlockUserMessage(
        id: 'b-3',
        sequence: 3,
        turnId: 't-done',
        createdAt: t2,
        text: 'c',
      ),
      now: t2,
    );

    final count = (await repo.markActiveTurnsInterrupted(now: t3)).valueOrNull;
    expect(count, 2);

    final detail = (await repo.getDetail('c-1')).valueOrNull!;
    expect(detail.turns[0].status, ChatTurnStatus.interrupted);
    expect(detail.turns[0].finishedAt, t3);
    expect(detail.turns[1].status, ChatTurnStatus.interrupted);
    expect(detail.turns[1].finishedAt, t3);
    expect(detail.turns[2].status, ChatTurnStatus.completed);
    expect(detail.turns[2].finishedAt, t2);
  });

  test(
    'startTurn with attachments persists rows, derives title, and lists files',
    () async {
      await repo.create(makeChat('c-att'));
      final att1 = ChatAttachment(
        id: 'att-1',
        chatId: 'c-att',
        blockId: 'b-1',
        fileName: 'report.pdf',
        mimeType: 'application/pdf',
        sizeBytes: 120,
        kind: ChatAttachmentKind.document,
        createdAt: t0,
      );
      final att2 = ChatAttachment(
        id: 'att-2',
        chatId: 'c-att',
        blockId: 'b-1',
        fileName: 'shot.png',
        mimeType: 'image/png',
        sizeBytes: 240,
        kind: ChatAttachmentKind.image,
        createdAt: t1,
      );

      final result = await repo.startTurn(
        'c-att',
        turn: ChatTurn(
          id: 't-1',
          chatId: 'c-att',
          sequence: 1,
          status: ChatTurnStatus.running,
          startedAt: t0,
        ),
        userMessage: ChatBlockUserMessage(
          id: 'b-1',
          sequence: 1,
          turnId: 't-1',
          createdAt: t0,
          text: '',
          attachmentIds: const ['att-1', 'att-2'],
        ),
        now: t0,
        attachments: [(att2, 'att-2.png'), (att1, 'att-1.pdf')],
      );
      expect(result.isSuccess, isTrue);

      final chat = (await repo.getById('c-att')).valueOrNull!;
      expect(chat.title, 'shot.png');

      final listed = (await repo.listAttachmentFiles('c-att')).valueOrNull!;
      expect(listed, [(att1, 'att-1.pdf'), (att2, 'att-2.png')]);
    },
  );

  test('getExternalSessionId and setExternalSessionId store, clear, and '
      'return NotFoundFailure for missing chat', () async {
    await repo.create(makeChat('c-ext'));

    final initial = await repo.getExternalSessionId('c-ext');
    expect(initial.valueOrNull, isNull);

    final setRes = await repo.setExternalSessionId('c-ext', 'sess-abc');
    expect(setRes.isSuccess, isTrue);
    expect((await repo.getExternalSessionId('c-ext')).valueOrNull, 'sess-abc');

    final cleared = await repo.setExternalSessionId('c-ext', null);
    expect(cleared.isSuccess, isTrue);
    expect((await repo.getExternalSessionId('c-ext')).valueOrNull, isNull);

    final missingGet = await repo.getExternalSessionId('missing');
    expect(missingGet.failureOrNull, isA<NotFoundFailure>());

    final missingSet = await repo.setExternalSessionId('missing', 'sess-x');
    expect(missingSet.failureOrNull, isA<NotFoundFailure>());
  });

  test('startTurn persists turn settings and getDetail returns them', () async {
    await repo.create(makeChat('c-turn-settings'));

    final turn1 = ChatTurn(
      id: 't-1',
      chatId: 'c-turn-settings',
      sequence: 1,
      status: ChatTurnStatus.running,
      startedAt: t0,
      harnessId: HarnessId.claudeCode,
      model: 'sonnet',
      effort: 'high',
      agentId: 'agent-1',
    );
    final res1 = await repo.startTurn(
      'c-turn-settings',
      turn: turn1,
      userMessage: ChatBlockUserMessage(
        id: 'b-1',
        sequence: 1,
        turnId: 't-1',
        createdAt: t0,
        text: 'hello',
      ),
      now: t0,
    );
    expect(res1.isSuccess, isTrue);

    final turn2 = ChatTurn(
      id: 't-2',
      chatId: 'c-turn-settings',
      sequence: 2,
      status: ChatTurnStatus.running,
      startedAt: t1,
      harnessId: HarnessId.codex,
    );
    final res2 = await repo.startTurn(
      'c-turn-settings',
      turn: turn2,
      userMessage: ChatBlockUserMessage(
        id: 'b-2',
        sequence: 2,
        turnId: 't-2',
        createdAt: t1,
        text: 'world',
      ),
      now: t1,
    );
    expect(res2.isSuccess, isTrue);

    final detail1 = (await repo.getDetail('c-turn-settings')).valueOrNull!;
    expect(detail1.turns, [turn1, turn2]);

    await repo.updateSettings(
      'c-turn-settings',
      harnessId: HarnessId.geminiCli,
      model: 'gemini-2.5-pro',
      effort: 'low',
      agentId: 'other-agent',
      fullPermissions: true,
      now: t2,
    );
    await repo.finishTurn('t-1', ChatTurnStatus.completed, finishedAt: t2);

    final detail2 = (await repo.getDetail('c-turn-settings')).valueOrNull!;
    expect(
      detail2.turns.first,
      turn1.copyWith(status: ChatTurnStatus.completed, finishedAt: t2),
    );
  });
}
