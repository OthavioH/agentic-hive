import 'dart:async';

import 'package:agentic_hive_frontend/core/backend/backend_client.dart';
import 'package:agentic_hive_frontend/core/backend/backend_client_provider.dart';
import 'package:agentic_hive_frontend/core/backend/backend_web_socket_session.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/agents/agent_providers.dart';
import 'package:agentic_hive_frontend/data/chats/chat_providers.dart';
import 'package:agentic_hive_frontend/data/harnesses/harness_repository_impl.dart';
import 'package:agentic_hive_frontend/data/harnesses/model_catalog_repository_impl.dart';
import 'package:agentic_hive_frontend/data/workspace/workspace_providers.dart';
import 'package:agentic_hive_frontend/domain/agents/agent_repository.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_repository.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_selection_store.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/pages/chat_page.dart';
import 'package:agentic_hive_frontend/presentation/harnesses/controllers/mcp_sign_in_controller.dart';
import 'package:agentic_hive_frontend/presentation/harnesses/pages/harnesses_page.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_chat_repository.dart';
import '../../support/fake_model_catalog_repository.dart';
import '../../support/reduced_motion.dart';
import 'scripted_harness_repository.dart';

Widget _wrapHarnesses(ThemeData theme) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: theme,
  home: const Scaffold(body: HarnessesPage()),
);

