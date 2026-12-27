@Tags(<String>['skip_very_good_optimization'])
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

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
import 'package:agentic_hive_frontend/presentation/harnesses/pages/harnesses_page.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../support/fake_chat_repository.dart';
import '../../support/fake_model_catalog_repository.dart';
import '../../support/reduced_motion.dart';
import 'scripted_harness_repository.dart';

const String _envCaptureDir = String.fromEnvironment('HIVE_CAPTURE_DIR');
const ValueKey<String> _boundaryKey = ValueKey<String>(
  'mcp_sign_in_gallery_boundary',
);
final DateTime _now = DateTime.utc(2026, 12, 27, 15);

Future<void> _loadFonts() async {
  const fonts = <String, String>{
    'BricolageGrotesque':
        'assets/fonts/bricolage_grotesque/BricolageGrotesque-Variable.ttf',
    'Geist': 'assets/fonts/geist/Geist-Variable.ttf',
    'GeistMono': 'assets/fonts/geist_mono/GeistMono-Variable.ttf',
  };
  for (final entry in fonts.entries) {
    final bytes = await File('../design_system/${entry.value}').readAsBytes();
    final loader = FontLoader('packages/design_system/${entry.key}')
      ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
    await loader.load();
  }
}

Future<void> _capture(WidgetTester tester, String fileName) async {
  if (_envCaptureDir.isEmpty) return;
  Directory(_envCaptureDir).createSync(recursive: true);
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_boundaryKey),
  );
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  });
  File(p.join(_envCaptureDir, '$fileName.png')).writeAsBytesSync(bytes!);
}

