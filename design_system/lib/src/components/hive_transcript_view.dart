import 'dart:collection';
import 'dart:math' as math;

import 'package:design_system/src/components/hive_agent_avatar.dart';
import 'package:design_system/src/components/hive_attachment_card.dart';
import 'package:design_system/src/components/hive_badge.dart';
import 'package:design_system/src/components/hive_banner.dart';
import 'package:design_system/src/components/hive_button.dart';
import 'package:design_system/src/components/hive_chip.dart';
import 'package:design_system/src/components/hive_code_block.dart';
import 'package:design_system/src/components/hive_diff_view.dart';
import 'package:design_system/src/components/hive_icon_button.dart';
import 'package:design_system/src/components/hive_log_stream_viewer.dart';
import 'package:design_system/src/components/hive_markdown_view.dart';
import 'package:design_system/src/foundation/hive_feedback_tone.dart';
import 'package:design_system/src/foundation/hive_follow_bottom.dart';
import 'package:design_system/src/foundation/hive_interaction.dart';
import 'package:design_system/src/foundation/hive_log_line_row.dart';
import 'package:design_system/src/foundation/hive_spinner.dart';
import 'package:design_system/src/foundation/hive_streamed_text.dart';
import 'package:design_system/src/foundation/hive_tooltip.dart';
import 'package:design_system/src/icons/hive_icons.dart';
import 'package:design_system/src/tokens/hive_colors.dart';
import 'package:design_system/src/tokens/hive_diff_colors.dart';
import 'package:design_system/src/tokens/hive_spacing.dart';
import 'package:design_system/src/tokens/hive_tokens_context.dart';
import 'package:design_system/src/tokens/hive_typography.dart';
import 'package:design_system/src/visuals/node_visual.dart';
import 'package:material_ui/material_ui.dart';

part 'hive_transcript/hive_transcript_block.dart';
part 'hive_transcript/hive_transcript_controller.dart';
part 'hive_transcript/hive_transcript_cut_text.dart';
part 'hive_transcript/hive_transcript_disclosure.dart';
part 'hive_transcript/hive_transcript_divider.dart';
part 'hive_transcript/hive_transcript_edited_files.dart';
part 'hive_transcript/hive_transcript_error.dart';
part 'hive_transcript/hive_transcript_final_result.dart';
part 'hive_transcript/hive_transcript_labels.dart';
part 'hive_transcript/hive_transcript_message.dart';
part 'hive_transcript/hive_transcript_message_meta.dart';
part 'hive_transcript/hive_transcript_path_line.dart';
part 'hive_transcript/hive_transcript_permission_request.dart';
part 'hive_transcript/hive_transcript_plain_text.dart';
part 'hive_transcript/hive_transcript_plan.dart';
part 'hive_transcript/hive_transcript_slot.dart';
part 'hive_transcript/hive_transcript_thinking.dart';
part 'hive_transcript/hive_transcript_tool_call.dart';
part 'hive_transcript/hive_transcript_tool_result.dart';
part 'hive_transcript/hive_transcript_turn_author.dart';
part 'hive_transcript/hive_transcript_turn_meta.dart';
part 'hive_transcript/hive_transcript_user_message.dart';
part 'hive_transcript/hive_transcript_working.dart';

/// Maximum number of lines shown before a block body is cut with a
/// "Show all" toggle.
const int hiveTranscriptCutLines = 200;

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
    this.onTapLink,
    super.key,
  });

  /// The blocks to display; the view rebuilds when it changes.
  final HiveTranscriptController controller;

  /// Localized labels for headers, buttons, and semantics.
  final HiveTranscriptLabels labels;

  /// Whether to wrap the list in the `surface1` card frame.
  final bool framed;

  /// Called with the link target when a Markdown link in a message is tapped.
  final ValueChanged<String>? onTapLink;

  @override
  State<HiveTranscriptView> createState() => HiveTranscriptViewState();
}

/// State of a [HiveTranscriptView]; exposes [isFollowing] and [jumpToBottom].
class HiveTranscriptViewState extends State<HiveTranscriptView>
    with HiveFollowBottomMixin<HiveTranscriptView> {
  final Set<String> _expanded = <String>{};
  final Set<String> _showAll = <String>{};

  /// Blocks of the last frame; null until the first one.
  Set<String>? _seen;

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
      _seen = null;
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

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _seen = <String>{for (final block in blocks) block.id};
    });
    final scope = _BlockScope(
      labels: widget.labels,
      isNew: (id) => !(_seen?.contains(id) ?? true),
      isExpanded: _expanded.contains,
      toggleExpanded: _toggleExpanded,
      isShowAll: _showAll.contains,
      toggleShowAll: _toggleShowAll,
      onTapLink: widget.onTapLink,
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
