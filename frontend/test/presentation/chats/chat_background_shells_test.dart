import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/chats/chat_providers.dart';
import 'package:agentic_hive_frontend/data/harnesses/model_catalog_repository_impl.dart';
import 'package:agentic_hive_frontend/domain/harnesses/model_catalog_repository.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/active_chat_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_options_provider.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/active_chat_conversation.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_background_shell_dialog.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_chat_repository.dart';
import '../../support/reduced_motion.dart';

void main() {
  final now = DateTime.utc(2026, 12, 27, 10);

  ChatDetail makeDetail({
    List<ChatBlock> blocks = const <ChatBlock>[],
    List<ChatBackgroundShell> backgroundShells = const <ChatBackgroundShell>[],
  }) => ChatDetail(
    chat: Chat(
      id: 'c1',
      title: 'Test chat',
      targetKind: ChatTargetKind.scratch,
      targetPath: '/tmp/c1',
      harnessId: HarnessId.claudeCode,
      fullPermissions: false,
      createdAt: now,
      updatedAt: now,
      lastUsedAt: now,
    ),
    turns: const <ChatTurn>[],
    blocks: blocks,
    attachments: const <ChatAttachment>[],
    backgroundShells: backgroundShells,
  );

  Future<void> mountConversation(
    WidgetTester tester, {
    required FakeChatRepository repo,
    bool offline = false,
  }) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    reduceMotion(tester);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          chatRepositoryProvider.overrideWithValue(repo),
          chatOptionsProvider().overrideWith(
            (ref) async => const ChatOptions(
              availableHarnesses: <HarnessInfo>[],
              unavailableHarnesses: <HarnessInfo>[],
              agents: <AgentSummary>[],
            ),
          ),
          modelCatalogRepositoryProvider.overrideWithValue(
            const _FakeModelCatalogRepository(),
          ),
        ],
        child: MaterialApp(
          theme: HiveTheme.dark(),
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                final active = ref
                    .watch(activeChatControllerProvider('c1'))
                    .asData
                    ?.value;
                if (active == null) return const SizedBox.shrink();
                return LayoutBuilder(
                  builder: (context, constraints) => ActiveChatConversation(
                    state: active,
                    workspace: null,
                    offline: offline,
                    constraints: constraints,
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('hides pill when no background shells are running', (
    tester,
  ) async {
    final repo = FakeChatRepository(initialDetails: {'c1': makeDetail()});
    addTearDown(repo.dispose);

    await mountConversation(tester, repo: repo);

    expect(find.byKey(const Key('chat_background_shells_pill')), findsNothing);
    expect(find.textContaining('Move to background'), findsNothing);
  });

  testWidgets(
    'pill counts running shells, expands list with elapsed time and Stop, '
    'opens full command and live output, and shows finish divider',
    (tester) async {
      const elapsedSeconds = 42;
      const dialogPumpMs = 300;
      final startedAt = DateTime.now().toUtc().subtract(
        const Duration(seconds: elapsedSeconds),
      );
      final shell = ChatBackgroundShell(
        id: 'task-1',
        name: 'Run dev server',
        command: 'npm run dev -- --port 3000',
        status: ChatBackgroundShellStatus.running,
        startedAt: startedAt,
        output: 'starting...\n',
      );
      final repo = FakeChatRepository(
        initialDetails: {
          'c1': makeDetail(backgroundShells: <ChatBackgroundShell>[shell]),
        },
      );
      addTearDown(repo.dispose);

      await mountConversation(tester, repo: repo);

      // Pill counts running shells above composer.
      expect(
        find.byKey(const Key('chat_background_shells_pill')),
        findsOneWidget,
      );
      expect(find.text('1 background shell'), findsOneWidget);
      // No adapter moves a command to the background (docs/research), so
      // the action stays hidden even with a running shell.
      expect(find.textContaining('Move to background'), findsNothing);
      expect(
        find.byKey(const Key('chat_background_shells_list')),
        findsNothing,
      );

      // Tapping the pill expands the list with elapsed time and Stop.
      await tester.tap(find.byKey(const Key('chat_background_shells_pill')));
      await tester.pump();

      expect(
        find.byKey(const Key('chat_background_shells_list')),
        findsOneWidget,
      );
      expect(find.text('Run dev server'), findsOneWidget);
      expect(find.text('npm run dev -- --port 3000'), findsOneWidget);
      expect(
        find.byKey(const Key('chat_background_shell_stop:task-1')),
        findsOneWidget,
      );

      // Opening the shell shows full command and live output.
      await tester.tap(
        find.byKey(const Key('chat_background_shell_row:task-1')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: dialogPumpMs));

      expect(
        find.byKey(const Key('chat_background_shell_dialog:task-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('chat_background_shell_command:task-1')),
        findsOneWidget,
      );
      expect(find.text('starting...'), findsOneWidget);

      // Live output delta streams into the open dialog.
      repo.eventsController.add(
        const ChatEventPayload.backgroundShellOutputDelta(
          chatId: 'c1',
          shellId: 'task-1',
          text: 'ready on :3000\n',
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('ready on :3000'), findsOneWidget);

      // Stopping from the dialog calls the repository and updates status.
      await tester.tap(
        find.byKey(const Key('chat_background_shell_dialog_stop:task-1')),
      );
      await tester.pump();

      expect(repo.stopBackgroundShellCalls, [
        (chatId: 'c1', shellId: 'task-1'),
      ]);
      expect(find.text('Stopped'), findsOneWidget);

      // Close dialog.
      await tester.tap(find.text('Close'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: dialogPumpMs));

      // Pill hides once no shells are running.
      expect(
        find.byKey(const Key('chat_background_shells_pill')),
        findsNothing,
      );

      // Finish divider appears in the conversation.
      repo.eventsController.add(
        ChatEventPayload.blockUpserted(
          chatId: 'c1',
          block: ChatBlock.divider(
            id: 'div-1',
            sequence: 1,
            createdAt: now,
            kind: ChatDividerKind.backgroundShellStopped,
            label: 'Run dev server',
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(
        find.text('Background shell stopped · Run dev server'),
        findsOneWidget,
      );
    },
  );

  test('formatBackgroundShellElapsed formats seconds, minutes, and hours', () {
    final start = DateTime.utc(2026, 12, 27, 10);
    expect(
      formatBackgroundShellElapsed(
        start,
        now: DateTime.utc(2026, 12, 27, 10, 0, 7),
      ),
      '7s',
    );
    expect(
      formatBackgroundShellElapsed(
        start,
        now: DateTime.utc(2026, 12, 27, 10, 2, 5),
      ),
      '2m 05s',
    );
    expect(
      formatBackgroundShellElapsed(
        start,
        now: DateTime.utc(2026, 12, 27, 11, 3, 9),
      ),
      '1h 03m 09s',
    );
  });
}

final class _FakeModelCatalogRepository implements ModelCatalogRepository {
  const new();

  @override
  Future<Result<ModelCatalogResponse>> read(
    String nodeType, {
    required bool refresh,
  }) async => const Success<ModelCatalogResponse>(
    ModelCatalogAvailable(
      catalog: ModelCatalog(
        nodeType: 'harness.claude_code',
        models: <CatalogModel>[],
      ),
    ),
  );

  @override
  Future<Result<ModelEffortsResponse>> readEfforts(
    String nodeType,
    String modelId,
  ) async => Success<ModelEffortsResponse>(
    ModelEffortsAvailable(nodeType: nodeType, modelId: modelId),
  );
}
