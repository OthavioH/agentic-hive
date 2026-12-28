import 'dart:async';
import 'dart:convert';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/engine/graph_engine.dart';
import 'package:agentic_hive_backend/src/domain/engine/resume_input.dart';
import 'package:agentic_hive_backend/src/domain/nodes/child_run_port.dart';
import 'package:agentic_hive_backend/src/domain/runs/checkpoint_repository.dart';
import 'package:agentic_hive_backend/src/domain/runs/node_override_applier.dart';
import 'package:agentic_hive_backend/src/domain/runs/process_tree_killer.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_attachment_store.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_attachment_validator.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_canceller.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_event_repository.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_log_store.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_preparation_registry.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_repository.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_target_preparer.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_transcript_service.dart';
import 'package:agentic_hive_backend/src/domain/settings/execution_settings_service.dart';
import 'package:agentic_hive_backend/src/domain/workflows/workflow_deletion_registry.dart';
import 'package:agentic_hive_backend/src/domain/workflows/workflow_normalizer.dart';
import 'package:agentic_hive_backend/src/domain/workflows/workflow_repository.dart';
import 'package:agentic_hive_backend/src/domain/workflows/workflow_runs_deleter.dart';
import 'package:agentic_hive_backend/src/domain/workflows/workflow_validator.dart';
import 'package:agentic_hive_backend/src/domain/workflows/workspace_workflow_repository.dart';
import 'package:agentic_hive_backend/src/domain/workspace/shadow_snapshot_service.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_preparation_service.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_service.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/worktree_service.dart';
import 'package:agentic_hive_backend/src/logging/log_event.dart';
import 'package:agentic_hive_backend/src/util/canonical_folder.dart';
import 'package:agentic_hive_backend/src/util/ids.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

/// Domain service / coordinator for starting, querying, resuming, cancelling,
/// and deleting [Run]s, [Checkpoint]s, [RunEvent]s, and node logs.
final class RunService implements WorkflowRunsDeleter, ChildRunPort {
  /// Creates a run service.
  new({
    required this._runs,
    required this._checkpoints,
    required this._events,
    this._snapshots,
    this._workflows,
    this._workspaceWorkflows,
    this._workflowValidator,
    this._workspaces,
    this._worktrees,
    this._executionSettings,
    this._engine,
    this._canceller,
    this._logStore,
    this._transcripts,
    this._attachments,
    this._deletions,
    this._processTreeKiller,
    this._normalizer,
    RunPreparationRegistry? preparations,
    p.Context? pathContext,
    String Function()? generateId,
    DateTime Function()? now,
  }) : _preparations = preparations ?? RunPreparationRegistry(),
       _pathContext = pathContext ?? p.context,
       _generateId = generateId ?? randomId,
       _now = now ?? _utcNow;

  /// Default page size when querying run events without an explicit limit.
  static const int defaultEventsLimit = 200;

  /// Maximum page size allowed when querying run events.
  static const int maxEventsLimit = 1000;

  /// Maximum UTF-8 byte length allowed for [StartRunRequest.input] (64 KiB).
  static const int maxInputBytes = 64 * 1024;

  static final _log = Logger('run_service');

  static DateTime _utcNow() => DateTime.now().toUtc();

  final RunRepository _runs;
  final CheckpointRepository _checkpoints;
  final RunEventRepository _events;
  final ShadowSnapshotService? _snapshots;
  final WorkflowRepository? _workflows;
  final WorkspaceWorkflowRepository? _workspaceWorkflows;
  final WorkflowValidator? _workflowValidator;
  final WorkspaceService? _workspaces;
  final WorktreeService? _worktrees;
  final ExecutionSettingsService? _executionSettings;
  final GraphEngine? _engine;

  /// Overrides the engine as canceller (tests only).
  final RunCanceller? _canceller;

  RunCanceller? get _effectiveCanceller => _canceller ?? _engine;
  final RunLogStore? _logStore;
  final RunTranscriptService? _transcripts;
  final RunAttachmentStore? _attachments;
  final WorkflowDeletionRegistry? _deletions;
  final ProcessTreeKiller? _processTreeKiller;
  final WorkflowNormalizer? _normalizer;
  final RunPreparationRegistry _preparations;
  final p.Context _pathContext;
  final String Function() _generateId;
  final DateTime Function() _now;

  final Map<String, Future<void>> _activeExecutions = <String, Future<void>>{};

  /// Synchronously reserved canonical target folders (the primary checkout or
  /// a worktree) for in-flight run starts/resumes before the database status
  /// is persisted, and for preparing runs until preparation transitions to
  /// `running` or cleanup finishes (ADR 0025, ADR 0031).
  final Set<String> _reservedFolders = <String>{};

  /// Synchronously claimed run IDs currently entering [resumeRun] so concurrent
  /// duplicate resume requests receive `409 Conflict`.
  final Set<String> _resumingRunIds = <String>{};

  /// Per-parent mutex serializing lent-folder child runs across all fan-out
  /// nodes of the same parent (ADR 0029).
  final Map<String, Completer<void>> _lendLocks = <String, Completer<void>>{};

  Future<void Function()> _acquireLendLock(String parentRunId) async {
    while (true) {
      final current = _lendLocks[parentRunId];
      if (current == null) {
        final completer = Completer<void>();
        _lendLocks[parentRunId] = completer;
        return () {
          if (identical(_lendLocks[parentRunId], completer)) {
            _lendLocks.remove(parentRunId);
          }
          if (!completer.isCompleted) {
            completer.complete();
          }
        };
      }
      await current.future;
    }
  }

  /// Waits for any in-flight background run executions launched by [startRun]
  /// or [resumeRun] to settle.
  Future<void> waitForActiveExecutions() async {
    while (_activeExecutions.isNotEmpty) {
      await Future.wait(_activeExecutions.values.toList(growable: false));
    }
  }

  /// Cancels any active in-flight run executions and waits for them to settle
  /// before backend shutdown closes the log store and database.
  Future<void> dispose() async {
    if (_activeExecutions.isNotEmpty) {
      final activeIds = _activeExecutions.keys.toList(growable: false);
      for (final runId in activeIds) {
        try {
          await (_preparations.cancel(runId) ?? _engine?.cancel(runId));
        } on Object {
          // Best-effort cancellation on shutdown.
        }
      }
    }
    await waitForActiveExecutions();
  }

  Workflow _normalize(Workflow workflow) =>
      _normalizer?.normalize(workflow) ?? workflow;

