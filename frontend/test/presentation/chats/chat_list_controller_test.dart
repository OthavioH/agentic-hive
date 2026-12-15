import 'dart:async';

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/chats/chat_providers.dart';
import 'package:agentic_hive_frontend/data/workspace/workspace_providers.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_repository.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_selection_store.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_list_controller.dart';
import 'package:agentic_hive_frontend/presentation/workspace/controllers/workspace_registry_controller.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_chat_repository.dart';

void main() {
  final now = DateTime.utc(2026, 12, 7, 10);

  Chat makeChat(String id, {String? workspaceId, String title = 'Chat'}) {
    return Chat(
      id: id,
      title: title,
      workspaceId: workspaceId,
      targetKind: workspaceId == null
          ? ChatTargetKind.scratch
          : ChatTargetKind.primaryCheckout,
      targetPath: '/tmp/$id',
      harnessId: HarnessId.claudeCode,
      fullPermissions: false,
      createdAt: now,
      updatedAt: now,
      lastUsedAt: now,
    );
  }

  group('ChatListController', () {
    test('scopes to selected workspace', () async {
      final repo = FakeChatRepository(
        initialChats: <Chat>[
          makeChat('c1', workspaceId: 'ws-1'),
          makeChat('c2', workspaceId: 'ws-2'),
        ],
      );
      final wsRepo = _FakeWorkspaceRepo(<Workspace>[
        Workspace(
          id: 'ws-1',
          name: 'One',
          rootPath: '/tmp/ws1',
          isGit: true,
          createdAt: now,
          updatedAt: now,
        ),
      ]);
      final container = ProviderContainer.test(
        overrides: [
          chatRepositoryProvider.overrideWithValue(repo),
          workspaceRepositoryProvider.overrideWithValue(wsRepo),
          workspaceSelectionStoreProvider.overrideWithValue(
            _FakeSelectionStore('ws-1'),
          ),
        ],
      )..listen(chatListControllerProvider, (_, _) {});

      final initial = await container.read(chatListControllerProvider.future);
      expect(initial.workspaceId, 'ws-1');
      expect(initial.items.map((c) => c.id).toList(), <String>['c1']);
      expect(repo.listCalls, <String?>['ws-1']);
    });

    test('Global lists all chats', () async {
      final repo = FakeChatRepository(
        initialChats: <Chat>[
          makeChat('c1', workspaceId: 'ws-1'),
          makeChat('c2'),
        ],
      );
      final wsRepo = _FakeWorkspaceRepo(<Workspace>[
        Workspace(
          id: 'ws-1',
          name: 'One',
          rootPath: '/tmp/ws1',
          isGit: true,
          createdAt: now,
          updatedAt: now,
        ),
      ]);
      final container = ProviderContainer.test(
        overrides: [
          chatRepositoryProvider.overrideWithValue(repo),
          workspaceRepositoryProvider.overrideWithValue(wsRepo),
          workspaceSelectionStoreProvider.overrideWithValue(
            _FakeSelectionStore(globalWorkspaceSelection),
          ),
        ],
      )..listen(chatListControllerProvider, (_, _) {});

      final initial = await container.read(chatListControllerProvider.future);
      expect(initial.workspaceId, isNull);
      expect(initial.items.map((c) => c.id).toList(), <String>['c1', 'c2']);
      expect(repo.listCalls, <String?>[null]);
    });

    test(
      'switching selection reloads and upsert ignores out-of-scope',
      () async {
        final repo = FakeChatRepository(
          initialChats: <Chat>[
            makeChat('c1', workspaceId: 'ws-1'),
            makeChat('c2', workspaceId: 'ws-2'),
          ],
        );
        final wsRepo = _FakeWorkspaceRepo(<Workspace>[
          Workspace(
            id: 'ws-1',
            name: 'One',
            rootPath: '/tmp/ws1',
            isGit: true,
            createdAt: now,
            updatedAt: now,
          ),
          Workspace(
            id: 'ws-2',
            name: 'Two',
            rootPath: '/tmp/ws2',
            isGit: true,
            createdAt: now,
            updatedAt: now,
          ),
        ]);
        final container = ProviderContainer.test(
          overrides: [
            chatRepositoryProvider.overrideWithValue(repo),
            workspaceRepositoryProvider.overrideWithValue(wsRepo),
            workspaceSelectionStoreProvider.overrideWithValue(
              _FakeSelectionStore('ws-1'),
            ),
          ],
        )..listen(chatListControllerProvider, (_, _) {});

        await container.read(chatListControllerProvider.future);
        container
            .read(chatListControllerProvider.notifier)
            .upsert(makeChat('c3', workspaceId: 'ws-2'));
        expect(
          container.read(chatListControllerProvider).requireValue.items.length,
          1,
        );

        await container
            .read(workspaceRegistryControllerProvider.notifier)
            .selectWorkspace('ws-2');
        final next = await container.read(chatListControllerProvider.future);
        expect(next.workspaceId, 'ws-2');
        expect(next.items.map((c) => c.id).toList(), <String>['c2']);
      },
    );

    test('rename updates the matching chat in the list', () async {
      final repo = FakeChatRepository(
        initialChats: <Chat>[makeChat('c1', title: 'Old')],
      );
      final container = ProviderContainer.test(
        overrides: [chatRepositoryProvider.overrideWithValue(repo)],
      )..listen(chatListControllerProvider, (_, _) {});

      await container.read(chatListControllerProvider.future);
      await container
          .read(chatListControllerProvider.notifier)
          .rename('c1', 'New title');

      final state = container.read(chatListControllerProvider).requireValue;
      expect(state.items.single.title, 'New title');
    });

    test(
      'delete sets stoppingIds while in flight and removes row on completion',
      () async {
        final completer = Completer<Result<void>>();
        final repo = FakeChatRepository(initialChats: <Chat>[makeChat('c1')])
          ..deleteCompleter = completer;

        final container = ProviderContainer.test(
          overrides: [chatRepositoryProvider.overrideWithValue(repo)],
        )..listen(chatListControllerProvider, (_, _) {});

        await container.read(chatListControllerProvider.future);
        final deleteFuture = container
            .read(chatListControllerProvider.notifier)
            .delete('c1');

        expect(
          container.read(chatListControllerProvider).requireValue.stoppingIds,
          contains('c1'),
        );

        completer.complete(const Success<void>(null));
        await deleteFuture;

        final after = container.read(chatListControllerProvider).requireValue;
        expect(after.stoppingIds, isEmpty);
        expect(after.items, isEmpty);
      },
    );

    test(
      'updates latestTurnStatus from turnStarted, questionRequested, finished',
      () async {
        final repo = FakeChatRepository(initialChats: <Chat>[makeChat('c1')]);
        final container = ProviderContainer.test(
          overrides: [chatRepositoryProvider.overrideWithValue(repo)],
        )..listen(chatListControllerProvider, (_, _) {});

        await container.read(chatListControllerProvider.future);

        repo.eventsController.add(
          ChatEventPayload.turnStarted(
            chatId: 'c1',
            turn: ChatTurn(
              id: 't1',
              chatId: 'c1',
              sequence: 1,
              status: ChatTurnStatus.running,
              startedAt: now,
            ),
          ),
        );
        await pumpEventQueue();
        expect(
          container
              .read(chatListControllerProvider)
              .requireValue
              .items
              .single
              .latestTurnStatus,
          ChatTurnStatus.running,
        );

        repo.eventsController.add(
          const ChatEventPayload.questionRequested(
            chatId: 'c1',
            turnId: 't1',
            questionId: 'q1',
            questions: <Question>[],
          ),
        );
        await pumpEventQueue();
        expect(
          container
              .read(chatListControllerProvider)
              .requireValue
              .items
              .single
              .latestTurnStatus,
          ChatTurnStatus.waiting,
        );

        repo.eventsController.add(
          ChatEventPayload.turnFinished(
            chatId: 'c1',
            turn: ChatTurn(
              id: 't1',
              chatId: 'c1',
              sequence: 1,
              status: ChatTurnStatus.interrupted,
              startedAt: now,
              finishedAt: now,
            ),
          ),
        );
        await pumpEventQueue();
        expect(
          container
              .read(chatListControllerProvider)
              .requireValue
              .items
              .single
              .latestTurnStatus,
          ChatTurnStatus.interrupted,
        );
      },
    );

    test('exposes error state when listChats returns Failure', () async {
      final repo = FakeChatRepository()
        ..listResult = const FailureResult<List<Chat>>(
          NetworkFailure('offline'),
        );
      final container = ProviderContainer.test(
        retry: (_, _) => null,
        overrides: [chatRepositoryProvider.overrideWithValue(repo)],
      )..listen(chatListControllerProvider, (_, _) {});

      await expectLater(
        container.read(chatListControllerProvider.future),
        throwsA(isA<StateError>()),
      );
      expect(container.read(chatListControllerProvider).hasError, isTrue);
    });
  });
}

final class _FakeWorkspaceRepo implements WorkspaceRepository {
  new(this._workspaces);
  final List<Workspace> _workspaces;

  @override
  Future<Result<List<Workspace>>> listWorkspaces() async =>
      Success<List<Workspace>>(_workspaces);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeSelectionStore implements WorkspaceSelectionStore {
  new(this._id);
  String? _id;

  @override
  Future<String?> load() async => _id;

  @override
  Future<void> save(String? workspaceId) async {
    _id = workspaceId;
  }
}
