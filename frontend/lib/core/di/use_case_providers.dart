// Entry point for Riverpod use case providers (ADR 0017).
//
// Feature use case providers are registered here so presentation controllers
// depend on domain use cases without importing data implementations.
import 'package:agentic_hive_frontend/data/agents/agent_providers.dart';
import 'package:agentic_hive_frontend/data/chats/chat_providers.dart';
import 'package:agentic_hive_frontend/data/harnesses/harness_repository_impl.dart';
import 'package:agentic_hive_frontend/data/harnesses/model_catalog_changes_providers.dart';
import 'package:agentic_hive_frontend/data/harnesses/model_catalog_repository_impl.dart';
import 'package:agentic_hive_frontend/data/harnesses/usage_limits_repository_impl.dart';
import 'package:agentic_hive_frontend/data/overview/overview_providers.dart';
import 'package:agentic_hive_frontend/data/pauses/pause_providers.dart';
import 'package:agentic_hive_frontend/data/runs/run_providers.dart';
import 'package:agentic_hive_frontend/data/settings/file_picker_repository_impl.dart';
import 'package:agentic_hive_frontend/data/settings/settings_repository_impl.dart';
import 'package:agentic_hive_frontend/data/skills/file_outdated_banner_store.dart';
import 'package:agentic_hive_frontend/data/skills/skill_notice_repository_impl.dart';
import 'package:agentic_hive_frontend/data/skills/skills_repository_impl.dart';
import 'package:agentic_hive_frontend/data/subagents/subagent_providers.dart';
import 'package:agentic_hive_frontend/data/updates/github_release_repository.dart';
import 'package:agentic_hive_frontend/data/updates/installation_providers.dart';
import 'package:agentic_hive_frontend/data/updates/url_launcher_link_opener.dart';
import 'package:agentic_hive_frontend/data/window/window_providers.dart';
import 'package:agentic_hive_frontend/data/workflows/workflow_deletion_providers.dart';
import 'package:agentic_hive_frontend/data/workflows/workflow_providers.dart';
import 'package:agentic_hive_frontend/data/workflows/workflow_reference_providers.dart';
import 'package:agentic_hive_frontend/data/workspace/workspace_providers.dart';
import 'package:agentic_hive_frontend/data/workspace/workspace_settings_providers.dart';
import 'package:agentic_hive_frontend/data/workspace/workspace_tree_changes_providers.dart';
import 'package:agentic_hive_frontend/domain/agents/create_agent_use_case.dart';
import 'package:agentic_hive_frontend/domain/agents/delete_agent_use_case.dart';
import 'package:agentic_hive_frontend/domain/agents/dismiss_agents_migration_use_case.dart';
import 'package:agentic_hive_frontend/domain/agents/get_agent_use_case.dart';
import 'package:agentic_hive_frontend/domain/agents/get_agents_migration_status_use_case.dart';
import 'package:agentic_hive_frontend/domain/agents/list_agents_use_case.dart';
import 'package:agentic_hive_frontend/domain/agents/update_agent_use_case.dart';
import 'package:agentic_hive_frontend/domain/agents/watch_agent_changes_use_case.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/add_chat_review_comment.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/answer_chat_form.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/answer_chat_permission.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/answer_chat_question.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/create_chat.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/delete_chat.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/delete_chat_review_comment.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/discard_chat_review_file.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/edit_queued_message.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/get_chat.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/get_chat_attachment.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/get_chat_commands.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/get_chat_preset.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/get_chat_review.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/get_chat_review_diff.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/get_chat_review_file.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/get_harness_commands.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/get_tool_call_image.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/list_chat_mcp_servers.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/list_chats.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/queue_chat_message.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/remove_queued_message.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/rename_chat.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/reorder_chat_queue.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/resume_chat_queue.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/retry_chat_turn.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/search_chat_mentions.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/search_workspace_mentions.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/send_chat_message.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/set_chat_mcp_server_enabled.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/set_chat_presence.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/steer_chat_message.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/steer_queued_message.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/stop_chat_background_shell.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/stop_chat_turn.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/undo_chat_review_discard.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/update_chat_settings.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/watch_chat_events.dart';
import 'package:agentic_hive_frontend/domain/harnesses/add_harness_mcp_server_use_case.dart';
import 'package:agentic_hive_frontend/domain/harnesses/cancel_mcp_sign_in_use_case.dart';
import 'package:agentic_hive_frontend/domain/harnesses/get_harnesses_use_case.dart';
import 'package:agentic_hive_frontend/domain/harnesses/get_model_catalog_use_case.dart';
import 'package:agentic_hive_frontend/domain/harnesses/get_model_efforts_use_case.dart';
import 'package:agentic_hive_frontend/domain/harnesses/get_usage_limits_use_case.dart';
import 'package:agentic_hive_frontend/domain/harnesses/install_harness_mcp_use_case.dart';
import 'package:agentic_hive_frontend/domain/harnesses/install_harness_skill_use_case.dart';
import 'package:agentic_hive_frontend/domain/harnesses/list_harness_mcp_servers_use_case.dart';
import 'package:agentic_hive_frontend/domain/harnesses/list_mcp_sign_in_states_use_case.dart';
import 'package:agentic_hive_frontend/domain/harnesses/refresh_harness_usage_use_case.dart';
import 'package:agentic_hive_frontend/domain/harnesses/refresh_harness_use_case.dart';
import 'package:agentic_hive_frontend/domain/harnesses/refresh_harnesses_use_case.dart';
import 'package:agentic_hive_frontend/domain/harnesses/remove_harness_mcp_server_use_case.dart';
import 'package:agentic_hive_frontend/domain/harnesses/remove_harness_skill_use_case.dart';
import 'package:agentic_hive_frontend/domain/harnesses/start_mcp_sign_in_use_case.dart';
import 'package:agentic_hive_frontend/domain/harnesses/update_harness_mcp_server_use_case.dart';
import 'package:agentic_hive_frontend/domain/harnesses/watch_harness_updates_use_case.dart';
import 'package:agentic_hive_frontend/domain/harnesses/watch_mcp_sign_in_updates_use_case.dart';
import 'package:agentic_hive_frontend/domain/harnesses/watch_model_catalog_changes_use_case.dart';
import 'package:agentic_hive_frontend/domain/harnesses/watch_usage_limit_threshold_crossings_use_case.dart';
import 'package:agentic_hive_frontend/domain/harnesses/watch_usage_updates_use_case.dart';
import 'package:agentic_hive_frontend/domain/overview/use_cases/get_overview_use_case.dart';
import 'package:agentic_hive_frontend/domain/overview/use_cases/watch_overview_events_use_case.dart';
import 'package:agentic_hive_frontend/domain/pauses/use_cases/answer_pause_use_case.dart';
import 'package:agentic_hive_frontend/domain/pauses/use_cases/list_pending_pauses_use_case.dart';
import 'package:agentic_hive_frontend/domain/pauses/use_cases/validate_proposal_draft.dart';
import 'package:agentic_hive_frontend/domain/pauses/use_cases/watch_pause_events_use_case.dart';
import 'package:agentic_hive_frontend/domain/pauses/use_cases/watch_pending_pauses_count_use_case.dart';
import 'package:agentic_hive_frontend/domain/runs/use_cases/build_run_output_messages.dart';
import 'package:agentic_hive_frontend/domain/runs/use_cases/cancel_run.dart';
import 'package:agentic_hive_frontend/domain/runs/use_cases/delete_run.dart';
import 'package:agentic_hive_frontend/domain/runs/use_cases/get_node_logs.dart';
import 'package:agentic_hive_frontend/domain/runs/use_cases/get_run.dart';
import 'package:agentic_hive_frontend/domain/runs/use_cases/get_run_checkpoints.dart';
import 'package:agentic_hive_frontend/domain/runs/use_cases/get_run_events.dart';
import 'package:agentic_hive_frontend/domain/runs/use_cases/list_runs.dart';
import 'package:agentic_hive_frontend/domain/runs/use_cases/resize_pty.dart';
import 'package:agentic_hive_frontend/domain/runs/use_cases/resume_run.dart';
import 'package:agentic_hive_frontend/domain/runs/use_cases/send_pty_input.dart';
import 'package:agentic_hive_frontend/domain/runs/use_cases/start_run.dart';
import 'package:agentic_hive_frontend/domain/runs/use_cases/subscribe_pty.dart';
import 'package:agentic_hive_frontend/domain/runs/use_cases/unsubscribe_pty.dart';
import 'package:agentic_hive_frontend/domain/settings/get_execution_settings.dart';
import 'package:agentic_hive_frontend/domain/settings/get_settings.dart';
import 'package:agentic_hive_frontend/domain/settings/pick_directory.dart';
import 'package:agentic_hive_frontend/domain/settings/pick_file.dart';
import 'package:agentic_hive_frontend/domain/settings/update_execution_settings.dart';
import 'package:agentic_hive_frontend/domain/settings/update_settings.dart';
import 'package:agentic_hive_frontend/domain/settings/watch_settings_updates.dart';
import 'package:agentic_hive_frontend/domain/skills/acknowledge_outdated_version_use_case.dart';
import 'package:agentic_hive_frontend/domain/skills/dismiss_skill_notice_use_case.dart';
import 'package:agentic_hive_frontend/domain/skills/get_acknowledged_outdated_version_use_case.dart';
import 'package:agentic_hive_frontend/domain/skills/get_pending_skill_notice_use_case.dart';
import 'package:agentic_hive_frontend/domain/skills/list_skills_use_case.dart';
import 'package:agentic_hive_frontend/domain/skills/open_skill_use_case.dart';
import 'package:agentic_hive_frontend/domain/skills/set_skill_enabled_use_case.dart';
import 'package:agentic_hive_frontend/domain/skills/watch_skill_notices_use_case.dart';
import 'package:agentic_hive_frontend/domain/subagents/use_cases/answer_subagent_permission.dart';
import 'package:agentic_hive_frontend/domain/subagents/use_cases/get_subagent.dart';
import 'package:agentic_hive_frontend/domain/subagents/use_cases/list_run_subagents.dart';
import 'package:agentic_hive_frontend/domain/subagents/use_cases/stop_subagent.dart';
import 'package:agentic_hive_frontend/domain/subagents/use_cases/watch_subagent_events.dart';
import 'package:agentic_hive_frontend/domain/updates/check_for_update_use_case.dart';
import 'package:agentic_hive_frontend/domain/updates/get_upgrade_command_use_case.dart';
import 'package:agentic_hive_frontend/domain/updates/open_external_link_use_case.dart';
import 'package:agentic_hive_frontend/domain/window/get_window_chrome_use_case.dart';
import 'package:agentic_hive_frontend/domain/window/hide_window_to_tray_use_case.dart';
import 'package:agentic_hive_frontend/domain/window/minimize_window_use_case.dart';
import 'package:agentic_hive_frontend/domain/window/set_window_title_use_case.dart';
import 'package:agentic_hive_frontend/domain/window/show_window_system_menu_use_case.dart';
import 'package:agentic_hive_frontend/domain/window/start_window_drag_use_case.dart';
import 'package:agentic_hive_frontend/domain/window/toggle_maximize_window_use_case.dart';
import 'package:agentic_hive_frontend/domain/window/watch_window_maximized_use_case.dart';
import 'package:agentic_hive_frontend/domain/workflows/use_cases/create_workflow.dart';
import 'package:agentic_hive_frontend/domain/workflows/use_cases/delete_workflow.dart';
import 'package:agentic_hive_frontend/domain/workflows/use_cases/duplicate_workflow.dart';
import 'package:agentic_hive_frontend/domain/workflows/use_cases/get_workflow.dart';
import 'package:agentic_hive_frontend/domain/workflows/use_cases/get_workflow_references.dart';
import 'package:agentic_hive_frontend/domain/workflows/use_cases/list_workflows.dart';
import 'package:agentic_hive_frontend/domain/workflows/use_cases/update_workflow.dart';
import 'package:agentic_hive_frontend/domain/workflows/use_cases/validate_workflow.dart';
import 'package:agentic_hive_frontend/domain/workflows/use_cases/watch_workflow_changes.dart';
import 'package:agentic_hive_frontend/domain/workflows/use_cases/watch_workflow_deletions.dart';
import 'package:agentic_hive_frontend/domain/workspace/use_cases/create_workspace.dart';
import 'package:agentic_hive_frontend/domain/workspace/use_cases/get_snapshot_diff.dart';
import 'package:agentic_hive_frontend/domain/workspace/use_cases/get_workspace_capabilities.dart';
import 'package:agentic_hive_frontend/domain/workspace/use_cases/get_workspace_settings.dart';
import 'package:agentic_hive_frontend/domain/workspace/use_cases/list_run_snapshots.dart';
import 'package:agentic_hive_frontend/domain/workspace/use_cases/list_workspaces.dart';
import 'package:agentic_hive_frontend/domain/workspace/use_cases/list_worktrees.dart';
import 'package:agentic_hive_frontend/domain/workspace/use_cases/load_last_workspace_id.dart';
import 'package:agentic_hive_frontend/domain/workspace/use_cases/remove_worktree.dart';
import 'package:agentic_hive_frontend/domain/workspace/use_cases/rename_workspace.dart';
import 'package:agentic_hive_frontend/domain/workspace/use_cases/restore_snapshot.dart';
import 'package:agentic_hive_frontend/domain/workspace/use_cases/save_last_workspace_id.dart';
import 'package:agentic_hive_frontend/domain/workspace/use_cases/unregister_workspace.dart';
import 'package:agentic_hive_frontend/domain/workspace/use_cases/update_workspace_settings.dart';
import 'package:agentic_hive_frontend/domain/workspace/use_cases/watch_workspace_tree_changes.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'use_case_providers.g.dart';

