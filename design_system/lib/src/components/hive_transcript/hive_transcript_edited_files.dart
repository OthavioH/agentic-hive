part of '../hive_transcript_view.dart';

/// One edited file entry inside [HiveTranscriptEditedFiles].
@immutable
class HiveTranscriptEditedFile {
  /// Creates an edited file entry.
  const new({
    required this.path,
    this.status = HiveDiffFileStatus.modified,
    this.diff,
  });

  /// File path as reported by the harness.
  final String path;

  /// Whether the file was modified, created, or deleted.
  final HiveDiffFileStatus status;

  /// Optional inline diff; null renders a non-expandable path row.
  final HiveDiffDocument? diff;
}

/// Localized labels required when [HiveTranscriptEditedFiles.files] is used.
@immutable
class HiveTranscriptEditedFilesLabels {
  /// Creates labels for edited file entries and their inline diffs.
  const new({
    required this.created,
    required this.deleted,
    required this.diff,
    required this.lineCounts,
  });

  /// Badge label for a created file, such as `Created`.
  final String created;

  /// Badge label for a deleted file, such as `Deleted`.
  final String deleted;

  /// Labels forwarded to each expanded [HiveDiffView].
  final HiveDiffLabels diff;

  /// Accessibility value for a modified file's added/removed counts.
  final String Function(int added, int removed) lineCounts;
}

/// A summary card listing files edited during a turn.
///
/// When [files] is provided, each entry shows its added/removed line counts or
/// a Created / Deleted label and expands inline into a lazy [HiveDiffView].
/// Passing only [paths] keeps the legacy path-only summary.
final class HiveTranscriptEditedFiles extends HiveTranscriptBlock {
  /// Creates an edited-files summary block.
  const new({
    required super.id,
    required this.title,
    this.paths = const <String>[],
    this.files = const <HiveTranscriptEditedFile>[],
    this.labels,
  });

  /// Localized card title.
  final String title;

  /// Legacy path-only list used when [files] is empty.
  final List<String> paths;

  /// Structured edited files with optional inline diffs.
  final List<HiveTranscriptEditedFile> files;

  /// Localized labels required when [files] is non-empty.
  final HiveTranscriptEditedFilesLabels? labels;

  @override
  Widget _buildBlock(BuildContext context, _BlockScope scope) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;

    return Container(
      padding: EdgeInsets.all(spacing.space2),
      decoration: BoxDecoration(
        color: colors.surface2,
        borderRadius: context.hiveRadii.card,
        border: Border.all(
          color: colors.borderSubtle,
          width: context.hiveElevation.hairline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              HiveIcon(
                HiveIcons.edit,
                size: spacing.space2,
                color: colors.onSurfaceMuted,
              ),
              SizedBox(width: spacing.space1),
              Expanded(
                child: Text(
                  title,
                  style: typography.labelLarge.copyWith(
                    color: colors.onSurface,
                  ),
                ),
              ),
            ],
          ),
          if (files.isNotEmpty) ...<Widget>[
            SizedBox(height: spacing.space1),
            for (var i = 0; i < files.length; i++) ...<Widget>[
              if (i > 0) SizedBox(height: spacing.spaceHalf),
              Builder(
                builder: (context) {
                  assert(
                    labels != null,
                    'Edited files entries require labels.',
                  );
                  return _EditedFileRow(
                    file: files[i],
                    labels: labels!,
                    expanded: scope.isExpanded('$id#file$i'),
                    onToggle: () => scope.toggleExpanded('$id#file$i'),
                  );
                },
              ),
            ],
          ] else if (paths.isNotEmpty) ...<Widget>[
            SizedBox(height: spacing.space1),
            for (final path in paths)
              _PathLine(path: path, color: colors.onSurface),
          ],
        ],
      ),
    );
  }
}

class _EditedFileRow extends StatelessWidget {
  const new({
    required this.file,
    required this.labels,
    required this.expanded,
    required this.onToggle,
  });

  final HiveTranscriptEditedFile file;
  final HiveTranscriptEditedFilesLabels labels;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final diffColors = context.hiveDiffColors;
    final spacing = context.hiveSpacing;
    final radius = context.hiveRadii.control;
    final motion = context.hiveMotion;
    final hairline = context.hiveElevation.hairline;
    final diff = file.diff;

