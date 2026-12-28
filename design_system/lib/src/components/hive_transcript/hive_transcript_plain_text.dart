part of '../hive_transcript_view.dart';

/// Plain text output (stdout or stderr), rendered line by line in mono with
/// the `stderr` gutter marker when [stream] is [HiveLogStream.stderr].
final class HiveTranscriptPlainText extends HiveTranscriptBlock {
  /// Creates a plain text block.
  const new({
    required super.id,
    required this.text,
    this.stream = HiveLogStream.stdout,
  });

  /// Output text (may span multiple lines).
  final String text;

  /// Output stream (`stdout` or `stderr`).
  final HiveLogStream stream;

  @override
  Widget _buildBlock(BuildContext context, _BlockScope scope) {
    final isStderr = stream == HiveLogStream.stderr;
    return _CutText(
      text: text,
      showAll: scope.isShowAll(id),
      labels: scope.labels,
      onToggleShowAll: () => scope.toggleShowAll(id),
      builder: (context, visible) {
        final lines = visible.split('\n');
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (final line in lines)
              HiveLogLineRow(
                text: line,
                isStderr: isStderr,
                stderrSemanticLabel: scope.labels.stderr,
              ),
          ],
        );
      },
    );
  }
}