/// Provides [ListAgentsUseCase].
@riverpod
ListAgentsUseCase listAgentsUseCase(Ref ref) =>
    ListAgentsUseCase(ref.watch(agentRepositoryProvider));

/// Provides [GetAgentUseCase].
@riverpod
GetAgentUseCase getAgentUseCase(Ref ref) =>
    GetAgentUseCase(ref.watch(agentRepositoryProvider));

/// Provides [CreateAgentUseCase].
@riverpod
CreateAgentUseCase createAgentUseCase(Ref ref) =>
    CreateAgentUseCase(ref.watch(agentRepositoryProvider));

/// Provides [UpdateAgentUseCase].
@riverpod
UpdateAgentUseCase updateAgentUseCase(Ref ref) =>
    UpdateAgentUseCase(ref.watch(agentRepositoryProvider));

/// Provides [DeleteAgentUseCase].
@riverpod
DeleteAgentUseCase deleteAgentUseCase(Ref ref) =>
    DeleteAgentUseCase(ref.watch(agentRepositoryProvider));

/// Provides [WatchAgentChangesUseCase].
@riverpod
WatchAgentChangesUseCase watchAgentChangesUseCase(Ref ref) =>
    WatchAgentChangesUseCase(ref.watch(agentRepositoryProvider));

