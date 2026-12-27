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
  'chat_context_gallery_boundary',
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

  const viewports =
      <
        ({
          String label,
          Size size,
          double textScale,
          ThemeData Function() theme,
        })
      >[
        (
          label: '1280x800_dark',
          size: Size(1280, 800),
          textScale: 1.0,
          theme: HiveTheme.dark,
        ),
        (
          label: '1280x800_light',
          size: Size(1280, 800),
          textScale: 1.0,
          theme: HiveTheme.light,
        ),
        (
          label: '1024x720_dark',
          size: Size(1024, 720),
          textScale: 1.0,
          theme: HiveTheme.dark,
        ),
        (
          label: '1024x720_large-text_dark',
          size: Size(1024, 720),
          textScale: 1.5,
          theme: HiveTheme.dark,
        ),
      ];

  ChatDetail buildDetail({required ChatContextUsage usage}) => ChatDetail(
    chat: Chat(
      id: 'c1',
      title: 'Investigate scheduler timeout across workers',
      workspaceId: 'ws-1',
      targetKind: ChatTargetKind.primaryCheckout,
      targetPath: '/src/agentic-hive',
      harnessId: HarnessId.claudeCode,
      model: 'claude-haiku-5-5',
      fullPermissions: false,
      contextUsage: usage,
      createdAt: _now,
      updatedAt: _now,
      lastUsedAt: _now,
    ),
    turns: <ChatTurn>[
      ChatTurn(
        id: 't1',
        chatId: 'c1',
        sequence: 1,
        status: ChatTurnStatus.completed,
        startedAt: _now,
        finishedAt: _now,
      ),
    ],
    blocks: <ChatBlock>[
      ChatBlock.userMessage(
        id: 'u1',
        sequence: 1,
        turnId: 't1',
        createdAt: _now,
        text: 'Check why the scheduler stalls after five minutes.',
      ),
      ChatBlock.agentMessage(
        id: 'a1',
        sequence: 2,
        turnId: 't1',
        createdAt: _now,
        markdown: 'I inspected the queue loop and found the retry backoff cap.',
      ),
    ],
    attachments: const <ChatAttachment>[],
  );

  for (final vp in viewports) {
    testWidgets('01_context_panel_open ${vp.label}', (tester) async {
      tester.view.physicalSize = vp.size;
      tester.view.devicePixelRatio = 1.0;
      reduceMotion(tester);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final detail = buildDetail(
        usage: ChatContextUsage(
          usedTokens: 41928,
          limitTokens: 1000000,
          inputTokens: 4,
          outputTokens: 192,
          cachedReadTokens: 56957,
          cachedWriteTokens: 24519,
          thoughtTokens: 116,
          totalTokens: 81672,
          model: 'claude-haiku-5-5',
          updatedAt: _now,
        ),
      );
      final repo = FakeChatRepository(
        initialChats: <Chat>[detail.chat],
        initialDetails: <String, ChatDetail>{'c1': detail},
      );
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
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(vp.textScale)),
                child: child!,
              ),
              home: const Scaffold(body: ChatPage(chatId: 'c1')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('chat_header_context')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      await _capture(tester, '01_context_panel_open_${vp.label}');
    });
  }

  testWidgets('02_context_panel_partial 1280x800_dark', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    reduceMotion(tester);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final detail = buildDetail(
      usage: const ChatContextUsage(
        usedTokens: 16728,
        inputTokens: 17824,
        outputTokens: 37,
      ),
    );
    final repo = FakeChatRepository(
      initialChats: <Chat>[detail.chat],
      initialDetails: <String, ChatDetail>{'c1': detail},
    );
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
            theme: HiveTheme.dark(),
            debugShowCheckedModeBanner: false,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: ChatPage(chatId: 'c1')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('chat_header_context')));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    await _capture(tester, '02_context_panel_partial_1280x800_dark');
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

final class _FakeHarnessRepo implements HarnessRepository {
  new(this._harnesses);
  final List<HarnessInfo> _harnesses;

  @override
  Future<Result<List<HarnessInfo>>> getHarnesses() async =>
      Success<List<HarnessInfo>>(_harnesses);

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
