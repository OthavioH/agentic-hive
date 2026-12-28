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

/// An image thumbnail shown under a [HiveTranscriptToolCall] header.
@immutable
class HiveTranscriptToolImage {
  /// Creates a thumbnail entry for [fileName].
  const new({
    required this.fileName,
    required this.image,
    this.onOpen,
    this.semanticLabel,
    this.errorSemanticLabel,
  });

  /// File name shown as the tooltip and as the fallback when the image is
  /// missing or unreadable.
  final String fileName;

  /// Full image; decoded near the thumbnail's size.
  final ImageProvider image;

  /// Called when the loaded thumbnail is activated to view it larger.
  final VoidCallback? onOpen;

  /// Accessibility label for the loaded thumbnail button; defaults to
  /// [fileName].
  final String? semanticLabel;

  /// Accessibility label when the image is unavailable; defaults to [fileName].
  final String? errorSemanticLabel;
}

/// How a [HiveTranscriptToolCall] ended, or whether it still runs.
enum HiveTranscriptToolStatus {
  /// Nothing to point out.
  none,

  /// Still running: a spinner.
  running,

  /// Failed: the only red icon of a tool row.
  failed,
}

/// A tool invocation block showing [name] and its [target] in a thin header,
/// expanding to optional [paths], [diffs], the full mono [input], the
/// [arguments] and the [result].
final class HiveTranscriptToolCall extends HiveTranscriptBlock {
  /// Creates a tool call block.
  const new({
    required super.id,
    required this.name,
    required this.input,
    this.icon = HiveIcons.tool,
    this.target,
    this.paths = const <String>[],
    this.diffs = const <HiveTranscriptDiff>[],
    this.images = const <HiveTranscriptToolImage>[],
    this.arguments,
    this.argumentsLabel,
    this.result,
    this.resultNote,
    this.status = HiveTranscriptToolStatus.none,
    this.statusLabel,
    this.statusBadge,
    this.depth = 0,
    this.nestedLabel,
  }) : assert(
         status == HiveTranscriptToolStatus.none || statusLabel != null,
         'A status needs a label.',
       ),
       assert(
         statusBadge == null || status == HiveTranscriptToolStatus.failed,
         'A status badge is only for a failed call.',
       ),
       assert(
         arguments == null || argumentsLabel != null,
         'Arguments need a label.',
       ),
       assert(
         depth == 0 || nestedLabel != null,
         'A nested call needs a label, since the indent is only visual.',
       );

  /// Tool name.
  final String name;

  /// Full tool input payload; empty shows none.
  final String input;

  /// Icon of the action.
  final HiveIconData icon;

  /// What the call acted on, such as a file or a command, shown mono in the
  /// header. Null previews the first line of [input] instead.
  final String? target;

  /// File paths touched or inspected by the tool call.
  final List<String> paths;

  /// File diffs produced by the tool call.
  final List<HiveTranscriptDiff> diffs;

  /// Image thumbnails shown directly under the tool call header.
  final List<HiveTranscriptToolImage> images;

  /// What the call was given beyond [target], shown mono under
  /// [argumentsLabel].
  final String? arguments;

  /// Localized label of [arguments], such as `Input`.
  final String? argumentsLabel;

  /// What the call returned.
  final String? result;

  /// Localized remark about [result], such as `Output not recorded`.
  final String? resultNote;

  /// How the call ended.
  final HiveTranscriptToolStatus status;

  /// Localized text of [status], such as `Failed`; shown even without an icon,
  /// and used as the screen-reader value when [statusBadge] replaces it
  /// visually.
  final String? statusLabel;

  /// Optional red badge shown for a failed call, such as `Exit 1`.
  final String? statusBadge;

  /// How many calls this one is nested in, inside a
  /// [HiveTranscriptToolGroup].
  final int depth;

  /// Localized text a screen reader says for a call another call made, such as
  /// `Called by a subagent`.
  final String? nestedLabel;

