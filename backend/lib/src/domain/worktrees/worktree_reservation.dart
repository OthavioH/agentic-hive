/// What a preparing run reserved in git, kept so cleanup knows what it may
/// delete (ADR 0032).
final class WorktreeReservation {
  /// Creates a worktree reservation record.
  const new({required this.createdBranch, required this.baseCommit});

  /// Whether this run created the branch (so cleanup may delete it when it has
  /// no commits of its own).
  final bool createdBranch;

  /// Full commit hash of the base ref resolved before creating the branch.
  final String baseCommit;
}
