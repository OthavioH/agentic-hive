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
import 'package:agentic_hive_frontend/data/skills/skills_repository_impl.dart';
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
import '../../support/fake_skills_repository.dart';
import '../../support/reduced_motion.dart';
import '../harnesses/scripted_harness_repository.dart';

const String _captureDir = String.fromEnvironment('HIVE_CAPTURE_DIR');
const _boundaryKey = ValueKey<String>('skills_gallery_boundary');
final DateTime _now = DateTime.utc(2026, 12, 27, 12);

Future<void> _loadFonts() async {
  const fonts = <String, String>{
    'BricolageGrotesque': 'bricolage_grotesque/BricolageGrotesque-Variable.ttf',
    'Geist': 'geist/Geist-Variable.ttf',
    'GeistMono': 'geist_mono/GeistMono-Variable.ttf',
  };
  for (final entry in fonts.entries) {
    final bytes = await File('../design_system/assets/fonts/${entry.value}')
        .readAsBytes();
    final loader = FontLoader('packages/design_system/${entry.key}')
      ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
    await loader.load();
  }
}

Future<void> _capture(WidgetTester tester, String name) async {
  if (_captureDir.isEmpty) return;
  Directory(_captureDir).createSync(recursive: true);
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_boundaryKey),
  );
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  });
  File(p.join(_captureDir, '$name.png')).writeAsBytesSync(bytes!);
}

