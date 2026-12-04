---
status: accepted
---

# Temporary worktrees are removed when their run finishes, opt-in

Runs started on a new worktree, and every fan-out child in a git workspace, leave a worktree behind, and these pile up. We let a run ask to have the worktree it created removed when it finishes. This is off by default. This supersedes two rules: ADR 0025's "a worktree is removed only when the user asks" and ADR 0029's "the child's worktree is never removed automatically". Everything else in those ADRs stands: deleting a run, a parent run or a workflow still never removes worktrees (ADR 0025, 0027, 0029).

## Decisions

- **What can be removed.** Only a **temporary worktree**: one the run created for itself, either the Start Run "new worktree" target or a fan-out child's worktree. It is marked as temporary when it is created. The primary checkout, a worktree created by hand, and an existing worktree a run only reused are never removed automatically. A temporary worktree stops being temporary as soon as another run targets it.
- **Opt-in, decided at start.**
  - A global setting, "Delete temporary worktrees when a run finishes", is off by default. It has no per-workspace override.
  - The setting is only a default. The Start Run checkbox is shown only for the "new worktree" target and is preselected from the setting; the user's choice wins.
  - A start request through MCP or the API takes an optional flag. When the flag is absent, the run uses the setting.
  - The fan-out node option has three values: "Use app setting" (default), "Delete" and "Keep". It decides for its children. The parent's own Start Run choice does not apply to its children.
  - The decision is stored on each run when it starts, so a later change to the setting does not affect runs already started. Runs started before this feature have no stored decision and are never cleaned up.
- **When a run without children is removed.** Its worktree is removed when the run succeeds or is cancelled. It is kept when the run fails. `interrupted` and `cancellationUncertain` are not final, so they never trigger removal. Cancelled and failed runs cannot be resumed (only interrupted runs can), so removing the worktree breaks no resume.
- **Children wait for their parent.** A child never removes its own worktree. Child worktrees are cleaned up only when the parent reaches a final state, so later nodes of the parent and fan-out re-runs can still see every child folder. The outcome is decided by the parent's status:
  - **Parent succeeds:** every child's temporary worktree is removed, whether that child succeeded, failed or was cancelled. The parent's own temporary worktree is removed too.
  - **Parent fails:** the temporary worktrees of succeeded and cancelled children are removed. The parent's worktree and the failed children's worktrees are kept.
  - **Parent cancelled:** only the temporary worktrees of succeeded children are removed. The parent's worktree and the cancelled and failed children's worktrees are kept, so a stopped batch can be inspected.
  - These rules apply to the parent's worktree only when the parent itself asked for removal, and to a child's worktree only when that child asked for it (through the fan-out option).
- **Never forced.** If a worktree has uncommitted changes, including untracked files, removal is skipped and the worktree is kept. ADR 0025's guards still apply: never the primary checkout, and never while a run is preparing or active in it.
- **The branch is always kept.** Automatic removal deletes only the folder, never the branch, so committed work stays available for a merge or PR. A manual removal still follows ADR 0025 and deletes the branch only if it is merged.
- **Best effort.** If removal fails (for example, a file locked on Windows or a git error), the worktree is kept and there is no automatic retry. The run's status never changes because of cleanup.
- **Visible.** Every removal and every skipped removal is recorded as a run event in the run's event log, with the reason: uncommitted changes, removal failed, or reused by another run. The side-rail tree refreshes on `worktreesChanged`, as it does today. There is no separate notification.
- **Survives restarts.** A cleanup that is still pending is stored with the run. On startup, run recovery applies the pending cleanups of runs that are already in a final state.
- **No git, no worktrees.** In a workspace without git the Start Run checkbox never appears, because there is no "new worktree" target. The fan-out option is still shown, with a hint that it has no effect there, and it is ignored at run time. Nothing is ever removed from the primary checkout or a lent folder.

## Considered options

- **Each child removes its own worktree on its own success or cancel.** This was the original request. Rejected: a later node of the parent (merge, review) or a fan-out re-run may still need the folder.
- **Force removal, or delete the branch too.** Rejected: uncommitted work exists nowhere else, and an unmerged branch is the only copy of committed work.
- **A global setting that forces deletion everywhere.** Rejected: an explicit choice on a run or a fan-out node should beat a default.
- **Per-workspace override of the setting.** Not needed yet; it can be added like the other execution settings.

## Consequences

- Runs gain a stored removal decision, a temporary mark for the worktree they created, and a pending-cleanup state. The `shared/` start-run request, the `Run` DTO, the execution settings and the fan-out node config gain the matching fields, and the workflow MCP tools describe the new fan-out option.
- Snapshots (ADR 0004) and checkpoints (ADR 0007) of a run whose worktree was removed stay in the database and the shadow repository. They can no longer be restored into that folder, which is acceptable because the run is final.
- Worktree reservation (`worktreeBranchCreated`) is unchanged. A temporary worktree is the one the run reserved and created.
