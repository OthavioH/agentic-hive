part of '../hive_transcript_view.dart';

/// An agent thinking/reasoning block (collapsed by default).
///
/// With a [title] it is one line, such as `Thinking` with the current subject
/// or `Thought` with how long it took.
final class HiveTranscriptThinking extends HiveTranscriptBlock {
  /// Creates a thinking block.
  const new({
    required super.id,
    required this.text,
    this.title,
    this.detail,
    this.running = false,
  });

  /// The thinking text.
  final String text;

  /// Localized one-line title. Defaults to [HiveTranscriptLabels.thinking].
  final String? title;

  /// Muted text after [title]. Omitted when null.
  final String? detail;

  /// Whether the agent is still thinking, which shows a spinner.
  final bool running;

  @override
  Widget _buildBlock(BuildContext context, _BlockScope scope) {
    return _Disclosure(
      icon: HiveIcons.thinking,
      title: title ?? scope.labels.thinking,
      subtitle: detail,
      dense: title != null,
      busy: running,
      expanded: scope.isExpanded(id),
      onToggle: () => scope.toggleExpanded(id),
      body: _CutText(
        text: text,
        showAll: scope.isShowAll(id),
        labels: scope.labels,
        onToggleShowAll: () => scope.toggleShowAll(id),
        builder: (context, visible) => Text(
          visible,
          style: context.hiveTypography.body.copyWith(
            color: context.hiveColors.onSurfaceMuted,
          ),
        ),
      ),
    );
  }
}
