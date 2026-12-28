part of '../hive_transcript_view.dart';

/// An inline widget slot in a [HiveTranscriptView] for custom interactive
/// cards such as `ask_human` prompts. For permission cards, prefer
/// [HiveTranscriptPermissionRequest].
///
/// The [child] preserves its own `State` across `upsert` calls because the view
/// keys each row by `ValueKey(id)`.
final class HiveTranscriptSlot extends HiveTranscriptBlock {
  /// Creates an inline widget slot block.
  const new({required super.id, required this.child});

  /// Widget rendered inline in the transcript stream.
  final Widget child;

  @override
  Widget _buildBlock(BuildContext context, _BlockScope scope) => child;
}
