/// Outcome of automatic temporary worktree cleanup for a run (ADR 0037).
enum WorktreeCleanupState {
  /// No automatic cleanup was attempted (kept or not applicable).
  none,

  /// Automatic cleanup has started and is in progress.
  pending,

  /// The temporary worktree was removed after the run finished.
  removed,

  /// Automatic removal was skipped because a safety guard matched.
  skipped,
}

/// Reason automatic temporary worktree removal was skipped (ADR 0037).
enum WorktreeRemovalSkipReason {
  /// Another run targeted the same worktree folder and cleared the mark.
  reusedByAnotherRun,

  /// Another active or preparing run is using the worktree folder.
  runActive,

  /// The worktree has uncommitted or untracked changes.
  uncommittedChanges,

  /// Removing the worktree failed.
  removalFailed,
}
