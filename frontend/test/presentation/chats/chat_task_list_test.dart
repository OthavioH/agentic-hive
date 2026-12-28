import 'package:agentic_hive_frontend/core/attachments/attachment_input_source.dart';
import 'package:agentic_hive_frontend/core/backend/backend_connection.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/agents/agent_providers.dart';
import 'package:agentic_hive_frontend/data/chats/chat_providers.dart';
import 'package:agentic_hive_frontend/data/harnesses/harness_repository_impl.dart';
import 'package:agentic_hive_frontend/data/harnesses/model_catalog_repository_impl.dart';
import 'package:agentic_hive_frontend/data/workspace/workspace_providers.dart';
import 'package:agentic_hive_frontend/domain/agents/agent_repository.dart';
import 'package:agentic_hive_frontend/domain/harnesses/harness_repository.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_repository.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/pages/chat_page.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_attachment_input_source.dart';
import '../../support/fake_backend_session.dart';
import '../../support/fake_chat_repository.dart';
import '../../support/fake_model_catalog_repository.dart';
import '../../support/reduced_motion.dart';

final DateTime _now = DateTime.utc(2026, 12, 27, 12);

void main() {
  late FakeChatRepository repo;
  late FakeAttachmentInputSource inputSource;
  late FakeBackendConnection connection;

  Future<void> mount(WidgetTester tester, {required ChatDetail detail}) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    reduceMotion(tester);
    repo = FakeChatRepository(
      initialDetails: <String, ChatDetail>{detail.chat.id: detail},
    );
    inputSource = FakeAttachmentInputSource();
    connection = FakeBackendConnection(FakeBackendSession());
    addTearDown(repo.dispose);
    addTearDown(inputSource.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backendConnectionProvider.overrideWith(() => connection),
          chatRepositoryProvider.overrideWithValue(repo),
          attachmentInputSourceProvider.overrideWithValue(inputSource),
          workspaceRepositoryProvider.overrideWithValue(_FakeWorkspaceRepo()),
          harnessRepositoryProvider.overrideWithValue(_FakeHarnessRepo()),
          modelCatalogRepositoryProvider.overrideWithValue(
            FakeModelCatalogRepository(),
          ),
          agentRepositoryProvider.overrideWithValue(_FakeAgentRepo()),
        ],
        child: MaterialApp(
          theme: HiveTheme.dark(),
          debugShowCheckedModeBanner: false,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: ChatPage(chatId: detail.chat.id)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows current task and progress above the composer, expands '
      'with finished items struck through, and omits the plan from the '
      'conversation', (tester) async {
    await mount(
      tester,
      detail: _detail(
        status: ChatTurnStatus.running,
        blocks: <ChatBlock>[
          ChatBlock.userMessage(
            id: 'b1',
            sequence: 1,
            createdAt: _now,
            turnId: 't1',
            text: 'Fix the scheduler',
          ),
          ChatBlock.toolCall(
            id: 'b2',
            sequence: 2,
            createdAt: _now,
            turnId: 't1',
            toolCallId: 'tc1',
            title: 'Read scheduler.dart',
            kind: 'read',
            status: 'completed',
          ),
          ChatBlock.plan(
            id: 'b3',
            sequence: 3,
            createdAt: _now,
            turnId: 't1',
            items: const <ChatPlanItem>[
              ChatPlanItem(
                content: 'Inspect scheduler',
                status: ChatPlanItemStatus.completed,
              ),
              ChatPlanItem(
                content: 'Patch cancellation',
                status: ChatPlanItemStatus.inProgress,
              ),
              ChatPlanItem(
                content: 'Run tests',
                status: ChatPlanItemStatus.pending,
              ),
            ],
          ),
          ChatBlock.toolCall(
            id: 'b4',
            sequence: 4,
            createdAt: _now,
            turnId: 't1',
            toolCallId: 'tc2',
            title: 'Edit scheduler.dart',
            kind: 'edit',
            status: 'completed',
          ),
        ],
      ),
    );

    // Task list appears above the composer on one line.
    final taskList = find.byType(HiveTaskList);
    expect(taskList, findsOneWidget);
    expect(
      find.descendant(of: taskList, matching: find.text('Patch cancellation')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: taskList, matching: find.text('1/3')),
      findsOneWidget,
    );
    expect(
      tester.getBottomLeft(taskList).dy,
      lessThanOrEqualTo(tester.getTopLeft(find.byType(HiveChatComposer)).dy),
    );

    // Plan does not appear in the conversation transcript.
    final transcript = find.byType(HiveTranscriptView);
    expect(
      find.descendant(of: transcript, matching: find.text('Plan')),
      findsNothing,
    );
    expect(
      find.descendant(of: transcript, matching: find.text('Inspect scheduler')),
      findsNothing,
    );
    expect(
      find.descendant(
        of: transcript,
        matching: find.text('Patch cancellation'),
      ),
      findsNothing,
    );

    // Tool calls around the plan block stay grouped in one summary line.
    expect(
      find.descendant(
        of: transcript,
        matching: find.text('Edited 1 file · Read 1 file'),
      ),
      findsOneWidget,
    );

    // Expanding shows every task, with completed items struck through.
    await tester.tap(find.descendant(of: taskList, matching: find.text('1/3')));
    await tester.pumpAndSettle();

    final completedFinder = find.descendant(
      of: taskList,
      matching: find.text('Inspect scheduler'),
    );
    expect(completedFinder, findsOneWidget);
    expect(
      tester.widget<Text>(completedFinder).style?.decoration,
      TextDecoration.lineThrough,
    );

    final pendingFinder = find.descendant(
      of: taskList,
      matching: find.text('Run tests'),
    );
    expect(pendingFinder, findsOneWidget);
    expect(tester.widget<Text>(pendingFinder).style?.decoration, isNull);
  });

  testWidgets('disappears when all tasks complete and the turn ends', (
    tester,
  ) async {
    await mount(
      tester,
      detail: _detail(
        status: ChatTurnStatus.running,
        blocks: <ChatBlock>[
          ChatBlock.plan(
            id: 'p1',
            sequence: 1,
            createdAt: _now,
            turnId: 't1',
            items: const <ChatPlanItem>[
              ChatPlanItem(
                content: 'Inspect scheduler',
                status: ChatPlanItemStatus.completed,
              ),
              ChatPlanItem(
                content: 'Run tests',
                status: ChatPlanItemStatus.inProgress,
              ),
            ],
          ),
        ],
      ),
    );

    expect(find.byType(HiveTaskList), findsOneWidget);

    // All tasks complete while turn is still running -> stays visible.
    repo.eventsController.add(
      ChatEventPayload.blockUpserted(
        chatId: 'c1',
        block: ChatBlock.plan(
          id: 'p1',
          sequence: 1,
          createdAt: _now,
          turnId: 't1',
          items: const <ChatPlanItem>[
            ChatPlanItem(
              content: 'Inspect scheduler',
              status: ChatPlanItemStatus.completed,
            ),
            ChatPlanItem(
              content: 'Run tests',
              status: ChatPlanItemStatus.completed,
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(HiveTaskList), findsOneWidget);
    expect(find.text('2/2'), findsOneWidget);

    // Turn ends -> task list disappears.
    repo.eventsController.add(
      ChatEventPayload.turnFinished(
        chatId: 'c1',
        turn: ChatTurn(
          id: 't1',
          chatId: 'c1',
          sequence: 1,
          status: ChatTurnStatus.completed,
          startedAt: _now,
          finishedAt: _now,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(HiveTaskList), findsNothing);

    // Starting a new turn does not revive the finished plan.
    repo.eventsController.add(
      ChatEventPayload.turnStarted(
        chatId: 'c1',
        turn: ChatTurn(
          id: 't2',
          chatId: 'c1',
          sequence: 2,
          status: ChatTurnStatus.running,
          startedAt: _now,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(HiveTaskList), findsNothing);
  });

  testWidgets('stays visible after the turn ends when tasks remain', (
    tester,
  ) async {
    await mount(
      tester,
      detail: _detail(
        status: ChatTurnStatus.running,
        blocks: <ChatBlock>[
          ChatBlock.plan(
            id: 'p1',
            sequence: 1,
            createdAt: _now,
            turnId: 't1',
            items: const <ChatPlanItem>[
              ChatPlanItem(
                content: 'Inspect scheduler',
                status: ChatPlanItemStatus.completed,
              ),
              ChatPlanItem(
                content: 'Run tests',
                status: ChatPlanItemStatus.pending,
              ),
            ],
          ),
        ],
      ),
    );

    repo.eventsController.add(
      ChatEventPayload.turnFinished(
        chatId: 'c1',
        turn: ChatTurn(
          id: 't1',
          chatId: 'c1',
          sequence: 1,
          status: ChatTurnStatus.completed,
          startedAt: _now,
          finishedAt: _now,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(HiveTaskList), findsOneWidget);
    expect(find.text('Run tests'), findsOneWidget);
    expect(find.text('1/2'), findsOneWidget);
  });
}

ChatDetail _detail({
  required ChatTurnStatus status,
  required List<ChatBlock> blocks,
}) => ChatDetail(
  chat: Chat(
    id: 'c1',
    title: 'Scheduler chat',
    harnessId: HarnessId.claudeCode,
    targetKind: ChatTargetKind.scratch,
    targetPath: '/repo',
    fullPermissions: false,
    latestTurnStatus: status,
    createdAt: _now,
    updatedAt: _now,
    lastUsedAt: _now,
  ),
  turns: <ChatTurn>[
    ChatTurn(
      id: 't1',
      chatId: 'c1',
      sequence: 1,
      status: status,
      startedAt: _now,
      finishedAt: status.isActive ? null : _now,
    ),
  ],
  blocks: blocks,
  attachments: const <ChatAttachment>[],
);

final class _FakeWorkspaceRepo implements WorkspaceRepository {
  @override
  Future<Result<List<Workspace>>> listWorkspaces() async =>
      const Success<List<Workspace>>(<Workspace>[]);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeHarnessRepo implements HarnessRepository {
  @override
  Future<Result<List<HarnessInfo>>> getHarnesses() async =>
      Success<List<HarnessInfo>>(<HarnessInfo>[
        HarnessInfo(
          id: HarnessId.claudeCode,
          displayName: 'Claude Code',
          status: HarnessStatus.ready,
          checkedAt: _now,
          adapterStatus: HarnessAdapterStatus.acpInUse,
        ),
      ]);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeAgentRepo implements AgentRepository {
  @override
  Future<Result<List<AgentSummary>>> listAgents({
    DefinitionScope? scope,
  }) async => const Success<List<AgentSummary>>(<AgentSummary>[]);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
