import 'dart:async';
import 'dart:io';

import 'package:agentic_hive_backend/src/config/app_config.dart';
import 'package:agentic_hive_backend/src/config/platform_paths.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/agents/agents_directory_migration.dart';
import 'package:agentic_hive_backend/src/di/dependencies.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_usage_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_prewarmer.dart';
import 'package:agentic_hive_backend/src/domain/pauses/pause_service.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_recovery_service.dart';
import 'package:agentic_hive_backend/src/domain/settings/settings_service.dart';
import 'package:agentic_hive_backend/src/domain/skills/skill_auto_install_service.dart';
import 'package:agentic_hive_backend/src/domain/subagents/subagent_service.dart';
import 'package:agentic_hive_backend/src/logging/log_event.dart';
import 'package:agentic_hive_backend/src/server/backend_server.dart';
import 'package:agentic_hive_backend/src/server/local_socket.dart';
import 'package:get_it/get_it.dart';
import 'package:logging/logging.dart';

/// A running backend: the entry point for `bin/server.dart` and for
/// integration tests.
final class Backend {
  new _(this._di, this.config);

  final GetIt _di;
  final Completer<void> _stopped = Completer<void>();
  Future<void>? _stopping;

  /// The configuration the backend was started with.
  final AppConfig config;

  /// Path of the Unix socket the backend listens on.
  String get socketPath => config.socketPath;

  /// Completes when [stop] finishes, including when triggered via
  /// `POST /api/v1/shutdown`.
  Future<void> get done => _stopped.future;

  /// Prepares the data folder, wires dependencies and starts serving.
  ///
  /// Pass a fresh `GetIt.asNewInstance()` as [di] in tests.
  ///
  /// [enableSkillAutoInstall] starts the automatic skill install. Off by
  /// default so tests never write into the real home folder.
  ///
  /// [enableModelCatalogPrewarm] starts the background model catalog prewarm
  /// after serving begins. Off by default so tests never spawn real harness
  /// CLIs.
  ///
  /// [enableUsageWarmUp] hydrates persisted usage snapshots, starts the usage
  /// scheduler, and kicks off parallel warm-up probes. Off by default so
  /// tests never launch real harness CLIs.
  static Future<Backend> start({
    required AppConfig config,
    PlatformPaths? platformPaths,
    GetIt? di,
    IOSink? consoleOut,
    bool enableSkillAutoInstall = false,
    bool enableModelCatalogPrewarm = false,
    bool enableUsageWarmUp = false,
  }) async {
    final paths = platformPaths ?? currentPlatformPaths();
    final container = di ?? GetIt.instance;
    final startedAt = DateTime.now();

    await Directory(config.dataDir).create(recursive: true);
    await paths.restrictToOwner(config.dataDir);
    await Directory(config.agentsDir).create(recursive: true);
    final agentsMigration = await AgentsDirectoryMigration(
      legacyDir: config.legacyAgentsDir,
      targetDir: config.agentsDir,
    ).run();

    // Fail fast, before opening the database or touching the log files, when
    // the path is too long or another backend already serves this folder.
    await LocalSocket(
      config.socketPath,
      maxPathBytes: paths.maxSocketPathBytes,
    ).prepare();

    final backend = Backend._(container, config);
    try {
      await registerDependencies(
        container,
        config: config,
        platformPaths: paths,
        startedAt: startedAt,
        onShutdown: backend.stop,
        consoleOut: consoleOut,
        agentsMigrationConflicts: agentsMigration.conflicts,
      );
      await container<SettingsService>().applyPersistedSettings();
      final recovery = await container<RunRecoveryService>()
          .recoverOrphanedRuns();
      if (recovery case FailureResult<int>(:final failure)) {
        throw StateError('Orphaned run recovery failed: ${failure.message}');
      }
      final interruptedChats = await container<ChatService>()
          .markInterruptedTurns();
      if (interruptedChats case FailureResult<int>(:final failure)) {
        throw StateError(
          'Interrupted chat turn recovery failed: ${failure.message}',
        );
      }
      final interruptedSubagents = await container<SubagentService>()
          .recoverInterruptedOnStartup();
      if (interruptedSubagents case FailureResult<int>(:final failure)) {
        throw StateError(
          'Interrupted subagent recovery failed: ${failure.message}',
        );
      }
      await container<ChatService>().sweepOrphanFolders();
      // A permission belongs to one live process, which ended with the
      // previous backend (ADR 0034).
      final expired = await container<PauseService>()
          .expirePermissionRequests();
      if (expired case FailureResult<int>(:final failure)) {
        Logger('backend').warning(
          LogEvent(
            'backend.permission_expiry_failed',
            fields: {'error': failure.message},
          ),
        );
      }
      if (enableUsageWarmUp) {
        await container<HarnessUsageService>().start();
      }
      await container<BackendServer>().start(startedAt: startedAt);
      // Delivery may start a harness turn, so it never blocks startup.
      unawaited(container<SubagentService>().deliverPendingRestartNotices());
      if (enableSkillAutoInstall) {
        container<SkillAutoInstallService>().start();
      }
      if (enableModelCatalogPrewarm) {
        container<ModelCatalogPrewarmer>().start();
      }
    } on Object {
      await container.reset();
      rethrow;
    }
    return backend;
  }

  /// Stops the server, closes WebSockets and the database, flushes logs.
  Future<void> stop() => _stopping ??= _performStop();

  Future<void> _performStop() async {
    try {
      await _di.reset();
    } finally {
      if (!_stopped.isCompleted) _stopped.complete();
    }
  }
}
