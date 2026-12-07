import 'package:agentic_hive_frontend/core/di/use_case_providers.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_attachment_drafts.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_list_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_options_provider.dart';
import 'package:agentic_hive_frontend/presentation/workspace/controllers/workspace_registry_controller.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'new_chat_controller.g.dart';

/// Selected run target kind for a new chat draft.
enum NewChatTargetKind {
  /// Scratch folder when no workspace is selected.
  scratch,

  /// Primary checkout of the selected workspace.
  primary,

  /// An existing git worktree of the selected workspace.
  existingWorktree,

  /// A new git worktree created for the chat.
  newWorktree,
}

/// Draft configuration for a new chat before the first message is sent.
@immutable
final class NewChatDraft {
  /// Creates a [NewChatDraft].
  const new({
    required this.targetKind,
    required this.fullPermissions,
    this.workspaceId,
    this.worktreeId,
    this.newWorktreeBranch,
    this.harnessId,
    this.model,
    this.effort,
    this.agentId,
    this.isStarting = false,
    this.startError,
  });

  /// Selected workspace id, or `null` for scratch folder.
  final String? workspaceId;

  /// Selected run target kind.
  final NewChatTargetKind targetKind;

  /// Selected worktree id when [targetKind] is
  /// [NewChatTargetKind.existingWorktree].
  final String? worktreeId;

  /// Optional branch name when [targetKind] is
  /// [NewChatTargetKind.newWorktree].
  final String? newWorktreeBranch;

  /// Selected ACP harness id.
  final HarnessId? harnessId;

  /// Selected model id, or `null` for harness default.
  final String? model;

  /// Selected effort level, or `null` for harness default.
  final String? effort;

  /// Selected agent id, or `null` for no agent.
  final String? agentId;

  /// Whether full permissions are enabled.
  final bool fullPermissions;

  /// Whether `start()` is currently creating the chat and sending the message.
  final bool isStarting;

  /// Error from the latest `start()` call, if any.
  final Failure? startError;

  /// Returns a copy with updated fields.
  NewChatDraft copyWith({
    String? Function()? workspaceId,
    NewChatTargetKind? targetKind,
    String? Function()? worktreeId,
    String? Function()? newWorktreeBranch,
    HarnessId? Function()? harnessId,
    String? Function()? model,
    String? Function()? effort,
    String? Function()? agentId,
    bool? fullPermissions,
    bool? isStarting,
    Failure? Function()? startError,
  }) => NewChatDraft(
    workspaceId: workspaceId != null ? workspaceId() : this.workspaceId,
    targetKind: targetKind ?? this.targetKind,
    worktreeId: worktreeId != null ? worktreeId() : this.worktreeId,
    newWorktreeBranch: newWorktreeBranch != null
        ? newWorktreeBranch()
        : this.newWorktreeBranch,
    harnessId: harnessId != null ? harnessId() : this.harnessId,
    model: model != null ? model() : this.model,
    effort: effort != null ? effort() : this.effort,
    agentId: agentId != null ? agentId() : this.agentId,
    fullPermissions: fullPermissions ?? this.fullPermissions,
    isStarting: isStarting ?? this.isStarting,
    startError: startError != null ? startError() : this.startError,
  );
}

/// Manages draft settings for `/chats/new` and starts a chat on first send.
@riverpod
class NewChatController extends _$NewChatController {
  @override
  Future<NewChatDraft> build() async {
    final registry = await ref.watch(
      workspaceRegistryControllerProvider.future,
    );
    final workspaceId = registry.isGlobalSelected
        ? null
        : registry.currentWorkspaceId;

    return await _resolveDraftForWorkspace(workspaceId);
  }

  Future<NewChatDraft> _resolveDraftForWorkspace(String? workspaceId) async {
    final getPreset = ref.read(getChatPresetProvider);
    final presetResult = await getPreset(workspaceId: workspaceId);
    final options = await ref.read(
      chatOptionsProvider(workspaceId: workspaceId).future,
    );

    final preset = switch (presetResult) {
      Success<ChatPreset>(:final value) => value,
      FailureResult<ChatPreset>() => const ChatPreset(fullPermissions: false),
    };

    final resolvedHarness =
        preset.harnessId ??
        (options.availableHarnesses.isNotEmpty
            ? options.availableHarnesses.first.id
            : null);

    final agentIds = <String>{for (final a in options.agents) a.id};
    final resolvedAgent =
        preset.agentId != null && agentIds.contains(preset.agentId)
        ? preset.agentId
        : null;

    return NewChatDraft(
      workspaceId: workspaceId,
      targetKind: workspaceId == null
          ? NewChatTargetKind.scratch
          : NewChatTargetKind.primary,
      harnessId: resolvedHarness,
      model: preset.model,
      effort: preset.effort,
      agentId: resolvedAgent,
      fullPermissions: preset.fullPermissions,
    );
  }