  /// Resolves [workflowId] for a run: workspace-scoped workflows of the run's
  /// workspace first, then global ones (ADR 0025). Workspace workflow ids are
  /// file slugs and global ids are random, so a hit in either is unambiguous.
  Future<Result<Workflow>> _resolveWorkflow(
    WorkflowRepository globalWorkflows,
    String workflowId,
    String? workspaceRoot,
  ) async {
    final scoped = _workspaceWorkflows;
    if (scoped != null && workspaceRoot != null) {
      final inWorkspace = await scoped.getById(workspaceRoot, workflowId);
      if (inWorkspace is Success<Workflow>) {
        return inWorkspace.map(_normalize);
      }
    }
    return (await globalWorkflows.getById(workflowId)).map(_normalize);
  }

  /// Validates [request] (including any per-run node overrides, which are
  /// applied to the run's frozen definition), resolves where the run executes
  /// (the primary checkout, an existing worktree or a new worktree), enforces
  /// the one-active-run-per-folder guard, creates the [Run] (as `preparing`
  /// for a new worktree, `running` otherwise), and starts preparation and/or
  /// `GraphEngine` execution asynchronously (ADR 0031).
  Future<Result<Run>> startRun(StartRunRequest request) => _startRun(request);

  Future<Result<Run>> _startRun(
    StartRunRequest request, {
    ChildRunRequest? child,
  }) async {
    final workflowId = request.workflowId.trim();
    if (workflowId.isEmpty) {
      return const FailureResult(
        ValidationFailure('Field "workflowId" must not be blank.'),
      );
    }
    final workspaceId = request.workspaceId.trim();
    if (workspaceId.isEmpty) {
      return const FailureResult(
        ValidationFailure('Field "workspaceId" must not be blank.'),
      );
    }
    final deleting = _deletingFailureFor(workflowId, workspaceId);
    if (deleting != null) return FailureResult(deleting);
    final workspaceService = _workspaces;
    if (workspaceService == null) {
      return const FailureResult(
        UnexpectedFailure('Workspace registry is not configured.'),
      );
    }
    final found = await workspaceService.get(workspaceId);
    if (found case FailureResult<Workspace>(:final failure)) {
      return FailureResult(failure);
    }
    final workspace = found.valueOrNull!;
    final workspaceRoot = workspace.rootPath;

    final rawInput = request.input?.trim();
    final runInput = (rawInput != null && rawInput.isNotEmpty)
        ? rawInput
        : null;
    if (runInput != null && utf8.encode(runInput).length > maxInputBytes) {
      return const FailureResult(
        ValidationFailure(
          'Field "input" must not exceed $maxInputBytes bytes.',
        ),
      );
    }

    final decodedAttachments = decodeRunAttachments(request.attachments);
    if (decodedAttachments case FailureResult(:final failure)) {
      return FailureResult(failure);
    }
    final attachmentFiles = decodedAttachments.valueOrNull!;
    if (attachmentFiles.isNotEmpty && _attachments == null) {
      return const FailureResult(
        UnexpectedFailure('Run attachment store is not configured.'),
      );
    }

    final workflows = _workflows;
    final engine = _engine;
    if (workflows == null || engine == null) {
      return const FailureResult(
        UnexpectedFailure('Run execution dependencies are not configured.'),
      );
    }

    // No target means the primary checkout (ADR 0025).
    final target = child != null
        ? RunTarget.newWorktree(
            name: child.worktreeName,
            baseBranch: child.baseCommit,
          )
        : request.target ?? const RunTarget.primary();
    final lend = child?.placement == ChildRunPlacement.lentFolder;
    var ignorePatterns = request.ignorePatterns;
    // A child follows its parent run, never the current setting (ADR 0034).
    var fullPermissions = child?.fullPermissions ?? false;
    var removeSetting = false;
    final executionSettings = _executionSettings;
    if (executionSettings != null &&
        (child == null || ignorePatterns == null)) {
      final effective = await executionSettings.effectiveFor(workspace.id);
      if (effective case FailureResult<EffectiveExecutionSettings>(
        :final failure,
      )) {
        return FailureResult(failure);
      }
      ignorePatterns ??= effective.valueOrNull!.ignorePatterns;
      removeSetting = effective.valueOrNull!.removeTemporaryWorktreesOnFinish;
      if (child == null) {
        fullPermissions = effective.valueOrNull!.fullPermissions;
      }
    }

    String? reservedFolder;
    RunTargetPreparer? preparer;
    void Function()? releaseLend;
    var launched = false;
    var launchedPreparing = false;

    // Claims [folder] for this run, or reports the conflicting active run.
    Future<ConflictFailure?> claim(String folder) async {
      final key = canonicalFolder(folder, _pathContext);
      if (!_reservedFolders.add(key)) {
        return ConflictFailure(
          'An active run is already starting or executing in "$key".',
        );
      }
      reservedFolder = key;
      return await _checkFolderConflict(key);
    }

    try {
      if (lend && child != null) {
        releaseLend = await _acquireLendLock(child.parentRunId);
        if (engine.isStopping(child.parentRunId)) {
          return FailureResult(
            ValidationFailure('Parent run "${child.parentRunId}" is stopping.'),
          );
        }
      }
      final Workflow workflow;
      if (child != null) {
        workflow = child.workflow;
      } else {
        final workflowResult = await _resolveWorkflow(
          workflows,
          workflowId,
          workspaceRoot,
        );
        if (workflowResult case FailureResult<Workflow>(:final failure)) {
          return FailureResult(failure);
        }
        workflow = workflowResult.valueOrNull!;
      }

      if (_workflowValidator != null) {
        final validation = _workflowValidator.validate(workflow);
        if (!validation.isValid) {
          final message = validation.issues
              .where((i) => i.severity == WorkflowValidationSeverity.error)
              .map((i) => i.message)
              .join('; ');
          return FailureResult(
            ValidationFailure(
              'Workflow "${workflow.name}" is invalid: $message',
            ),
          );
        }
      }

      final overridesResult = _applyOverrides(workflow, request.nodeOverrides);
      if (overridesResult case FailureResult<Workflow>(:final failure)) {
        return FailureResult(failure);
      }
      final effectiveWorkflow = overridesResult.valueOrNull!;

      final runId = _generateId();
      final PreparedWorkspace prepared;
      if (lend) {
        prepared = PreparedWorkspace(
          targetFolder: workspaceRoot,
          isolationMode: WorkspaceIsolationMode.direct,
        );
      } else {
        final targetPreparer = preparer = RunTargetPreparer.forTarget(
          target,
          worktrees: _worktrees,
        );
        final preparedResult = await targetPreparer.prepare(
          workspace: workspace,
          runId: runId,
          claim: claim,
        );
        if (preparedResult case FailureResult<PreparedWorkspace>(
          :final failure,
        )) {
          return FailureResult(failure);
        }
        prepared = preparedResult.valueOrNull!;
      }

      final preparing = prepared.reservation != null;
      final temporary = prepared.reservation != null;
      final removeOnFinish =
          temporary &&
          switch (child?.childWorktrees) {
            null => request.removeWorktreeOnFinish ?? removeSetting,
            ChildWorktreePolicy.useAppSetting => removeSetting,
            ChildWorktreePolicy.delete => true,
            ChildWorktreePolicy.keep => false,
          };
      var attachmentsWritten = false;
      var rowCreated = false;
      var undone = false;
      Future<void> undo() async {
        if (undone) return;
        undone = true;
        _snapshots?.configureRunExclusions(runId, const []);
        if (rowCreated) {
          final now = _now().toUtc();
          await _runs.updateStatus(
            runId,
            status: RunStatus.failed,
            changedAt: now,
            finishedAt: now,
            errorMessage: 'Run preparation aborted before start.',
          );
          await _runs.delete(runId);
        }
        if (attachmentsWritten) {
          await _attachments?.deleteRun(runId);
        }
        await preparer?.discard(workspace, prepared);
      }

      try {
        if (ignorePatterns != null && ignorePatterns.isNotEmpty) {
          _snapshots?.configureRunExclusions(runId, ignorePatterns);
        }

        final run = Run(
          id: runId,
          workflowId: workflow.id,
          workflowName: workflow.name,
          workflowDefinition: effectiveWorkflow,
          workspaceRoot: workspaceRoot,
          workspaceId: workspace.id,
          status: preparing ? RunStatus.preparing : RunStatus.running,
          startedAt: _now().toUtc(),
          isolationMode: prepared.isolationMode,
          worktreePath: prepared.worktreePath,
          worktreeBranch: prepared.worktreeBranch,
          input: runInput,
          attachments: attachmentFiles.isEmpty
              ? null
              : [for (final f in attachmentFiles) f.toMetadata()],
          parentRunId: child?.parentRunId,
          parentNodeId: child?.parentNodeId,
          childIndex: child?.index,
          childName: child?.name,
          fullPermissions: fullPermissions,
          removeWorktreeOnFinish: removeOnFinish,
          worktreeTemporary: temporary,
        );

        if (_deletingFailureFor(workflowId, workspace.id)
            case final deletingFailure?) {
          await undo();
          return FailureResult(deletingFailure);
        }

        if (attachmentFiles.isNotEmpty) {
          final written = await _attachments!.write(runId, attachmentFiles);
          if (written case FailureResult(:final failure)) {
            await undo();
            return FailureResult(failure);
          }
          attachmentsWritten = true;
        }

        final createResult = await _runs.create(
          run,
          reservation: prepared.reservation,
        );
        if (createResult case FailureResult<Run>(:final failure)) {
          await undo();
          return FailureResult(failure);
        }
        rowCreated = true;

        if (prepared.worktreePath case final path?) {
          final cleared = await _runs.clearWorktreeTemporary(
            workspaceId: workspace.id,
            worktreePath: path,
            exceptRunId: runId,
          );
          if (cleared case FailureResult<void>(:final failure)) {
            await undo();
            return FailureResult(failure);
          }
        }

        if (preparing) {
          if (_deletingFailureFor(workflowId, workspace.id)
              case final deletingFailure?) {
            await undo();
            return FailureResult(deletingFailure);
          }
          final appended = await _events.append(
            id: _generateId(),
            runId: runId,
            type: RunEventType.runPreparing,
            createdAt: run.startedAt,
            payload: <String, Object?>{
              'worktreePath': run.worktreePath,
              'worktreeBranch': run.worktreeBranch,
            },
          );
          if (appended case FailureResult<RunEvent>(:final failure)) {
            await undo();
            return FailureResult(failure);
          }
          final folderToRelease = reservedFolder;
          var folderReleased = false;
          void releaseFolder() {
            if (folderReleased) return;
            folderReleased = true;
            if (folderToRelease != null) {
              _reservedFolders.remove(folderToRelease);
            }
          }

          final prep = _Preparation(
            run,
            workspace,
            preparer!,
            prepared,
            releaseFolder,
          );
          _preparations.register(runId, () => _cancelPreparation(prep));
          launched = true;
          launchedPreparing = true;
          _launchBackground(runId, () => _prepareThenStart(prep, engine));
          return Success(run);
        }

        launched = true;
        _launchBackground(
          runId,
          () => engine.start(runId),
          onSettled: releaseLend,
        );
        return Success(run);
      } on Object {
        if (!launched) {
          await undo();
        }
        rethrow;
      }
    } finally {
      if (!launched) {
        releaseLend?.call();
      }
      final reserved = reservedFolder;
      if (reserved != null && !launchedPreparing) {
        // Once a synchronous run row is persisted as `running` (or if setup
        // failed), the DB status check owns the guard. Preparing runs hold the
        // reservation until preparation completes or cleanup finishes.
        _reservedFolders.remove(reserved);
      }
    }
  }

