@Tags(<String>['skip_very_good_optimization'])
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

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
import 'package:agentic_hive_frontend/domain/runs/run_attachment_drafts.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_repository.dart';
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

import '../../support/fake_attachment_input_source.dart';
import '../../support/fake_backend_session.dart';
import '../../support/fake_chat_repository.dart';
import '../../support/fake_model_catalog_repository.dart';
import '../../support/reduced_motion.dart';

const String _captureDir = String.fromEnvironment('HIVE_CAPTURE_DIR');
const ValueKey<String> _boundaryKey = ValueKey<String>('queue_boundary');
final DateTime _now = DateTime.utc(2026, 12, 27, 12);

void main() {
  setUpAll(_loadFonts);

  late FakeChatRepository repo;
  late FakeAttachmentInputSource inputSource;
  late FakeBackendConnection connection;

  Future<void> mount(
    WidgetTester tester, {
    ChatTurnStatus status = ChatTurnStatus.running,
    ChatQueue queue = const ChatQueue(),
    Size size = const Size(1280, 800),
    double textScale = 1,
    ThemeData Function() theme = HiveTheme.dark,
    bool steering = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    reduceMotion(tester);
    repo = FakeChatRepository(
      initialDetails: <String, ChatDetail>{
        'c1': _detail(status, queue).copyWith(steeringSupported: steering),
      },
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
        child: RepaintBoundary(
          key: _boundaryKey,
          child: MaterialApp(
            theme: theme(),
            debugShowCheckedModeBanner: false,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
            home: const Scaffold(body: ChatPage(chatId: 'c1')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder composer() => find.descendant(
    of: find.byKey(const Key('chat_composer_input')),
    matching: find.byType(TextField),
  );

  Finder editor() => find.descendant(
    of: find.byType(HiveMessageQueue),
    matching: find.byType(TextField),
  );

  String draft(WidgetTester tester) =>
      tester.widget<TextField>(composer()).controller!.text;

  Future<void> press(
    WidgetTester tester,
    LogicalKeyboardKey key, {
    LogicalKeyboardKey? holding,
  }) async {
    if (holding != null) await tester.sendKeyDownEvent(holding);
    await tester.sendKeyEvent(key);
    if (holding != null) await tester.sendKeyUpEvent(holding);
    await tester.pumpAndSettle();
  }

  Future<void> emit(WidgetTester tester, ChatEventPayload event) async {
    repo.eventsController.add(event);
    await tester.pumpAndSettle();
  }

  testWidgets('Ctrl+Enter queues the draft and its files during a turn', (
    tester,
  ) async {
    await mount(tester);
    inputSource.pickedFiles = <RunAttachmentCandidate>[
      const RunAttachmentCandidate(
        fileName: 'spec.pdf',
        sizeBytes: 3,
        bytes: null,
        path: '/tmp/spec.pdf',
      ),
    ];
    await tester.tap(find.byKey(const Key('chat_attach_button')));
    await tester.enterText(composer(), 'Then run the tests');
    await tester.pumpAndSettle();

    await press(
      tester,
      LogicalKeyboardKey.enter,
      holding: LogicalKeyboardKey.controlLeft,
    );
    expect(repo.queueCalls, ['add Then run the tests']);
    expect(repo.sendCalls, isEmpty);
    expect(draft(tester), isEmpty);
    expect(find.text('1 queued message'), findsOneWidget);
    expect(find.text('Then run the tests'), findsOneWidget);
    expect(find.text('spec.pdf'), findsOneWidget);
  });

  testWidgets('Ctrl+Enter sends when nothing runs or waits, and queues behind '
      'a message still being sent', (tester) async {
    await mount(tester, status: ChatTurnStatus.completed);
    repo.sendCompleter = Completer<Result<ChatTurn>>();
    await tester.enterText(composer(), 'one');
    await press(
      tester,
      LogicalKeyboardKey.enter,
      holding: LogicalKeyboardKey.controlLeft,
    );
    expect(repo.sendCalls.single.text, 'one');

    await tester.enterText(composer(), 'two');
    await press(
      tester,
      LogicalKeyboardKey.enter,
      holding: LogicalKeyboardKey.metaLeft,
    );
    // It waits for the first one, so the backend gets them in order.
    expect(repo.queueCalls, isEmpty);
    repo.sendCompleter!.complete(
      Success<ChatTurn>(_turn('t2', 2, ChatTurnStatus.running)),
    );
    await tester.pumpAndSettle();
    expect(repo.queueCalls, ['add two']);
  });

  testWidgets('a refused message goes back into the draft, before what was '
      'typed meanwhile', (tester) async {
    await mount(tester);
    repo
      ..queueCompleter = Completer<void>()
      ..queueResult = const FailureResult<ChatQueue>(
        BackendFailure('The disk is full.', statusCode: 500),
      );
    await tester.enterText(composer(), 'first');
    await press(
      tester,
      LogicalKeyboardKey.enter,
      holding: LogicalKeyboardKey.controlLeft,
    );
    await tester.enterText(composer(), 'second');
    repo.queueCompleter!.complete();
    await tester.pumpAndSettle();
    expect(draft(tester), 'first\nsecond');
    expect(find.text('The disk is full.'), findsOneWidget);
  });

  testWidgets('Enter steers the running turn and marks the message', (
    tester,
  ) async {
    await mount(tester, steering: true);
    expect(find.text('Steer the running turn… Ctrl+Enter to queue'), findsOne);
    await tester.enterText(composer(), 'Use the other API');
    await press(tester, LogicalKeyboardKey.enter);
    expect(repo.steerCalls.single.text, 'Use the other API');
    expect(repo.queueCalls, isEmpty);
    expect(draft(tester), isEmpty);
    expect(find.text('Use the other API'), findsOneWidget);
    expect(find.text('Steered'), findsOneWidget);

    // Ctrl+Enter still queues.
    await tester.enterText(composer(), 'After that');
    await press(
      tester,
      LogicalKeyboardKey.enter,
      holding: LogicalKeyboardKey.controlLeft,
    );
    expect(repo.queueCalls, ['add After that']);
  });

  testWidgets('Enter queues when the harness cannot steer, and the composer '
      'says so', (tester) async {
    await mount(tester);
    expect(find.text('Write the next message… Enter to queue'), findsOne);
    expect(find.bySemanticsLabel('Steer with message 1'), findsNothing);
    await tester.enterText(composer(), 'Then run the tests');
    await press(tester, LogicalKeyboardKey.enter);
    expect(repo.queueCalls, ['add Then run the tests']);
    expect(repo.steerCalls, isEmpty);
    expect(draft(tester), isEmpty);
  });

  testWidgets('a queued message is turned into a steer', (tester) async {
    await mount(tester, steering: true, queue: _queue(['alpha', 'beta']));
    await tester.tap(find.bySemanticsLabel('Steer with message 2'));
    await tester.pumpAndSettle();
    expect(repo.steerQueuedCalls.single.messageId, 'beta');
    expect(find.text('1 queued message'), findsOneWidget);
    expect(find.text('Steered'), findsOneWidget);
  });

  testWidgets('messages are edited, moved and removed without losing the '
      'draft', (tester) async {
    await mount(tester, queue: _queue(['alpha', 'beta', 'gamma']));
    await tester.enterText(composer(), 'my draft');

    await tester.tap(find.bySemanticsLabel('Edit message 2'));
    await tester.pumpAndSettle();
    await tester.enterText(editor(), 'beta, but better');
    await press(tester, LogicalKeyboardKey.enter);
    expect(repo.queueCalls.last, 'edit beta beta, but better');
    expect(editor(), findsNothing);
    expect(find.text('beta, but better'), findsOneWidget);

    // The focus is back on the edit button; the next one is "move up".
    await press(tester, LogicalKeyboardKey.tab);
    await press(tester, LogicalKeyboardKey.enter);
    expect(repo.queueCalls.last, 'order beta alpha gamma');
    expect(
      tester.takeAnnouncements().map((a) => a.message),
      contains('Message moved to position 1 of 3'),
    );

    await tester.tap(find.bySemanticsLabel('Remove message 2'));
    await tester.pumpAndSettle();
    expect(repo.queueCalls.last, 'remove alpha');
    expect(find.text('2 queued messages'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Edit message 1'));
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.escape);
    expect(editor(), findsNothing);
    expect(repo.queueCalls, hasLength(3));
    expect(draft(tester), 'my draft');
  });

  testWidgets('a message that starts while it is edited keeps the typed text, '
      'which can be queued as new', (tester) async {
    await mount(tester, queue: _queue(['alpha']));
    await tester.tap(find.bySemanticsLabel('Edit message 1'));
    await tester.pumpAndSettle();
    await tester.enterText(editor(), 'alpha, more precisely');

    repo.details['c1'] = repo.details['c1']!.copyWith(queue: const ChatQueue());
    await emit(
      tester,
      const ChatEventPayload.queueUpdated(chatId: 'c1', queue: ChatQueue()),
    );
    expect(
      tester.widget<TextField>(editor()).controller!.text,
      'alpha, more precisely',
    );
    expect(find.textContaining('already left the queue'), findsOneWidget);

    await tester.tap(find.text('Queue as new'));
    await tester.pumpAndSettle();
    expect(repo.queueCalls, ['add alpha, more precisely']);
    expect(editor(), findsNothing);
    expect(find.text('1 queued message'), findsOneWidget);
  });

  testWidgets('shows why the queue is paused until it is resumed', (
    tester,
  ) async {
    const reasons = <ChatQueuePauseReason, String>{
      ChatQueuePauseReason.stopped: 'Paused because you stopped the turn.',
      ChatQueuePauseReason.failed: 'Paused because the last turn failed.',
      ChatQueuePauseReason.interrupted:
          'Paused because the Agentic Hive backend restarted.',
      ChatQueuePauseReason.notStarted:
          'Paused because the next message could not be sent.',
    };
    await mount(tester, status: ChatTurnStatus.cancelled);
    for (final reason in ChatQueuePauseReason.values) {
      final queue = _queue(['alpha']).copyWith(pauseReason: reason);
      repo.details['c1'] = repo.details['c1']!.copyWith(queue: queue);
      await emit(
        tester,
        ChatEventPayload.queueUpdated(chatId: 'c1', queue: queue),
      );
      expect(find.text(reasons[reason]!), findsOneWidget);
    }
    await tester.tap(find.text('Resume'));
    await tester.pumpAndSettle();
    expect(repo.queueCalls, ['resume']);
    expect(find.text('Resume'), findsNothing);
  });

  testWidgets('a new connection loads the queue the backend paused', (
    tester,
  ) async {
    await mount(tester, queue: _queue(['alpha']));
    await tester.enterText(composer(), 'my draft');
    repo.details['c1'] = _detail(
      ChatTurnStatus.interrupted,
      _queue(['alpha']).copyWith(pauseReason: ChatQueuePauseReason.interrupted),
    );
    connection.reconnectWith(FakeBackendSession());
    await tester.pumpAndSettle();
    expect(find.textContaining('backend restarted'), findsOneWidget);
    expect(draft(tester), 'my draft');
  });

  final captures =
      <({String name, Size size, double scale, ThemeData Function() theme})>[
        (
          name: '1280x800_dark',
          size: const Size(1280, 800),
          scale: 1,
          theme: HiveTheme.dark,
        ),
        (
          name: '1280x800_light',
          size: const Size(1280, 800),
          scale: 1,
          theme: HiveTheme.light,
        ),
        (
          name: '1024x720_dark',
          size: const Size(1024, 720),
          scale: 1,
          theme: HiveTheme.dark,
        ),
        (
          name: '1024x720_large-text_light',
          size: const Size(1024, 720),
          scale: 1.5,
          theme: HiveTheme.light,
        ),
      ];
  final samples = ChatQueue(
    messages: <ChatQueuedMessage>[
      _message('q1', 'Then run the affected tests and fix what fails.'),
      _message(
        'q2',
        'Compare the result with the mockup, and list every difference in '
            'spacing, color and type before you change any of the widgets, so '
            'that I can decide which ones matter for this release.',
        files: ['login-mockup.png', 'spec.md'],
      ),
      _message('q3', 'Open the pull request.'),
    ],
  );
  for (final c in captures) {
    testWidgets('fits above the composer ${c.name}', (tester) async {
      await mount(
        tester,
        queue: samples,
        size: c.size,
        textScale: c.scale,
        theme: c.theme,
      );
      expect(tester.takeException(), isNull);
      await _capture(tester, '01_queue_running_${c.name}');

      final paused = samples.copyWith(
        pauseReason: ChatQueuePauseReason.stopped,
      );
      await emit(
        tester,
        ChatEventPayload.turnFinished(
          chatId: 'c1',
          turn: _turn('t1', 1, ChatTurnStatus.cancelled),
        ),
      );
      await emit(
        tester,
        ChatEventPayload.queueUpdated(chatId: 'c1', queue: paused),
      );
      expect(tester.takeException(), isNull);
      await _capture(tester, '02_queue_paused_${c.name}');

      await tester.tap(find.bySemanticsLabel('Edit message 1'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _capture(tester, '03_queue_editing_${c.name}');

      await emit(
        tester,
        const ChatEventPayload.queueUpdated(chatId: 'c1', queue: ChatQueue()),
      );
      expect(tester.takeException(), isNull);
      await _capture(tester, '04_queue_edited_message_left_${c.name}');
    });
  }
}

ChatDetail _detail(ChatTurnStatus status, ChatQueue queue) => ChatDetail(
  chat: Chat(
    id: 'c1',
    title: 'Fix the login screen',
    targetKind: ChatTargetKind.scratch,
    targetPath: '/tmp/c1',
    harnessId: HarnessId.claudeCode,
    fullPermissions: false,
    createdAt: _now,
    updatedAt: _now,
    lastUsedAt: _now,
  ),
  turns: <ChatTurn>[_turn('t1', 1, status)],
  blocks: <ChatBlock>[
    ChatBlock.userMessage(
      id: 'u1',
      sequence: 1,
      turnId: 't1',
      createdAt: _now,
      text: 'The login button does nothing on the second try. Fix it.',
    ),
    ChatBlock.agentMessage(
      id: 'a1',
      sequence: 2,
      turnId: 't1',
      createdAt: _now,
      markdown:
          'I am reading the form state to see why the second submit is '
          'ignored.',
    ),
  ],
  attachments: const <ChatAttachment>[],
  queue: queue,
);

ChatTurn _turn(String id, int sequence, ChatTurnStatus status) => ChatTurn(
  id: id,
  chatId: 'c1',
  sequence: sequence,
  status: status,
  startedAt: _now,
  finishedAt: status.isActive ? null : _now,
);

ChatQueue _queue(List<String> texts) => ChatQueue(
  messages: <ChatQueuedMessage>[for (final text in texts) _message(text, text)],
);

ChatQueuedMessage _message(
  String id,
  String text, {
  List<String> files = const <String>[],
}) => ChatQueuedMessage(
  id: id,
  text: text,
  createdAt: _now,
  attachments: <ChatAttachment>[
    for (final file in files)
      ChatAttachment(
        id: '$id-$file',
        chatId: 'c1',
        fileName: file,
        mimeType: 'text/plain',
        sizeBytes: 1,
        kind: ChatAttachmentKind.document,
        createdAt: _now,
      ),
  ],
);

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
  File(p.join(_captureDir, '$fileName.png')).writeAsBytesSync(bytes!);
}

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
