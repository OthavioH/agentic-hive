import 'dart:async';

import 'package:agentic_hive_frontend/app.dart';
import 'package:agentic_hive_frontend/core/backend/backend_client.dart';
import 'package:agentic_hive_frontend/core/backend/backend_client_provider.dart';
import 'package:agentic_hive_frontend/core/backend/backend_web_socket_session.dart';
import 'package:agentic_hive_frontend/core/lifecycle/backend_launcher.dart';
import 'package:agentic_hive_frontend/core/lifecycle/tray_service.dart';
import 'package:agentic_hive_frontend/core/lifecycle/window_lifecycle_service.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/chats/chat_providers.dart';
import 'package:agentic_hive_frontend/data/harnesses/harness_repository_impl.dart';
import 'package:agentic_hive_frontend/data/skills/file_outdated_banner_store.dart';
import 'package:agentic_hive_frontend/data/skills/skill_notice_repository_impl.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/pages/chat_page.dart';
import 'package:agentic_hive_frontend/presentation/shell/widgets/app_shell.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_chat_repository.dart';
import '../../support/reduced_motion.dart';
import '../harnesses/scripted_harness_repository.dart';
import '../skills/memory_outdated_banner_store.dart';
import '../skills/scripted_skill_notice_repository.dart';

void main() {
  testWidgets('end-to-end chat flow: create, stream, stop, rename, delete', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    reduceMotion(tester);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final now = DateTime.utc(2026, 12, 7, 10);
    final chatRepo = FakeChatRepository();
    addTearDown(chatRepo.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backendClientProvider.overrideWithValue(_FakeBackendClient()),
          backendLauncherProvider.overrideWithValue(_FakeBackendLauncher()),
          windowLifecycleServiceProvider.overrideWithValue(
            _FakeWindowLifecycleService(),
          ),
          trayServiceProvider.overrideWithValue(_FakeTrayService()),
          harnessRepositoryProvider.overrideWithValue(
            ScriptedHarnessRepository(),
          ),
          skillNoticeRepositoryProvider.overrideWithValue(
            ScriptedSkillNoticeRepository(),
          ),
          outdatedBannerStoreProvider.overrideWithValue(
            MemoryOutdatedBannerStore(),
          ),
          chatRepositoryProvider.overrideWithValue(chatRepo),
        ],
        child: const HiveApp(),
      ),
    );
    await tester.pump();
    await tester.pump(HiveMotionTokens.standard.short);
    await tester.pump(HiveMotionTokens.standard.short);

    final l10n = AppLocalizations.of(tester.element(find.byType(AppShell)))!;

    // 1. Navigate to New Chat.
    await tester.tap(find.bySemanticsLabel(l10n.navNewChat));
    await tester.pump();
    await tester.pump(HiveMotionTokens.standard.short);
    await tester.pump(HiveMotionTokens.standard.long);
    expect(find.byType(ChatPage), findsOneWidget);

    // 2. Type and press Enter -> create + send.
    final input = find.descendant(
      of: find.byKey(const Key('chat_composer_input')),
      matching: find.byType(TextField),
    );
    await tester.ensureVisible(input);
    await tester.pump();
    await tester.tap(input);
    await tester.enterText(input, 'Hello harness');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump(HiveMotionTokens.standard.long);
    await tester.pump(HiveMotionTokens.standard.long);

    expect(chatRepo.createCalls, hasLength(1));
    expect(chatRepo.sendCalls, hasLength(1));
    expect(tester.widget<ChatPage>(find.byType(ChatPage)).chatId, 'chat-1');

    // 4. Push turnStarted / blockUpserted / markdownDelta.
    chatRepo.eventsController.add(
      ChatEventPayload.turnStarted(
        chatId: 'chat-1',
        turn: ChatTurn(
          id: 't1',
          chatId: 'chat-1',
          sequence: 1,
          status: ChatTurnStatus.running,
          startedAt: now,
        ),
      ),
    );
    chatRepo.eventsController.add(
      ChatEventPayload.blockUpserted(
        chatId: 'chat-1',
        block: ChatBlock.agentMessage(
          id: 'b1',
          sequence: 1,
          createdAt: now,
          turnId: 't1',
          markdown: 'Hi',
        ),
      ),
    );
    chatRepo.eventsController.add(
      const ChatEventPayload.markdownDelta(
        chatId: 'chat-1',
        turnId: 't1',
        blockId: 'b1',
        text: ' there',
      ),
    );
    await tester.pumpAndSettle();
    final stopButton = find.byWidgetPredicate(
      (w) => w is HiveIconButton && w.semanticLabel == l10n.chatStop,
    );
    expect(stopButton, findsOneWidget);

    // 5. Stop -> stopTurn + cancelled banner.
    await tester.ensureVisible(stopButton);
    await tester.pump();
    await tester.tap(stopButton);
    await tester.pumpAndSettle();
    expect(chatRepo.stopCalls, <String>['chat-1']);
    expect(find.text(l10n.chatTurnCancelled), findsOneWidget);

    // 6. Rename via header.
    await tester.tap(find.byKey(const Key('chat_header_rename')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('chat_rename_title_field')),
      'Renamed chat',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('chat_rename_save_button')));
    await tester.pumpAndSettle();
    expect(find.text('Renamed chat'), findsWidgets);

    // 7. Delete via header -> confirm -> navigates to /chats/new.
    await tester.tap(find.byKey(const Key('chat_header_delete')));
    await tester.pump();
    await tester.pump(HiveMotionTokens.standard.long);
    await tester.tap(find.text(l10n.chatDeleteConfirmAction));
    await tester.pump();
    await tester.pump(HiveMotionTokens.standard.long);
    await tester.pump(HiveMotionTokens.standard.long);
    expect(tester.widget<ChatPage>(find.byType(ChatPage)).chatId, isNull);
  });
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
  bool get isClosed => _done.isCompleted;

  @override
  Future<Result<void>> send(WsEnvelope envelope) async => const Success(null);

  @override
  Future<void> close([int? code, String? reason]) async {
    if (!_done.isCompleted) _done.complete();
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
  Future<Result<JsonMap>> getJson(String path, {Duration? timeout}) async {
    if (path == '/api/v1/workspaces' ||
        path == '/api/v1/runs' ||
        path == '/api/v1/pauses' ||
        path == '/api/v1/agents') {
      return const Success<JsonMap>(<String, Object?>{'items': <Object?>[]});
    }
    if (path.startsWith('/api/v1/harnesses/usage')) {
      return const Success<JsonMap>(<String, Object?>{'windows': <Object?>[]});
    }
    return const Success<JsonMap>(<String, Object?>{});
  }

  @override
  Future<Result<JsonMap>> sendJsonRequest(
    String method,
    String path, {
    JsonMap? body,
    Duration? timeout,
  }) async {
    if (path == '/api/v1/workspaces') {
      return const Success<JsonMap>(<String, Object?>{'items': <Object?>[]});
    }
    if (path == '/api/v1/runs') {
      return const Success<JsonMap>(<String, Object?>{'items': <Object?>[]});
    }
    if (path == '/api/v1/pauses') {
      return const Success<JsonMap>(<String, Object?>{'items': <Object?>[]});
    }
    if (path == '/api/v1/agents') {
      return const Success<JsonMap>(<String, Object?>{'items': <Object?>[]});
    }
    return const Success<JsonMap>(<String, Object?>{});
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeBackendLauncher implements BackendLauncher {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeWindowLifecycleService implements WindowLifecycleService {
  final ValueNotifier<bool> _isMaximized = ValueNotifier<bool>(false);

  @override
  bool get hasCustomTitleBar => true;

  @override
  bool get showSystemMenuOnRelease => false;

  @override
  ValueListenable<bool> get isMaximized => _isMaximized;

  @override
  void configureTitleBar() {}

  @override
  Future<Result<void>> setTitle(String title) async =>
      const Success<void>(null);

  @override
  Future<void> initialize({
    required VoidCallback onCloseRequested,
    VoidCallback? onQuitRequested,
  }) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeTrayService implements TrayService {
  @override
  Future<void> initialize({
    required VoidCallback onTrayClick,
    required void Function(TrayAction) onAction,
  }) async {}

  @override
  Future<void> updateMenu({
    required TrayMenuLabels labels,
    required bool canStopBackend,
  }) async {}

  @override
  Future<void> dispose() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
