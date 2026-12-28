import 'dart:async';

import 'package:agentic_hive_frontend/core/di/use_case_providers.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/get_chat_attachment.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/get_tool_call_image.dart';
import 'package:agentic_hive_frontend/domain/subagents/subagent_repository.dart';
import 'package:agentic_hive_frontend/domain/subagents/use_cases/answer_subagent_permission.dart';
import 'package:agentic_hive_frontend/domain/subagents/use_cases/get_subagent.dart';
import 'package:agentic_hive_frontend/domain/subagents/use_cases/list_run_subagents.dart';
import 'package:agentic_hive_frontend/domain/subagents/use_cases/stop_subagent.dart';
import 'package:agentic_hive_frontend/domain/subagents/use_cases/watch_subagent_events.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_transcript.dart';
import 'package:agentic_hive_frontend/presentation/subagents/widgets/chat_subagents_bar.dart';
import 'package:agentic_hive_frontend/presentation/subagents/widgets/run_node_subagents_section.dart';
import 'package:agentic_hive_frontend/presentation/subagents/widgets/subagent_session_panel.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_chat_repository.dart';

void main() {
  final now = DateTime.utc(2026, 12, 28, 12);

  Subagent makeSubagent({
    required String id,
    required String name,
    required SubagentStatus status,
    String? model,
    String? effort,
    String? agentId,
    String? branch,
  }) => Subagent(
    id: id,
    ownerKind: SubagentOwnerKind.chat,
    chatId: 'chat-1',
    name: name,
    task: 'Do work',
    harnessId: HarnessId.codex,
    model: model,
    effort: effort,
    agentId: agentId,
    fullPermissions: false,
    targetPath: '/repo',
    worktreePath: branch == null ? null : '/repo/wt/$id',
    worktreeBranch: branch,
    status: status,
    createdAt: now,
    updatedAt: now,
  );

  Widget wrapApp(
    Widget child, {
    ThemeData? theme,
    List<Override> overrides = const [],
  }) => ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: theme ?? HiveTheme.dark(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: child),
    ),
  );

  group('ChatSubagentsBar', () {
    testWidgets(
      'renders wrapping chips with robot icon, name, status, and semantics',
      (tester) async {
        String? selected;
        final subagents = [
          makeSubagent(
            id: 's1',
            name: 'worker-a',
            status: SubagentStatus.running,
          ),
          makeSubagent(
            id: 's2',
            name: 'worker-b',
            status: SubagentStatus.finished,
          ),
          makeSubagent(
            id: 's3',
            name: 'worker-c',
            status: SubagentStatus.failed,
          ),
          makeSubagent(
            id: 's4',
            name: 'worker-d',
            status: SubagentStatus.cancelled,
          ),
        ];

        for (final theme in [HiveTheme.dark(), HiveTheme.light()]) {
          await tester.pumpWidget(
            wrapApp(
              Builder(
                builder: (context) => SizedBox(
                  width: context.hiveSpacing.space8 * 6,
                  child: ChatSubagentsBar(
                    subagents: subagents,
                    selectedSubagentId: 's1',
                    onSelect: (id) => selected = id,
                  ),
                ),
              ),
              theme: theme,
            ),
          );

          expect(find.byType(Wrap), findsOneWidget);
          expect(find.text('worker-a'), findsOneWidget);
          expect(find.text('Running'), findsOneWidget);
          expect(find.text('Finished'), findsOneWidget);
          expect(find.text('Failed'), findsOneWidget);
          expect(find.text('Cancelled'), findsOneWidget);

          await tester.tap(find.byKey(const Key('chat_subagent_chip:s2')));
          expect(selected, equals('s2'));
        }
      },
    );

    testWidgets('chip is a labelled button that opens from the keyboard', (
      tester,
    ) async {
      String? selected;
      await tester.pumpWidget(
        wrapApp(
          ChatSubagentsBar(
            subagents: [
              makeSubagent(
                id: 's1',
                name: 'worker-a',
                status: SubagentStatus.running,
              ),
            ],
            selectedSubagentId: null,
            onSelect: (id) => selected = id,
          ),
        ),
      );

      expect(find.bySemanticsLabel(RegExp('worker-a')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(selected, equals('s1'));
    });
  });

  group('SubagentStartedRow', () {
    testWidgets('shows name, harness, model, effort, agent and branch', (
      tester,
    ) async {
      final repo = FakeChatRepository();
      addTearDown(repo.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: HiveTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ChatTranscript(
              detail: ChatDetail(
                chat: Chat(
                  id: 'chat-1',
                  title: 'Chat',
                  targetKind: ChatTargetKind.scratch,
                  targetPath: '/tmp/chat-1',
                  harnessId: HarnessId.claudeCode,
                  fullPermissions: false,
                  createdAt: now,
                  updatedAt: now,
                  lastUsedAt: now,
                ),
                turns: <ChatTurn>[
                  ChatTurn(
                    id: 't1',
                    chatId: 'chat-1',
                    sequence: 1,
                    status: ChatTurnStatus.completed,
                    startedAt: now,
                    finishedAt: now,
                  ),
                ],
                blocks: <ChatBlock>[
                  ChatBlock.subagentStarted(
                    id: 'start-1',
                    sequence: 1,
                    createdAt: now,
                    turnId: 't1',
                    subagentId: 's1',
                    name: 'worker-a',
                    harnessId: HarnessId.codex,
                    effort: 'high',
                    branch: 'subagent/worker-a-1',
                  ),
                ],
                attachments: const <ChatAttachment>[],
              ),
              pendingPermissions:
                  const <String, ChatEventPermissionRequested>{},
              pendingQuestions: const <String, ChatEventQuestionRequested>{},
              getAttachment: GetChatAttachment(repo),
              getToolCallImage: GetToolCallImage(repo),
              onRetry: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('chat_subagent_started:s1')), findsOneWidget);
      expect(find.text('Started subagent worker-a'), findsOneWidget);
      expect(find.textContaining('Codex'), findsOneWidget);
      expect(find.textContaining('high'), findsOneWidget);
      expect(find.textContaining('subagent/worker-a-1'), findsOneWidget);
    });
  });

  group('SubagentSessionPanel', () {
    testWidgets(
      'shows live read-only transcript, Stop while running, closes on Escape',
      (tester) async {
        final events = StreamController<SubagentEventPayload>.broadcast();
        addTearDown(events.close);
        var stopped = false;
        var closed = false;

        final runningSub = makeSubagent(
          id: 's1',
          name: 'codex-worker',
          status: SubagentStatus.running,
          model: 'gpt-5.4',
          branch: 'subagent/codex-worker-1',
        );
        final repo = _FakeSubagentRepository(
          detail: SubagentDetail(
            subagent: runningSub,
            blocks: [
              ChatBlock.agentMessage(
                id: 'b1',
                sequence: 1,
                createdAt: now,
                markdown: 'Inspecting files...',
              ),
            ],
          ),
          events: events.stream,
          onStop: (id) async {
            stopped = true;
            final cancelled = runningSub.copyWith(
              status: SubagentStatus.cancelled,
            );
            events.add(SubagentEventPayload.upserted(subagent: cancelled));
            return Success(cancelled);
          },
        );

        await tester.pumpWidget(
          wrapApp(
            Builder(
              builder: (context) => SizedBox(
                width: context.hiveSpacing.space8 * 8,
                height: context.hiveSpacing.space8 * 9,
                child: SubagentSessionPanel(
                  subagentId: 's1',
                  offline: false,
                  onClose: () => closed = true,
                ),
              ),
            ),
            overrides: [
              getSubagentProvider.overrideWithValue(GetSubagent(repo)),
              stopSubagentProvider.overrideWithValue(StopSubagent(repo)),
              answerSubagentPermissionProvider.overrideWithValue(
                AnswerSubagentPermission(repo),
              ),
              watchSubagentEventsProvider.overrideWithValue(
                WatchSubagentEvents(repo),
              ),
              listRunSubagentsProvider.overrideWithValue(
                ListRunSubagents(repo),
              ),
            ],
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(find.text('codex-worker'), findsOneWidget);
        expect(find.textContaining('Inspecting files...'), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
        expect(
          find.byKey(const Key('subagent_session_stop:s1')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('subagent_session_stop:s1')));
        await tester.pump();
        await tester.pump();
        expect(stopped, isTrue);
        expect(find.byKey(const Key('subagent_session_stop:s1')), findsNothing);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(closed, isTrue);
      },
    );
  });

  group('RunNodeSubagentsSection', () {
    testWidgets('renders nothing when empty and shows rows when present', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapApp(
          RunNodeSubagentsSection(
            subagents: const <Subagent>[],
            onSelect: (_) {},
          ),
        ),
      );
      expect(find.byKey(const Key('run_node_subagents_section')), findsNothing);

      String? opened;
      await tester.pumpWidget(
        wrapApp(
          RunNodeSubagentsSection(
            subagents: [
              makeSubagent(
                id: 's-run',
                name: 'audit-bot',
                status: SubagentStatus.finished,
                branch: 'subagent/audit-bot-1',
              ),
            ],
            onSelect: (id) => opened = id,
          ),
        ),
      );

      expect(
        find.byKey(const Key('run_node_subagents_section')),
        findsOneWidget,
      );
      expect(find.text('Subagents'), findsOneWidget);
      expect(find.text('audit-bot'), findsOneWidget);
      expect(find.textContaining('subagent/audit-bot-1'), findsOneWidget);

      await tester.tap(find.byKey(const Key('run_node_subagent_row:s-run')));
      expect(opened, equals('s-run'));
    });
  });
}

final class _FakeSubagentRepository implements SubagentRepository {
  const new({required this.detail, required this.events, required this.onStop});

  final SubagentDetail detail;
  final Stream<SubagentEventPayload> events;
  final Future<Result<Subagent>> Function(String id) onStop;

  @override
  Future<Result<SubagentDetail>> getSubagent(String id) async =>
      Success(detail);

  @override
  Future<Result<List<Subagent>>> listRunSubagents(
    String runId, {
    String? nodeId,
    int? attempt,
  }) async => Success([detail.subagent]);

  @override
  Future<Result<Subagent>> stopSubagent(String id) => onStop(id);

  @override
  Future<Result<void>> answerPermission(
    String id,
    String requestId,
    String optionId,
  ) async => const Success<void>(null);

  @override
  Stream<SubagentEventPayload> watchEvents() => events;
}