  /// Optional hook invoked when a run is cancelled so running subagents are
  /// stopped alongside the run's node processes (ADR 0052).
  Future<void> Function(String runId)? onRunCancelling;

  /// Initiates cancellation for an active run or retries cancellation for a
  /// `cancellationUncertain` run.
  Future<Result<Run>> cancelRun(String id) async {
    if (_preparations.cancel(id) case final pending?) return await pending;
    await onRunCancelling?.call(id);
    final canceller = _effectiveCanceller;
    if (canceller == null) {
      return const FailureResult(
        UnexpectedFailure('GraphEngine is not configured.'),
      );
    }
    return await canceller.cancel(id);
  }

  /// Resumes an `interrupted` run from its latest checkpoint.
  ///
  /// Returns [WorkflowDeletingFailure] (`409 workflow_deleting`) while the
  /// run's workflow is being deleted (ADR 0027), and [ConflictFailure]
  /// (`409 Conflict`) when the run is `paused`, is already being resumed, or
  /// is in any status other than `interrupted`.
  Future<Result<Run>> resumeRun(String id) async {
    final runResult = await _runs.getById(id);
    if (runResult case FailureResult<Run>(:final failure)) {
      return FailureResult(failure);
    }
    final run = runResult.valueOrNull!;
    final workflowId = run.workflowId;
    final deleting = workflowId == null
        ? null
        : _deletingFailureFor(workflowId, run.workspaceId);
    if (deleting != null) return FailureResult(deleting);
    return await _resumeWithStatus(id, expectedStatus: RunStatus.interrupted);
  }

