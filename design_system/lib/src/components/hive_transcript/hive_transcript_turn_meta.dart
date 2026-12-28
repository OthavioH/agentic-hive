part of '../hive_transcript_view.dart';

/// Footer metadata (copy action and timestamp) for a finished agent turn.
final class HiveTranscriptTurnMeta extends HiveTranscriptBlock {
  /// Creates an agent turn metadata block.
  const new({required super.id, required this.meta});

  /// Timestamp and copy callback for the turn.
  final HiveTranscriptMessageMeta meta;

  @override
  Widget _buildBlock(BuildContext context, _BlockScope scope) {
    return _MetaRow(meta: meta, alignEnd: false);
  }
}
