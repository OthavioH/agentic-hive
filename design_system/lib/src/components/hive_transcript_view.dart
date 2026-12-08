import 'dart:collection';
import 'dart:math' as math;

import 'package:design_system/src/components/hive_agent_avatar.dart';
import 'package:design_system/src/components/hive_banner.dart';
import 'package:design_system/src/components/hive_button.dart';
import 'package:design_system/src/components/hive_chip.dart';
import 'package:design_system/src/components/hive_code_block.dart';
import 'package:design_system/src/components/hive_icon_button.dart';
import 'package:design_system/src/components/hive_log_stream_viewer.dart';
import 'package:design_system/src/components/hive_markdown_view.dart';
import 'package:design_system/src/foundation/hive_feedback_tone.dart';
import 'package:design_system/src/foundation/hive_follow_bottom.dart';
import 'package:design_system/src/foundation/hive_interaction.dart';
import 'package:design_system/src/foundation/hive_log_line_row.dart';
import 'package:design_system/src/foundation/hive_tooltip.dart';
import 'package:design_system/src/icons/hive_icons.dart';
import 'package:design_system/src/tokens/hive_colors.dart';
import 'package:design_system/src/tokens/hive_spacing.dart';
import 'package:design_system/src/tokens/hive_tokens_context.dart';
import 'package:design_system/src/visuals/node_visual.dart';
import 'package:material_ui/material_ui.dart';

/// Maximum number of lines shown before a block body is cut with a
/// "Show all" toggle.
const int hiveTranscriptCutLines = 200;

/// Localized labels required by [HiveTranscriptView].
@immutable
class HiveTranscriptLabels {
  /// Creates a set of labels for a transcript view.
  const new({
    required this.semanticLabel,
    required this.jumpToBottom,
    required this.thinking,
    required this.toolResult,
    required this.error,
    required this.stderr,
    required this.showLess,
    required this.showAll,
    this.emptyLabel,
  });

  /// Localized name of the transcript region, such as `Transcript`.
  final String semanticLabel;

  /// Localized label of the jump button, such as `Jump to bottom`.
  final String jumpToBottom;

  /// Title for thinking blocks, such as `Thinking`.
  final String thinking;

  /// Title for tool result blocks, such as `Tool result`.
  final String toolResult;

  /// Title for error banners, such as `Error`.
  final String error;

  /// Semantics prefix announced before `stderr` lines, such as `Error`.
  final String stderr;

  /// Button label to collapse a long block back to [hiveTranscriptCutLines].
  final String showLess;

  /// Builds the button label to expand a cut block, given its total line count.
  final String Function(int lines) showAll;

  /// Muted text shown while there are no entries.
  final String? emptyLabel;
}

/// A single metric chip displayed on a [HiveTranscriptFinalResult].
@immutable
class HiveTranscriptMetric {
  /// Creates a metric with a [label] and formatted [value].
  const new({required this.label, required this.value});

  /// Metric name, such as `Duration` or `Cost`.
  final String label;

  /// Formatted metric value, such as `12s` or `$0.04`.
  final String value;
}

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

/// Optional metadata (timestamp and copy action) for a transcript message or
/// agent turn.
@immutable
class HiveTranscriptMessageMeta {
  /// Creates message metadata with pre-formatted [time] and [fullDateTime].
  const new({
    required this.time,
    required this.fullDateTime,
    required this.copyLabel,
    required this.onCopy,
  });

  /// Local wall-clock time, such as `2:34 PM`.
  final String time;

  /// Full date and time for the tooltip and semantics, such as
  /// `Tuesday, December 8, 2026 at 2:34 PM`.
  final String fullDateTime;

  /// Tooltip and semantics label for the copy button, such as `Copy message`.
  final String copyLabel;

  /// Called when the copy button is activated.
  final VoidCallback onCopy;
}

/// One entry in a [HiveTranscriptView].
///
/// Each subclass draws itself via [_buildBlock]; the view never switches on
/// the block type.
@immutable
sealed class HiveTranscriptBlock {
  /// Creates a transcript block with a stable [id].
  const new({required this.id});