/// Provides [GetAgentsMigrationStatusUseCase].
@riverpod
GetAgentsMigrationStatusUseCase getAgentsMigrationStatusUseCase(Ref ref) =>
    GetAgentsMigrationStatusUseCase(
      ref.watch(agentsMigrationRepositoryProvider),
    );

/// Provides [DismissAgentsMigrationUseCase].
@riverpod
DismissAgentsMigrationUseCase dismissAgentsMigrationUseCase(Ref ref) =>
    DismissAgentsMigrationUseCase(ref.watch(agentsMigrationRepositoryProvider));

/// Provides [GetHarnessesUseCase].
@riverpod
GetHarnessesUseCase getHarnessesUseCase(Ref ref) =>
    GetHarnessesUseCase(ref.watch(harnessRepositoryProvider));

/// Provides [GetModelCatalogUseCase].
@Riverpod(keepAlive: true)
GetModelCatalogUseCase getModelCatalogUseCase(Ref ref) =>
    GetModelCatalogUseCase(ref.watch(modelCatalogRepositoryProvider));

/// Provides [GetModelEffortsUseCase].
@riverpod
GetModelEffortsUseCase getModelEffortsUseCase(Ref ref) =>
    GetModelEffortsUseCase(ref.watch(modelCatalogRepositoryProvider));

/// Provides [WatchModelCatalogChanges].
@Riverpod(keepAlive: true)
WatchModelCatalogChanges watchModelCatalogChanges(Ref ref) =>
    WatchModelCatalogChanges(ref.watch(modelCatalogChangesSourceProvider));

/// Provides [GetUsageLimitsUseCase].
@Riverpod(keepAlive: true)
GetUsageLimitsUseCase getUsageLimitsUseCase(Ref ref) =>
    GetUsageLimitsUseCase(ref.watch(usageLimitsRepositoryProvider));