void main() {
  setUpAll(_loadFonts);

  Future<void> pump(
    WidgetTester tester, {
    required Widget page,
    required FakeSkillsRepository skills,
    FakeChatRepository? chats,
    Size size = const Size(1280, 800),
    double textScale = 1,
    ThemeData? theme,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    reduceMotion(tester);
    addTearDown(tester.view.reset);
    final harnesses = ScriptedHarnessRepository()
      ..getResult = Success(<HarnessInfo>[harnessWith()]);
    addTearDown(harnesses.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backendClientProvider.overrideWithValue(_FakeBackendClient()),
          chatRepositoryProvider.overrideWithValue(
            chats ?? FakeChatRepository(),
          ),
          skillsRepositoryProvider.overrideWithValue(skills),
          harnessRepositoryProvider.overrideWithValue(harnesses),
          workspaceRepositoryProvider.overrideWithValue(_FakeWorkspaceRepo()),
          workspaceSelectionStoreProvider.overrideWithValue(
            _FakeSelectionStore(),
          ),
          agentRepositoryProvider.overrideWithValue(_FakeAgentRepo()),
          modelCatalogRepositoryProvider.overrideWithValue(
            FakeModelCatalogRepository(),
          ),
        ],
        child: RepaintBoundary(
          key: _boundaryKey,
          child: MaterialApp(
            theme: theme ?? HiveTheme.dark(),
            debugShowCheckedModeBanner: false,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
            home: Scaffold(body: page),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  FakeChatRepository chatRepository({bool turnRunning = false}) {
    final detail = ChatDetail(
      chat: Chat(
        id: 'c1',
        title: 'Skills demo',
        targetKind: ChatTargetKind.scratch,
        targetPath: '/work',
        harnessId: HarnessId.claudeCode,
        fullPermissions: false,
        createdAt: _now,
        updatedAt: _now,
        lastUsedAt: _now,
      ),
      turns: <ChatTurn>[
        if (turnRunning)
          ChatTurn(
            id: 't1',
            chatId: 'c1',
            sequence: 1,
            status: ChatTurnStatus.running,
            startedAt: _now,
          ),
      ],
      blocks: const <ChatBlock>[],
      attachments: const <ChatAttachment>[],
    );
    final repo = FakeChatRepository(
      initialChats: <Chat>[detail.chat],
      initialDetails: <String, ChatDetail>{'c1': detail},
    );
    addTearDown(repo.dispose);
    return repo;
  }

  final composer = find.descendant(
    of: find.byType(HiveChatComposer),
    matching: find.byType(TextField),
  );

  Future<void> openWithSlash(WidgetTester tester) async {
    await tester.tap(composer);
    await tester.enterText(composer, '/skills');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
  }

  Finder row(String id) => find.byKey(ValueKey<String>('skill_row_$id'));
  Finder toggle(String id) => find.byKey(ValueKey<String>('skill_switch_$id'));

  testWidgets('/skills lists, searches, switches and opens', (tester) async {
    final semantics = tester.ensureSemantics();
    final skills = FakeSkillsRepository(sampleSkills());
    final chats = chatRepository();
    await pump(
      tester,
      page: const ChatPage(chatId: 'c1'),
      skills: skills,
      chats: chats,
    );
    chats.eventsController.add(
      const ChatEventPayload.availableCommandsUpdated(
        chatId: 'c1',
        commands: <ChatAvailableCommand>[
          ChatAvailableCommand(
            name: 'deploy',
            description: 'Ships it',
            group: ChatCommandGroup.skills,
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    await openWithSlash(tester);
    expect(skills.listed, <Object>[
      (harnessId: HarnessId.claudeCode, chatId: 'c1'),
    ]);
    expect(chats.sendCalls, isEmpty);
    expect(find.text('Changes apply to this folder only.'), findsOneWidget);
    expect(find.text('Workspace'), findsNWidgets(2));
    expect(find.text('Plugin'), findsOneWidget);

    // Only skills the harness can really switch have a switch.
    expect(toggle('deploy'), findsOneWidget);
    expect(toggle('diagram'), findsNothing);
    expect(toggle('notes'), findsNothing);
    expect(
      find.text(
        'Comes with the tools plugin. Switch the plugin in Claude Code.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('does not load this folder'), findsOneWidget);

    final search = find.byKey(const Key('skills_search_field'));
    await tester.enterText(search, 'Two Axes');
    await tester.pumpAndSettle();
    expect(row('deploy'), findsNothing);
    expect(toggle('review'), findsOneWidget);
    expect(
      find.descendant(of: row('review'), matching: find.text('Global')),
      findsOneWidget,
    );

    await tester.enterText(search, 'publishes');
    await tester.pumpAndSettle();
    expect(row('deploy'), findsOneWidget);
    expect(row('review'), findsNothing);

    await tester.tap(find.bySemanticsLabel('Open the folder of deploy'));
    await tester.tap(find.bySemanticsLabel('Open SKILL.md of deploy'));
    await tester.pumpAndSettle();
    expect(skills.opened, <Object>[
      ('deploy', SkillOpenTarget.folder),
      ('deploy', SkillOpenTarget.skillFile),
    ]);

    await tester.tap(find.bySemanticsLabel('Enable deploy'));
    await tester.pumpAndSettle();
    expect(skills.toggled, <Object>[('deploy', false)]);
    expect(tester.widget<HiveSwitch>(toggle('deploy')).value, isFalse);

    // The / menu reads its commands again instead of offering it still.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.enterText(composer, '/dep');
    await tester.pumpAndSettle();
    expect(find.text('/deploy'), findsNothing);
    semantics.dispose();
  });

  testWidgets('shows a failed switch and keeps the list', (tester) async {
    final skills = FakeSkillsRepository(sampleSkills())
      ..actionFailure = const BackendFailure('The settings file is broken.');
    await pump(
      tester,
      page: const ChatPage(chatId: 'c1'),
      skills: skills,
      chats: chatRepository(),
    );
    await openWithSlash(tester);
    await tester.tap(toggle('deploy'));
    await tester.pumpAndSettle();
    expect(find.text('The settings file is broken.'), findsOneWidget);
    expect(tester.widget<HiveSwitch>(toggle('deploy')).value, isTrue);
  });

  testWidgets('locks switches, not opening, while a turn runs', (tester) async {
    final skills = FakeSkillsRepository(sampleSkills());
    await pump(
      tester,
      page: const ChatPage(chatId: 'c1'),
      skills: skills,
      chats: chatRepository(turnRunning: true),
    );
    await tester.tap(find.byKey(const Key('chat_header_tools')));
    await tester.pump();
    expect(skills.listed, isEmpty);
    await tester.tap(find.text('Skills'));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('skills_locked_banner')), findsOneWidget);
    expect(tester.widget<HiveSwitch>(toggle('deploy')).onChanged, isNull);
    await tester.tap(
      find.byKey(const ValueKey<String>('skill_open_folder_deploy')),
    );
    await tester.pump();
    expect(skills.opened, hasLength(1));
  });

  testWidgets('the harness card reads skills when its section opens', (
    tester,
  ) async {
    final skills = FakeSkillsRepository(
      sampleSkills(reach: McpServerReach.allFolders),
    );
    await pump(tester, page: const HarnessesPage(), skills: skills);
    expect(skills.listed, isEmpty);

    final section = find.byKey(
      const ValueKey<String>('harness_skills_claude_code'),
    );
    await tester.ensureVisible(section);
    await tester.tap(find.text('Skills'));
    await tester.pumpAndSettle();
    expect(skills.listed, <Object>[
      (harnessId: HarnessId.claudeCode, chatId: null),
    ]);
    expect(find.text('Changes apply to all folders.'), findsOneWidget);
    await tester.ensureVisible(toggle('deploy'));
    await tester.pumpAndSettle();
    await tester.tap(toggle('deploy'));
    await tester.pumpAndSettle();
    expect(skills.toggled, <Object>[('deploy', false)]);
  });

  final views = <({String name, Size size, double scale, ThemeData theme})>[
    for (final (name, theme) in <(String, ThemeData)>[
      ('dark', HiveTheme.dark()),
      ('light', HiveTheme.light()),
    ]) ...<({String name, Size size, double scale, ThemeData theme})>[
      (
        name: '1280x800_$name',
        size: const Size(1280, 800),
        scale: 1,
        theme: theme,
      ),
      (
        name: '1024x720_$name',
        size: const Size(1024, 720),
        scale: 1,
        theme: theme,
      ),
      (
        name: '1024x720_1.5x_$name',
        size: const Size(1024, 720),
        scale: 1.5,
        theme: theme,
      ),
    ],
  ];
  for (final view in views) {
    testWidgets('gallery ${view.name}', (tester) async {
      await pump(
        tester,
        page: const ChatPage(chatId: 'c1'),
        skills: FakeSkillsRepository(sampleSkills()),
        chats: chatRepository(),
        size: view.size,
        textScale: view.scale,
        theme: view.theme,
      );
      await openWithSlash(tester);
      expect(tester.takeException(), isNull);
      await _capture(tester, 'skills_dialog_${view.name}');

      // Drops the navigator with the open dialog.
      await tester.pumpWidget(const SizedBox.shrink());

      await pump(
        tester,
        page: const HarnessesPage(),
        skills: FakeSkillsRepository(
          sampleSkills(reach: McpServerReach.allFolders),
          message: 'Could not understand settings.json. It was not changed.',
        ),
        size: view.size,
        textScale: view.scale,
        theme: view.theme,
      );
      await tester.ensureVisible(find.text('Skills'));
      await tester.tap(find.text('Skills'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('skills_refresh')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _capture(tester, 'skills_harness_${view.name}');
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
  @override
  ServerHelloPayload get serverHello => const ServerHelloPayload(
    serverVersion: '0.1.0',
    protocolVersion: wsProtocolVersion,
  );

  @override
  Stream<WsEnvelope> get messages => const Stream<WsEnvelope>.empty();

  @override
  Future<void> get done => Completer<void>().future;

  @override
  bool get isClosed => false;

  @override
  Future<void> close([int? code, String? reason]) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeWorkspaceRepo implements WorkspaceRepository {
  @override
  Future<Result<List<Workspace>>> listWorkspaces() async =>
      const Success<List<Workspace>>(<Workspace>[]);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeSelectionStore implements WorkspaceSelectionStore {
  @override
  Future<String?> load() async => null;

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