    final trailing = _EditedFileMeta(
      status: file.status,
      added: diff?.addedCount ?? 0,
      removed: diff?.removedCount ?? 0,
      labels: labels,
      diffColors: diffColors,
    );
    final semanticValue = switch (file.status) {
      HiveDiffFileStatus.created =>
        diff != null && diff.addedCount > 0
            ? '${labels.created}, ${labels.lineCounts(diff.addedCount, 0)}'
            : labels.created,
      HiveDiffFileStatus.deleted =>
        diff != null && diff.removedCount > 0
            ? '${labels.deleted}, ${labels.lineCounts(0, diff.removedCount)}'
            : labels.deleted,
      HiveDiffFileStatus.modified =>
        diff == null
            ? null
            : labels.lineCounts(diff.addedCount, diff.removedCount),
    };

    if (diff == null) {
      return Semantics(
        label: file.path,
        value: semanticValue,
        child: ExcludeSemantics(
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: spacing.space1,
              vertical: spacing.spaceHalf,
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: _PathLine(path: file.path, color: colors.onSurface),
                ),
                if (file.status != HiveDiffFileStatus.modified) ...<Widget>[
                  SizedBox(width: spacing.space1),
                  trailing,
                ],
              ],
            ),
          ),
        ),
      );
    }

    final header = HiveInteraction(
      semanticLabel: file.path,
      semanticValue: semanticValue,
      expanded: expanded,
      onPressed: onToggle,
      builder: (context, states) => HiveFocusRing(
        focused: states.contains(WidgetState.focused),
        shape: RoundedRectangleBorder(borderRadius: radius),
        child: AnimatedContainer(
          duration: motion.resolve(context, motion.short),
          curve: motion.standardCurve,
          padding: EdgeInsets.symmetric(
            horizontal: spacing.space1,
            vertical: spacing.space1,
          ),
          decoration: BoxDecoration(
            borderRadius: expanded
                ? BorderRadius.vertical(top: radius.topLeft)
                : radius,
            color: hiveStateLayer(
              base: colors.surface2.withValues(alpha: 0),
              foreground: colors.onSurface,
              states: states,
              colors: colors,
            ),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: _PathLine(path: file.path, color: colors.onSurface),
              ),
              SizedBox(width: spacing.space1),
              trailing,
              SizedBox(width: spacing.space1),
              AnimatedRotation(
                turns: expanded ? 0.5 : 0,
                duration: motion.resolve(context, motion.medium),
                curve: motion.standardCurve,
                child: HiveIcon(
                  HiveIcons.chevronDown,
                  size: spacing.space2,
                  color: colors.onSurfaceMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(color: colors.borderSubtle, width: hairline),
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            header,
            if (expanded) ...<Widget>[
              SizedBox(
                height: hairline,
                child: ColoredBox(color: colors.borderSubtle),
              ),
              HiveDiffView(
                document: diff,
                path: file.path,
                labels: labels.diff,
                maxHeight: spacing.space8 * 6,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EditedFileMeta extends StatelessWidget {
  const new({
    required this.status,
    required this.added,
    required this.removed,
    required this.labels,
    required this.diffColors,
  });

  final HiveDiffFileStatus status;
  final int added;
  final int removed;
  final HiveTranscriptEditedFilesLabels labels;
  final HiveDiffColors diffColors;

  @override
  Widget build(BuildContext context) {
    final spacing = context.hiveSpacing;
    final mono = context.hiveTypography.mono;
    final colors = context.hiveColors;
    final showAdded =
        added > 0 || (status == HiveDiffFileStatus.modified && removed == 0);
    final showRemoved = removed > 0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: spacing.space1,
      children: <Widget>[
        if (status == HiveDiffFileStatus.created)
          HiveBadge(label: labels.created, tone: HiveBadgeTone.success),
        if (status == HiveDiffFileStatus.deleted)
          HiveBadge(label: labels.deleted, tone: HiveBadgeTone.danger),
        if (status != HiveDiffFileStatus.deleted && showAdded)
          Text(
            '+$added',
            maxLines: 1,
            style: mono.copyWith(
              color: added > 0 ? diffColors.addedText : colors.onSurfaceMuted,
            ),
          ),
        if (status != HiveDiffFileStatus.created && showRemoved)
          Text(
            '-$removed',
            maxLines: 1,
            style: mono.copyWith(color: diffColors.removedText),
          ),
      ],
    );
  }
}
