import 'dart:async';
import 'dart:io';

import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/api/agents/agents_handler.dart';
import 'package:agentic_hive_backend/src/api/agents/agents_migration_handler.dart';
import 'package:agentic_hive_backend/src/api/chats/chats_handler.dart';
import 'package:agentic_hive_backend/src/api/harnesses/harness_usage_handler.dart';
import 'package:agentic_hive_backend/src/api/harnesses/harnesses_handler.dart';
import 'package:agentic_hive_backend/src/api/harnesses/model_catalog_handler.dart';
import 'package:agentic_hive_backend/src/api/mcp_tools/mcp_tools_handler.dart';
import 'package:agentic_hive_backend/src/api/overview/overview_handler.dart';
import 'package:agentic_hive_backend/src/api/pauses/pauses_handler.dart';
import 'package:agentic_hive_backend/src/api/result_contract/result_contract_handler.dart';
import 'package:agentic_hive_backend/src/api/runs/runs_handler.dart';
import 'package:agentic_hive_backend/src/api/settings/execution_settings_handler.dart';
import 'package:agentic_hive_backend/src/api/settings/settings_handler.dart';
import 'package:agentic_hive_backend/src/api/skills/skill_auto_install_handler.dart';
import 'package:agentic_hive_backend/src/api/subagents/subagents_handler.dart';
import 'package:agentic_hive_backend/src/api/workflows/workflow_deletion_handler.dart';
import 'package:agentic_hive_backend/src/api/workflows/workflow_handler.dart';
import 'package:agentic_hive_backend/src/api/workspace/workspace_handler.dart';
import 'package:agentic_hive_backend/src/api/workspace/workspaces_handler.dart';
import 'package:agentic_hive_backend/src/api/worktrees/worktrees_handler.dart';
import 'package:agentic_hive_backend/src/config/app_config.dart';
import 'package:agentic_hive_backend/src/config/platform_paths.dart';
import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/agents/agent_directory_watcher.dart';
import 'package:agentic_hive_backend/src/data/agents/layered_agent_repository.dart';
import 'package:agentic_hive_backend/src/data/agents/local_agent_repository.dart';
import 'package:agentic_hive_backend/src/data/agents/local_workspace_agent_repositories.dart';
import 'package:agentic_hive_backend/src/data/agents/repository_agent_prompt_resolver.dart';
import 'package:agentic_hive_backend/src/data/agents/workspace_agent_watchers.dart';
import 'package:agentic_hive_backend/src/data/chats/drift_chat_repository.dart';
import 'package:agentic_hive_backend/src/data/chats/file_chat_folder_store.dart';
import 'package:agentic_hive_backend/src/data/chats/folder_operation_queue.dart';
import 'package:agentic_hive_backend/src/data/chats/fs_chat_mention_search.dart';
import 'package:agentic_hive_backend/src/data/chats/fs_chat_review_watcher.dart';
import 'package:agentic_hive_backend/src/data/chats/git_chat_review_discarder.dart';
import 'package:agentic_hive_backend/src/data/chats/git_chat_review_reader.dart';
import 'package:agentic_hive_backend/src/data/harnesses/antigravity_mcp_installer.dart';
import 'package:agentic_hive_backend/src/data/harnesses/antigravity_mcp_manager.dart';
import 'package:agentic_hive_backend/src/data/harnesses/antigravity_skill_installer.dart';
import 'package:agentic_hive_backend/src/data/harnesses/antigravity_skill_manager.dart';
import 'package:agentic_hive_backend/src/data/harnesses/claude_code_mcp_installer.dart';
import 'package:agentic_hive_backend/src/data/harnesses/claude_code_mcp_manager.dart';
import 'package:agentic_hive_backend/src/data/harnesses/claude_code_skill_installer.dart';
import 'package:agentic_hive_backend/src/data/harnesses/claude_code_skill_manager.dart';
import 'package:agentic_hive_backend/src/data/harnesses/codex_mcp_installer.dart';
import 'package:agentic_hive_backend/src/data/harnesses/codex_mcp_manager.dart';
import 'package:agentic_hive_backend/src/data/harnesses/codex_skill_manager.dart';
import 'package:agentic_hive_backend/src/data/harnesses/drift_model_catalog_repository.dart';
import 'package:agentic_hive_backend/src/data/harnesses/drift_usage_limit_announcement_repository.dart';
import 'package:agentic_hive_backend/src/data/harnesses/drift_usage_snapshot_repository.dart';
import 'package:agentic_hive_backend/src/data/harnesses/gemini_cli_mcp_installer.dart';
import 'package:agentic_hive_backend/src/data/harnesses/gemini_cli_skill_manager.dart';
import 'package:agentic_hive_backend/src/data/harnesses/io_process_runner.dart';
import 'package:agentic_hive_backend/src/data/harnesses/mcp_installer_helpers.dart';
import 'package:agentic_hive_backend/src/data/harnesses/os_executable_locator.dart';
import 'package:agentic_hive_backend/src/data/harnesses/shared_agents_skill_installer.dart';
import 'package:agentic_hive_backend/src/data/nodes/dart_duplex_process_launcher.dart';
import 'package:agentic_hive_backend/src/data/nodes/dart_process_runner.dart';
import 'package:agentic_hive_backend/src/data/nodes/os_process_platform.dart';
import 'package:agentic_hive_backend/src/data/nodes/os_shell_provider.dart';
import 'package:agentic_hive_backend/src/data/nodes/pty_runner_factory.dart';
import 'package:agentic_hive_backend/src/data/overview/repository_overview_repository.dart';
import 'package:agentic_hive_backend/src/data/pauses/drift_pause_repository.dart';
import 'package:agentic_hive_backend/src/data/result_contract/hive_result_contract.dart';
import 'package:agentic_hive_backend/src/data/runs/drift_checkpoint_repository.dart';
import 'package:agentic_hive_backend/src/data/runs/drift_run_event_repository.dart';
import 'package:agentic_hive_backend/src/data/runs/drift_run_repository.dart';
import 'package:agentic_hive_backend/src/data/runs/file_run_attachment_store.dart';
import 'package:agentic_hive_backend/src/data/runs/file_run_log_store.dart';
import 'package:agentic_hive_backend/src/data/runs/process_tree_killer_factory.dart';
import 'package:agentic_hive_backend/src/data/settings/drift_settings_repository.dart';
import 'package:agentic_hive_backend/src/data/settings/file_workspace_settings_store.dart';
import 'package:agentic_hive_backend/src/data/settings/os_executable_validator.dart';
import 'package:agentic_hive_backend/src/data/skills/local_agents_skill_discovery_service.dart';
import 'package:agentic_hive_backend/src/data/skills/located_bundled_skill_loader.dart';
import 'package:agentic_hive_backend/src/data/skills/metadata_skill_auto_install_mark_store.dart';
import 'package:agentic_hive_backend/src/data/skills/os_file_system_opener.dart';
import 'package:agentic_hive_backend/src/data/subagents/drift_subagent_repository.dart';
import 'package:agentic_hive_backend/src/data/watching/folder_tree_watcher.dart';
import 'package:agentic_hive_backend/src/data/workflows/drift_workflow_repository.dart';
import 'package:agentic_hive_backend/src/data/workflows/file_workspace_workflow_repository.dart';
import 'package:agentic_hive_backend/src/data/workflows/workspace_workflow_watcher.dart';
import 'package:agentic_hive_backend/src/data/workspace/drift_snapshot_repository.dart';
import 'package:agentic_hive_backend/src/data/workspace/drift_workspace_repository.dart';
import 'package:agentic_hive_backend/src/data/workspace/git_client.dart';
import 'package:agentic_hive_backend/src/data/workspace/workspace_branch_watcher.dart';
import 'package:agentic_hive_backend/src/data/worktrees/run_repository_active_run_lookup.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_backend/src/db/database_health_check.dart';
import 'package:agentic_hive_backend/src/db/metadata_repository.dart';
import 'package:agentic_hive_backend/src/domain/agents/agent_repository.dart';
import 'package:agentic_hive_backend/src/domain/agents/agent_service.dart';
import 'package:agentic_hive_backend/src/domain/agents/agents_migration_service.dart';
import 'package:agentic_hive_backend/src/domain/agents/workspace_agent_repositories.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_commands_service.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_folder_activity_checker.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_folder_store.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_mention_search.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_repository.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_review_discard_service.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_review_reader.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_review_service.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_review_watcher.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_service.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_session_manager.dart';
import 'package:agentic_hive_backend/src/domain/engine/graph_engine.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/acp_harness_profile.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/executable_locator.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_adapter_detector.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_detector.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_mcp_installer.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_mcp_manager.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_mcp_sign_in_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_skill_installer.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_skill_manager.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_skill_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_usage_probes.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_usage_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_events.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_prewarmer.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_repository.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/usage_limit_announcement_repository.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/usage_snapshot_repository.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/usage_threshold_detector.dart';
import 'package:agentic_hive_backend/src/domain/mcp_tools/building_blocks_text_formatter.dart';
import 'package:agentic_hive_backend/src/domain/mcp_tools/mcp_scope_resolver.dart';
import 'package:agentic_hive_backend/src/domain/mcp_tools/mcp_tool_registry.dart';
import 'package:agentic_hive_backend/src/domain/mcp_tools/tools/create_workflow_tool.dart';
import 'package:agentic_hive_backend/src/domain/mcp_tools/tools/delete_workflow_tool.dart';
import 'package:agentic_hive_backend/src/domain/mcp_tools/tools/duplicate_workflow_tool.dart';
import 'package:agentic_hive_backend/src/domain/mcp_tools/tools/edit_workflow_tool.dart';
import 'package:agentic_hive_backend/src/domain/mcp_tools/tools/get_workflow_tool.dart';
import 'package:agentic_hive_backend/src/domain/mcp_tools/tools/list_building_blocks_tool.dart';
import 'package:agentic_hive_backend/src/domain/mcp_tools/tools/list_workflows_tool.dart';
import 'package:agentic_hive_backend/src/domain/mcp_tools/tools/list_workspaces_tool.dart';
import 'package:agentic_hive_backend/src/domain/mcp_tools/workflow_create_input.dart';
import 'package:agentic_hive_backend/src/domain/mcp_tools/workflow_patcher.dart';
import 'package:agentic_hive_backend/src/domain/mcp_tools/workflow_text_formatter.dart';
import 'package:agentic_hive_backend/src/domain/nodes/antigravity_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/child_run_port.dart';
import 'package:agentic_hive_backend/src/domain/nodes/claude_code_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/codex_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_registry.dart';
import 'package:agentic_hive_backend/src/domain/nodes/pty_session.dart';
import 'package:agentic_hive_backend/src/domain/overview/overview_repository.dart';
import 'package:agentic_hive_backend/src/domain/overview/overview_service.dart';
import 'package:agentic_hive_backend/src/domain/pauses/pause_repository.dart';
import 'package:agentic_hive_backend/src/domain/pauses/pause_service.dart';
import 'package:agentic_hive_backend/src/domain/result_contract/human_pause_gateway.dart';
import 'package:agentic_hive_backend/src/domain/result_contract/result_contract_coordinator.dart';
import 'package:agentic_hive_backend/src/domain/result_contract/result_contract_validator.dart';
import 'package:agentic_hive_backend/src/domain/runs/checkpoint_repository.dart';
import 'package:agentic_hive_backend/src/domain/runs/pausing_human_approval_port.dart';
import 'package:agentic_hive_backend/src/domain/runs/process_tree_killer.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_attachment_store.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_event_repository.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_log_store.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_preparation_registry.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_recovery_service.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_repository.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_service.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_transcript_service.dart';
import 'package:agentic_hive_backend/src/domain/settings/executable_validator.dart';
import 'package:agentic_hive_backend/src/domain/settings/execution_settings_service.dart';
import 'package:agentic_hive_backend/src/domain/settings/settings_repository.dart';
import 'package:agentic_hive_backend/src/domain/settings/settings_service.dart';
import 'package:agentic_hive_backend/src/domain/settings/workspace_settings_store.dart';
import 'package:agentic_hive_backend/src/domain/skills/bundled_skill_loader.dart';
import 'package:agentic_hive_backend/src/domain/skills/file_system_opener.dart';
import 'package:agentic_hive_backend/src/domain/skills/skill_auto_install_mark_store.dart';
import 'package:agentic_hive_backend/src/domain/skills/skill_auto_install_service.dart';
import 'package:agentic_hive_backend/src/domain/skills/skill_discovery_service.dart';
import 'package:agentic_hive_backend/src/domain/subagents/subagent_owner.dart';
import 'package:agentic_hive_backend/src/domain/subagents/subagent_repository.dart';
import 'package:agentic_hive_backend/src/domain/subagents/subagent_service.dart';
import 'package:agentic_hive_backend/src/domain/subagents/subagent_worktree_helper.dart';
import 'package:agentic_hive_backend/src/domain/workflows/workflow_deletion_events.dart';
import 'package:agentic_hive_backend/src/domain/workflows/workflow_deletion_registry.dart';
import 'package:agentic_hive_backend/src/domain/workflows/workflow_events.dart';
import 'package:agentic_hive_backend/src/domain/workflows/workflow_normalizer.dart';
import 'package:agentic_hive_backend/src/domain/workflows/workflow_repository.dart';
import 'package:agentic_hive_backend/src/domain/workflows/workflow_service.dart';
import 'package:agentic_hive_backend/src/domain/workflows/workflow_validator.dart';
import 'package:agentic_hive_backend/src/domain/workflows/workspace_workflow_repository.dart';
import 'package:agentic_hive_backend/src/domain/workspace/shadow_snapshot_service.dart';
import 'package:agentic_hive_backend/src/domain/workspace/snapshot_repository.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_capabilities_service.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_events.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_repository.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_service.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/active_run_lookup.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/temporary_worktree_cleanup.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/worktree_service.dart';
import 'package:agentic_hive_backend/src/http/api_handler.dart';
import 'package:agentic_hive_backend/src/http/handlers/shutdown_handler.dart';
import 'package:agentic_hive_backend/src/http/handlers/status_handler.dart';
import 'package:agentic_hive_backend/src/logging/log_formatter.dart';
import 'package:agentic_hive_backend/src/logging/log_sink.dart';
import 'package:agentic_hive_backend/src/logging/logging_setup.dart';
import 'package:agentic_hive_backend/src/logging/redactor.dart';
import 'package:agentic_hive_backend/src/mcp/hive_mcp_locator.dart';
import 'package:agentic_hive_backend/src/server/backend_server.dart';
import 'package:agentic_hive_backend/src/server/local_socket.dart';
import 'package:agentic_hive_backend/src/server/server_info_file.dart';
import 'package:agentic_hive_backend/src/version.dart';
import 'package:agentic_hive_backend/src/ws/connection_registry.dart';
import 'package:agentic_hive_backend/src/ws/ws_gateway.dart';
import 'package:agentic_hive_backend/src/ws/ws_model_catalog_events.dart';
import 'package:agentic_hive_backend/src/ws/ws_workflow_deletion_events.dart';
import 'package:agentic_hive_backend/src/ws/ws_workflow_events.dart';
import 'package:agentic_hive_backend/src/ws/ws_workspace_events.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:get_it/get_it.dart';