  /// The refusal for a run or start of [workflowId] in [workspaceId] while
  /// that workflow is being deleted: the workspace's operation first, then the
  /// global one with the same id (ADR 0027). Null when nothing is deleting.
  WorkflowDeletingFailure? _deletingFailureFor(
    String workflowId,
    String? workspaceId,
  ) {
    final deletions = _deletions;
    final deleting =
        deletions?.runningFor(
          workflowId,
          scope: DefinitionScope.ofWorkspaceId(workspaceId),
        ) ??
        deletions?.runningFor(workflowId);
    if (deleting == null) return null;
    return WorkflowDeletingFailure(
      'Workflow "$workflowId" is being deleted.',
      operationId: deleting.id,
    );
  }

  /// Resumes a `paused` run with [input] (either an [ApprovalDecisionInput]
  /// or a post-restart [HumanAnswerInput]), or queues [input] into an active
  /// execution of [id] when another paused branch of the same run was just
  /// answered.
  Future<Result<Run>> resumePausedRun(
    String id, {
    required ResumeInput input,
  }) async {
    final engine = _engine;
    if (engine == null) {
      return const FailureResult(
        UnexpectedFailure('GraphEngine is not configured.'),
      );
    }

    final runResult = await _runs.getById(id);
    if (runResult case FailureResult<Run>(:final failure)) {
      return FailureResult(failure);
    }
    final run = runResult.valueOrNull!;

    var reservedDirect = false;
    String? targetFolder;
    var launched = false;
    try {
      if (!engine.isExecuting(id)) {
        targetFolder = canonicalFolder(_targetFolder(run), _pathContext);
        if (!_isLentChildWithExecutingParent(run, engine)) {
          if (!_reservedFolders.add(targetFolder)) {
            return FailureResult(
              ConflictFailure(
                'An active run is already starting or executing in '
                '"$targetFolder".',
              ),
            );
          }
          reservedDirect = true;
        }
        final conflict = await _checkFolderConflict(
          targetFolder,
          excludeRunIds: _resumeConflictExclusions(run),
        );
        if (conflict != null) return FailureResult(conflict);
      }

      final started = await engine.beginPausedResume(id, input: input);
      if (started case FailureResult<({Run run, Future<Result<Run>> done})>(
        :final failure,
      )) {
        return FailureResult(failure);
      }
      final (run: resumedRun, :done) = started.valueOrNull!;
      if (!_activeExecutions.containsKey(id)) {
        launched = true;
        _launchBackground(
          id,
          () => done,
          onSettled: () {
            if (reservedDirect && targetFolder != null) {
              _reservedFolders.remove(targetFolder);
            }
          },
        );
      }
      return Success(resumedRun);
    } finally {
      if (!launched && reservedDirect && targetFolder != null) {
        _reservedFolders.remove(targetFolder);
      }
    }
  }

  Future<Result<Run>> _resumeWithStatus(
    String id, {
    required RunStatus expectedStatus,
    ResumeInput? input,
  }) async {
    final engine = _engine;
    if (engine == null) {
      return const FailureResult(
        UnexpectedFailure('GraphEngine is not configured.'),
      );
    }

    if (!_resumingRunIds.add(id) || engine.isExecuting(id)) {
      return FailureResult(
        ConflictFailure('Run "$id" is already being resumed or executed.'),
      );
    }

    var reservedDirect = false;
    String? targetFolder;
    void Function()? releaseLend;
    var launched = false;
    try {
      final runResult = await _runs.getById(id);
      if (runResult case FailureResult<Run>(:final failure)) {
        return FailureResult(failure);
      }
      final run = runResult.valueOrNull!;

      if (run.status != expectedStatus) {
        return FailureResult(
          ConflictFailure(
            'Run "$id" is ${run.status.name}; only ${expectedStatus.name} '
            'runs can be resumed.',
          ),
        );
      }

      {
        final parentExecuting = _isLentChildWithExecutingParent(run, engine);
        targetFolder = canonicalFolder(_targetFolder(run), _pathContext);
        if (!parentExecuting) {
          if (!_reservedFolders.add(targetFolder)) {
            return FailureResult(
              ConflictFailure(
                'An active run is already starting or executing in '
                '"$targetFolder".',
              ),
            );
          }
          reservedDirect = true;
        }
        final conflict = await _checkFolderConflict(
          targetFolder,
          excludeRunIds: _resumeConflictExclusions(run),
        );
        if (conflict != null) return FailureResult(conflict);
        if (parentExecuting) {
          releaseLend = await _acquireLendLock(run.parentRunId!);
        }
      }

      launched = true;
      _launchBackground(
        id,
        () => engine.resume(id, input: input),
        onSettled: () {
          releaseLend?.call();
          _resumingRunIds.remove(id);
          if (reservedDirect && targetFolder != null) {
            _reservedFolders.remove(targetFolder);
          }
        },
      );
      return Success(run);
    } finally {
      if (!launched) {
        releaseLend?.call();
        _resumingRunIds.remove(id);
        if (reservedDirect && targetFolder != null) {
          _reservedFolders.remove(targetFolder);
        }
      }
    }
  }

  /// Returns stored `stdout`/`stderr` logs for `(runId, nodeId)` for [attempt]
  /// (defaulting to the latest attempt).
  Future<Result<RunNodeLogsResponse>> getNodeLogs({
    required String runId,
    required String nodeId,
    int? attempt,
    int? tail,
  }) async {
    final runResult = await _runs.getById(runId);
    if (runResult case FailureResult<Run>(:final failure)) {
      return FailureResult(failure);
    }
    final run = (runResult as Success<Run>).value;

    final logStore = _logStore;
    if (logStore == null) {
      return Success(
        RunNodeLogsResponse(
          runId: runId,
          nodeId: nodeId,
          attempt: attempt ?? 1,
        ),
      );
    }

    final logsResult = await logStore.readLogs(
      runId: runId,
      nodeId: nodeId,
      attempt: attempt,
      tailLines: tail,
    );
    final transcripts = _transcripts;
    if (transcripts != null) {
      if (logsResult case Success(:final value)) {
        return await transcripts.withTranscript(
          run,
          value,
          tailed: tail != null,
        );
      }
    }
    return logsResult;
  }