  @override
  Widget _buildBlock(BuildContext context, _BlockScope scope) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final target = this.target;
    final arguments = this.arguments;
    final result = this.result;
    final resultNote = this.resultNote;
    final statusLabel = this.statusLabel;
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
      if (input.isNotEmpty)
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
      if (arguments != null)
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              argumentsLabel!,
              style: typography.bodySmall.copyWith(
                color: colors.onSurfaceMuted,
              ),
            ),
            SizedBox(height: spacing.spaceHalf),
            _CutText(
              text: arguments,
              showAll: scope.isShowAll('$id#arguments'),
              labels: scope.labels,
              onToggleShowAll: () => scope.toggleShowAll('$id#arguments'),
              builder: (context, visible) => Text(
                visible,
                style: typography.mono.copyWith(color: colors.onSurface),
              ),
            ),
          ],
        ),
      if (resultNote != null)
        Text(
          resultNote,
          style: typography.bodySmall.copyWith(color: colors.onSurfaceMuted),
        ),
      if (result != null)
        _CutText(
          text: result,
          showAll: scope.isShowAll('$id#result'),
          labels: scope.labels,
          onToggleShowAll: () => scope.toggleShowAll('$id#result'),
          builder: (context, visible) => _ToolResultWell(
            text: visible,
            failed: status == HiveTranscriptToolStatus.failed,
          ),
        ),
    ];

    return _Disclosure(
      dense: true,
      icon: icon,
      title: name,
      subtitle: target ?? _firstNonEmptyLine(input),
      subtitleStyle: target == null ? null : _smallMono(typography),
      semanticNote: nestedLabel,
      status: statusLabel == null
          ? null
          : _ToolStatus(status: status, label: statusLabel, badge: statusBadge),
      expanded: scope.isExpanded(id),
      onToggle: () => scope.toggleExpanded(id),
      belowHeader: images.isEmpty
          ? null
          : Wrap(
              spacing: spacing.space1,
              runSpacing: spacing.space1,
              children: <Widget>[
                for (final item in images) _ToolImageThumbnail(item: item),
              ],
            ),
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

/// Consecutive tool calls behind one line: [title] sums them up, and expanding
/// shows one row per call.
final class HiveTranscriptToolGroup extends HiveTranscriptBlock {
  /// Creates a group of [calls].
  const new({
    required super.id,
    required this.title,
    required this.calls,
    this.running = false,
    this.statusLabel,
  });

  /// Localized summary, such as `Edited 3 files · Ran 2 commands`.
  final String title;

  /// The calls, in display order.
  final List<HiveTranscriptToolCall> calls;

  /// Whether a call still runs.
  final bool running;

  /// Localized state of the calls, such as `Running` or `1 failed`. The red
  /// icon stays on the failed call itself.
  final String? statusLabel;

  @override
  Widget _buildBlock(BuildContext context, _BlockScope scope) {
    final spacing = context.hiveSpacing;
    final statusLabel = this.statusLabel;
    final expanded = scope.isExpanded(id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _Disclosure(
          dense: true,
          icon: HiveIcons.tool,
          title: title,
          status: statusLabel == null
              ? null
              : _ToolStatus(
                  status: running
                      ? HiveTranscriptToolStatus.running
                      : HiveTranscriptToolStatus.none,
                  label: statusLabel,
                ),
          expanded: expanded,
          onToggle: () => scope.toggleExpanded(id),
        ),
        if (expanded)
          for (final call in calls)
            Padding(
              key: ValueKey<String>(call.id),
              padding: EdgeInsetsDirectional.only(
                top: spacing.spaceHalf,
                start: spacing.space3 * (call.depth + 1),
              ),
              child: call._buildBlock(context, scope),
            ),
      ],
    );
  }
}

/// The state of a tool row at the end of its header, always with its text.
class _ToolStatus extends StatelessWidget {
  const new({required this.status, required this.label, this.badge});

  final HiveTranscriptToolStatus status;
  final String label;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final badge = this.badge;
    final icon = switch (status) {
      HiveTranscriptToolStatus.none => null,
      HiveTranscriptToolStatus.running => HiveSpinner(
        size: spacing.space2,
        color: colors.onSurfaceMuted,
      ),
      HiveTranscriptToolStatus.failed => HiveIcon(
        HiveIcons.alert,
        size: spacing.space2,
        color: colors.danger,
      ),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (icon != null) ...<Widget>[
          icon,
          SizedBox(width: badge == null ? spacing.spaceHalf : spacing.space1),
        ],
        if (badge != null)
          HiveBadge(label: badge, tone: HiveBadgeTone.danger)
        else
          Text(
            label,
            style: context.hiveTypography.bodySmall.copyWith(
              color: colors.onSurfaceMuted,
            ),
          ),
      ],
    );
  }
}

/// Scrolling `surface2` output well capped at `space8 * 4` so long command
/// output scrolls inside its card without expanding the transcript.
class _ToolResultWell extends StatefulWidget {
  const new({required this.text, this.failed = false});

  final String text;

  /// Whether the call failed; its output text turns `danger`.
  final bool failed;

  @override
  State<_ToolResultWell> createState() => _ToolResultWellState();
}