void main() {
  setUpAll(_loadFonts);

  const viewports = <({String label, Size size, ThemeData Function() theme})>[
    (label: '1280x800_dark', size: Size(1280, 800), theme: HiveTheme.dark),
    (label: '1280x800_light', size: Size(1280, 800), theme: HiveTheme.light),
    (label: '1024x720_dark', size: Size(1024, 720), theme: HiveTheme.dark),
    (label: '1024x720_light', size: Size(1024, 720), theme: HiveTheme.light),
  ];

  ScriptedHarnessRepository harnessesFixture() => ScriptedHarnessRepository()
    ..getResult = Success(<HarnessInfo>[
      harnessWith(),
      harnessWith(
        id: HarnessId.codex,
        executablePath: '/usr/local/bin/codex',
        version: '0.177.4',
      ),
      harnessWith(
        id: HarnessId.antigravity,
        executablePath: '/usr/local/bin/agy',
        version: '1.6.4',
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
          McpServerTransport.sse,
        ],
        servers: <McpServerConfig>[
          McpServerConfig(
            name: 'docs',
            transport: McpServerTransport.http,
            enabled: true,
            host: 'https://docs.example.com',
            urlMasked: true,
          ),
        ],
      ),
      HarnessId.codex: const HarnessMcpConfigListResponse(
        harnessId: HarnessId.codex,
        supported: true,
        reach: McpServerReach.allFolders,
        supportsSignIn: true,
        supportedTransports: <McpServerTransport>[
          McpServerTransport.stdio,
          McpServerTransport.http,
        ],
        servers: <McpServerConfig>[
          McpServerConfig(
            name: 'linear',
            transport: McpServerTransport.http,
            enabled: true,
            host: 'https://mcp.linear.app',
            urlMasked: true,
          ),
        ],
      ),
      HarnessId.antigravity: const HarnessMcpConfigListResponse(
        harnessId: HarnessId.antigravity,
        supported: true,
        reach: McpServerReach.allFolders,
        signInInstructions:
            'Antigravity CLI has no MCP sign-in command. Sign in to this '
            'server directly in Antigravity (its IDE or CLI settings).',
        supportedTransports: <McpServerTransport>[
          McpServerTransport.stdio,
          McpServerTransport.http,
        ],
        servers: <McpServerConfig>[
          McpServerConfig(
            name: 'remote-agy',
            transport: McpServerTransport.http,
            enabled: true,
            host: 'https://agy.example.com',
            urlMasked: true,
          ),
        ],
      ),
    }
    ..signInStatesByHarness = <HarnessId, List<McpSignInState>>{
      HarnessId.codex: <McpSignInState>[
        McpSignInState(
          sessionId: 'sess-codex',
          harnessId: HarnessId.codex,
          serverName: 'linear',
          status: McpSignInStatus.inProgress,
          startedAt: _now,
        ),
      ],
    };

  for (final vp in viewports) {
    testWidgets('01_harnesses_mcp_sign_in ${vp.label}', (tester) async {
      tester.view.physicalSize = vp.size;
      tester.view.devicePixelRatio = 1.0;
      reduceMotion(tester);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = harnessesFixture();
      addTearDown(repo.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [harnessRepositoryProvider.overrideWithValue(repo)],
          child: RepaintBoundary(
            key: _boundaryKey,
            child: MaterialApp(
              theme: vp.theme(),
              debugShowCheckedModeBanner: false,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const Scaffold(body: HarnessesPage()),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(HiveMotionTokens.standard.short);

      expect(tester.takeException(), isNull);
      await _capture(tester, '01_harnesses_mcp_sign_in_${vp.label}');

      if (vp.label == '1280x800_dark' || vp.label == '1280x800_light') {
        await tester.ensureVisible(
          find.byKey(
            const ValueKey<String>(
              'harness_mcp_sign_in_unsupported_antigravity',
            ),
          ),
        );
        await tester.pump();
        await tester.pump(HiveMotionTokens.standard.short);
        expect(tester.takeException(), isNull);
        await _capture(tester, '03_harnesses_unsupported_sign_in_${vp.label}');
      }
    });
  }

  for (final vp in viewports.take(2)) {
    testWidgets('02_tools_dialog_sign_in ${vp.label}', (tester) async {
      tester.view.physicalSize = vp.size;
      tester.view.devicePixelRatio = 1.0;
      reduceMotion(tester);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final detail = ChatDetail(
        chat: Chat(
          id: 'c1',
          title: 'MCP sign-in preview',
          workspaceId: 'ws-1',
          targetKind: ChatTargetKind.primaryCheckout,
          targetPath: '/src/agentic-hive',
          harnessId: HarnessId.claudeCode,
          model: 'claude-opus-5-5',
          fullPermissions: false,
          createdAt: _now,
          updatedAt: _now,
          lastUsedAt: _now,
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
                  name: 'oauth-idle',
                  status: McpServerStatus.waitingForSignIn,
                  enabled: true,
                  reach: McpServerReach.thisFolder,
                  transport: McpServerTransport.http,
                  host: 'https://docs.example.com',
                  reason: 'Sign in required.',
                ),
                McpServerInfo(
                  name: 'oauth-active',
                  status: McpServerStatus.waitingForSignIn,
                  enabled: true,
                  reach: McpServerReach.thisFolder,
                  transport: McpServerTransport.sse,
                  host: 'https://auth.example.com',
                  reason: 'Sign in required.',
                ),
                McpServerInfo(
                  name: 'oauth-failed',
                  status: McpServerStatus.waitingForSignIn,
                  enabled: true,
                  reach: McpServerReach.thisFolder,
                  transport: McpServerTransport.http,
                  host: 'https://api.example.com',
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
            checkedAt: _now,
            adapterStatus: HarnessAdapterStatus.acpInUse,
          ),
        ])
        ..signInStatesByHarness = <HarnessId, List<McpSignInState>>{
          HarnessId.claudeCode: <McpSignInState>[
            McpSignInState(
              sessionId: 's-active',
              harnessId: HarnessId.claudeCode,
              serverName: 'oauth-active',
              status: McpSignInStatus.inProgress,
              startedAt: _now,
            ),
            McpSignInState(
              sessionId: 's-failed',
              harnessId: HarnessId.claudeCode,
              serverName: 'oauth-failed',
              status: McpSignInStatus.failed,
              startedAt: _now,
              finishedAt: _now,
              message: 'Sign-in was denied or cancelled in the browser.',
            ),
          ],
        };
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
                  name: 'agentic-hive',
                  rootPath: '/src/agentic-hive',
                  isGit: true,
                  createdAt: _now,
                  updatedAt: _now,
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
          child: RepaintBoundary(
            key: _boundaryKey,
            child: MaterialApp(
              theme: vp.theme(),
              debugShowCheckedModeBanner: false,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const Scaffold(body: ChatPage(chatId: 'c1')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('chat_header_tools')));
      await tester.pump();
      await tester.pump(HiveMotionTokens.standard.short);

      expect(tester.takeException(), isNull);
      await _capture(tester, '02_tools_dialog_sign_in_${vp.label}');
    });
  }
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