  void _launchBackground(
    String runId,
    Future<Result<Run>> Function() task, {
    void Function()? onSettled,
  }) {
    final future = () async {
      try {
        final result = await task();
        if (result case FailureResult<Run>(:final failure)) {
          await _handleBackgroundFailure(runId, failure.message);
        }
      } on Object catch (error, stackTrace) {
        _log.severe(
          LogEvent(
            'runs.background_execution_crashed',
            fields: {'runId': runId, 'error': '$error'},
          ),
          error,
          stackTrace,
        );
        await _handleBackgroundFailure(
          runId,
          'Background run execution crashed: $error',
        );
      }
    }();
    _activeExecutions[runId] = future;
    unawaited(
      future.whenComplete(() {
        onSettled?.call();
        if (identical(_activeExecutions[runId], future)) {
          unawaited(_activeExecutions.remove(runId));
        }
      }),
    );
  }

  Future<Result<Run>> _prepareThenStart(
    _Preparation p,
    GraphEngine engine,
  ) async {
    Future<Result<Run>> failPreparation(String message) async {
      final failing = p.failing = Completer<void>();
      try {
        await _handleBackgroundFailure(p.run.id, message);
        _snapshots?.configureRunExclusions(p.run.id, const []);
        await p.preparer.discard(p.workspace, p.prepared);
        return Success(p.run);
      } finally {
        _preparations.unregister(p.run.id);
        p.releaseFolder();
        failing.complete();
      }
    }

    String? message;
    try {
      await Future<void>.value();
      if (!p.cancelRequested) {
        message = await _runComplete(p);
      }
    } finally {
      if (!p.gitDone.isCompleted) {
        p.gitDone.complete();
      }
    }

    if (p.cancelRequested) {
      await p.cancelling;
      return Success(p.run);
    }
    if (message != null) {
      return await failPreparation(message);
    }

    final handOff = p.handOff = Completer<void>();
    String? handOffFailure;
    try {
      final updated = await _runs.updateStatus(
        p.run.id,
        status: RunStatus.running,
        changedAt: _now().toUtc(),
      );
      if (updated case FailureResult<Run>(:final failure)) {
        handOffFailure = failure.message;
      }
    } on Object catch (error, stackTrace) {
      _log.severe(
        LogEvent(
          'runs.preparation_crashed',
          fields: {'runId': p.run.id, 'error': '$error'},
        ),
        error,
        stackTrace,
      );
      handOffFailure = '$error';
    }
    if (handOffFailure != null) {
      try {
        return await failPreparation(handOffFailure);
      } finally {
        handOff.complete();
      }
    }

    // Keep unregister + engine.start synchronous (no await in between) so any
    // concurrent cancel routes to engine.cancel once handOff completes.
    _preparations.unregister(p.run.id);
    p.releaseFolder();
    final started = engine.start(p.run.id);
    handOff.complete();
    return await started;
  }

  Future<String?> _runComplete(_Preparation p) async {
    try {
      final completed = await p.preparer.complete(
        p.workspace,
        p.prepared,
        runId: p.run.id,
      );
      if (completed case FailureResult<void>(:final failure)) {
        return failure.message;
      }
      return null;
    } on Object catch (error, stackTrace) {
      _log.severe(
        LogEvent(
          'runs.preparation_crashed',
          fields: {'runId': p.run.id, 'error': '$error'},
        ),
        error,
        stackTrace,
      );
      return '$error';
    }
  }

  Future<Result<Run>> _cancelPreparation(_Preparation p) async {
    if (p.handOff case final handOff?) {
      await handOff.future;
      final canceller = _effectiveCanceller;
      if (canceller == null) {
        return const FailureResult(
          UnexpectedFailure('GraphEngine is not configured.'),
        );
      }
      return await canceller.cancel(p.run.id);
    }
    if (p.failing case final failing?) {
      await failing.future;
      return FailureResult(
        ConflictFailure(
          'Run "${p.run.id}" finished as failed before the cancellation '
          'took effect.',
        ),
      );
    }
    return await (p.cancelling ??= _doCancelPreparation(p)
        .whenComplete(() => p.cancelling = null));
  }

  Future<Result<Run>> _doCancelPreparation(_Preparation p) async {
    p.cancelRequested = true;
    final id = p.run.id;

    final current = await _runs.getById(id);
    if (current case FailureResult<Run>(:final failure)) {
      _preparations.unregister(id);
      p.releaseFolder();
      return FailureResult(failure);
    }
    final retry =
        current.valueOrNull!.status == RunStatus.cancellationUncertain;
    final from = retry ? 'cancellationUncertain' : 'preparing';

    final cancellingAt = _now().toUtc();
    final toCancelling = await _runs.updateStatus(
      id,
      status: RunStatus.cancelling,
      changedAt: cancellingAt,
      clearFinishedAt: retry,
      clearErrorMessage: retry,
    );
    if (toCancelling case FailureResult<Run>(:final failure)) {
      return FailureResult(failure);
    }
    await _events.append(
      id: _generateId(),
      runId: id,
      type: RunEventType.runCancelling,
      createdAt: cancellingAt,
      payload: <String, Object?>{'from': from, if (retry) 'retry': true},
    );

    final grace = _engine?.cancelGracePeriod ?? const Duration(seconds: 10);
    const pollInterval = Duration(milliseconds: 25);
    String? unconfirmedMessage;
    final killer = _processTreeKiller;
    if (killer == null) {
      unconfirmedMessage = 'Process tree killer is not configured.';
    } else {
      final elapsed = Stopwatch()..start();
      while (true) {
        final killResult = await killer.killTree(runId: id);
        if (killResult case FailureResult<void>(:final failure)) {
          unconfirmedMessage = failure.message;
          break;
        }
        if (p.gitDone.isCompleted) {
          break;
        }
        final remaining = grace - elapsed.elapsed;
        if (remaining <= Duration.zero) {
          unconfirmedMessage =
              'Timed out waiting for preparation process to exit.';
          break;
        }
        final step = remaining < pollInterval ? remaining : pollInterval;
        try {
          await p.gitDone.future.timeout(step);
          break;
        } on TimeoutException {
          // Git may be tracked only after the previous killTree; retry.
        }
      }
    }

    final now = _now().toUtc();
    if (unconfirmedMessage != null) {
      final uncertain = await _runs.updateStatus(
        id,
        status: RunStatus.cancellationUncertain,
        changedAt: now,
        finishedAt: now,
        errorMessage:
            'Could not confirm that all processes exited: $unconfirmedMessage',
      );
      await _events.append(
        id: _generateId(),
        runId: id,
        type: RunEventType.runCancellationUncertain,
        createdAt: now,
        payload: <String, Object?>{'from': from, 'error': unconfirmedMessage},
      );
      p.releaseFolder();
      return uncertain;
    }

    final cancelled = await _runs.updateStatus(
      id,
      status: RunStatus.cancelled,
      changedAt: now,
      finishedAt: now,
    );
    if (cancelled case FailureResult<Run>(:final failure)) {
      _preparations.unregister(id);
      p.releaseFolder();
      return FailureResult(failure);
    }
    await _events.append(
      id: _generateId(),
      runId: id,
      type: RunEventType.runCancelled,
      createdAt: now,
      payload: <String, Object?>{'from': from},
    );
    await _attachments?.deleteRunBestEffort(id);
    _snapshots?.configureRunExclusions(id, const []);
    await p.preparer.discard(p.workspace, p.prepared);
    _preparations.unregister(id);
    p.releaseFolder();
    return cancelled;
  }