  /// Stable identifier used to update streamed blocks in place and preserve
  /// per-block UI state (expanded and show-all).
  final String id;

  double _gapBefore(HiveSpacing spacing) => spacing.space1;

  Widget _buildBlock(BuildContext context, _BlockScope scope);
}

/// An agent Markdown message (always open).
final class HiveTranscriptMessage extends HiveTranscriptBlock {
  /// Creates a Markdown message block.
  const new({required super.id, required this.markdown});

  /// The Markdown source.
  final String markdown;

  @override
  Widget _buildBlock(BuildContext context, _BlockScope scope) {
    return _CutText(
      text: markdown,
      showAll: scope.isShowAll(id),
      labels: scope.labels,
      onToggleShowAll: () => scope.toggleShowAll(id),
      builder: (context, visible) =>
          HiveMarkdownView(data: visible, selectable: false),
    );
  }
}

/// An agent thinking/reasoning block (collapsed by default).
final class HiveTranscriptThinking extends HiveTranscriptBlock {
  /// Creates a thinking block.
  const new({required super.id, required this.text});

  /// The thinking text.
  final String text;

  @override
  Widget _buildBlock(BuildContext context, _BlockScope scope) {
    return _Disclosure(
      icon: HiveIcons.thinking,
      title: scope.labels.thinking,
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

/// Output returned by a tool call (collapsed by default, mono body).
final class HiveTranscriptToolResult extends HiveTranscriptBlock {
  /// Creates a tool result block.
  const new({required super.id, required this.text});

  /// The tool result text.
  final String text;

  @override
  Widget _buildBlock(BuildContext context, _BlockScope scope) {
    return _Disclosure(
      title: scope.labels.toolResult,
      expanded: scope.isExpanded(id),
      onToggle: () => scope.toggleExpanded(id),
      body: _CutText(
        text: text,
        showAll: scope.isShowAll(id),
        labels: scope.labels,
        onToggleShowAll: () => scope.toggleShowAll(id),
        builder: (context, visible) => Text(
          visible,
          style: context.hiveTypography.mono.copyWith(
            color: context.hiveColors.onSurface,
          ),
        ),
      ),
    );
  }
}

/// An inline error block rendered as a compact danger [HiveBanner].
final class HiveTranscriptError extends HiveTranscriptBlock {
  /// Creates an error block.
  const new({required super.id, required this.message});

  /// Error message.
  final String message;

  @override
  Widget _buildBlock(BuildContext context, _BlockScope scope) {
    return _CutText(
      text: message,
      showAll: scope.isShowAll(id),
      labels: scope.labels,
      onToggleShowAll: () => scope.toggleShowAll(id),
      builder: (context, visible) => HiveBanner(
        tone: HiveFeedbackTone.danger,
        title: scope.labels.error,
        message: visible,
        density: HiveBannerDensity.compact,
      ),
    );
  }
}

/// The terminal outcome of a run or turn, with optional metric chips.
final class HiveTranscriptFinalResult extends HiveTranscriptBlock {
  /// Creates a final result block.
  const new({
    required super.id,
    required this.statusLabel,
    required this.tone,
    this.metrics = const <HiveTranscriptMetric>[],
  });

  /// Human-readable status, such as `Succeeded` or `Failed`.
  final String statusLabel;

  /// Visual tone for the leading status icon.
  final HiveFeedbackTone tone;

  /// Optional metrics; no chips are rendered when empty.
  final List<HiveTranscriptMetric> metrics;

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
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              HiveIcon(
                tone.icon,
                size: spacing.space2,
                color: tone.color(colors),
              ),
              SizedBox(width: spacing.space1),
              Expanded(
                child: Text(
                  statusLabel,
                  style: typography.labelLarge.copyWith(
                    color: colors.onSurface,
                  ),
                ),
              ),
            ],
          ),
          if (metrics.isNotEmpty) ...<Widget>[
            SizedBox(height: spacing.space1),
            Wrap(
              spacing: spacing.space1,
              runSpacing: spacing.space1,
              children: <Widget>[
                for (final metric in metrics)
                  HiveChip.readOnly(label: '${metric.label}: ${metric.value}'),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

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

/// A user message bubble with optional attachment chips (end-aligned).
final class HiveTranscriptUserMessage extends HiveTranscriptBlock {
  /// Creates a user message block.
  ///
  /// Either [text] must be non-blank or [attachments] must be non-empty.
  new({
    required super.id,
    this.text = '',
    this.attachments = const <String>[],
    this.meta,
  }) : assert(
         text.trim().isNotEmpty || attachments.isNotEmpty,
         'User message must have non-blank text or at least one attachment.',
       );

  /// Optional message text; blank text renders attachments only.
  final String text;

  /// Display filenames for attached files.
  final List<String> attachments;

  /// Optional timestamp and copy action rendered below the bubble.
  final HiveTranscriptMessageMeta? meta;

  @override
  double _gapBefore(HiveSpacing spacing) => spacing.space3;

  @override
  Widget _buildBlock(BuildContext context, _BlockScope scope) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final hasText = text.trim().isNotEmpty;
    final cornerRadius = context.hiveRadii.card.topLeft;
    final bubbleRadius = BorderRadiusDirectional.only(
      topStart: cornerRadius,
      topEnd: cornerRadius,
      bottomStart: cornerRadius,
      bottomEnd: Radius.circular(spacing.space1),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (hasText)
          LayoutBuilder(
            builder: (context, constraints) => ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: math.min(
                  constraints.maxWidth,
                  spacing.space8 * 8 + spacing.space6,
                ),
              ),
              child: Container(
                padding: EdgeInsets.all(spacing.space2),
                decoration: BoxDecoration(
                  color: colors.surface2,
                  borderRadius: bubbleRadius,
                  border: Border.all(
                    color: colors.borderSubtle,
                    width: context.hiveElevation.hairline,
                  ),
                ),
                child: _CutText(
                  text: text,
                  showAll: scope.isShowAll(id),
                  labels: scope.labels,
                  onToggleShowAll: () => scope.toggleShowAll(id),
                  builder: (context, visible) => Text(
                    visible,
                    style: typography.body.copyWith(color: colors.onSurface),
                  ),
                ),
              ),
            ),
          ),
        if (hasText && attachments.isNotEmpty) SizedBox(height: spacing.space1),
        if (attachments.isNotEmpty)
          Wrap(
            spacing: spacing.space1,
            runSpacing: spacing.space1,
            alignment: WrapAlignment.end,
            children: <Widget>[
              for (final name in attachments) HiveChip.readOnly(label: name),
            ],
          ),
        if (meta != null) ...<Widget>[
          SizedBox(height: spacing.spaceHalf),
          _MetaRow(meta: meta!, alignEnd: true),
        ],
      ],
    );
  }
}

/// Author header for an agent turn in a chat transcript.
final class HiveTranscriptTurnAuthor extends HiveTranscriptBlock {
  /// Creates an agent turn author block.
  const new({
    required super.id,
    required this.visual,
    required this.harnessName,
    this.settingsLabel,
  });

