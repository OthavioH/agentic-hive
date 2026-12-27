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
import 'package:agentic_hive_frontend/domain/harnesses/harness_repository.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_repository.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_selection_store.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/pages/chat_page.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../support/fake_chat_repository.dart';
import '../../support/fake_model_catalog_repository.dart';
import '../../support/reduced_motion.dart';

const String _envCaptureDir = String.fromEnvironment('HIVE_CAPTURE_DIR');
const ValueKey<String> _boundaryKey = ValueKey<String>(
  'chat_mcp_gallery_boundary',
);
final DateTime _now = DateTime.utc(2026, 12, 27, 12);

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

  HarnessMcpServersResponse mcpSnapshot() => const HarnessMcpServersResponse(
    harnessId: HarnessId.claudeCode,
    defaultReach: McpServerReach.thisFolder,
    supported: true,
    supportsSignIn: true,
    servers: <McpServerInfo>[
      McpServerInfo(
        name: 'hive',
        status: McpServerStatus.connected,
        enabled: true,
        reach: McpServerReach.thisFolder,
        transport: McpServerTransport.stdio,
        reason: 'Connected via stdio.',
        isHive: true,
      ),
      McpServerInfo(
        name: 'docs',
        status: McpServerStatus.failed,
        enabled: true,
        reach: McpServerReach.thisFolder,
        transport: McpServerTransport.http,
        host: 'https://docs.example.com',
        reason: 'Connection closed',
      ),
      McpServerInfo(
        name: 'oauth-api',
        status: McpServerStatus.waitingForSignIn,
        enabled: true,
        reach: McpServerReach.thisFolder,
        transport: McpServerTransport.sse,
        host: 'https://auth.example.com',
        reason: 'Sign in required.',
      ),
      McpServerInfo(
        name: 'analytics',
        status: McpServerStatus.off,
        enabled: false,
        reach: McpServerReach.thisFolder,
        transport: McpServerTransport.stdio,
        reason: 'Disabled for this folder.',
      ),
      McpServerInfo(
        name: 'local-index',
        status: McpServerStatus.unknown,
        enabled: true,
        reach: McpServerReach.thisFolder,
        reason: 'Not checked by Claude Code in this folder.',
      ),
    ],
  );

  for (final vp in viewports) {
    testWidgets('01_tools_dialog_open ${vp.label}', (tester) async {
      tester.view.physicalSize = vp.size;
      tester.view.devicePixelRatio = 1.0;
      reduceMotion(tester);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final detail = ChatDetail(
        chat: Chat(
          id: 'c1',
          title: 'Investigate scheduler timeout',
          workspaceId: 'ws-1',
          targetKind: ChatTargetKind.primaryCheckout,
          targetPath: '/src/agentic-hive',
          harnessId: HarnessId.claudeCode,
          model: 'claude-opus-5-5',
          effort: 'high',
          fullPermissions: false,
          createdAt: _now,
          updatedAt: _now,
          lastUsedAt: _now,
        ),
        turns: const <ChatTurn>[],
        blocks: const <ChatBlock>[],
        attachments: const <ChatAttachment>[],
      );
      final repo = FakeChatRepository(
        initialChats: <Chat>[detail.chat],
        initialDetails: <String, ChatDetail>{'c1': detail},
      )..mcpServersByChat['c1'] = mcpSnapshot();
      addTearDown(repo.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            backendClientProvider.overrideWithValue(_FakeBackendClient()),
            chatRepositoryProvider.overrideWithValue(repo),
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
            harnessRepositoryProvider.overrideWithValue(
              _FakeHarnessRepo(<HarnessInfo>[
                HarnessInfo(
                  id: HarnessId.claudeCode,
                  displayName: 'Claude Code',
                  status: HarnessStatus.ready,
                  checkedAt: _now,
                  adapterStatus: HarnessAdapterStatus.acpInUse,
                ),
              ]),
            ),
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
      await tester.pumpAndSettle();

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);
      await gesture.moveTo(
        tester.getCenter(find.byKey(const Key('chat_mcp_status_docs'))),
      );
      await tester.pump(HiveMotionTokens.standard.long);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      await _capture(tester, '01_tools_dialog_open_${vp.label}');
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

final class _FakeHarnessRepo implements HarnessRepository {
  new(this._harnesses);
  final List<HarnessInfo> _harnesses;

  @override
  Future<Result<List<HarnessInfo>>> getHarnesses() async =>
      Success<List<HarnessInfo>>(_harnesses);

  @override
  Future<Result<List<McpSignInState>>> listMcpSignInStates(
    HarnessId id,
  ) async => const Success(<McpSignInState>[]);

  @override
  Stream<McpSignInState> watchMcpSignInUpdates() => const Stream.empty();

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