  Future<void> _handleBackgroundFailure(String runId, String message) async {
    _log.warning(
      LogEvent(
        'runs.background_execution_failed',
        fields: {'runId': runId, 'error': message},
      ),
    );
    final currentResult = await _runs.getById(runId);
    if (currentResult case Success<Run>(:final value)
        when value.status == RunStatus.preparing ||
            value.status == RunStatus.running ||
            value.status == RunStatus.paused ||
            value.status == RunStatus.interrupted) {
      final now = _now().toUtc();
      final updated = await _runs.updateStatus(
        runId,
        status: RunStatus.failed,
        changedAt: now,
        finishedAt: now,
        errorMessage: message,
      );
      if (updated is Success<Run>) {
        await _attachments?.deleteRunBestEffort(runId);
      }
      await _events.append(
        id: _generateId(),
        runId: runId,
        type: RunEventType.runFailed,
        createdAt: now,
        payload: <String, Object?>{'reason': message},
      );
    }
  }

  /// The run's target folder: its worktree, or the workspace root.
  static String _targetFolder(Run run) => run.worktreePath ?? run.workspaceRoot;

  static bool _isLentChild(Run run) =>
      run.parentRunId != null &&
      run.isolationMode == WorkspaceIsolationMode.direct;

  static bool _isLentChildWithExecutingParent(Run run, GraphEngine engine) =>
      _isLentChild(run) && engine.isExecuting(run.parentRunId!);

  Set<String> _resumeConflictExclusions(Run run) => {
    run.id,
    if (_isLentChild(run)) run.parentRunId!,
  };

  Result<Workflow> _applyOverrides(
    Workflow workflow,
    Map<String, NodeOverride>? overrides,
  ) {
    if (overrides == null || overrides.isEmpty) {
      return Success(workflow);
    }
    final issues = NodeOverrideValidation.validate(overrides, workflow);
    if (issues.isNotEmpty) {
      final joined = issues.map((i) => i.message).join('; ');
      return FailureResult(
        ValidationFailure(
          'Invalid node overrides: $joined',
          details: {for (final i in issues) i.field: i.message},
        ),
      );
    }
    return Success(NodeOverrideApplier.apply(workflow, overrides));
  }

  @override
  Future<Result<Workflow>> pinWorkflow({
    required String workflowId,
    required String workspaceId,
  }) async {
    final workflows = _workflows;
    if (workflows == null) {
      return const FailureResult(
        UnexpectedFailure('Workflow repository is not configured.'),
      );
    }
    final workspaces = _workspaces;
    if (workspaces == null) {
      return const FailureResult(
        UnexpectedFailure('Workspace service is not configured.'),
      );
    }
    final wsResult = await workspaces.get(workspaceId);
    if (wsResult case FailureResult<Workspace>(:final failure)) {
      return FailureResult(failure);
    }
    return await _resolveWorkflow(
      workflows,
      workflowId,
      wsResult.valueOrNull!.rootPath,
    );
  }

  @override
  Future<Result<ParentWorkspaceInfo>> inspectParentWorkspace({
    required String runId,
  }) async {
    final runResult = await _runs.getById(runId);
    if (runResult case FailureResult<Run>(:final failure)) {
      return FailureResult(failure);
    }
    final run = runResult.valueOrNull!;
    final workspaceId = run.workspaceId;
    if (workspaceId == null) {
      return const FailureResult(
        ValidationFailure('Parent run has no registered workspace.'),
      );
    }
    final workspaces = _workspaces;
    if (workspaces == null) {
      return const FailureResult(
        UnexpectedFailure('Workspace service is not configured.'),
      );
    }
    final wsResult = await workspaces.get(workspaceId);
    if (wsResult case FailureResult<Workspace>(:final failure)) {
      return FailureResult(failure);
    }
    final workspace = wsResult.valueOrNull!;
    if (!workspace.isGit) {
      return const Success(ParentWorkspaceInfo(isGit: false));
    }
    final worktrees = _worktrees;
    if (worktrees == null) {
      return const FailureResult(
        UnexpectedFailure('Worktree service is not configured.'),
      );
    }
    final headResult = await worktrees.inspectHead(_targetFolder(run));
    if (headResult case FailureResult<FolderHead>(:final failure)) {
      return FailureResult(failure);
    }
    final head = headResult.valueOrNull!;
    return Success(
      ParentWorkspaceInfo(
        isGit: true,
        headCommit: head.commit,
        hasUncommittedChanges: head.hasUncommittedChanges,
      ),
    );
  }

  @override
  Future<Result<Run>> startChildRun(ChildRunRequest request) => _startRun(
    StartRunRequest(
      workflowId: request.workflow.id,
      workspaceId: request.workspaceId,
      input: request.input,
      nodeOverrides: request.nodeOverrides,
    ),
    child: request,
  );

  @override
  bool isStopping(String parentRunId) =>
      _engine?.isStopping(parentRunId) ?? false;