  /// Harness or node visual shown in the avatar.
  final NodeVisual visual;

  /// Localized harness name used as the avatar's semantics label.
  final String harnessName;

  /// Optional caller-formatted settings summary, such as
  /// `Claude Code · claude-opus-5-5 · High`. Omitted when null.
  final String? settingsLabel;

  @override
  double _gapBefore(HiveSpacing spacing) => spacing.space3;

  @override
  Widget _buildBlock(BuildContext context, _BlockScope scope) {
    final spacing = context.hiveSpacing;
    final label = settingsLabel;

    return Padding(
      padding: EdgeInsets.only(bottom: spacing.space1),
      child: Row(
        children: <Widget>[
          Semantics(
            container: true,
            child: HiveAgentAvatar(
              visual: visual,
              semanticLabel: harnessName,
              size: HiveAvatarSize.xSmall,
            ),
          ),
          if (label != null) ...<Widget>[
            SizedBox(width: spacing.space1),
            Flexible(
              child: HiveTooltip(
                message: label,
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.hiveTypography.label.copyWith(
                    color: context.hiveColors.onSurfaceMuted,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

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

/// A permission request card prompting the user to approve or reject an action.
final class HiveTranscriptPermissionRequest extends HiveTranscriptBlock {
  /// Creates a permission request block.
  const new({
    required super.id,
    required this.title,
    required this.statusLabel,
    this.command,
    this.actions = const <Widget>[],
  });

  /// Request title, such as `Claude Code wants to run a command`.
  final String title;

  /// Live-region status line, such as `Waiting for your approval`.
  final String statusLabel;

  /// Optional command or payload shown in a [HiveCodeBlock].
  final String? command;

  /// Caller-built action buttons, laid out in a wrapping row.
  final List<Widget> actions;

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
          color: colors.warning,
          width: context.hiveElevation.hairline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            title,
            style: typography.labelLarge.copyWith(color: colors.onSurface),
          ),
          if (command != null) ...<Widget>[
            SizedBox(height: spacing.space1),
            HiveCodeBlock(code: command!, maxHeight: spacing.space8 * 3),
          ],
          if (actions.isNotEmpty) ...<Widget>[
            SizedBox(height: spacing.space2),
            Wrap(
              spacing: spacing.space1,
              runSpacing: spacing.space1,
              children: actions,
            ),
          ],
          SizedBox(height: spacing.space1),
          Semantics(
            liveRegion: true,
            child: Row(
              children: <Widget>[
                HiveIcon(
                  HiveIcons.clock,
                  size: spacing.space2,
                  color: colors.warning,
                ),
                SizedBox(width: spacing.space1),
                Expanded(
                  child: Text(
                    statusLabel,
                    style: typography.bodySmall.copyWith(
                      color: colors.onSurfaceMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Progress status of a [HiveTranscriptPlanItem].
enum HiveTranscriptPlanStatus {
  /// Step has not started yet.
  pending(HiveIcons.clock, _planPendingColor),

  /// Step is currently running.
  inProgress(HiveIcons.play, _planInProgressColor),

  /// Step has finished.
  completed(HiveIcons.check, _planCompletedColor);

  new(this.icon, this.iconColor);

  /// Leading status icon.
  final HiveIconData icon;

  /// Resolves the icon color from [HiveColors]; never used for text.
  final HiveColorRole iconColor;
}

Color _planPendingColor(HiveColors c) => c.onSurfaceMuted;
Color _planInProgressColor(HiveColors c) => c.statusRunning;
Color _planCompletedColor(HiveColors c) => c.success;

/// A single step inside a [HiveTranscriptPlan].
@immutable
class HiveTranscriptPlanItem {
  /// Creates a plan step with its [text], [status], and localized
  /// [statusLabel].
  const new({
    required this.text,
    required this.status,
    required this.statusLabel,
  });

  /// Step description.
  final String text;

  /// Current status of the step.
  final HiveTranscriptPlanStatus status;

  /// Localized status label used for tooltip and semantics, e.g. `Completed`.
  final String statusLabel;
}

/// A checklist of plan steps rendered inside a `surface2` card.
final class HiveTranscriptPlan extends HiveTranscriptBlock {
  /// Creates a plan checklist block.
  const new({required super.id, required this.title, required this.items});

  /// Localized card title.
  final String title;

  /// Ordered plan items; an empty list renders [title] only.
  final List<HiveTranscriptPlanItem> items;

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
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            title,
            style: typography.labelLarge.copyWith(color: colors.onSurface),
          ),
          for (final item in items) ...<Widget>[
            SizedBox(height: spacing.space1),
            Semantics(
              container: true,
              label: '${item.statusLabel}: ${item.text}',
              child: ExcludeSemantics(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    HiveTooltip(
                      message: item.statusLabel,
                      child: HiveIcon(
                        item.status.icon,
                        size: spacing.space2,
                        color: item.status.iconColor(colors),
                      ),
                    ),
                    SizedBox(width: spacing.space1),
                    Expanded(
                      child: Text(
                        item.text,
                        style: typography.body.copyWith(
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A summary card listing file paths edited during a turn.
final class HiveTranscriptEditedFiles extends HiveTranscriptBlock {
  /// Creates an edited-files summary block.
  const new({required super.id, required this.title, required this.paths});

  /// Localized card title.
  final String title;

  /// Edited file paths; an empty list renders the header only.
  final List<String> paths;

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
        crossAxisAlignment: CrossAxisAlignment.start,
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
          if (paths.isNotEmpty) ...<Widget>[
            SizedBox(height: spacing.space1),
            for (final path in paths)
              _PathLine(path: path, color: colors.onSurface),
          ],
        ],
      ),
    );
  }
}

/// A centered [label] between two subtle hairlines marking a session or
/// harness boundary.
final class HiveTranscriptDivider extends HiveTranscriptBlock {
  /// Creates a transcript divider block.
  const new({required super.id, required this.label});

  /// Localized divider label.
  final String label;

  @override
  Widget _buildBlock(BuildContext context, _BlockScope scope) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final hairlineHeight = context.hiveElevation.hairline;

    Widget line() =>
        Container(height: hairlineHeight, color: colors.borderSubtle);

    return Padding(
      padding: EdgeInsets.symmetric(vertical: spacing.space1),
      child: Row(
        children: <Widget>[
          Expanded(child: line()),
          SizedBox(width: spacing.space2),
          Flexible(
            child: HiveTooltip(
              message: label,
              child: Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.hiveTypography.label.copyWith(
                  color: colors.onSurfaceMuted,
                ),
              ),
            ),
          ),
          SizedBox(width: spacing.space2),
          Expanded(child: line()),
        ],
      ),
    );
  }
}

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

/// Holds the ordered [HiveTranscriptBlock]s of a [HiveTranscriptView] and
/// supports in-place updates by block id.
class HiveTranscriptController extends ChangeNotifier {
  /// Creates a controller, optionally seeded with [initialBlocks].
  new({
    Iterable<HiveTranscriptBlock> initialBlocks = const <HiveTranscriptBlock>[],
  }) {
    initialBlocks.forEach(_upsertOne);
  }

  final List<HiveTranscriptBlock> _blocks = <HiveTranscriptBlock>[];
  final Map<String, int> _indexById = <String, int>{};

  /// The current blocks in display order.
  UnmodifiableListView<HiveTranscriptBlock> get blocks =>
      UnmodifiableListView<HiveTranscriptBlock>(_blocks);

  /// Number of blocks.
  int get length => _blocks.length;

  /// Whether there are no blocks.
  bool get isEmpty => _blocks.isEmpty;

  /// Replaces the existing block with the same `id` in place, or appends it.
  void upsert(HiveTranscriptBlock block) {
    _upsertOne(block);
    notifyListeners();
  }

  /// Upserts all [blocks] and notifies listeners once.
  void upsertAll(Iterable<HiveTranscriptBlock> blocks) {
    blocks.forEach(_upsertOne);
    notifyListeners();
  }

  /// Removes every block.
  void clear() {
    _blocks.clear();
    _indexById.clear();
    notifyListeners();
  }

  void _upsertOne(HiveTranscriptBlock block) {
    final existing = _indexById[block.id];
    if (existing != null) {
      _blocks[existing] = block;
    } else {
      _indexById[block.id] = _blocks.length;
      _blocks.add(block);
    }
  }
}

/// A lazy, auto-following transcript of [HiveTranscriptBlock]s.
///
/// When [framed] is true (default), sits on `surface1` with a hairline border
/// and `radiusCard`; when false, renders directly on the parent background.
/// Fills its parent, which must give it bounded constraints.
class HiveTranscriptView extends StatefulWidget {
  /// Creates a transcript view driven by [controller].
  const new({
    required this.controller,
    required this.labels,
    this.framed = true,
    super.key,
  });

  /// The blocks to display; the view rebuilds when it changes.
  final HiveTranscriptController controller;

  /// Localized labels for headers, buttons, and semantics.
  final HiveTranscriptLabels labels;

  /// Whether to wrap the list in the `surface1` card frame.
  final bool framed;

  @override
  State<HiveTranscriptView> createState() => HiveTranscriptViewState();
}

/// State of a [HiveTranscriptView]; exposes [isFollowing] and [jumpToBottom].
class HiveTranscriptViewState extends State<HiveTranscriptView>
    with HiveFollowBottomMixin<HiveTranscriptView> {
  final Set<String> _expanded = <String>{};
  final Set<String> _showAll = <String>{};

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(onFollowContentChanged);
    initFollowBottom();
  }

  @override
  void didUpdateWidget(HiveTranscriptView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(onFollowContentChanged);
      _expanded.clear();
      _showAll.clear();
      widget.controller.addListener(onFollowContentChanged);
      onFollowContentChanged();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(onFollowContentChanged);
    disposeFollowBottom();
    super.dispose();
  }

  void _toggleExpanded(String id) {
    setState(() {
      if (!_expanded.add(id)) {
        _expanded.remove(id);
      }
    });
    recheckFollowBottom();
  }

  /// Sets the expanded state of the block with [id].
  void setBlockExpanded(String id, {required bool expanded}) {
    setState(() {
      if (expanded) {
        _expanded.add(id);
      } else {
        _expanded.remove(id);
      }
    });
    recheckFollowBottom();
  }

  void _toggleShowAll(String id) {
    setState(() {
      if (!_showAll.add(id)) {
        _showAll.remove(id);
      }
    });
    recheckFollowBottom();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final hairline = context.hiveElevation.hairline;
    final blocks = widget.controller.blocks;
    final emptyLabel = widget.labels.emptyLabel;

    final scope = _BlockScope(
      labels: widget.labels,
      isExpanded: _expanded.contains,
      toggleExpanded: _toggleExpanded,
      isShowAll: _showAll.contains,
      toggleShowAll: _toggleShowAll,
    );

    final Widget body;
    if (blocks.isEmpty) {
      body = Padding(
        padding: EdgeInsets.all(spacing.space2),
        child: Text(
          emptyLabel ?? '',
          style: context.hiveTypography.body.copyWith(
            color: colors.onSurfaceMuted,
          ),
        ),
      );
    } else {
      body = Scrollbar(
        controller: followScrollController,
        child: SelectionArea(
          child: ListView.builder(
            controller: followScrollController,
            padding: widget.framed
                ? EdgeInsets.all(spacing.space2)
                : EdgeInsetsDirectional.only(
                    top: spacing.space3,
                    bottom: spacing.space3,
                    end: spacing.space2,
                  ),
            itemCount: blocks.length,
            itemBuilder: (context, index) {
              final block = blocks[index];
              final built = block._buildBlock(context, scope);
              return Padding(
                key: ValueKey<String>(block.id),
                padding: EdgeInsets.only(
                  top: index == 0 ? 0 : block._gapBefore(spacing),
                ),
                child: built,
              );
            },
          ),
        ),
      );
    }

    final stack = Stack(
      children: <Widget>[
        Positioned.fill(child: body),
        if (!isFollowing && blocks.isNotEmpty)
          buildJumpToBottomButton(widget.labels.jumpToBottom),
      ],
    );

    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: widget.labels.semanticLabel,
      child: widget.framed
          ? DecoratedBox(
              decoration: BoxDecoration(
                color: colors.surface1,
                borderRadius: context.hiveRadii.card,
                border: Border.all(color: colors.borderSubtle, width: hairline),
              ),
              child: ClipRRect(
                borderRadius: context.hiveRadii.card,
                child: stack,
              ),
            )
          : stack,
    );
  }
}

class _BlockScope {
  const new({
    required this.labels,
    required this.isExpanded,
    required this.toggleExpanded,
    required this.isShowAll,
    required this.toggleShowAll,
  });

  final HiveTranscriptLabels labels;
  final bool Function(String id) isExpanded;
  final ValueChanged<String> toggleExpanded;
  final bool Function(String id) isShowAll;
  final ValueChanged<String> toggleShowAll;
}

class _Disclosure extends StatelessWidget {
  const new({
    required this.title,
    required this.expanded,
    required this.onToggle,
    required this.body,
    this.icon,
    this.subtitle,
    this.dense = false,
  });

  final HiveIconData? icon;
  final String title;
  final String? subtitle;
  final bool expanded;
  final VoidCallback onToggle;
  final Widget body;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final motion = context.hiveMotion;
    final radius = context.hiveRadii.card;
    final leading = icon;
    final preview = subtitle;

    final titleWidget = HiveTooltip(
      message: title,
      child: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: (dense ? typography.label : typography.labelLarge).copyWith(
          color: colors.onSurface,
        ),
      ),
    );
    final previewWidget = preview == null
        ? null
        : HiveTooltip(
            message: preview,
            child: Text(
              preview,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: typography.bodySmall.copyWith(
                color: colors.onSurfaceMuted,
              ),
            ),
          );

    final header = HiveInteraction(
      semanticLabel: title,
      semanticValue: preview,
      expanded: expanded,
      onPressed: onToggle,
      builder: (context, states) => HiveFocusRing(
        focused: states.contains(WidgetState.focused),
        shape: RoundedRectangleBorder(borderRadius: radius),
        child: AnimatedContainer(
          duration: motion.resolve(context, motion.short),
          curve: motion.standardCurve,
          padding: dense
              ? EdgeInsets.symmetric(
                  horizontal: spacing.space2,
                  vertical: spacing.space1,
                )
              : EdgeInsets.all(spacing.space2),
          decoration: BoxDecoration(
            borderRadius: radius,
            color: hiveStateLayer(
              base: colors.surface1.withValues(alpha: 0),
              foreground: colors.onSurface,
              states: states,
              colors: colors,
            ),
          ),
          child: Row(
            children: <Widget>[
              if (leading != null) ...<Widget>[
                HiveIcon(
                  leading,
                  size: spacing.space2,
                  color: colors.onSurfaceMuted,
                ),
                SizedBox(width: spacing.space1),
              ],
              if (dense) ...<Widget>[
                if (previewWidget != null) ...<Widget>[
                  Expanded(
                    child: Row(
                      children: <Widget>[
                        Flexible(child: titleWidget),
                        SizedBox(width: spacing.space1),
                        Flexible(child: previewWidget),
                      ],
                    ),
                  ),
                ] else
                  Expanded(child: titleWidget),
              ] else
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[titleWidget, ?previewWidget],
                  ),
                ),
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
        border: Border.all(
          color: colors.borderSubtle,
          width: context.hiveElevation.hairline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          header,
          if (expanded)
            Padding(
              padding: EdgeInsets.fromLTRB(
                spacing.space2,
                0,
                spacing.space2,
                spacing.space2,
              ),
              child: body,
            ),
        ],
      ),
    );
  }
}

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

class _PathLine extends StatelessWidget {
  const new({required this.path, required this.color});

  final String path;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final typography = context.hiveTypography;
    return HiveTooltip(
      message: path,
      child: Text(
        path,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: typography.mono.copyWith(
          fontSize: typography.bodySmall.fontSize,
          height: typography.bodySmall.height,
          color: color,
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

class _MetaRow extends StatelessWidget {
  const new({required this.meta, required this.alignEnd});

  final HiveTranscriptMessageMeta meta;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;

    return Align(
      alignment: alignEnd
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Semantics(
            container: true,
            child: HiveTooltip(
              message: meta.copyLabel,
              child: HiveIconButton(
                icon: HiveIcons.copy,
                semanticLabel: meta.copyLabel,
                size: HiveButtonSize.small,
                onPressed: meta.onCopy,
              ),
            ),
          ),
          SizedBox(width: spacing.spaceHalf),
          HiveTooltip(
            message: meta.fullDateTime,
            child: Semantics(
              label: meta.fullDateTime,
              excludeSemantics: true,
              child: Text(
                meta.time,
                style: typography.bodySmall.copyWith(
                  color: colors.onSurfaceMuted,
                ),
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
