part of '../hive_transcript_view.dart';

class _CutText extends StatelessWidget {
  const new({
    required this.text,
    required this.showAll,
    required this.labels,
    required this.onToggleShowAll,
    required this.builder,
  });

  final String text;
  final bool showAll;
  final HiveTranscriptLabels labels;
  final VoidCallback onToggleShowAll;
  final Widget Function(BuildContext context, String visibleText) builder;

  @override
  Widget build(BuildContext context) {
    final normalized = text.endsWith('\n')
        ? text.substring(0, text.length - 1)
        : text;
    final lines = normalized.split('\n');
    if (lines.length <= hiveTranscriptCutLines) {
      return builder(context, text);
    }
    final visible = showAll
        ? text
        : lines.take(hiveTranscriptCutLines).join('\n');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        builder(context, visible),
        SizedBox(height: context.hiveSpacing.space1),
        HiveButton(
          label: showAll ? labels.showLess : labels.showAll(lines.length),
          variant: HiveButtonVariant.ghost,
          size: HiveButtonSize.small,
          onPressed: onToggleShowAll,
        ),
      ],
    );
  }
}