/// Provides [RefreshHarnessUsageUseCase].
@Riverpod(keepAlive: true)
RefreshHarnessUsageUseCase refreshHarnessUsageUseCase(Ref ref) =>
    RefreshHarnessUsageUseCase(ref.watch(usageLimitsRepositoryProvider));

/// Provides [WatchUsageLimitThresholdCrossingsUseCase].
@riverpod
WatchUsageLimitThresholdCrossingsUseCase
watchUsageLimitThresholdCrossingsUseCase(Ref ref) =>
    WatchUsageLimitThresholdCrossingsUseCase(
      ref.watch(usageLimitsRepositoryProvider),
    );

/// Provides [WatchUsageUpdatesUseCase].
@Riverpod(keepAlive: true)
WatchUsageUpdatesUseCase watchUsageUpdatesUseCase(Ref ref) =>
    WatchUsageUpdatesUseCase(ref.watch(usageLimitsRepositoryProvider));

/// Provides [RefreshHarnessesUseCase].
@riverpod
RefreshHarnessesUseCase refreshHarnessesUseCase(Ref ref) =>
    RefreshHarnessesUseCase(ref.watch(harnessRepositoryProvider));

/// Provides [RefreshHarnessUseCase].
@riverpod
RefreshHarnessUseCase refreshHarnessUseCase(Ref ref) =>
    RefreshHarnessUseCase(ref.watch(harnessRepositoryProvider));

/// Provides [InstallHarnessMcpUseCase].
@riverpod
InstallHarnessMcpUseCase installHarnessMcpUseCase(Ref ref) =>
    InstallHarnessMcpUseCase(ref.watch(harnessRepositoryProvider));

/// Provides [InstallHarnessSkillUseCase].
@riverpod
InstallHarnessSkillUseCase installHarnessSkillUseCase(Ref ref) =>
    InstallHarnessSkillUseCase(ref.watch(harnessRepositoryProvider));

/// Provides [RemoveHarnessSkillUseCase].
@riverpod
RemoveHarnessSkillUseCase removeHarnessSkillUseCase(Ref ref) =>
    RemoveHarnessSkillUseCase(ref.watch(harnessRepositoryProvider));

/// Provides [ListHarnessMcpServersUseCase].
@riverpod
ListHarnessMcpServersUseCase listHarnessMcpServersUseCase(Ref ref) =>
    ListHarnessMcpServersUseCase(ref.watch(harnessRepositoryProvider));

/// Provides [AddHarnessMcpServerUseCase].
@riverpod
AddHarnessMcpServerUseCase addHarnessMcpServerUseCase(Ref ref) =>
    AddHarnessMcpServerUseCase(ref.watch(harnessRepositoryProvider));

/// Provides [UpdateHarnessMcpServerUseCase].
@riverpod
UpdateHarnessMcpServerUseCase updateHarnessMcpServerUseCase(Ref ref) =>
    UpdateHarnessMcpServerUseCase(ref.watch(harnessRepositoryProvider));

/// Provides [RemoveHarnessMcpServerUseCase].
@riverpod
RemoveHarnessMcpServerUseCase removeHarnessMcpServerUseCase(Ref ref) =>
    RemoveHarnessMcpServerUseCase(ref.watch(harnessRepositoryProvider));

/// Provides [ListMcpSignInStatesUseCase].
@riverpod
ListMcpSignInStatesUseCase listMcpSignInStatesUseCase(Ref ref) =>
    ListMcpSignInStatesUseCase(ref.watch(harnessRepositoryProvider));

/// Provides [StartMcpSignInUseCase].
@riverpod
StartMcpSignInUseCase startMcpSignInUseCase(Ref ref) =>
    StartMcpSignInUseCase(ref.watch(harnessRepositoryProvider));

/// Provides [CancelMcpSignInUseCase].
@riverpod
CancelMcpSignInUseCase cancelMcpSignInUseCase(Ref ref) =>
    CancelMcpSignInUseCase(ref.watch(harnessRepositoryProvider));

/// Provides [WatchMcpSignInUpdatesUseCase].
@riverpod
WatchMcpSignInUpdatesUseCase watchMcpSignInUpdatesUseCase(Ref ref) =>
    WatchMcpSignInUpdatesUseCase(ref.watch(harnessRepositoryProvider));

/// Provides [WatchHarnessUpdatesUseCase].
@riverpod
WatchHarnessUpdatesUseCase watchHarnessUpdatesUseCase(Ref ref) =>
    WatchHarnessUpdatesUseCase(ref.watch(harnessRepositoryProvider));

/// Provides [ListSkillsUseCase].
@riverpod
ListSkillsUseCase listSkillsUseCase(Ref ref) =>
    ListSkillsUseCase(ref.watch(skillsRepositoryProvider));

/// Provides [SetSkillEnabledUseCase].
@riverpod
SetSkillEnabledUseCase setSkillEnabledUseCase(Ref ref) =>
    SetSkillEnabledUseCase(ref.watch(skillsRepositoryProvider));

/// Provides [OpenSkillUseCase].
@riverpod
OpenSkillUseCase openSkillUseCase(Ref ref) =>
    OpenSkillUseCase(ref.watch(skillsRepositoryProvider));

/// Provides [GetPendingSkillNoticeUseCase].
@riverpod
GetPendingSkillNoticeUseCase getPendingSkillNoticeUseCase(Ref ref) =>
    GetPendingSkillNoticeUseCase(ref.watch(skillNoticeRepositoryProvider));

