import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/agents/agent_providers.dart';
import 'package:agentic_hive_frontend/data/chats/chat_providers.dart';
import 'package:agentic_hive_frontend/data/harnesses/harness_repository_impl.dart';
import 'package:agentic_hive_frontend/data/workspace/workspace_providers.dart';
import 'package:agentic_hive_frontend/domain/agents/agent_repository.dart';
import 'package:agentic_hive_frontend/domain/harnesses/harness_repository.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_repository.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_selection_store.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_list_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/new_chat_controller.dart';
import 'package:agentic_hive_frontend/presentation/workspace/controllers/workspace_registry_controller.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_chat_repository.dart';

void main() {
  final now = DateTime.utc(2026, 12, 7, 10);

  group('NewChatController', () {
    ProviderContainer createContainer({
      required FakeChatRepository chatRepo,
      List<Workspace>? workspaces,
      String? lastWorkspaceId = 'ws-1',
      List<HarnessInfo>? harnesses,
      List<AgentSummary>? agents,
    }) {
      final wsList =
          workspaces ??
          <Workspace>[
            Workspace(
              id: 'ws-1',
              name: 'Repo 1',
              rootPath: '/tmp/ws1',
              isGit: true,
              createdAt: now,
              updatedAt: now,
            ),
            Workspace(
              id: 'ws-2',
              name: 'Repo 2',
              rootPath: '/tmp/ws2',
              isGit: true,
              createdAt: now,
              updatedAt: now,
            ),
          ];
      final harnessList =
          harnesses ??
          <HarnessInfo>[
            HarnessInfo(
              id: HarnessId.claudeCode,
              displayName: 'Claude Code',
              status: HarnessStatus.ready,
              checkedAt: now,
              adapterStatus: HarnessAdapterStatus.acpInUse,
            ),
            HarnessInfo(
              id: HarnessId.codex,
              displayName: 'Codex',
              status: HarnessStatus.ready,
              checkedAt: now,
              adapterStatus: HarnessAdapterStatus.notInstalled,
            ),
          ];
      final agentList =
          agents ??
          <AgentSummary>[
            AgentSummary(
              id: 'a-global',
              name: 'global-agent',
              contentHash: 'h1',
              updatedAt: now,
            ),
            AgentSummary(
              id: 'a-ws1',
              name: 'ws1-agent',
              contentHash: 'h2',
              updatedAt: now,
              scope: const WorkspaceScope('ws-1'),
            ),
          ];

      return ProviderContainer.test(
        overrides: [
          chatRepositoryProvider.overrideWithValue(chatRepo),
          workspaceRepositoryProvider.overrideWithValue(
            _FakeWorkspaceRepository(wsList),
          ),
          workspaceSelectionStoreProvider.overrideWithValue(
            _FakeSelectionStore(lastWorkspaceId),
          ),
          harnessRepositoryProvider.overrideWithValue(
            _FakeHarnessRepository(harnessList),
          ),
          agentRepositoryProvider.overrideWithValue(
            _FakeAgentRepository(agentList),
          ),
        ],
      );
    }

    test('applies preset from repository for active workspace', () async {
      final chatRepo = FakeChatRepository(
        initialPreset: const ChatPreset(
          harnessId: HarnessId.claudeCode,
          model: 'sonnet',
          effort: 'high',
          agentId: 'a-ws1',
          fullPermissions: true,
        ),
      );
      final container = createContainer(chatRepo: chatRepo);

      final draft = await container.read(newChatControllerProvider.future);
      expect(draft.workspaceId, 'ws-1');
      expect(draft.targetKind, NewChatTargetKind.primary);
      expect(draft.harnessId, HarnessId.claudeCode);
      expect(draft.model, 'sonnet');
      expect(draft.effort, 'high');
      expect(draft.agentId, 'a-ws1');
      expect(draft.fullPermissions, isTrue);
    });

    test(
      'falls back to first acpInUse harness when preset harnessId is null',
      () async {
        final chatRepo = FakeChatRepository(
          initialPreset: const ChatPreset(fullPermissions: false),
        );
        final container = createContainer(chatRepo: chatRepo);

        final draft = await container.read(newChatControllerProvider.future);
        expect(draft.harnessId, HarnessId.claudeCode);
      },
    );

    test('uses scratch target when isGlobalSelected is true', () async {
      final chatRepo = FakeChatRepository();
      final container = createContainer(chatRepo: chatRepo);

      await container.read(workspaceRegistryControllerProvider.future);
      await container
          .read(workspaceRegistryControllerProvider.notifier)
          .selectGlobal();

      final draft = await container.read(newChatControllerProvider.future);
      expect(draft.workspaceId, isNull);
      expect(draft.targetKind, NewChatTargetKind.scratch);
    });

    test('defaults to rail-selected workspace with primary target', () async {
      final chatRepo = FakeChatRepository();
      final container = createContainer(
        chatRepo: chatRepo,
        lastWorkspaceId: 'ws-2',
      );

      final registry = await container.read(
        workspaceRegistryControllerProvider.future,
      );
      final draft = await container.read(newChatControllerProvider.future);
      expect(draft.workspaceId, registry.currentWorkspaceId);
      expect(draft.workspaceId, 'ws-2');
      expect(draft.targetKind, NewChatTargetKind.primary);
    });

    test('setWorkspace resets target to primary and clears worktree', () async {
      final chatRepo = FakeChatRepository();
      final container = createContainer(chatRepo: chatRepo);

      await container.read(newChatControllerProvider.future);
      final notifier = container.read(newChatControllerProvider.notifier)
        ..setTargetKind(NewChatTargetKind.existingWorktree)
        ..setWorktreeId('wt-1');

      await notifier.setWorkspace('ws-2');

      final updated = container.read(newChatControllerProvider).requireValue;
      expect(updated.workspaceId, 'ws-2');
      expect(updated.targetKind, NewChatTargetKind.primary);
      expect(updated.worktreeId, isNull);
    });

    test('changing workspace clears agentId when out of scope', () async {
      final chatRepo = FakeChatRepository(
        initialPreset: const ChatPreset(
          harnessId: HarnessId.claudeCode,
          agentId: 'a-ws1',
          fullPermissions: false,
        ),
      );
      final container = createContainer(chatRepo: chatRepo);

      await container.read(newChatControllerProvider.future);
      await container
          .read(newChatControllerProvider.notifier)
          .setWorkspace('ws-2');

      final updated = container.read(newChatControllerProvider).requireValue;
      expect(updated.workspaceId, 'ws-2');
      expect(updated.agentId, isNull);
    });

    test(
      'start creates chat, sends message, and upserts into chat list',
      () async {
        final chatRepo = FakeChatRepository();
        final container = createContainer(chatRepo: chatRepo);

        await container.read(chatListControllerProvider.future);
        await container.read(newChatControllerProvider.future);

        final result = await container
            .read(newChatControllerProvider.notifier)
            .start('Hello agent');

        expect(result, isA<Success<Chat>>());
        expect(chatRepo.createCalls, hasLength(1));
        expect(chatRepo.sendCalls, hasLength(1));
        expect(chatRepo.sendCalls.single.text, 'Hello agent');
        final list = container.read(chatListControllerProvider).requireValue;
        expect(list.items, hasLength(1));
      },
    );
  });
}

final class _FakeWorkspaceRepository implements WorkspaceRepository {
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

final class _FakeHarnessRepository implements HarnessRepository {
  new(this._harnesses);
  final List<HarnessInfo> _harnesses;

  @override
  Future<Result<List<HarnessInfo>>> getHarnesses() async =>
      Success<List<HarnessInfo>>(_harnesses);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeAgentRepository implements AgentRepository {
  new(this._agents);
  final List<AgentSummary> _agents;

  @override
  Future<Result<List<AgentSummary>>> listAgents({
    DefinitionScope? scope,
  }) async => Success<List<AgentSummary>>(_agents);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