void main() {
  final now = DateTime.utc(2026, 12, 27, 15);
  const desktop = Size(1280, 960);

  group('McpSignInController', () {
    test(
      'keeps terminal WS update when stale 202 HTTP response arrives late',
      () async {
        final repo = ScriptedHarnessRepository();
        final pendingStart = Completer<Result<McpSignInState>>();
        repo.pendingStartSignIn = pendingStart;
        addTearDown(repo.dispose);

        final container = ProviderContainer.test(
          overrides: [harnessRepositoryProvider.overrideWithValue(repo)],
        );
        final sub = container.listen(
          mcpSignInControllerProvider(HarnessId.claudeCode),
          (_, _) {},
        );
        addTearDown(sub.close);
        await container.read(
          mcpSignInControllerProvider(HarnessId.claudeCode).future,
        );

        final startFuture = container
            .read(mcpSignInControllerProvider(HarnessId.claudeCode).notifier)
            .startSignIn('docs');

        repo.signInUpdates.add(
          McpSignInState(
            sessionId: 'sess-race',
            harnessId: HarnessId.claudeCode,
            serverName: 'docs',
            status: McpSignInStatus.succeeded,
            startedAt: now,
            finishedAt: now,
          ),
        );
        await pumpEventQueue();

        pendingStart.complete(
          Success(
            McpSignInState(
              sessionId: 'sess-race',
              harnessId: HarnessId.claudeCode,
              serverName: 'docs',
              status: McpSignInStatus.inProgress,
              startedAt: now,
            ),
          ),
        );
        await startFuture;

        final state = container
            .read(mcpSignInControllerProvider(HarnessId.claudeCode))
            .asData!
            .value
            .states['docs']!;
        expect(state.status, McpSignInStatus.succeeded);
      },
    );
  });

  group('HarnessesPage MCP sign-in', () {
    for (final themeCase in <({String name, ThemeData Function() theme})>[
      (name: 'dark', theme: HiveTheme.dark),
      (name: 'light', theme: HiveTheme.light),
    ]) {
      testWidgets(
        'sign-in, cancel, failure, cancelUncertain, success, and unsupported '
        '(${themeCase.name})',
        (tester) async {
          await tester.binding.setSurfaceSize(desktop);
          reduceMotion(tester);
          addTearDown(() => tester.binding.setSurfaceSize(null));

          final repo = ScriptedHarnessRepository()
            ..getResult = Success(<HarnessInfo>[
              harnessWith(),
              harnessWith(
                id: HarnessId.antigravity,
                executablePath: '/usr/local/bin/agy',
              ),
            ])
            ..mcpServersByHarness = <HarnessId, HarnessMcpConfigListResponse>{
              HarnessId.claudeCode: const HarnessMcpConfigListResponse(
                harnessId: HarnessId.claudeCode,
                supported: true,
                reach: McpServerReach.allFolders,
                supportsSignIn: true,
                supportedTransports: <McpServerTransport>[
                  McpServerTransport.stdio,
                  McpServerTransport.http,
                ],
                servers: <McpServerConfig>[
                  McpServerConfig(
                    name: 'local-stdio',
                    transport: McpServerTransport.stdio,
                    enabled: true,
                    command: 'node',
                  ),
                  McpServerConfig(
                    name: 'docs',
                    transport: McpServerTransport.http,
                    enabled: true,
                    host: 'https://docs.example.com',
                    urlMasked: true,
                  ),
                ],
              ),
              HarnessId.antigravity: const HarnessMcpConfigListResponse(
                harnessId: HarnessId.antigravity,
                supported: true,
                reach: McpServerReach.allFolders,
                signInInstructions:
                    'Antigravity CLI has no MCP sign-in command. Sign in '
                    'directly in Antigravity.',
                supportedTransports: <McpServerTransport>[
                  McpServerTransport.stdio,
                  McpServerTransport.http,
                ],
                servers: <McpServerConfig>[
                  McpServerConfig(
                    name: 'agy-remote',
                    transport: McpServerTransport.http,
                    enabled: true,
                    host: 'https://agy.example.com',
                    urlMasked: true,
                  ),
                ],
              ),
            };
          addTearDown(repo.dispose);

          await tester.pumpWidget(
            ProviderScope(
              overrides: [harnessRepositoryProvider.overrideWithValue(repo)],
              child: _wrapHarnesses(themeCase.theme()),
            ),
          );
          await tester.pumpAndSettle();

          // Stdio server does not show Sign in; remote server does.
          expect(
            find.byKey(
              const ValueKey<String>(
                'harness_mcp_sign_in_claude_code_local-stdio',
              ),
            ),
            findsNothing,
          );
          expect(
            find.byKey(
              const ValueKey<String>('harness_mcp_sign_in_claude_code_docs'),
            ),
            findsOneWidget,
          );
          // Unsupported harness explains honestly without a Sign in button.
          expect(
            find.byKey(
              const ValueKey<String>(
                'harness_mcp_sign_in_antigravity_agy-remote',
              ),
            ),
            findsNothing,
          );
          expect(
            find.byKey(
              const ValueKey<String>(
                'harness_mcp_sign_in_unsupported_antigravity',
              ),
            ),
            findsOneWidget,
          );
          expect(
            find.textContaining('Antigravity CLI has no MCP sign-in command'),
            findsOneWidget,
          );

          // Start sign-in -> inProgress + Cancel, Edit/Remove disabled.
          repo.nextStartSignInResult = Success(
            McpSignInState(
              sessionId: 's1',
              harnessId: HarnessId.claudeCode,
              serverName: 'docs',
              status: McpSignInStatus.inProgress,
              startedAt: now,
            ),
          );
          await tester.tap(
            find.byKey(
              const ValueKey<String>('harness_mcp_sign_in_claude_code_docs'),
            ),
          );
          await tester.pump();
          await tester.pump();

          expect(repo.startSignInCalls, hasLength(1));
          expect(find.text('Waiting for browser sign-in...'), findsOneWidget);
          expect(
            tester
                .widget<HiveIconButton>(
                  find.byKey(
                    const ValueKey<String>('harness_mcp_edit_claude_code_docs'),
                  ),
                )
                .onPressed,
            isNull,
          );

          // Cancel -> cancelled.
          final pendingCancel = Completer<Result<McpSignInState>>();
          repo.pendingCancelSignIn = pendingCancel;
          await tester.tap(
            find.byKey(
              const ValueKey<String>(
                'harness_mcp_claude_code_sign_in_cancel_docs',
              ),
            ),
          );
          await tester.pump();
          expect(find.text('Stopping sign-in...'), findsOneWidget);
          pendingCancel.complete(
            Success(
              McpSignInState(
                sessionId: 's1',
                harnessId: HarnessId.claudeCode,
                serverName: 'docs',
                status: McpSignInStatus.cancelled,
                startedAt: now,
                finishedAt: now,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Sign-in cancelled.'), findsOneWidget);
          expect(
            find.byKey(
              const ValueKey<String>('harness_mcp_sign_in_claude_code_docs'),
            ),
            findsOneWidget,
          );

          // Failure shows banner and keeps Sign in available.
          repo.signInUpdates.add(
            McpSignInState(
              sessionId: 's2',
              harnessId: HarnessId.claudeCode,
              serverName: 'docs',
              status: McpSignInStatus.failed,
              startedAt: now,
              finishedAt: now,
              message: 'Sign-in was denied or cancelled in the browser.',
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.text('Sign-in was denied or cancelled in the browser.'),
            findsOneWidget,
          );

          // Cancel uncertain shows warning banner.
          repo.signInUpdates.add(
            McpSignInState(
              sessionId: 's3',
              harnessId: HarnessId.claudeCode,
              serverName: 'docs',
              status: McpSignInStatus.cancelUncertain,
              startedAt: now,
              finishedAt: now,
              message: 'Could not confirm that the sign-in process stopped.',
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.text('Could not confirm that the sign-in process stopped.'),
            findsOneWidget,
          );

          // Transition from active -> succeeded shows success state and toast.
          repo.signInUpdates
            ..add(
              McpSignInState(
                sessionId: 's4',
                harnessId: HarnessId.claudeCode,
                serverName: 'docs',
                status: McpSignInStatus.inProgress,
                startedAt: now,
              ),
            )
            ..add(
              McpSignInState(
                sessionId: 's4',
                harnessId: HarnessId.claudeCode,
                serverName: 'docs',
                status: McpSignInStatus.succeeded,
                startedAt: now,
                finishedAt: now,
              ),
            );
          await tester.pumpAndSettle();
          expect(find.text('Signed in to docs.'), findsAtLeastNWidgets(1));
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group('Tools dialog MCP sign-in', () {
    testWidgets(
      'starts sign-in with chatId, refreshes MCP list on success, and explains '
      'unsupported harness',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        reduceMotion(tester);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final detail = ChatDetail(
          chat: Chat(
            id: 'c1',
            title: 'OAuth chat',
            workspaceId: 'ws-1',
            targetKind: ChatTargetKind.primaryCheckout,
            targetPath: '/tmp/ws1',
            harnessId: HarnessId.claudeCode,
            fullPermissions: false,
            createdAt: now,
            updatedAt: now,
            lastUsedAt: now,
          ),
          turns: const <ChatTurn>[],
          blocks: const <ChatBlock>[],
          attachments: const <ChatAttachment>[],
        );
        final chatRepo =
            FakeChatRepository(
                initialChats: <Chat>[detail.chat],
                initialDetails: <String, ChatDetail>{'c1': detail},
              )
              ..mcpServersByChat['c1'] = const HarnessMcpServersResponse(
                harnessId: HarnessId.claudeCode,
                defaultReach: McpServerReach.thisFolder,
                supported: true,
                supportsSignIn: true,
                servers: <McpServerInfo>[
                  McpServerInfo(
                    name: 'oauth-api',
                    status: McpServerStatus.waitingForSignIn,
                    enabled: true,
                    reach: McpServerReach.thisFolder,
                    transport: McpServerTransport.http,
                    host: 'https://auth.example.com',
                    reason: 'Sign in required.',
                  ),
                ],
              );
        final harnessRepo = ScriptedHarnessRepository()
          ..getResult = Success(<HarnessInfo>[
            HarnessInfo(
              id: HarnessId.claudeCode,
              displayName: 'Claude Code',
              status: HarnessStatus.ready,
              checkedAt: now,
              adapterStatus: HarnessAdapterStatus.acpInUse,
            ),
          ])
          ..nextStartSignInResult = Success(
            McpSignInState(
              sessionId: 's-chat-1',
              harnessId: HarnessId.claudeCode,
              serverName: 'oauth-api',
              status: McpSignInStatus.inProgress,
              startedAt: now,
            ),
          );
        addTearDown(chatRepo.dispose);
        addTearDown(harnessRepo.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              backendClientProvider.overrideWithValue(_FakeBackendClient()),
              chatRepositoryProvider.overrideWithValue(chatRepo),
              workspaceRepositoryProvider.overrideWithValue(
                _FakeWorkspaceRepo(<Workspace>[
                  Workspace(
                    id: 'ws-1',
                    name: 'Workspace One',
                    rootPath: '/tmp/ws1',
                    isGit: true,
                    createdAt: now,
                    updatedAt: now,
                  ),
                ]),
              ),
              workspaceSelectionStoreProvider.overrideWithValue(
                _FakeSelectionStore('ws-1'),
              ),
              harnessRepositoryProvider.overrideWithValue(harnessRepo),
              agentRepositoryProvider.overrideWithValue(_FakeAgentRepo()),
              modelCatalogRepositoryProvider.overrideWithValue(
                FakeModelCatalogRepository(),
              ),
            ],
            child: MaterialApp(
              theme: HiveTheme.dark(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const Scaffold(body: ChatPage(chatId: 'c1')),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('chat_header_tools')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('chat_mcp_sign_in_oauth-api')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('chat_mcp_sign_in_oauth-api')),
        );
        await tester.pumpAndSettle();

        expect(harnessRepo.startSignInCalls.single.chatId, 'c1');
        expect(harnessRepo.startSignInCalls.single.name, 'oauth-api');
        expect(find.text('Waiting for browser sign-in...'), findsOneWidget);

        // Simulate successful browser sign-in -> list refreshes to Connected.
        chatRepo.mcpServersByChat['c1'] = const HarnessMcpServersResponse(
          harnessId: HarnessId.claudeCode,
          defaultReach: McpServerReach.thisFolder,
          supported: true,
          supportsSignIn: true,
          servers: <McpServerInfo>[
            McpServerInfo(
              name: 'oauth-api',
              status: McpServerStatus.connected,
              enabled: true,
              reach: McpServerReach.thisFolder,
              transport: McpServerTransport.http,
              host: 'https://auth.example.com',
            ),
          ],
        );
        harnessRepo.signInUpdates.add(
          McpSignInState(
            sessionId: 's-chat-1',
            harnessId: HarnessId.claudeCode,
            serverName: 'oauth-api',
            status: McpSignInStatus.succeeded,
            startedAt: now,
            finishedAt: now,
          ),
        );
        await tester.pumpAndSettle();

        expect(chatRepo.listMcpServersCalls.length, greaterThanOrEqualTo(2));
        expect(find.text('Connected'), findsOneWidget);
      },
    );

    testWidgets('Tools dialog explains unsupported sign-in for Antigravity', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      reduceMotion(tester);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final detail = ChatDetail(
        chat: Chat(
          id: 'c2',
          title: 'Antigravity chat',
          workspaceId: 'ws-1',
          targetKind: ChatTargetKind.primaryCheckout,
          targetPath: '/tmp/ws1',
          harnessId: HarnessId.antigravity,
          fullPermissions: false,
          createdAt: now,
          updatedAt: now,
          lastUsedAt: now,
        ),
        turns: const <ChatTurn>[],
        blocks: const <ChatBlock>[],
        attachments: const <ChatAttachment>[],
      );
      final chatRepo =
          FakeChatRepository(
              initialChats: <Chat>[detail.chat],
              initialDetails: <String, ChatDetail>{'c2': detail},
            )
            ..mcpServersByChat['c2'] = const HarnessMcpServersResponse(
              harnessId: HarnessId.antigravity,
              defaultReach: McpServerReach.allFolders,
              supported: true,
              signInInstructions:
                  'Antigravity CLI has no MCP sign-in command. '
                  'Sign in directly in Antigravity.',
              servers: <McpServerInfo>[
                McpServerInfo(
                  name: 'agy-oauth',
                  status: McpServerStatus.waitingForSignIn,
                  enabled: true,
                  reach: McpServerReach.allFolders,
                  transport: McpServerTransport.http,
                  host: 'https://agy.example.com',
                  reason: 'Sign in required.',
                ),
              ],
            );
      final harnessRepo = ScriptedHarnessRepository()
        ..getResult = Success(<HarnessInfo>[
          HarnessInfo(
            id: HarnessId.antigravity,
            displayName: 'Antigravity',
            status: HarnessStatus.ready,
            checkedAt: now,
            adapterStatus: HarnessAdapterStatus.acpInUse,
          ),
        ]);
      addTearDown(chatRepo.dispose);
      addTearDown(harnessRepo.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            backendClientProvider.overrideWithValue(_FakeBackendClient()),
            chatRepositoryProvider.overrideWithValue(chatRepo),
            workspaceRepositoryProvider.overrideWithValue(
              _FakeWorkspaceRepo(<Workspace>[
                Workspace(
                  id: 'ws-1',
                  name: 'Workspace One',
                  rootPath: '/tmp/ws1',
                  isGit: true,
                  createdAt: now,
                  updatedAt: now,
                ),
              ]),
            ),
            workspaceSelectionStoreProvider.overrideWithValue(
              _FakeSelectionStore('ws-1'),
            ),
            harnessRepositoryProvider.overrideWithValue(harnessRepo),
            agentRepositoryProvider.overrideWithValue(_FakeAgentRepo()),
            modelCatalogRepositoryProvider.overrideWithValue(
              FakeModelCatalogRepository(),
            ),
          ],
          child: MaterialApp(
            theme: HiveTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: ChatPage(chatId: 'c2')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('chat_header_tools')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('chat_mcp_sign_in_agy-oauth')),
        findsNothing,
      );
      expect(
        find.byKey(
          const ValueKey<String>('chat_mcp_sign_in_unsupported_agy-oauth'),
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('Antigravity CLI has no MCP sign-in command'),
        findsOneWidget,
      );
    });
  });
}

final class _FakeBackendClient implements BackendClient {
  @override
  Future<Result<StatusResponse>> checkStatus() async => const Success(
    StatusResponse(
      status: BackendStatus.ok,
      version: '0.1.0',
      uptimeSeconds: 10,
      dataDir: '/tmp/hive',
      database: DatabaseStatus(ok: true, schemaVersion: 1),
    ),
  );

  @override
  Future<Result<BackendWebSocketSession>> connectWebSocket() async =>
      Success<BackendWebSocketSession>(_FakeWebSocketSession());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeWebSocketSession implements BackendWebSocketSession {
  final StreamController<WsEnvelope> _messages =
      StreamController<WsEnvelope>.broadcast();
  final Completer<void> _done = Completer<void>();

  @override
  ServerHelloPayload get serverHello => const ServerHelloPayload(
    serverVersion: '0.1.0',
    protocolVersion: wsProtocolVersion,
  );

  @override
  Stream<WsEnvelope> get messages => _messages.stream;

  @override
  Future<void> get done => _done.future;

  @override
  bool get isClosed => false;

  @override
  Future<Result<void>> send(WsEnvelope envelope) async =>
      const Success<void>(null);

  @override
  Future<void> close([int? code, String? reason]) async {}
}

final class _FakeWorkspaceRepo implements WorkspaceRepository {
  new(this._workspaces);
  final List<Workspace> _workspaces;

  @override
  Future<Result<List<Workspace>>> listWorkspaces() async =>
      Success<List<Workspace>>(_workspaces);

  @override
  Future<Result<List<Worktree>>> listWorktrees(String workspaceId) async =>
      const Success<List<Worktree>>(<Worktree>[]);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeSelectionStore implements WorkspaceSelectionStore {
  new(this._id);
  final String? _id;

  @override
  Future<String?> load() async => _id;

  @override
  Future<void> save(String? workspaceId) async {}
}

final class _FakeAgentRepo implements AgentRepository {
  @override
  Future<Result<List<AgentSummary>>> listAgents({
    DefinitionScope? scope,
  }) async => const Success<List<AgentSummary>>(<AgentSummary>[]);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