/// Provides [DismissSkillNoticeUseCase].
@riverpod
DismissSkillNoticeUseCase dismissSkillNoticeUseCase(Ref ref) =>
    DismissSkillNoticeUseCase(ref.watch(skillNoticeRepositoryProvider));

/// Provides [WatchSkillNoticesUseCase].
@riverpod
WatchSkillNoticesUseCase watchSkillNoticesUseCase(Ref ref) =>
    WatchSkillNoticesUseCase(ref.watch(skillNoticeRepositoryProvider));

/// Provides [GetAcknowledgedOutdatedVersionUseCase].
@Riverpod(keepAlive: true)
GetAcknowledgedOutdatedVersionUseCase getAcknowledgedOutdatedVersionUseCase(
  Ref ref,
) => GetAcknowledgedOutdatedVersionUseCase(
  ref.watch(outdatedBannerStoreProvider),
);

/// Provides [AcknowledgeOutdatedVersionUseCase].
@Riverpod(keepAlive: true)
AcknowledgeOutdatedVersionUseCase acknowledgeOutdatedVersionUseCase(Ref ref) =>
    AcknowledgeOutdatedVersionUseCase(ref.watch(outdatedBannerStoreProvider));

/// Provides [ListWorkflows].
@riverpod
ListWorkflows listWorkflows(Ref ref) =>
    ListWorkflows(ref.watch(workflowRepositoryProvider));

/// Provides [GetWorkflow].
@riverpod
GetWorkflow getWorkflow(Ref ref) =>
    GetWorkflow(ref.watch(workflowRepositoryProvider));

/// Provides [CreateWorkflow].
@riverpod
CreateWorkflow createWorkflow(Ref ref) =>
    CreateWorkflow(ref.watch(workflowRepositoryProvider));

/// Provides [UpdateWorkflow].
@riverpod
UpdateWorkflow updateWorkflow(Ref ref) =>
    UpdateWorkflow(ref.watch(workflowRepositoryProvider));

/// Provides [DuplicateWorkflow].
@riverpod
DuplicateWorkflow duplicateWorkflow(Ref ref) =>
    DuplicateWorkflow(ref.watch(workflowRepositoryProvider));

/// Provides [DeleteWorkflow].
@riverpod
DeleteWorkflow deleteWorkflow(Ref ref) =>
    DeleteWorkflow(ref.watch(workflowRepositoryProvider));

/// Provides [GetWorkflowReferences].
@riverpod
GetWorkflowReferences getWorkflowReferences(Ref ref) =>
    GetWorkflowReferences(ref.watch(workflowReferenceRepositoryProvider));

/// Provides [WatchWorkflowChanges].
@riverpod
WatchWorkflowChanges watchWorkflowChanges(Ref ref) =>
    WatchWorkflowChanges(ref.watch(workflowChangesSourceProvider));

/// Provides [WatchWorkflowDeletions].
@riverpod
WatchWorkflowDeletions watchWorkflowDeletions(Ref ref) =>
    WatchWorkflowDeletions(ref.watch(workflowDeletionEventsSourceProvider));

/// Provides [WatchWorkspaceTreeChanges].
@riverpod
WatchWorkspaceTreeChanges watchWorkspaceTreeChanges(Ref ref) =>
    WatchWorkspaceTreeChanges(ref.watch(workspaceTreeChangesSourceProvider));

/// Provides [ValidateWorkflow].
@riverpod
ValidateWorkflow validateWorkflow(Ref ref) =>
    ValidateWorkflow(ref.watch(workflowRepositoryProvider));

/// Provides [ListRuns].
@riverpod
ListRuns listRuns(Ref ref) => ListRuns(ref.watch(runRepositoryProvider));

/// Provides [GetRun].
@riverpod
GetRun getRun(Ref ref) => GetRun(ref.watch(runRepositoryProvider));

/// Provides [GetRunEvents].
@riverpod
GetRunEvents getRunEvents(Ref ref) =>
    GetRunEvents(ref.watch(runRepositoryProvider));

/// Provides [GetRunCheckpoints].
@riverpod
GetRunCheckpoints getRunCheckpoints(Ref ref) =>
    GetRunCheckpoints(ref.watch(runRepositoryProvider));

/// Provides [BuildRunOutputMessages].
@riverpod
BuildRunOutputMessages buildRunOutputMessages(Ref ref) =>
    const BuildRunOutputMessages();

/// Provides [DeleteRun].
@riverpod
DeleteRun deleteRun(Ref ref) => DeleteRun(ref.watch(runRepositoryProvider));

/// Provides [StartRun].
@riverpod
StartRun startRun(Ref ref) => StartRun(ref.watch(runRepositoryProvider));

/// Provides [CancelRun].
@riverpod
CancelRun cancelRun(Ref ref) => CancelRun(ref.watch(runRepositoryProvider));

/// Provides [ResumeRun].
@riverpod
ResumeRun resumeRun(Ref ref) => ResumeRun(ref.watch(runRepositoryProvider));

/// Provides [GetNodeLogs].
@riverpod
GetNodeLogs getNodeLogs(Ref ref) =>
    GetNodeLogs(ref.watch(runRepositoryProvider));

/// Provides [SubscribePty].
@riverpod
SubscribePty subscribePty(Ref ref) =>
    SubscribePty(ref.watch(ptyRepositoryProvider));

/// Provides [UnsubscribePty].
@riverpod
UnsubscribePty unsubscribePty(Ref ref) =>
    UnsubscribePty(ref.watch(ptyRepositoryProvider));

/// Provides [SendPtyInput].
@riverpod
SendPtyInput sendPtyInput(Ref ref) =>
    SendPtyInput(ref.watch(ptyRepositoryProvider));