class _ToolResultWellState extends State<_ToolResultWell> {
  final ScrollController _controller = ScrollController();
  bool _overflows = false;
  bool _focused = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool _onMetrics(ScrollMetricsNotification notification) {
    final overflows = notification.metrics.maxScrollExtent > 0;
    if (overflows != _overflows) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _overflows = overflows);
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final radius = context.hiveRadii.control;
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: _onMetrics,
      child: HiveFocusRing(
        focused: _focused && _overflows,
        shape: RoundedRectangleBorder(borderRadius: radius),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surface2,
            borderRadius: radius,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: spacing.space8 * 4),
            child: ClipRRect(
              borderRadius: radius,
              child: ScrollbarTheme(
                data: ScrollbarThemeData(
                  thumbColor: WidgetStateProperty.resolveWith<Color>(
                    (states) => states.contains(WidgetState.dragged)
                        ? colors.onSurface
                        : states.contains(WidgetState.hovered)
                        ? colors.onSurfaceMuted
                        : colors.borderStrong,
                  ),
                  radius: context.hiveRadii.pill.topLeft,
                  thickness: WidgetStatePropertyAll<double>(spacing.spaceHalf),
                  crossAxisMargin: spacing.spaceHalf,
                  mainAxisMargin: spacing.space1,
                ),
                child: Scrollbar(
                  controller: _controller,
                  thumbVisibility: _overflows,
                  child: SingleChildScrollView(
                    controller: _controller,
                    primary: false,
                    padding: EdgeInsetsDirectional.fromSTEB(
                      spacing.space1,
                      spacing.space1,
                      _overflows ? spacing.space2 : spacing.space1,
                      spacing.space1,
                    ),
                    child: Focus(
                      canRequestFocus: _overflows,
                      onFocusChange: (focused) =>
                          setState(() => _focused = focused),
                      child: Text(
                        widget.text,
                        style: context.hiveTypography.mono.copyWith(
                          color: widget.failed
                              ? colors.danger
                              : colors.onSurface,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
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

class _ToolImageThumbnail extends StatefulWidget {
  const new({required this.item});

  final HiveTranscriptToolImage item;

  @override
  State<_ToolImageThumbnail> createState() => _ToolImageThumbnailState();
}

class _ToolImageThumbnailState extends State<_ToolImageThumbnail> {
  bool _failed = false;

  @override
  void didUpdateWidget(_ToolImageThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.image != widget.item.image) {
      _failed = false;
    }
  }

  void _markFailed() {
    if (_failed) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_failed) {
        setState(() => _failed = true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    if (_failed) {
      return _ToolImageFallback(
        fileName: item.fileName,
        semanticLabel: item.errorSemanticLabel,
      );
    }

    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final radius = context.hiveRadii.control;
    final shape = RoundedRectangleBorder(borderRadius: radius);
    final width = spacing.space8 + spacing.space1;
    final height = spacing.space6;
    final side = (width * 3 * MediaQuery.devicePixelRatioOf(context)).round();
    final onOpen = item.onOpen;

    Widget frame(Set<WidgetState> states) => Container(
      width: width,
      height: height,
      clipBehavior: Clip.antiAlias,
      decoration: ShapeDecoration(
        color: hiveStateLayer(
          base: colors.surface2,
          foreground: colors.onSurface,
          states: states,
          colors: colors,
        ),
        shape: shape,
      ),
      foregroundDecoration: ShapeDecoration(
        shape: shape.copyWith(
          side: BorderSide(
            color: colors.borderSubtle,
            width: context.hiveElevation.hairline,
          ),
        ),
      ),
      child: Image(
        image: ResizeImage(
          item.image,
          width: side,
          height: side,
          policy: ResizeImagePolicy.fit,
        ),
        fit: BoxFit.cover,
        excludeFromSemantics: true,
        frameBuilder: (context, child, frame, _) => frame == null
            ? Center(
                child: HiveIcon(
                  HiveIcons.image,
                  size: spacing.space3,
                  color: colors.onSurfaceMuted,
                ),
              )
            : child,
        errorBuilder: (_, _, _) {
          _markFailed();
          return _ToolImageFallback(
            fileName: item.fileName,
            borderless: true,
            includeChrome: false,
          );
        },
      ),
    );

    return HiveTooltip(
      message: item.fileName,
      child: onOpen == null
          ? Semantics(
              container: true,
              image: true,
              label: item.semanticLabel ?? item.fileName,
              child: frame(const <WidgetState>{}),
            )
          : HiveInteraction(
              semanticLabel: item.semanticLabel ?? item.fileName,
              onPressed: () {
                if (!_failed) onOpen();
              },
              builder: (context, states) => HiveFocusRing(
                focused: states.contains(WidgetState.focused),
                shape: shape,
                child: frame(states),
              ),
            ),
    );
  }
}

class _ToolImageFallback extends StatelessWidget {
  const new({
    required this.fileName,
    this.semanticLabel,
    this.borderless = false,
    this.includeChrome = true,
  });

  final String fileName;
  final String? semanticLabel;
  final bool borderless;
  final bool includeChrome;

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final shape = RoundedRectangleBorder(
      borderRadius: context.hiveRadii.control,
    );
    final content = ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: spacing.space8 * 3 + spacing.space1,
        minHeight: spacing.space6,
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: spacing.space1),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            HiveIcon(
              HiveIcons.imageBroken,
              size: spacing.space3,
              color: colors.onSurfaceMuted,
            ),
            SizedBox(width: spacing.space1),
            Flexible(
              child: ExcludeSemantics(
                child: Text(
                  fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.hiveTypography.label.copyWith(
                    color: colors.onSurface,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    final body = borderless
        ? content
        : Container(
            height: spacing.space6,
            clipBehavior: Clip.antiAlias,
            decoration: ShapeDecoration(color: colors.surface2, shape: shape),
            foregroundDecoration: ShapeDecoration(
              shape: shape.copyWith(
                side: BorderSide(
                  color: colors.borderSubtle,
                  width: context.hiveElevation.hairline,
                ),
              ),
            ),
            child: content,
          );

    if (!includeChrome) return body;
    return HiveTooltip(
      message: fileName,
      child: Semantics(
        container: true,
        label: semanticLabel ?? fileName,
        child: body,
      ),
    );
  }
}