  /// Changes the workspace, re-resolving preset and dropping out-of-scope
  /// agents.
  Future<void> setWorkspace(String? workspaceId) async {
    final next = await _resolveDraftForWorkspace(workspaceId);
    if (!ref.mounted) return;
    state = AsyncData<NewChatDraft>(next);
  }

  /// Updates the run target kind and clears worktree fields when switching.
  void setTargetKind(NewChatTargetKind kind) {
    final current = state.asData?.value;
    if (current == null) return;
    state = AsyncData<NewChatDraft>(
      current.copyWith(
        targetKind: kind,
        worktreeId: kind == NewChatTargetKind.existingWorktree
            ? () => current.worktreeId
            : () => null,
        newWorktreeBranch: kind == NewChatTargetKind.newWorktree
            ? () => current.newWorktreeBranch
            : () => null,
      ),
    );
  }

  /// Selects an existing worktree id.
  void setWorktreeId(String? worktreeId) {
    final current = state.asData?.value;
    if (current == null) return;
    state = AsyncData<NewChatDraft>(
      current.copyWith(
        targetKind: NewChatTargetKind.existingWorktree,
        worktreeId: () => worktreeId,
      ),
    );
  }

  /// Sets the branch name for a new worktree target.
  void setNewWorktreeBranch(String? branch) {
    final current = state.asData?.value;
    if (current == null) return;
    state = AsyncData<NewChatDraft>(
      current.copyWith(
        targetKind: NewChatTargetKind.newWorktree,
        newWorktreeBranch: () => branch,
      ),
    );
  }

  /// Selects a harness id and resets model/effort to harness default.
  void setHarnessId(HarnessId? harnessId) {
    final current = state.asData?.value;
    if (current == null) return;
    state = AsyncData<NewChatDraft>(
      current.copyWith(
        harnessId: () => harnessId,
        model: () => null,
        effort: () => null,
      ),
    );
  }

  /// Updates model and effort together.
  void setModelAndEffort(String? model, String? effort) {
    final current = state.asData?.value;
    if (current == null) return;
    state = AsyncData<NewChatDraft>(
      current.copyWith(model: () => model, effort: () => effort),
    );
  }

  /// Selects an agent id, or `null` for no agent.
  void setAgentId(String? agentId) {
    final current = state.asData?.value;
    if (current == null) return;
    state = AsyncData<NewChatDraft>(current.copyWith(agentId: () => agentId));
  }

  /// Toggles full permissions.
  void setFullPermissions(bool fullPermissions) {
    final current = state.asData?.value;
    if (current == null) return;
    state = AsyncData<NewChatDraft>(
      current.copyWith(fullPermissions: fullPermissions),
    );
  }

  /// Creates the chat, sends [text] and [attachments], and upserts the chat
  /// into the list.
  Future<Result<Chat>> start(
    String text, {
    List<ChatAttachmentDraft> attachments = const [],
  }) async {
    final current = state.asData?.value;
    if (current == null) {
      return const FailureResult<Chat>(
        UnexpectedFailure('New chat draft is not ready.'),
      );
    }
    if (text.trim().isEmpty && attachments.isEmpty) {
      return const FailureResult<Chat>(
        ValidationFailure('Message cannot be empty.'),
      );
    }

    state = AsyncData<NewChatDraft>(
      current.copyWith(isStarting: true, startError: () => null),
    );

    final target = switch (current.targetKind) {
      NewChatTargetKind.scratch ||
      NewChatTargetKind.primary => const RunTarget.primary(),
      NewChatTargetKind.existingWorktree =>
        current.worktreeId != null
            ? RunTarget.worktree(worktreeId: current.worktreeId!)
            : const RunTarget.primary(),
      NewChatTargetKind.newWorktree => RunTarget.newWorktree(
        branch: current.newWorktreeBranch,
      ),
    };

    final createResult = await ref.read(createChatProvider)(
      CreateChatRequest(
        workspaceId: current.workspaceId,
        target: target,
        harnessId: current.harnessId,
        model: current.model,
        effort: current.effort,
        agentId: current.agentId,
        fullPermissions: current.fullPermissions,
      ),
    );
    if (!ref.mounted) return createResult;

    if (createResult case FailureResult<Chat>(:final failure)) {
      final latest = state.asData?.value;
      if (latest != null) {
        state = AsyncData<NewChatDraft>(
          latest.copyWith(isStarting: false, startError: () => failure),
        );
      }
      return createResult;
    }

    final chat = (createResult as Success<Chat>).value;
    final sendResult = await ref.read(sendChatMessageProvider)(
      chat.id,
      text,
      attachments: [for (final d in attachments) d.toPayload()],
    );
    if (!ref.mounted) return Success<Chat>(chat);

    ref.read(chatListControllerProvider.notifier).upsert(chat);
    final latest = state.asData?.value;
    if (latest != null) {
      state = AsyncData<NewChatDraft>(
        latest.copyWith(
          isStarting: false,
          startError: sendResult is FailureResult<ChatTurn>
              ? () => sendResult.failure
              : () => null,
        ),
      );
    }
    return Success<Chat>(chat);
  }
}