/// Provides [ResizePty].
@riverpod
ResizePty resizePty(Ref ref) => ResizePty(ref.watch(ptyRepositoryProvider));

/// Provides [GetWorkspaceCapabilities].
@riverpod
GetWorkspaceCapabilities getWorkspaceCapabilities(Ref ref) =>
    GetWorkspaceCapabilities(ref.watch(workspaceRepositoryProvider));

/// Provides [ListRunSnapshots].
@riverpod
ListRunSnapshots listRunSnapshots(Ref ref) =>
    ListRunSnapshots(ref.watch(workspaceRepositoryProvider));

/// Provides [GetSnapshotDiff].
@riverpod
GetSnapshotDiff getSnapshotDiff(Ref ref) =>
    GetSnapshotDiff(ref.watch(workspaceRepositoryProvider));

/// Provides [RestoreSnapshot].
@riverpod
RestoreSnapshot restoreSnapshot(Ref ref) =>
    RestoreSnapshot(ref.watch(workspaceRepositoryProvider));

/// Provides [GetSettings].
@riverpod
GetSettings getSettings(Ref ref) =>
    GetSettings(ref.watch(settingsRepositoryProvider));

/// Provides [UpdateSettings].
@riverpod
UpdateSettings updateSettings(Ref ref) =>
    UpdateSettings(ref.watch(settingsRepositoryProvider));

/// Provides [GetExecutionSettings].
@riverpod
GetExecutionSettings getExecutionSettings(Ref ref) =>
    GetExecutionSettings(ref.watch(settingsRepositoryProvider));

/// Provides [UpdateExecutionSettings].
@riverpod
UpdateExecutionSettings updateExecutionSettings(Ref ref) =>
    UpdateExecutionSettings(ref.watch(settingsRepositoryProvider));

/// Provides [WatchSettingsUpdates].
@riverpod
WatchSettingsUpdates watchSettingsUpdates(Ref ref) =>
    WatchSettingsUpdates(ref.watch(settingsRepositoryProvider));

/// Provides [PickDirectory].
@riverpod
PickDirectory pickDirectory(Ref ref) =>
    PickDirectory(ref.watch(filePickerRepositoryProvider));

/// Provides [PickFile].
@riverpod
PickFile pickFile(Ref ref) => PickFile(ref.watch(filePickerRepositoryProvider));

/// Provides [ListPendingPausesUseCase].
@riverpod
ListPendingPausesUseCase listPendingPausesUseCase(Ref ref) =>
    ListPendingPausesUseCase(ref.watch(pauseRepositoryProvider));

/// Provides [AnswerPauseUseCase].
@riverpod
AnswerPauseUseCase answerPauseUseCase(Ref ref) =>
    AnswerPauseUseCase(ref.watch(pauseRepositoryProvider));

/// Provides [ValidateProposalDraft].
@riverpod
ValidateProposalDraft validateProposalDraftUseCase(Ref ref) =>
    const ValidateProposalDraft();

/// Provides [WatchPendingPausesCountUseCase].
@riverpod
WatchPendingPausesCountUseCase watchPendingPausesCountUseCase(Ref ref) =>
    WatchPendingPausesCountUseCase(ref.watch(pauseRepositoryProvider));

/// Provides [WatchPauseEventsUseCase].
@riverpod
WatchPauseEventsUseCase watchPauseEventsUseCase(Ref ref) =>
    WatchPauseEventsUseCase(ref.watch(pauseRepositoryProvider));

/// Provides [GetOverviewUseCase].
@riverpod
GetOverviewUseCase getOverviewUseCase(Ref ref) =>
    GetOverviewUseCase(ref.watch(overviewRepositoryProvider));

/// Provides [WatchOverviewEventsUseCase].
@riverpod
WatchOverviewEventsUseCase watchOverviewEventsUseCase(Ref ref) =>
    WatchOverviewEventsUseCase(ref.watch(overviewRepositoryProvider));

/// Provides [ListWorkspaces].
@riverpod
ListWorkspaces listWorkspaces(Ref ref) =>
    ListWorkspaces(ref.watch(workspaceRepositoryProvider));

/// Provides [CreateWorkspace].
@riverpod
CreateWorkspace createWorkspace(Ref ref) =>
    CreateWorkspace(ref.watch(workspaceRepositoryProvider));

/// Provides [RenameWorkspace].
@riverpod
RenameWorkspace renameWorkspace(Ref ref) =>
    RenameWorkspace(ref.watch(workspaceRepositoryProvider));

/// Provides [UnregisterWorkspace].
@riverpod
UnregisterWorkspace unregisterWorkspace(Ref ref) =>
    UnregisterWorkspace(ref.watch(workspaceRepositoryProvider));

/// Provides [GetWorkspaceSettings].
@riverpod
GetWorkspaceSettings getWorkspaceSettings(Ref ref) =>
    GetWorkspaceSettings(ref.watch(workspaceSettingsRepositoryProvider));

/// Provides [UpdateWorkspaceSettings].
@riverpod
UpdateWorkspaceSettings updateWorkspaceSettings(Ref ref) =>
    UpdateWorkspaceSettings(ref.watch(workspaceSettingsRepositoryProvider));

/// Provides [LoadLastWorkspaceId].
@riverpod
LoadLastWorkspaceId loadLastWorkspaceId(Ref ref) =>
    LoadLastWorkspaceId(ref.watch(workspaceSelectionStoreProvider));

/// Provides [SaveLastWorkspaceId].
@riverpod
SaveLastWorkspaceId saveLastWorkspaceId(Ref ref) =>
    SaveLastWorkspaceId(ref.watch(workspaceSelectionStoreProvider));