  @override
  Future<Result<Map<String, Object?>?>> finalOutputOf(String runId) async {
    final cpResult = await _checkpoints.getLatestForRun(runId);
    if (cpResult case FailureResult<Checkpoint?>(:final failure)) {
      return FailureResult(failure);
    }
    final cp = cpResult.valueOrNull;
    final completedNodeId = cp?.completedNodeId;
    if (cp == null || completedNodeId == null) {
      return const Success(null);
    }
    final raw = cp.nodeOutputs[completedNodeId];
    return Success(raw == null ? null : Map<String, Object?>.from(raw));
  }

  @override
  Future<void> recordWarning({
    required String runId,
    required String nodeId,
    required String message,
  }) async {
    await _events.append(
      id: _generateId(),
      runId: runId,
      type: RunEventType.warning,
      nodeId: nodeId,
      payload: {'message': message, 'source': 'fan_out'},
      createdAt: _now().toUtc(),
    );
  }

  @override
  Future<Result<List<Run>>> listChildRuns({
    required String parentRunId,
    required String parentNodeId,
  }) => _runs.listChildren(parentRunId, parentNodeId: parentNodeId);

  @override
  Future<Result<Run>> resumeChildRun(String runId) => resumeRun(runId);

  @override
  Future<Result<Run>> cancelChildRun(String runId) => cancelRun(runId);

  Future<ConflictFailure?> _checkFolderConflict(
    String normalizedFolder, {
    Set<String> excludeRunIds = const {},
  }) async {
    for (final status in RunStatus.values.where((s) => s.isActive)) {
      final listResult = await _runs.listByStatus(status);
      if (listResult case FailureResult<List<Run>>()) continue;
      for (final active in listResult.valueOrNull!) {
        if (excludeRunIds.contains(active.id)) continue;
        if (canonicalFolder(_targetFolder(active), _pathContext) ==
            normalizedFolder) {
          return ConflictFailure(
            'An active run ("${active.id}") is already executing in '
            '"$normalizedFolder".',
          );
        }
      }
    }
    return null;
  }

  /// Lists runs ordered by `startedAt DESC` with optional filters.
  Future<Result<RunsListResponse>> listRuns({
    RunStatus? status,
    String? workflowId,
    String? workspaceId,
    int limit = 50,
    int offset = 0,
  }) async {
    if (limit <= 0) {
      return const FailureResult(
        ValidationFailure('Query parameter "limit" must be greater than 0.'),
      );
    }
    if (offset < 0) {
      return const FailureResult(
        ValidationFailure('Query parameter "offset" must be >= 0.'),
      );
    }

    final result = await _runs.list(
      status: status,
      workflowId: workflowId,
      workspaceId: workspaceId,
      limit: limit,
      offset: offset,
    );
    return result.map(
      (page) => RunsListResponse(items: page.items, total: page.total),
    );
  }

  /// Fetches a single run by [id].
  @override
  Future<Result<Run>> getRun(String id) => _runs.getById(id);

  /// Lists events for [runId] ordered by `sequence ASC`.
  Future<Result<RunEventsResponse>> getRunEvents(
    String runId, {
    int? afterSequence,
    int? limit,
  }) async {
    if (afterSequence != null && afterSequence < 0) {
      return const FailureResult(
        ValidationFailure('Query parameter "afterSequence" must be >= 0.'),
      );
    }
    if (limit != null && limit <= 0) {
      return const FailureResult(
        ValidationFailure('Query parameter "limit" must be greater than 0.'),
      );
    }

    final runResult = await _runs.getById(runId);
    if (runResult case FailureResult<Run>(:final failure)) {
      return FailureResult(failure);
    }

    final effectiveLimit = (limit ?? defaultEventsLimit).clamp(
      1,
      maxEventsLimit,
    );
    final eventsResult = await _events.listForRun(
      runId,
      afterSequence: afterSequence,
      limit: effectiveLimit,
    );
    return eventsResult.map(
      (page) =>
          RunEventsResponse(items: page.items, lastSequence: page.lastSequence),
    );
  }

  /// Lists checkpoints for [runId] ordered by `sequence ASC`, or only the
  /// latest checkpoint when [latest] is true.
  Future<Result<RunCheckpointsResponse>> getRunCheckpoints(
    String runId, {
    bool latest = false,
  }) async {
    final runResult = await _runs.getById(runId);
    if (runResult case FailureResult<Run>(:final failure)) {
      return FailureResult(failure);
    }

    if (latest) {
      final latestResult = await _checkpoints.getLatestForRun(runId);
      return latestResult.map(
        (checkpoint) => RunCheckpointsResponse(
          items: checkpoint == null ? const [] : [checkpoint],
        ),
      );
    }

    final listResult = await _checkpoints.listForRun(runId);
    return listResult.map((items) => RunCheckpointsResponse(items: items));
  }

  /// Atomically deletes a non-active run [id] and its child runs (cascading
  /// their checkpoints, events, and snapshots) and cleans up their shadow
  /// repositories and log files. Their worktrees are kept (ADR 0025).
  ///
  /// Returns [ConflictFailure] when the run or any of its children is active
  /// (`running`, `paused`, or `cancelling`).
  Future<Result<void>> deleteRun(String id) async {
    final deleteResult = await _runs.delete(id);
    if (deleteResult case FailureResult<List<String>>(:final failure)) {
      return FailureResult(failure);
    }

    for (final deletedId in deleteResult.valueOrNull!) {
      await _cleanUpRunArtifacts(deletedId);
    }
    return const Success<void>(null);
  }

  /// Lists active runs ([RunStatus.isActive]) of [workflowId] in
  /// [workspaceId]'s scope, children included, oldest first. A null scope
  /// matches all.
  @override
  Future<Result<Map<String, RunStatus>>> activeRunsOfWorkflow(
    String workflowId, {
    String? workspaceId,
  }) async {
    final activeRuns = <Run>[];
    for (final status in RunStatus.values.where((s) => s.isActive)) {
      final result = await _runs.listByStatus(status);
      if (result case FailureResult<List<Run>>(:final failure)) {
        return FailureResult(failure);
      }
      activeRuns.addAll(result.valueOrNull!);
    }
    final matching = await _filterWorkflowRuns(
      activeRuns,
      workflowId,
      workspaceId,
    );
    matching.sort((a, b) => a.startedAt.compareTo(b.startedAt));
    return Success({for (final run in matching) run.id: run.status});
  }

