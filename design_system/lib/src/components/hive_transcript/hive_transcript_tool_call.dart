part of '../hive_transcript_view.dart';

/// A file diff shown inside an expanded [HiveTranscriptToolCall].
@immutable
class HiveTranscriptDiff {
  /// Creates a diff entry for [path].
  const new({required this.path, required this.diff});

  /// File path.
  final String path;

  /// Unified diff text.
  final String diff;
}

/// A tool invocation block showing [name] and a one-line preview of [input]
/// in a thin header, expanding to optional [paths], [diffs], and the full
/// mono [input].
final class HiveTranscriptToolCall extends HiveTranscriptBlock {
  /// Creates a tool call block.
  const new({
    required super.id,
    required this.name,
    required this.input,
    this.paths = const <String>[],
    this.diffs = const <HiveTranscriptDiff>[],
  });

  /// Tool name.
  final String name;

  /// Full tool input payload.
  final String input;

  /// File paths touched or inspected by the tool call.
  final List<String> paths;

  /// File diffs produced by the tool call.
  final List<HiveTranscriptDiff> diffs;

  @override
  Widget _buildBlock(BuildContext context, _BlockScope scope) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final preview = _firstNonEmptyLine(input);
    final entries = <Widget>[
      if (paths.isNotEmpty)
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (final path in paths)
              _PathLine(path: path, color: colors.onSurfaceMuted),
          ],
        ),
      for (var i = 0; i < diffs.length; i++)
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _PathLine(path: diffs[i].path, color: colors.onSurface),
            SizedBox(height: spacing.spaceHalf),
            _CutText(
              text: diffs[i].diff,
              showAll: scope.isShowAll('$id#diff$i'),
              labels: scope.labels,
              onToggleShowAll: () => scope.toggleShowAll('$id#diff$i'),
              builder: (context, visible) {
                final lines = visible.split('\n');
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    for (final line in lines) _DiffLine(line: line),
                  ],
                );
              },
            ),
          ],
        ),
      _CutText(
        text: input,
        showAll: scope.isShowAll(id),
        labels: scope.labels,
        onToggleShowAll: () => scope.toggleShowAll(id),
        builder: (context, visible) => Text(
          visible,
          style: typography.mono.copyWith(color: colors.onSurface),
        ),
      ),
    ];

    return _Disclosure(
      dense: true,
      icon: HiveIcons.tool,
      title: name,
      subtitle: preview,
      expanded: scope.isExpanded(id),
      onToggle: () => scope.toggleExpanded(id),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (var i = 0; i < entries.length; i++) ...<Widget>[
            if (i > 0) SizedBox(height: spacing.space1),
            entries[i],
          ],
        ],
      ),
    );
  }
}

class _DiffLine extends StatelessWidget {
  const new({required this.line});

  final String line;

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final Color? markerColor;
    if (line.startsWith('+') && !line.startsWith('+++')) {
      markerColor = colors.success;
    } else if (line.startsWith('-') && !line.startsWith('---')) {
      markerColor = colors.danger;
    } else {
      markerColor = null;
    }

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SizedBox(
            width: spacing.space2,
            child: markerColor == null
                ? null
                : Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Padding(
                      padding: EdgeInsetsDirectional.only(
                        end: spacing.spaceHalf,
                      ),
                      child: SizedBox(
                        width: spacing.spaceHalf,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: markerColor,
                            borderRadius: context.hiveRadii.pill,
                          ),
                          child: const SizedBox.expand(),
                        ),
                      ),
                    ),
                  ),
          ),
          Expanded(
            child: Text(
              line,
              style: context.hiveTypography.mono.copyWith(
                color: colors.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String? _firstNonEmptyLine(String text) {
  for (final line in text.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.isNotEmpty) return trimmed;
  }
  return null;
}