/// Provides [ListWorktrees].
@riverpod
ListWorktrees listWorktrees(Ref ref) =>
    ListWorktrees(ref.watch(workspaceRepositoryProvider));

/// Provides [RemoveWorktree].
@riverpod
RemoveWorktree removeWorktree(Ref ref) =>
    RemoveWorktree(ref.watch(workspaceRepositoryProvider));

/// Provides [GetWindowChromeUseCase].
@riverpod
GetWindowChromeUseCase getWindowChromeUseCase(Ref ref) =>
    GetWindowChromeUseCase(ref.watch(windowControlsRepositoryProvider));

/// Provides [WatchWindowMaximizedUseCase].
@riverpod
WatchWindowMaximizedUseCase watchWindowMaximizedUseCase(Ref ref) =>
    WatchWindowMaximizedUseCase(ref.watch(windowControlsRepositoryProvider));

/// Provides [SetWindowTitleUseCase].
@riverpod
SetWindowTitleUseCase setWindowTitleUseCase(Ref ref) =>
    SetWindowTitleUseCase(ref.watch(windowControlsRepositoryProvider));

/// Provides [MinimizeWindowUseCase].
@riverpod
MinimizeWindowUseCase minimizeWindowUseCase(Ref ref) =>
    MinimizeWindowUseCase(ref.watch(windowControlsRepositoryProvider));

/// Provides [ToggleMaximizeWindowUseCase].
@riverpod
ToggleMaximizeWindowUseCase toggleMaximizeWindowUseCase(Ref ref) =>
    ToggleMaximizeWindowUseCase(ref.watch(windowControlsRepositoryProvider));

/// Provides [HideWindowToTrayUseCase].
@riverpod
HideWindowToTrayUseCase hideWindowToTrayUseCase(Ref ref) =>
    HideWindowToTrayUseCase(ref.watch(windowControlsRepositoryProvider));

/// Provides [StartWindowDragUseCase].
@riverpod
StartWindowDragUseCase startWindowDragUseCase(Ref ref) =>
    StartWindowDragUseCase(ref.watch(windowControlsRepositoryProvider));

/// Provides [ShowWindowSystemMenuUseCase].
@riverpod
ShowWindowSystemMenuUseCase showWindowSystemMenuUseCase(Ref ref) =>
    ShowWindowSystemMenuUseCase(ref.watch(windowControlsRepositoryProvider));

/// Provides [ListChats].
@riverpod
ListChats listChats(Ref ref) => ListChats(ref.watch(chatRepositoryProvider));

/// Provides [GetChatPreset].
@riverpod
GetChatPreset getChatPreset(Ref ref) =>
    GetChatPreset(ref.watch(chatRepositoryProvider));

/// Provides [CreateChat].
@riverpod
CreateChat createChat(Ref ref) => CreateChat(ref.watch(chatRepositoryProvider));

/// Provides [GetChat].
@riverpod
GetChat getChat(Ref ref) => GetChat(ref.watch(chatRepositoryProvider));

/// Provides [GetChatAttachment].
@riverpod
GetChatAttachment getChatAttachment(Ref ref) =>
    GetChatAttachment(ref.watch(chatRepositoryProvider));

/// Provides [GetToolCallImage].
@riverpod
GetToolCallImage getToolCallImage(Ref ref) =>
    GetToolCallImage(ref.watch(chatRepositoryProvider));

/// Provides [GetChatCommands].
@riverpod
GetChatCommands getChatCommands(Ref ref) =>
    GetChatCommands(ref.watch(chatRepositoryProvider));

/// Provides [GetHarnessCommands].
@riverpod
GetHarnessCommands getHarnessCommands(Ref ref) =>
    GetHarnessCommands(ref.watch(chatRepositoryProvider));

/// Provides [SearchChatMentions].
@riverpod
SearchChatMentions searchChatMentions(Ref ref) =>
    SearchChatMentions(ref.watch(chatRepositoryProvider));

/// Provides [SearchWorkspaceMentions].
@riverpod
SearchWorkspaceMentions searchWorkspaceMentions(Ref ref) =>
    SearchWorkspaceMentions(ref.watch(chatRepositoryProvider));

/// Provides [ListChatMcpServers].
@riverpod
ListChatMcpServers listChatMcpServers(Ref ref) =>
    ListChatMcpServers(ref.watch(chatRepositoryProvider));

/// Provides [SetChatMcpServerEnabled].
@riverpod
SetChatMcpServerEnabled setChatMcpServerEnabled(Ref ref) =>
    SetChatMcpServerEnabled(ref.watch(chatRepositoryProvider));

/// Provides [GetChatReview].
@riverpod
GetChatReview getChatReview(Ref ref) =>
    GetChatReview(ref.watch(chatRepositoryProvider));

/// Provides [GetChatReviewDiff].
@riverpod
GetChatReviewDiff getChatReviewDiff(Ref ref) =>
    GetChatReviewDiff(ref.watch(chatRepositoryProvider));

/// Provides [GetChatReviewFile].
@riverpod
GetChatReviewFile getChatReviewFile(Ref ref) =>
    GetChatReviewFile(ref.watch(chatRepositoryProvider));

/// Provides [AddChatReviewComment].
@riverpod
AddChatReviewComment addChatReviewComment(Ref ref) =>
    AddChatReviewComment(ref.watch(chatRepositoryProvider));

/// Provides [DeleteChatReviewComment].
@riverpod
DeleteChatReviewComment deleteChatReviewComment(Ref ref) =>
    DeleteChatReviewComment(ref.watch(chatRepositoryProvider));

/// Provides [DiscardChatReviewFile].
@riverpod
DiscardChatReviewFile discardChatReviewFile(Ref ref) =>
    DiscardChatReviewFile(ref.watch(chatRepositoryProvider));