Future<void> _noOpShutdown() async {}

/// Registers every backend dependency in [di].
///
/// The single place that wires implementations to interfaces. Classes receive
/// their dependencies through constructors and never call `GetIt` themselves.
/// Tests pass `GetIt.asNewInstance()` and may push a scope that shadows any
/// registration.
///
/// `di.reset()` disposes in reverse order: server and WebSockets first,
/// then the database, then logging.
Future<void> registerDependencies(
  GetIt di, {
  required AppConfig config,
  required PlatformPaths platformPaths,
  required DateTime startedAt,
  Future<void> Function()? onShutdown,
  IOSink? consoleOut,
  List<String> agentsMigrationConflicts = const <String>[],
}) async {
  void offerSessionCatalog(ModelCatalog catalog) =>
      unawaited(di<ModelCatalogService>().offerSessionCatalog(catalog));

  di
    ..registerSingleton<AppConfig>(config)
    ..registerSingleton<PlatformPaths>(platformPaths)
    ..registerSingleton<Redactor>(Redactor())
    ..registerSingleton<LogFormatter>(LogFormatter(di<Redactor>()))
    ..registerSingleton<LoggingSetup>(
      LoggingSetup(
        level: config.logLevel,
        sinks: [
          ConsoleLogSink(di<LogFormatter>(), out: consoleOut),
          RotatingFileLogSink(
            di<LogFormatter>(),
            directory: config.logsDir,
            retentionDays: config.logRetentionDays,
          ),
        ],
      ),
      dispose: (logging) => logging.close(),
    )
    ..registerSingletonAsync<AppDatabase>(() async {
      final db = AppDatabase.open(File(config.databasePath));
      await db.customSelect('SELECT 1').get();
      return db;
    }, dispose: (db) => db.close())
    ..registerSingletonWithDependencies<MetadataRepository>(
      () => DriftMetadataRepository(di<AppDatabase>()),
      dependsOn: [AppDatabase],
    )
    ..registerSingletonWithDependencies<DatabaseHealthCheck>(
      () => DriftDatabaseHealthCheck(di<AppDatabase>()),
      dependsOn: [AppDatabase],
    )
    ..registerSingleton<ProcessRunner>(const IoProcessRunner())
    ..registerSingleton<ExecutableLocator>(
      currentExecutableLocator(di<ProcessRunner>()),
    )
    ..registerSingleton<List<HarnessDetector>>([
      ClaudeCodeDetector(
        executableLocator: di<ExecutableLocator>(),
        processRunner: di<ProcessRunner>(),
      ),
      CodexDetector(
        executableLocator: di<ExecutableLocator>(),
        processRunner: di<ProcessRunner>(),
      ),
      GeminiCliDetector(
        executableLocator: di<ExecutableLocator>(),
        processRunner: di<ProcessRunner>(),
      ),
      AntigravityDetector(
        executableLocator: di<ExecutableLocator>(),
        processRunner: di<ProcessRunner>(),
      ),
    ])
    ..registerSingleton<HiveMcpLocator>(
      HiveMcpLocator(pathContext: platformPaths.context),
    )
    ..registerSingleton<HarnessMcpInstallerRegistry>(
      HarnessMcpInstallerRegistry([
        ClaudeCodeMcpInstaller(
          processRunner: di<ProcessRunner>(),
          pathContext: platformPaths.context,
        ),
        CodexMcpInstaller(
          processRunner: di<ProcessRunner>(),
          pathContext: platformPaths.context,
        ),
        GeminiCliMcpInstaller(
          processRunner: di<ProcessRunner>(),
          pathContext: platformPaths.context,
        ),
        AntigravityMcpInstaller(processRunner: di<ProcessRunner>()),
      ]),
    )
    ..registerSingleton<HarnessMcpManagerRegistry>(
      HarnessMcpManagerRegistry([
        ClaudeCodeMcpManager(
          processRunner: di<ProcessRunner>(),
          pathContext: platformPaths.context,
        ),
        CodexMcpManager(
          processRunner: di<ProcessRunner>(),
          pathContext: platformPaths.context,
        ),
        AntigravityMcpManager(
          processRunner: di<ProcessRunner>(),
          pathContext: platformPaths.context,
        ),
      ]),
    )
    ..registerSingleton<HarnessSkillManagerRegistry>(
      HarnessSkillManagerRegistry([
        ClaudeCodeSkillManager(platformPaths: platformPaths),
        CodexSkillManager(platformPaths: platformPaths),
        AntigravitySkillManager(
          platformPaths: platformPaths,
          processRunner: di<ProcessRunner>(),
        ),
        GeminiCliSkillManager(platformPaths: platformPaths),
      ]),
    )
    ..registerSingleton<FileSystemOpener>(currentFileSystemOpener())
    ..registerSingleton<BundledSkillLoader>(LocatedBundledSkillLoader())
    ..registerSingleton<HarnessSkillInstallerRegistry>(
      HarnessSkillInstallerRegistry([
        ClaudeCodeSkillInstaller(
          platformPaths: platformPaths,
          bundledSkillLoader: di<BundledSkillLoader>(),
          appVersion: backendVersion,
        ),
        SharedAgentsSkillInstaller(
          platformPaths: platformPaths,
          bundledSkillLoader: di<BundledSkillLoader>(),
          appVersion: backendVersion,
        ),
        AntigravitySkillInstaller(
          platformPaths: platformPaths,
          bundledSkillLoader: di<BundledSkillLoader>(),
          appVersion: backendVersion,
        ),
      ]),
    )
    ..registerSingleton<List<HarnessAdapterDetector>>([
      ClaudeAgentAcpDetector(
        executableLocator: di<ExecutableLocator>(),
        processRunner: di<ProcessRunner>(),
      ),
      CodexAcpDetector(
        executableLocator: di<ExecutableLocator>(),
        processRunner: di<ProcessRunner>(),
      ),
      AntigravityAcpDetector(
        executableLocator: di<ExecutableLocator>(),
        processRunner: di<ProcessRunner>(),
      ),
    ])
    ..registerSingleton<HarnessService>(
      DefaultHarnessService(
        detectors: di<List<HarnessDetector>>(),
        mcpInstallers: di<HarnessMcpInstallerRegistry>(),
        mcpLocator: di<HiveMcpLocator>(),
        mcpManagers: di<HarnessMcpManagerRegistry>(),
        onMcpServersChanged: (id) async {
          if (di.isRegistered<ChatSessionManager>()) {
            await di<ChatSessionManager>().endIdleSessionsForHarness(id);
          }
        },
        skillInstallers: di<HarnessSkillInstallerRegistry>(),
        adapterDetectors: di<List<HarnessAdapterDetector>>(),
      ),
      dispose: (service) => service.dispose(),
    )
    ..registerSingleton<HarnessSkillService>(
      HarnessSkillService(
        managers: di<HarnessSkillManagerRegistry>(),
        harnesses: di<HarnessService>(),
        opener: di<FileSystemOpener>(),
        onSkillsChanged: (id) async {
          di<ChatCommandsService>().forget(id);
          if (di.isRegistered<ChatSessionManager>()) {
            await di<ChatSessionManager>().endIdleSessionsForHarness(id);
          }
        },
      ),
    )
    ..registerSingletonWithDependencies<WorkflowRepository>(
      () => DriftWorkflowRepository(di<AppDatabase>()),
      dependsOn: [AppDatabase],
    )
    ..registerSingleton<OsProcessPlatform>(currentProcessPlatform())
    ..registerSingleton<DefaultShellProvider>(currentDefaultShellProvider())
    ..registerSingleton<ManagedProcessTreeKiller>(currentProcessTreeKiller())
    ..registerSingleton<ProcessTreeKiller>(
      di<ManagedProcessTreeKiller>().killer,
    )
    ..registerSingleton<ProcessTreeTracker>(
      di<ManagedProcessTreeKiller>().tracker,
    )
    ..registerSingleton<NodeProcessRunner>(
      DartProcessRunner(
        platform: di<OsProcessPlatform>(),
        processTracker: di<ProcessTreeTracker>(),
      ),
    )
    ..registerSingleton<DuplexProcessLauncher>(
      DartDuplexProcessLauncher(
        platform: di<OsProcessPlatform>(),
        processTracker: di<ProcessTreeTracker>(),
      ),
    )
    ..registerSingleton<PtySessionRegistry>(
      PtySessionRegistry(),
      dispose: (registry) => registry.dispose(),
    )
    ..registerSingleton<PtyRunner>(
      currentPtyRunner(
        processTracker: di<ProcessTreeTracker>(),
        processTreeKiller: di<ProcessTreeKiller>(),
        sessionRegistry: di<PtySessionRegistry>(),
      ),
    )
    ..registerSingleton<ResultContractValidator>(
      ResultContractValidator(pathContext: platformPaths.context),
    )
    ..registerSingleton<ResultContractCoordinator>(
      ResultContractCoordinator(validator: di<ResultContractValidator>()),
    )
    ..registerSingleton<HumanPauseGateway>(
      InMemoryHumanPauseGateway(),
      dispose: (gateway) {
        if (gateway is InMemoryHumanPauseGateway) {
          gateway.dispose();
        }
      },
    )
    ..registerSingleton<ResultContract>(
      HiveResultContract(
        coordinator: di<ResultContractCoordinator>(),
        dataDir: config.dataDir,
        socketPath: config.socketPath,
        mcpLocator: di<HiveMcpLocator>(),
        humanPauseGateway: di<HumanPauseGateway>(),
        validator: di<ResultContractValidator>(),
        pathContext: platformPaths.context,
      ),
    )
    ..registerSingleton<ResultContractHandler>(
      ResultContractHandler(
        coordinator: di<ResultContractCoordinator>(),
        humanPauseGateway: di<HumanPauseGateway>(),
      ),
    )
    ..registerSingleton<HumanApprovalPort>(const PausingHumanApprovalPort())
    ..registerSingleton<LocalAgentRepository>(
      LocalAgentRepository(
        agentsDir: config.agentsDir,
        pathContext: platformPaths.context,
      ),
    )
    ..registerSingleton<AgentRepository>(di<LocalAgentRepository>())
    ..registerSingleton<WorkspaceAgentRepositories>(
      LocalWorkspaceAgentRepositories(
        findWorkspace: (id) => di<WorkspaceService>().get(id),
        pathContext: platformPaths.context,
      ),
    )
    ..registerSingleton<AgentPromptResolver>(
      RepositoryAgentPromptResolver(
        di<AgentRepository>(),
        workspaceAgents: (root) => LocalAgentRepository(
          agentsDir: platformPaths.context.join(root, '.agents', 'agents'),
          pathContext: platformPaths.context,
        ),
      ),
    )
    ..registerSingleton<NodeRegistry>(
      NodeRegistry.withDefaults(
        adapterDetectors: di<List<HarnessAdapterDetector>>(),
        catalogAdapterDetectors: [
          ClaudeAgentAcpDetector(
            executableLocator: di<ExecutableLocator>(),
            processRunner: di<ProcessRunner>(),
            timeout: fallbackAdapterProbeTimeout,
            cacheByFingerprint: true,
          ),
          CodexAcpDetector(
            executableLocator: di<ExecutableLocator>(),
            processRunner: di<ProcessRunner>(),
            timeout: fallbackAdapterProbeTimeout,
            cacheByFingerprint: true,
          ),
        ],
        processRunner: di<NodeProcessRunner>(),
        acpProcessLauncher: di<DuplexProcessLauncher>(),
        ptyRunner: di<PtyRunner>(),
        defaultShellProvider: di<DefaultShellProvider>(),
        resultContract: di<ResultContract>(),
        approvalPort: di<HumanApprovalPort>(),
        agentPromptResolver: di<AgentPromptResolver>(),
        processTreeKiller: di<ProcessTreeKiller>(),
        executionSettings: () => di<ExecutionSettingsService>(),
        childRuns: () => di<ChildRunPort>(),
        onSessionCatalog: offerSessionCatalog,
        claudeCodeUsageObserver: (windows) => unawaited(
          di<HarnessUsageService>().ingestPassiveUsage(
            HarnessId.claudeCode,
            windows,
          ),
        ),
      ),
    )
    ..registerSingleton<WorkflowValidator>(
      WorkflowValidator(nodeRegistry: di<NodeRegistry>()),
    )
    ..registerSingleton<WorkflowNormalizer>(
      WorkflowNormalizer(di<NodeRegistry>()),
    )
    ..registerSingletonWithDependencies<WorkspaceRepository>(
      () => DriftWorkspaceRepository(di<AppDatabase>()),
      dependsOn: [AppDatabase],
    )
    ..registerSingleton<WorkspaceWorkflowRepository>(
      FileWorkspaceWorkflowRepository(pathContext: platformPaths.context),
    )
    ..registerSingletonWithDependencies<RunRepository>(
      () => DriftRunRepository(di<AppDatabase>()),
      dependsOn: [AppDatabase],
    )
    ..registerSingletonWithDependencies<CheckpointRepository>(
      () => DriftCheckpointRepository(di<AppDatabase>()),
      dependsOn: [AppDatabase],
    )
    ..registerSingletonWithDependencies<DriftRunEventRepository>(
      () => DriftRunEventRepository(di<AppDatabase>()),
      dependsOn: [AppDatabase],
      dispose: (repo) => repo.close(),
    )
    ..registerSingletonWithDependencies<RunEventRepository>(
      () => di<DriftRunEventRepository>(),
      dependsOn: [DriftRunEventRepository],
    )
    ..registerSingletonWithDependencies<DriftPauseRepository>(
      () => DriftPauseRepository(di<AppDatabase>()),
      dependsOn: [AppDatabase],
      dispose: (repo) => repo.close(),
    )
    ..registerSingletonWithDependencies<PauseRepository>(
      () => di<DriftPauseRepository>(),
      dependsOn: [DriftPauseRepository],
    )
    ..registerSingleton<RunLogStore>(
      FileRunLogStore(
        runsDir: config.runsDir,
        pathContext: platformPaths.context,
      ),
      dispose: (store) => store.close(),
    )
    ..registerSingletonWithDependencies<RunTranscriptService>(
      () => RunTranscriptService(
        runs: di<RunRepository>(),
        events: di<RunEventRepository>(),
        logStore: di<RunLogStore>(),
        nodes: di<NodeRegistry>(),
        runEvents: di<DriftRunEventRepository>().events,
      ),
      dependsOn: [RunRepository, RunEventRepository, DriftRunEventRepository],
      dispose: (service) => service.close(),
    )
    ..registerSingleton<RunAttachmentStore>(
      FileRunAttachmentStore(
        runsDir: config.runsDir,
        pathContext: platformPaths.context,
      ),
    )
    ..registerSingleton<GitClient>(
      GitClient(di<ProcessRunner>(), tracked: di<NodeProcessRunner>()),
    )
    ..registerSingleton<WorkspaceCapabilitiesService>(
      WorkspaceCapabilitiesService(di<GitClient>()),
    )
    ..registerSingletonWithDependencies<ChatRepository>(
      () => DriftChatRepository(di<AppDatabase>()),
      dependsOn: [AppDatabase],
    )
    ..registerSingleton<ChatFolderStore>(
      FileChatFolderStore(
        chatsDir: config.chatsDir,
        pathContext: platformPaths.context,
      ),
    )
    ..registerSingleton<List<AcpHarnessProfile>>([
      AntigravityNode(
        processLauncher: di<DuplexProcessLauncher>(),
        resultContract: di<ResultContract>(),
        agentPromptResolver: di<AgentPromptResolver>(),
        onSessionCatalog: offerSessionCatalog,
      ),
      ClaudeCodeAcpNode(
        processLauncher: di<DuplexProcessLauncher>(),
        resultContract: di<ResultContract>(),
        agentPromptResolver: di<AgentPromptResolver>(),
        onSessionCatalog: offerSessionCatalog,
      ),
      CodexAcpNode(
        processLauncher: di<DuplexProcessLauncher>(),
        resultContract: di<ResultContract>(),
        agentPromptResolver: di<AgentPromptResolver>(),
        onSessionCatalog: offerSessionCatalog,
      ),
    ])
    ..registerSingleton<SkillDiscoveryService>(
      LocalAgentsSkillDiscoveryService(
        platformPaths: platformPaths,
        managers: di<HarnessSkillManagerRegistry>(),
      ),
    )
    ..registerSingleton<ChatCommandsService>(
      DefaultChatCommandsService(
        profiles: di<List<AcpHarnessProfile>>(),
        skillDiscovery: di<SkillDiscoveryService>(),
        pathContext: platformPaths.context,
      ),
      dispose: (service) => service.dispose(),
    )
    ..registerSingleton<ChatMentionSearch>(
      FsChatMentionSearch(
        processRunner: di<ProcessRunner>(),
        pathContext: platformPaths.context,
      ),
    )
    ..registerSingleton<ChatReviewReader>(
      GitChatReviewReader(
        processRunner: di<ProcessRunner>(),
        pathContext: platformPaths.context,
      ),
    )
    ..registerSingleton<ChatReviewWatcher>(
      FsChatReviewWatcher(
        tree: currentFolderTreeWatcher(processRunner: di<ProcessRunner>()),
        pathContext: platformPaths.context,
      ),
      dispose: (watcher) => watcher.close(),
    )
    ..registerSingletonWithDependencies<ChatSessionManager>(
      () => ChatSessionManager(
        chats: di<ChatRepository>(),
        folders: di<ChatFolderStore>(),
        commands: di<ChatCommandsService>(),
        skills: di<SkillDiscoveryService>(),
        mcpManagers: di<HarnessMcpManagerRegistry>(),
        harnessExecutablePath: (id) =>
            di<HarnessService>().cachedInfo(id)?.executablePath,
        pathContext: platformPaths.context,
        onChatNoViewers: di<ChatReviewWatcher>().stopChat,
        hiveMcpServer: (chatId) {
          final cmd = di<HiveMcpLocator>().resolve().valueOrNull;
          if (cmd == null) return null;
          return AcpStdioMcpServer(
            name: 'hive',
            command: cmd.executable,
            args: cmd.chatArgumentsFor(
              socketPath: config.socketPath,
              chatId: chatId,
            ),
            env: <String, String>{
              'HIVE_SOCKET_PATH': config.socketPath,
              'HIVE_CHAT_ID': chatId,
            },
          );
        },
        profiles: di<List<AcpHarnessProfile>>(),
      ),
      dependsOn: [ChatRepository],
      dispose: (manager) => manager.dispose(),
    )
    ..registerSingletonWithDependencies<WorkspaceService>(
      () => WorkspaceService(
        workspaces: di<WorkspaceRepository>(),
        capabilities: di<WorkspaceCapabilitiesService>(),
        chats: di<ChatRepository>(),
        chatFolders: di<ChatFolderStore>(),
        chatSessions: di<ChatSessionManager>(),
        pathContext: platformPaths.context,
      ),
      dependsOn: [WorkspaceRepository, ChatRepository, ChatSessionManager],
    )
    ..registerSingletonWithDependencies<WorkspaceWorkflowWatcher>(
      () => WorkspaceWorkflowWatcher(
        workspaces: di<WorkspaceRepository>(),
        repository: di<WorkspaceWorkflowRepository>(),
        validator: di<WorkflowValidator>(),
        registry: di<ConnectionRegistry>(),
        pathContext: platformPaths.context,
      ),
      dependsOn: [WorkspaceRepository],
      dispose: (watcher) => watcher.close(),
    )
    ..registerSingletonWithDependencies<WorkspaceBranchWatcher>(
      () => WorkspaceBranchWatcher(
        workspaces: di<WorkspaceRepository>(),
        events: di<WorkspaceEvents>(),
        pathContext: platformPaths.context,
      ),
      dependsOn: [WorkspaceRepository],
      dispose: (watcher) => watcher.close(),
    )
    ..registerSingletonWithDependencies<WorkspacesHandler>(
      () => WorkspacesHandler(
        service: di<WorkspaceService>(),
        onChanged: () async {
          await di<WorkspaceAgentWatchers>().sync();
          await di<WorkspaceBranchWatcher>().sync();
        },
        events: di<WorkspaceEvents>(),
      ),
      dependsOn: [WorkspaceService],
    )
    ..registerSingletonWithDependencies<SettingsRepository>(
      () => DriftSettingsRepository(di<AppDatabase>()),
      dependsOn: [AppDatabase],
    )
    ..registerSingleton<WorkspaceSettingsStore>(
      FileWorkspaceSettingsStore(pathContext: platformPaths.context),
    )
    ..registerSingletonWithDependencies<ExecutionSettingsService>(
      () => DefaultExecutionSettingsService(
        settings: di<SettingsRepository>(),
        workspaces: di<WorkspaceRepository>(),
        store: di<WorkspaceSettingsStore>(),
        shellProvider: di<DefaultShellProvider>(),
      ),
      dependsOn: [SettingsRepository, WorkspaceRepository],
    )
    ..registerSingletonWithDependencies<ExecutionSettingsHandler>(
      () => ExecutionSettingsHandler(di<ExecutionSettingsService>()),
      dependsOn: [ExecutionSettingsService],
    )
    ..registerSingletonWithDependencies<ActiveRunLookup>(
      () => RunRepositoryActiveRunLookup(di<RunRepository>()),
      dependsOn: [RunRepository],
    )
    ..registerSingletonWithDependencies<WorktreeService>(
      () => WorktreeService(
        git: di<GitClient>(),
        activeRuns: di<ActiveRunLookup>(),
        worktreesDir: config.worktreesDir,
        events: di<WorkspaceEvents>(),
        pathContext: platformPaths.context,
      ),
      dependsOn: [ActiveRunLookup],
    )
    ..registerSingletonWithDependencies<WorktreesHandler>(
      () => WorktreesHandler(
        workspaces: di<WorkspaceService>(),
        worktrees: di<WorktreeService>(),
      ),
      dependsOn: [WorkspaceService, WorktreeService],
    )
    ..registerSingletonWithDependencies<SnapshotRepository>(
      () => DriftSnapshotRepository(di<AppDatabase>()),
      dependsOn: [AppDatabase],
    )
    ..registerSingletonWithDependencies<ShadowSnapshotService>(
      () => ShadowSnapshotService(
        git: di<GitClient>(),
        runs: di<RunRepository>(),
        snapshots: di<SnapshotRepository>(),
        events: di<RunEventRepository>(),
        snapshotsDir: config.snapshotsDir,
        pathContext: platformPaths.context,
      ),
      dependsOn: [RunRepository, SnapshotRepository, RunEventRepository],
    )
    ..registerSingletonWithDependencies<WorkspaceHandler>(
      () => WorkspaceHandler(
        capabilities: di<WorkspaceCapabilitiesService>(),
        snapshots: di<ShadowSnapshotService>(),
      ),
      dependsOn: [ShadowSnapshotService],
    )
    ..registerSingletonWithDependencies<TemporaryWorktreeCleanup>(
      () => TemporaryWorktreeCleanup(
        runs: di<RunRepository>(),
        events: di<RunEventRepository>(),
        workspaces: di<WorkspaceRepository>(),
        worktrees: di<WorktreeService>(),
        activeRuns: di<ActiveRunLookup>(),
      ),
      dependsOn: [
        RunRepository,
        RunEventRepository,
        WorkspaceRepository,
        WorktreeService,
        ActiveRunLookup,
      ],
    )
    ..registerSingletonWithDependencies<RunRecoveryService>(
      () => RunRecoveryService(
        runs: di<RunRepository>(),
        checkpoints: di<CheckpointRepository>(),
        events: di<RunEventRepository>(),
        worktrees: di<WorktreeService>(),
        attachments: di<RunAttachmentStore>(),
        worktreeCleanup: di<TemporaryWorktreeCleanup>(),
      ),
      dependsOn: [
        RunRepository,
        CheckpointRepository,
        RunEventRepository,
        WorktreeService,
        TemporaryWorktreeCleanup,
      ],
    )
    ..registerSingleton<RunPreparationRegistry>(RunPreparationRegistry())
    ..registerSingletonWithDependencies<GraphEngine>(
      () => GraphEngine(
        registry: di<NodeRegistry>(),
        runs: di<RunRepository>(),
        checkpoints: di<CheckpointRepository>(),
        events: di<RunEventRepository>(),
        recovery: di<RunRecoveryService>(),
        snapshots: di<ShadowSnapshotService>(),
        pauseGateway: di<HumanPauseGateway>(),
        processTreeKiller: di<ProcessTreeKiller>(),
        pauses: di<PauseRepository>(),
        logStore: di<RunLogStore>(),
        attachments: di<RunAttachmentStore>(),
        preparations: di<RunPreparationRegistry>(),
        worktreeCleanup: di<TemporaryWorktreeCleanup>(),
      ),
      dependsOn: [
        RunRepository,
        CheckpointRepository,
        RunEventRepository,
        RunRecoveryService,
        ShadowSnapshotService,
        PauseRepository,
        TemporaryWorktreeCleanup,
      ],
    )
    ..registerSingleton<WorkflowDeletionRegistry>(WorkflowDeletionRegistry())
    ..registerSingletonWithDependencies<RunService>(
      () => RunService(
        runs: di<RunRepository>(),
        checkpoints: di<CheckpointRepository>(),
        events: di<RunEventRepository>(),
        snapshots: di<ShadowSnapshotService>(),
        workflows: di<WorkflowRepository>(),
        workspaceWorkflows: di<WorkspaceWorkflowRepository>(),
        workflowValidator: di<WorkflowValidator>(),
        workspaces: di<WorkspaceService>(),
        worktrees: di<WorktreeService>(),
        executionSettings: di<ExecutionSettingsService>(),
        engine: di<GraphEngine>(),
        logStore: di<RunLogStore>(),
        transcripts: di<RunTranscriptService>(),
        attachments: di<RunAttachmentStore>(),
        deletions: di<WorkflowDeletionRegistry>(),
        processTreeKiller: di<ProcessTreeKiller>(),
        normalizer: di<WorkflowNormalizer>(),
        preparations: di<RunPreparationRegistry>(),
        pathContext: platformPaths.context,
      ),
      dependsOn: [
        RunRepository,
        CheckpointRepository,
        RunEventRepository,
        ShadowSnapshotService,
        WorkflowRepository,
        WorkspaceService,
        WorktreeService,
        ExecutionSettingsService,
        GraphEngine,
        RunTranscriptService,
      ],
      dispose: (service) => service.dispose(),
    )
    ..registerSingletonWithDependencies<ChildRunPort>(
      () => di<RunService>(),
      dependsOn: [RunService],
    )
    ..registerSingletonWithDependencies<WorkflowService>(
      () => WorkflowService(
        repository: di<WorkflowRepository>(),
        validator: di<WorkflowValidator>(),
        workspaceWorkflows: di<WorkspaceWorkflowRepository>(),
        workspaces: di<WorkspaceRepository>(),
        runsDeleter: di<RunService>(),
        deletions: di<WorkflowDeletionRegistry>(),
        deletionEvents: di<WorkflowDeletionEvents>(),
        normalizer: di<WorkflowNormalizer>(),
      ),
      dependsOn: [WorkflowRepository, WorkspaceRepository, RunService],
    )
    ..registerSingletonWithDependencies<WorkflowHandler>(
      () => WorkflowHandler(service: di<WorkflowService>()),
      dependsOn: [WorkflowService],
    )
    ..registerSingletonWithDependencies<WorkflowDeletionHandler>(
      () => WorkflowDeletionHandler(service: di<WorkflowService>()),
      dependsOn: [WorkflowService],
    )
    ..registerSingletonWithDependencies<McpScopeResolver>(
      () => McpScopeResolver(
        workspaces: di<WorkspaceRepository>(),
        worktreesDir: config.worktreesDir,
        path: platformPaths.context,
      ),
      dependsOn: [WorkspaceRepository],
    )
    ..registerSingletonWithDependencies<McpToolRegistry>(
      () {
        const formatter = WorkflowTextFormatter();
        final scopes = di<McpScopeResolver>();
        final workflows = di<WorkflowService>();
        return McpToolRegistry([
          ListWorkspacesTool(
            workspaces: di<WorkspaceRepository>(),
            globalWorkflows: di<WorkflowRepository>(),
            workspaceWorkflows: di<WorkspaceWorkflowRepository>(),
            formatter: formatter,
          ),
          ListWorkflowsTool(
            scopes: scopes,
            workflows: workflows,
            formatter: formatter,
          ),
          GetWorkflowTool(
            scopes: scopes,
            workflows: workflows,
            formatter: formatter,
          ),
          CreateWorkflowTool(
            scopes: scopes,
            workflows: workflows,
            parser: WorkflowCreateInputParser(
              describe: di<NodeRegistry>().descriptorFor,
            ),
            formatter: formatter,
            events: di<WorkflowEvents>(),
          ),
          DuplicateWorkflowTool(
            scopes: scopes,
            workflows: workflows,
            formatter: formatter,
            events: di<WorkflowEvents>(),
          ),
          EditWorkflowTool(
            scopes: scopes,
            workflows: workflows,
            patcher: WorkflowPatcher(
              describe: di<NodeRegistry>().descriptorFor,
            ),
            formatter: formatter,
            events: di<WorkflowEvents>(),
          ),
          DeleteWorkflowTool(
            scopes: scopes,
            workflows: workflows,
            events: di<WorkflowEvents>(),
          ),
          ListBuildingBlocksTool(
            scopes: scopes,
            nodeTypes: () => di<NodeRegistry>().descriptors,
            agents: di<AgentService>(),
            formatter: const BuildingBlocksTextFormatter(),
          ),
        ]);
      },
      dependsOn: [
        McpScopeResolver,
        WorkflowService,
        WorkflowRepository,
        WorkspaceRepository,
      ],
    )
    ..registerSingletonWithDependencies<McpToolsHandler>(
      () => McpToolsHandler(registry: di<McpToolRegistry>()),
      dependsOn: [McpToolRegistry],
    )
    ..registerSingletonWithDependencies<RunsHandler>(
      () => RunsHandler(service: di<RunService>()),
      dependsOn: [RunService],
    )
    ..registerSingletonWithDependencies<PauseService>(
      () => PauseService(
        pauses: di<PauseRepository>(),
        pauseGateway: di<HumanPauseGateway>(),
        resumePausedRun: di<RunService>().resumePausedRun,
      ),
      dependsOn: [PauseRepository, RunService],
    )
    ..registerSingletonWithDependencies<PausesHandler>(
      () => PausesHandler(service: di<PauseService>()),
      dependsOn: [PauseService],
    )
    ..registerSingletonWithDependencies<OverviewRepository>(
      () => RepositoryOverviewRepository(
        runs: di<RunRepository>(),
        events: di<RunEventRepository>(),
        pauses: di<PauseRepository>(),
        agents: di<AgentRepository>(),
      ),
      dependsOn: [RunRepository, RunEventRepository, PauseRepository],
    )
    ..registerSingletonWithDependencies<OverviewService>(
      () => OverviewService(di<OverviewRepository>()),
      dependsOn: [OverviewRepository],
    )
    ..registerSingletonWithDependencies<OverviewHandler>(
      () => OverviewHandler(service: di<OverviewService>()),
      dependsOn: [OverviewService],
    )
    ..registerSingleton<ConnectionRegistry>(ConnectionRegistry())
    ..registerSingleton<WorkspaceEvents>(
      WsWorkspaceEvents(di<ConnectionRegistry>()),
    )
    ..registerSingleton<WorkflowDeletionEvents>(
      WsWorkflowDeletionEvents(di<ConnectionRegistry>()),
    )
    ..registerSingleton<WorkflowEvents>(
      WsWorkflowEvents(di<ConnectionRegistry>()),
    )
    ..registerSingleton<ModelCatalogEvents>(
      WsModelCatalogEvents(di<ConnectionRegistry>()),
    )
    ..registerSingletonWithDependencies<ModelCatalogRepository>(
      () => DriftModelCatalogRepository(di<AppDatabase>()),
      dependsOn: [AppDatabase],
    )
    ..registerSingletonWithDependencies<ModelCatalogService>(
      () => DefaultModelCatalogService(
        registry: di<NodeRegistry>(),
        repository: di<ModelCatalogRepository>(),
        events: di<ModelCatalogEvents>(),
        executableLocator: di<ExecutableLocator>(),
      ),
      dependsOn: [ModelCatalogRepository],
    )
    ..registerSingletonWithDependencies<ModelCatalogPrewarmer>(
      () => DefaultModelCatalogPrewarmer(
        harnesses: di<HarnessService>(),
        catalogs: di<ModelCatalogService>(),
      ),
      dependsOn: [ModelCatalogService],
      dispose: (prewarmer) => prewarmer.dispose(),
    )
    ..registerSingletonWithDependencies<ModelCatalogHandler>(
      () => ModelCatalogHandler(service: di<ModelCatalogService>()),
      dependsOn: [ModelCatalogService],
    )
    ..registerSingleton<AgentService>(
      AgentService(
        di<AgentRepository>(),
        workspaces: di<WorkspaceAgentRepositories>(),
        layer: LayeredAgentRepository.new,
        onWorkspaceAgentsChanged: () => di<WorkspaceAgentWatchers>().sync(),
      ),
    )
    ..registerSingletonWithDependencies<AgentsMigrationHandler>(
      () => AgentsMigrationHandler(
        AgentsMigrationService(
          legacyDir: config.legacyAgentsDir,
          targetDir: config.agentsDir,
          conflicts: agentsMigrationConflicts,
          settings: di<SettingsRepository>(),
        ),
      ),
      dependsOn: [SettingsRepository],
    )
    ..registerSingleton<AgentsHandler>(AgentsHandler(di<AgentService>()))
    ..registerSingletonWithDependencies<SubagentRepository>(
      () => DriftSubagentRepository(di<AppDatabase>()),
      dependsOn: [AppDatabase],
    )
    ..registerSingletonWithDependencies<SubagentWorktreeHelper>(
      () => SubagentWorktreeHelper(
        worktrees: di<WorktreeService>(),
        git: di<GitClient>(),
        pathContext: platformPaths.context,
      ),
      dependsOn: [WorktreeService],
    )
    ..registerSingletonWithDependencies<SubagentService>(
      () => SubagentService(
        repository: di<SubagentRepository>(),
        worktreeHelper: di<SubagentWorktreeHelper>(),
        harnesses: di<HarnessService>(),
        modelCatalog: di<ModelCatalogService>(),
        agents: di<AgentService>(),
        agentPrompts: di<AgentPromptResolver>(),
        profiles: di<List<AcpHarnessProfile>>(),
        subagentsDir: platformPaths.context.join(config.dataDir, 'subagents'),
        humanPauseGateway: di<HumanPauseGateway>(),
        hiveMcpServer: (subagentId) {
          final cmd = di<HiveMcpLocator>().resolve().valueOrNull;
          if (cmd == null) return null;
          return AcpStdioMcpServer(
            name: 'hive',
            command: cmd.executable,
            args: cmd.subagentArgumentsFor(
              socketPath: config.socketPath,
              subagentId: subagentId,
            ),
            env: <String, String>{
              'HIVE_SOCKET_PATH': config.socketPath,
              'HIVE_SUBAGENT_ID': subagentId,
            },
          );
        },
      ),
      dependsOn: [
        SubagentRepository,
        SubagentWorktreeHelper,
        ModelCatalogService,
      ],
      dispose: (service) => service.dispose(),
    )
    ..registerSingletonWithDependencies<SubagentsHandler>(
      () => SubagentsHandler(service: di<SubagentService>()),
      dependsOn: [SubagentService],
    )
    ..registerSingletonWithDependencies<ChatService>(
      () => ChatService(
        chats: di<ChatRepository>(),
        folders: di<ChatFolderStore>(),
        workspaces: di<WorkspaceRepository>(),
        worktrees: di<WorktreeService>(),
        agents: di<AgentService>(),
        harnesses: di<HarnessService>(),
        executionSettings: di<ExecutionSettingsService>(),
        sessions: di<ChatSessionManager>(),
        agentPrompts: di<AgentPromptResolver>(),
        commands: di<ChatCommandsService>(),
        mentionSearch: di<ChatMentionSearch>(),
        mcpManagers: di<HarnessMcpManagerRegistry>(),
        skills: di<HarnessSkillService>(),
        subagents: di<SubagentService>(),
        pathContext: platformPaths.context,
      ),
      dependsOn: [
        ChatRepository,
        WorkspaceRepository,
        WorktreeService,
        ExecutionSettingsService,
        ChatSessionManager,
        SubagentService,
      ],
    )
    ..registerSingletonWithDependencies<ChatReviewService>(
      () => ChatReviewService(
        chats: di<ChatRepository>(),
        reader: di<ChatReviewReader>(),
        watcher: di<ChatReviewWatcher>(),
      ),
      dependsOn: [ChatRepository],
    )
    ..registerSingletonWithDependencies<ChatReviewDiscardService>(
      () => ChatReviewDiscardService(
        chats: di<ChatRepository>(),
        folders: di<ChatFolderStore>(),
        activity: LiveChatFolderActivityChecker(
          sessions: di<ChatSessionManager>(),
          chats: di<ChatRepository>(),
          activeRuns: di<ActiveRunLookup>(),
          pathContext: platformPaths.context,
        ),
        discarder: GitChatReviewDiscarder(
          processRunner: di<ProcessRunner>(),
          pathContext: platformPaths.context,
        ),
        queue: FolderOperationQueue(pathContext: platformPaths.context),
      ),
      dependsOn: [ChatRepository, ChatSessionManager, ActiveRunLookup],
    )
    ..registerSingletonWithDependencies<ChatsHandler>(
      () => ChatsHandler(
        service: di<ChatService>(),
        reviewService: di<ChatReviewService>(),
        discardService: di<ChatReviewDiscardService>(),
      ),
      dependsOn: [ChatService, ChatReviewService, ChatReviewDiscardService],
    )
    ..registerSingletonWithDependencies<WorkspaceAgentWatchers>(
      () => WorkspaceAgentWatchers(
        listWorkspaces: () => di<WorkspaceService>().list(),
        repositoryFor: di<WorkspaceAgentRepositories>().forRoot,
        registry: di<ConnectionRegistry>(),
        pathContext: platformPaths.context,
      ),
      dependsOn: [WorkspaceService],
      dispose: (watchers) => watchers.close(),
    )
    ..registerSingletonAsync<AgentDirectoryWatcher>(() async {
      final watcher = AgentDirectoryWatcher(
        agentsDir: config.agentsDir,
        repository: di<AgentRepository>(),
        registry: di<ConnectionRegistry>(),
        pathContext: platformPaths.context,
      );
      await watcher.start();
      return watcher;
    }, dispose: (watcher) => watcher.close())
    ..registerSingleton<ExecutableValidator>(currentExecutableValidator())
    ..registerSingletonWithDependencies<SettingsService>(
      () => DefaultSettingsService(
        repository: di<SettingsRepository>(),
        config: config,
        executableValidator: di<ExecutableValidator>(),
        agentRepository: di<LocalAgentRepository>(),
        agentDirectoryWatcher: di<AgentDirectoryWatcher>(),
        harnessService: di<HarnessService>(),
        pathContext: platformPaths.context,
      ),
      dependsOn: [SettingsRepository, AgentDirectoryWatcher],
      dispose: (service) => service.dispose(),
    )
    ..registerSingletonWithDependencies<SettingsHandler>(
      () => SettingsHandler(di<SettingsService>()),
      dependsOn: [SettingsService],
    )
    ..registerSingletonWithDependencies<UsageLimitAnnouncementRepository>(
      () => DriftUsageLimitAnnouncementRepository(di<AppDatabase>()),
      dependsOn: [AppDatabase],
    )
    ..registerSingletonWithDependencies<UsageThresholdDetector>(
      () => UsageThresholdDetector(
        repository: di<UsageLimitAnnouncementRepository>(),
      ),
      dependsOn: [UsageLimitAnnouncementRepository],
      dispose: (detector) => detector.dispose(),
    )
    ..registerSingletonWithDependencies<UsageSnapshotRepository>(
      () => DriftUsageSnapshotRepository(di<AppDatabase>()),
      dependsOn: [AppDatabase],
    )
    ..registerSingletonWithDependencies<HarnessUsageService>(
      () => HarnessUsageService(
        harnessService: di<HarnessService>(),
        settingsService: di<SettingsService>(),
        probes: harnessUsageProbes(
          executableLocator: di<ExecutableLocator>(),
          processRunner: di<ProcessRunner>(),
          processLauncher: di<DuplexProcessLauncher>(),
        ),
        thresholdDetector: di<UsageThresholdDetector>(),
        snapshots: di<UsageSnapshotRepository>(),
      ),
      dependsOn: [
        SettingsService,
        UsageThresholdDetector,
        UsageSnapshotRepository,
      ],
      dispose: (service) => service.dispose(),
    )
    ..registerSingletonWithDependencies<HarnessUsageHandler>(
      () => HarnessUsageHandler(service: di<HarnessUsageService>()),
      dependsOn: [HarnessUsageService],
    )
    ..registerSingletonWithDependencies<SkillAutoInstallMarkStore>(
      () => MetadataSkillAutoInstallMarkStore(di<MetadataRepository>()),
      dependsOn: [MetadataRepository],
    )
    ..registerSingletonWithDependencies<SkillAutoInstallService>(
      () => DefaultSkillAutoInstallService(
        harnessService: di<HarnessService>(),
        settingsService: di<SettingsService>(),
        markStore: di<SkillAutoInstallMarkStore>(),
        skillInstallers: di<HarnessSkillInstallerRegistry>(),
        mcpInstallers: di<HarnessMcpInstallerRegistry>(),
      ),
      dependsOn: [SettingsService, SkillAutoInstallMarkStore],
      dispose: (service) => service.dispose(),
    )
    ..registerSingletonWithDependencies<SkillAutoInstallHandler>(
      () => SkillAutoInstallHandler(di<SkillAutoInstallService>()),
      dependsOn: [SkillAutoInstallService],
    )
    ..registerSingletonWithDependencies<HarnessMcpSignInService>(
      () => DefaultHarnessMcpSignInService(
        mcpManagers: di<HarnessMcpManagerRegistry>(),
        processLauncher: di<DuplexProcessLauncher>(),
        processTreeKiller: di<ProcessTreeKiller>(),
        defaultWorkingDirectory: resolveUserHomePath(),
        resolveExecutable: (id) async {
          final cached = di<HarnessService>().cachedInfo(id);
          if (cached != null) return cached.executablePath;
          final listed = await di<HarnessService>().listHarnesses();
          if (listed case Success<List<HarnessInfo>>(:final value)) {
            for (final info in value) {
              if (info.id == id) return info.executablePath;
            }
          }
          return null;
        },
        resolveChatFolder: (chatId) async {
          final chatResult = await di<ChatRepository>().getById(chatId);
          if (chatResult case FailureResult<Chat>(:final failure)) {
            return FailureResult(failure);
          }
          final chat = chatResult.valueOrNull!;
          if (!Directory(chat.targetPath).existsSync()) {
            return FailureResult(
              ChatFolderMissingFailure(
                "This chat's folder no longer exists.",
                path: chat.targetPath,
              ),
            );
          }
          return Success(chat.targetPath);
        },
        onSignInSucceeded: (id) async {
          if (di.isRegistered<ChatSessionManager>()) {
            await di<ChatSessionManager>().endIdleSessionsForHarness(id);
          }
        },
      ),
      dependsOn: [ChatRepository],
      dispose: (service) => service.dispose(),
    )
    ..registerSingletonWithDependencies<HarnessesHandler>(
      () => HarnessesHandler(
        harnessService: di<HarnessService>(),
        mcpSignInService: di<HarnessMcpSignInService>(),
        skillService: di<HarnessSkillService>(),
      ),
      dependsOn: [HarnessMcpSignInService],
    )
    ..registerSingletonWithDependencies<WsGateway>(
      () => WsGateway(
        registry: di<ConnectionRegistry>(),
        pingInterval: config.webSocketPingInterval,
        serverVersion: backendVersion,
        harnessStatusUpdates: di<HarnessService>().statusUpdates,
        harnessMcpSignInUpdates: di<HarnessMcpSignInService>().updates,
        settingsUpdates: di<SettingsService>().settingsUpdates,
        runEvents: di<DriftRunEventRepository>().events,
        runOutputs: di<RunTranscriptService>().outputs,
        ptySessions: di<PtySessionRegistry>(),
        chatSessions: di<ChatSessionManager>(),
        reviewEvents: di<ChatReviewWatcher>().events,
        pauseCreated: di<DriftPauseRepository>().created,
        pauseResolved: di<DriftPauseRepository>().resolved,
        skillAutoInstalls: di<SkillAutoInstallService>().notices,
        usageThresholdCrossings: di<UsageThresholdDetector>().crossings,
        usageUpdates: di<HarnessUsageService>().updates,
        subagentEvents: di<SubagentService>().events,
      ),
      dependsOn: [
        SettingsService,
        DriftRunEventRepository,
        DriftPauseRepository,
        SkillAutoInstallService,
        RunTranscriptService,
        UsageThresholdDetector,
        HarnessUsageService,
        ChatSessionManager,
        HarnessMcpSignInService,
        SubagentService,
      ],
      dispose: (gateway) => gateway.close(),
    )
    ..registerSingletonWithDependencies<StatusHandler>(
      () => StatusHandler(
        databaseHealthCheck: di<DatabaseHealthCheck>(),
        version: backendVersion,
        dataDir: config.dataDir,
        startedAt: startedAt,
      ),
      dependsOn: [DatabaseHealthCheck],
    )
    ..registerSingleton<ShutdownHandler>(
      ShutdownHandler(onShutdown: onShutdown ?? _noOpShutdown),
    )
    ..registerSingletonWithDependencies<BackendServer>(
      () => BackendServer(
        handler: buildApiHandler(
          statusHandler: di<StatusHandler>(),
          shutdownHandler: di<ShutdownHandler>(),
          webSocketHandler: di<WsGateway>().handler,
          agentsHandler: di<AgentsHandler>(),
          agentsMigrationHandler: di<AgentsMigrationHandler>(),
          harnessesHandler: di<HarnessesHandler>(),
          harnessUsageHandler: di<HarnessUsageHandler>(),
          modelCatalogHandler: di<ModelCatalogHandler>(),
          workflowHandler: di<WorkflowHandler>(),
          workflowDeletionHandler: di<WorkflowDeletionHandler>(),
          resultContractHandler: di<ResultContractHandler>(),
          mcpToolsHandler: di<McpToolsHandler>(),
          runsHandler: di<RunsHandler>(),
          pausesHandler: di<PausesHandler>(),
          overviewHandler: di<OverviewHandler>(),
          workspaceHandler: di<WorkspaceHandler>(),
          workspacesHandler: di<WorkspacesHandler>(),
          worktreesHandler: di<WorktreesHandler>(),
          chatsHandler: di<ChatsHandler>(),
          settingsHandler: di<SettingsHandler>(),
          executionSettingsHandler: di<ExecutionSettingsHandler>(),
          skillAutoInstallHandler: di<SkillAutoInstallHandler>(),
          subagentsHandler: di<SubagentsHandler>(),
        ),
        socket: LocalSocket(
          config.socketPath,
          maxPathBytes: platformPaths.maxSocketPathBytes,
        ),
        serverInfo: ServerInfoFile(config.serverInfoPath),
        connections: di<ConnectionRegistry>(),
        version: backendVersion,
      ),
      dependsOn: [
        StatusHandler,
        AgentDirectoryWatcher,
        WorkflowHandler,
        WorkflowDeletionHandler,
        McpToolsHandler,
        RunsHandler,
        PausesHandler,
        OverviewHandler,
        WorkspaceHandler,
        WorkspacesHandler,
        WorktreesHandler,
        ChatsHandler,
        SettingsHandler,
        HarnessUsageHandler,
        ExecutionSettingsHandler,
        SkillAutoInstallHandler,
        SubagentsHandler,
        WsGateway,
      ],
      dispose: (server) => server.stop(),
    );

  await di.allReady();

  final subagents = di<SubagentService>();
  di<ResultContractCoordinator>().activeSubagentNames =
      subagents.activeSubagentNamesForAttempt;
  di<RunService>().onRunCancelling = subagents.stopAllForRun;
  subagents.attachCallbacks(
    resolveOwner: (owner) async {
      switch (owner) {
        case ChatSubagentOwner(:final chatId):
          final chatRes = await di<ChatRepository>().getById(chatId);
          if (chatRes case FailureResult<Chat>(:final failure)) {
            return FailureResult(failure);
          }
          final chat = chatRes.valueOrNull!;
          Workspace? ws;
          if (chat.workspaceId case final wsId?) {
            ws = (await di<WorkspaceRepository>().getById(wsId)).valueOrNull;
          }
          return Success(
            ResolvedSubagentOwner(
              owner: owner,
              workingDirectory: chat.targetPath,
              fullPermissions: chat.fullPermissions,
              workspace: ws,
              turnId: di<ChatSessionManager>().activeTurnId(chatId),
            ),
          );
        case RunNodeSubagentOwner(:final runId):
          final runRes = await di<RunRepository>().getById(runId);
          if (runRes case FailureResult<Run>(:final failure)) {
            return FailureResult(failure);
          }
          final run = runRes.valueOrNull!;
          Workspace? ws;
          if (run.workspaceId case final wsId?) {
            ws = (await di<WorkspaceRepository>().getById(wsId)).valueOrNull;
          }
          return Success(
            ResolvedSubagentOwner(
              owner: owner,
              workingDirectory: run.worktreePath ?? run.workspaceRoot,
              fullPermissions: run.fullPermissions,
              workspace: ws,
            ),
          );
      }
    },
    deliverToChat: di<ChatService>().deliverSubagentMessage,
    recordChatSubagentStarted: (chatId, {required subagent, turnId}) async {
      await di<ChatSessionManager>().addSubagentStarted(
        chatId,
        subagent: subagent,
        turnId: turnId,
      );
    },
    emitChatEvent: di<ChatSessionManager>().emitEvent,
    recordChatRestartNotice: (chatId, names) async {
      await di<ChatSessionManager>().addDivider(
        chatId,
        ChatDividerKind.sessionRestored,
        label:
            'Subagent(s) cancelled by backend restart: '
            '${names.join(', ')}',
      );
    },
  );

  await di<WorkspaceAgentWatchers>().sync();
  await di<WorkspaceWorkflowWatcher>().start();
  await di<WorkspaceBranchWatcher>().start();
}