  @override
  Future<Result<WorkflowRunsDeletion>> deleteRunsOfWorkflow(
    String workflowId, {
    String? workspaceId,
    bool force = false,
    WorkflowRunsProgressListener? onProgress,
  }) async {
    final uncertainResult = await _runs.listByStatus(
      RunStatus.cancellationUncertain,
    );
    if (uncertainResult case FailureResult<List<Run>>(:final failure)) {
      return FailureResult(failure);
    }
    final preExistingUncertain = await _filterWorkflowRuns(
      uncertainResult.valueOrNull!,
      workflowId,
      workspaceId,
    );
    final preExistingIds = [for (final run in preExistingUncertain) run.id];

    final first = await _deleteRunsAndArtifacts(
      workflowId,
      workspaceId: workspaceId,
      orphanIds: preExistingIds,
      onProgress: onProgress,
    );
    if (!force) return first;
    if (first case FailureResult<WorkflowRunsDeletion>(
      failure: WorkflowHasActiveRunsFailure(:final activeRuns),
    )) {
      final canceller = _effectiveCanceller;
      if (canceller == null) {
        return const FailureResult(
          UnexpectedFailure('GraphEngine is not configured.'),
        );
      }
      final ids = activeRuns.keys.toList(growable: false);
      onProgress?.call(
        WorkflowRunsProgress(
          phase: WorkflowDeletionPhase.stoppingRuns,
          runsToStop: ids.length,
        ),
      );
      var stopped = 0;
      final unconfirmed = await Future.wait([
        for (final id in ids)
          _cancelAndCheckUnconfirmed(canceller, id).then((result) {
            stopped++;
            onProgress?.call(
              WorkflowRunsProgress(
                phase: WorkflowDeletionPhase.stoppingRuns,
                runsToStop: ids.length,
                runsStopped: stopped,
              ),
            );
            return result;
          }),
      ]);
      final allOrphans =
          <({String id, DateTime? startedAt})>[
            for (final run in preExistingUncertain)
              (id: run.id, startedAt: run.startedAt),
            for (var i = 0; i < ids.length; i++)
              if (unconfirmed[i] case final run?)
                (id: run.id, startedAt: run.startedAt),
          ]..sort((a, b) {
            if (a.startedAt == null && b.startedAt == null) return 0;
            if (a.startedAt == null) return 1;
            if (b.startedAt == null) return -1;
            return a.startedAt!.compareTo(b.startedAt!);
          });
      final orphanIds = [for (final entry in allOrphans) entry.id];
      return await _deleteRunsAndArtifacts(
        workflowId,
        workspaceId: workspaceId,
        orphanIds: orphanIds,
        onProgress: onProgress,
      );
    }
    return first;
  }

  Future<Result<WorkflowRunsDeletion>> _deleteRunsAndArtifacts(
    String workflowId, {
    String? workspaceId,
    List<String> orphanIds = const [],
    WorkflowRunsProgressListener? onProgress,
  }) async {
    final deleted = await _runs.deleteAllOfWorkflow(
      workflowId,
      workspaceId: workspaceId,
      orphanIds: orphanIds.toSet(),
    );
    if (deleted case FailureResult<List<String>>(:final failure)) {
      return FailureResult(failure);
    }
    final ids = deleted.valueOrNull!;
    onProgress?.call(
      const WorkflowRunsProgress(phase: WorkflowDeletionPhase.deletingRuns),
    );
    for (var i = 0; i < ids.length; i++) {
      final id = ids[i];
      await _cleanUpRunArtifacts(id);
      onProgress?.call(
        WorkflowRunsProgress(
          phase: WorkflowDeletionPhase.deletingRuns,
          runsDeleted: i + 1,
        ),
      );
    }
    return Success(
      WorkflowRunsDeletion(deletedRuns: ids.length, orphanedRuns: orphanIds),
    );
  }

  /// Cancels [runId], waits for the cancel to settle, and returns a record
  /// with its `id` and `startedAt` if the run must be kept because its stop is
  /// not confirmed (#104 R6), or `null` if it settled or was already deleted.
  Future<({String id, DateTime? startedAt})?> _cancelAndCheckUnconfirmed(
    RunCanceller canceller,
    String runId,
  ) async {
    try {
      await (_preparations.cancel(runId) ?? canceller.cancel(runId));
    } on Object catch (error, stackTrace) {
      _log.warning(
        LogEvent(
          'runs.forced_delete_cancel_crashed',
          fields: {'runId': runId, 'error': '$error'},
        ),
        error,
        stackTrace,
      );
    }
    final current = await _runs.getById(runId);
    return switch (current) {
      Success<Run>(:final value)
          when value.status == RunStatus.cancellationUncertain ||
              value.status.isActive =>
        (id: runId, startedAt: value.startedAt),
      Success<Run>() => null,
      FailureResult<Run>(failure: NotFoundFailure()) => null,
      FailureResult<Run>() => (id: runId, startedAt: null),
    };
  }

  /// Filters [candidates] to runs that belong to [workflowId] in
  /// [workspaceId]'s scope, directly or as a child of a run that does
  /// (spec #130, R5), fetching parents in a single batch query.
  Future<List<Run>> _filterWorkflowRuns(
    List<Run> candidates,
    String workflowId,
    String? workspaceId,
  ) async {
    bool inScope(Run r) =>
        r.workflowId == workflowId &&
        (workspaceId == null || r.workspaceId == workspaceId);

    final parentIds = <String>{
      for (final run in candidates)
        if (!inScope(run) && run.parentRunId != null) run.parentRunId!,
    };
    final parentsById = parentIds.isEmpty
        ? const <String, Run>{}
        : (await _runs.getByIds(parentIds)).valueOrNull ??
              const <String, Run>{};

    return [
      for (final run in candidates)
        if (inScope(run) ||
            (run.parentRunId != null &&
                parentsById[run.parentRunId!] != null &&
                inScope(parentsById[run.parentRunId!]!)))
          run,
    ];
  }

  Future<void> _cleanUpRunArtifacts(String id) async {
    if (_snapshots != null) {
      _snapshots.configureRunExclusions(id, const []);
      await _snapshots.deleteShadowRepository(id);
    }
    if (_logStore != null) {
      await _logStore.deleteRunLogs(id);
    }
    await _attachments?.deleteRunBestEffort(id);
  }
}

final class _Preparation {
  new(
    this.run,
    this.workspace,
    this.preparer,
    this.prepared,
    this.releaseFolder,
  );

  final Run run;
  final Workspace workspace;
  final RunTargetPreparer preparer;
  final PreparedWorkspace prepared;
  final void Function() releaseFolder;

  bool cancelRequested = false;
  final gitDone = Completer<void>();
  Future<Result<Run>>? cancelling;
  Completer<void>? handOff;
  Completer<void>? failing;
}
