import 'package:json_annotation/json_annotation.dart';

/// Where a chat operates on disk.
enum ChatTargetKind {
  /// A private folder under the backend's chats directory.
  @JsonValue('scratch')
  scratch,

  /// A workspace's primary checkout folder.
  @JsonValue('primary_checkout')
  primaryCheckout,

  /// A git worktree of a workspace.
  @JsonValue('worktree')
  worktree,
}