/// Provides [UndoChatReviewDiscard].
@riverpod
UndoChatReviewDiscard undoChatReviewDiscard(Ref ref) =>
    UndoChatReviewDiscard(ref.watch(chatRepositoryProvider));

/// Provides [RenameChat].
@riverpod
RenameChat renameChat(Ref ref) => RenameChat(ref.watch(chatRepositoryProvider));

/// Provides [UpdateChatSettings].
@riverpod
UpdateChatSettings updateChatSettings(Ref ref) =>
    UpdateChatSettings(ref.watch(chatRepositoryProvider));

/// Provides [SendChatMessage].
@riverpod
SendChatMessage sendChatMessage(Ref ref) =>
    SendChatMessage(ref.watch(chatRepositoryProvider));

/// Provides [SteerChatMessage].
@riverpod
SteerChatMessage steerChatMessage(Ref ref) =>
    SteerChatMessage(ref.watch(chatRepositoryProvider));

/// Provides [QueueChatMessage].
@riverpod
QueueChatMessage queueChatMessage(Ref ref) =>
    QueueChatMessage(ref.watch(chatRepositoryProvider));

/// Provides [SteerQueuedMessage].
@riverpod
SteerQueuedMessage steerQueuedMessage(Ref ref) =>
    SteerQueuedMessage(ref.watch(chatRepositoryProvider));

/// Provides [EditQueuedMessage].
@riverpod
EditQueuedMessage editQueuedMessage(Ref ref) =>
    EditQueuedMessage(ref.watch(chatRepositoryProvider));

/// Provides [RemoveQueuedMessage].
@riverpod
RemoveQueuedMessage removeQueuedMessage(Ref ref) =>
    RemoveQueuedMessage(ref.watch(chatRepositoryProvider));

/// Provides [ReorderChatQueue].
@riverpod
ReorderChatQueue reorderChatQueue(Ref ref) =>
    ReorderChatQueue(ref.watch(chatRepositoryProvider));

/// Provides [ResumeChatQueue].
@riverpod
ResumeChatQueue resumeChatQueue(Ref ref) =>
    ResumeChatQueue(ref.watch(chatRepositoryProvider));

/// Provides [StopChatTurn].
@riverpod
StopChatTurn stopChatTurn(Ref ref) =>
    StopChatTurn(ref.watch(chatRepositoryProvider));

/// Provides [StopChatBackgroundShell].
@riverpod
StopChatBackgroundShell stopChatBackgroundShell(Ref ref) =>
    StopChatBackgroundShell(ref.watch(chatRepositoryProvider));

/// Provides [AnswerChatPermission].
@riverpod
AnswerChatPermission answerChatPermission(Ref ref) =>
    AnswerChatPermission(ref.watch(chatRepositoryProvider));

/// Provides [AnswerChatQuestion].
@riverpod
AnswerChatQuestion answerChatQuestion(Ref ref) =>
    AnswerChatQuestion(ref.watch(chatRepositoryProvider));

/// Provides [AnswerChatForm].
@riverpod
AnswerChatForm answerChatForm(Ref ref) =>
    AnswerChatForm(ref.watch(chatRepositoryProvider));

/// Provides [RetryChatTurn].
@riverpod
RetryChatTurn retryChatTurn(Ref ref) =>
    RetryChatTurn(ref.watch(chatRepositoryProvider));

/// Provides [DeleteChat].
@riverpod
DeleteChat deleteChat(Ref ref) => DeleteChat(ref.watch(chatRepositoryProvider));

/// Provides [WatchChatEvents].
@riverpod
WatchChatEvents watchChatEvents(Ref ref) =>
    WatchChatEvents(ref.watch(chatRepositoryProvider));

/// Provides [SetChatPresence].
@riverpod
SetChatPresence setChatPresence(Ref ref) =>
    SetChatPresence(ref.watch(chatRepositoryProvider));

/// Provides [CheckForUpdateUseCase].
@Riverpod(keepAlive: true)
CheckForUpdateUseCase checkForUpdateUseCase(Ref ref) =>
    CheckForUpdateUseCase(ref.watch(releaseRepositoryProvider));

/// Provides [GetUpgradeCommandUseCase].
@Riverpod(keepAlive: true)
GetUpgradeCommandUseCase getUpgradeCommandUseCase(Ref ref) =>
    GetUpgradeCommandUseCase(ref.watch(installationProvider));

/// Provides [OpenExternalLinkUseCase].
@Riverpod(keepAlive: true)
OpenExternalLinkUseCase openExternalLinkUseCase(Ref ref) =>
    OpenExternalLinkUseCase(ref.watch(externalLinkOpenerProvider));

/// Provides [GetSubagent].
@riverpod
GetSubagent getSubagent(Ref ref) =>
    GetSubagent(ref.watch(subagentRepositoryProvider));

/// Provides [ListRunSubagents].
@riverpod
ListRunSubagents listRunSubagents(Ref ref) =>
    ListRunSubagents(ref.watch(subagentRepositoryProvider));

/// Provides [StopSubagent].
@riverpod
StopSubagent stopSubagent(Ref ref) =>
    StopSubagent(ref.watch(subagentRepositoryProvider));

/// Provides [AnswerSubagentPermission].
@riverpod
AnswerSubagentPermission answerSubagentPermission(Ref ref) =>
    AnswerSubagentPermission(ref.watch(subagentRepositoryProvider));

/// Provides [WatchSubagentEvents].
@riverpod
WatchSubagentEvents watchSubagentEvents(Ref ref) =>
    WatchSubagentEvents(ref.watch(subagentRepositoryProvider));
