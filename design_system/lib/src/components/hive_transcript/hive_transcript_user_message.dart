part of '../hive_transcript_view.dart';

/// A user message bubble with optional attachments (end-aligned).
final class HiveTranscriptUserMessage extends HiveTranscriptBlock {
  /// Creates a user message block.
  ///
  /// Either [text] must be non-blank or [attachments] must be non-empty.
  new({
    required super.id,
    this.text = '',
    this.attachments = const <HiveAttachmentCard>[],
    this.badge,
    this.meta,
  }) : assert(
         text.trim().isNotEmpty || attachments.isNotEmpty,
         'User message must have non-blank text or at least one attachment.',
       );

  /// Optional message text; blank text renders attachments only.
  final String text;

  /// Cards of the attached files, shown above the bubble.
  final List<HiveAttachmentCard> attachments;

  /// Optional short label shown above the bubble (for example "Steered").
  final String? badge;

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
      bottomEnd: Radius.circular(spacing.spaceHalf),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (badge case final label?) ...<Widget>[
          HiveBadge(label: label, tone: HiveBadgeTone.accentMuted),
          SizedBox(height: spacing.spaceHalf),
        ],
        if (attachments.isNotEmpty)
          Wrap(
            spacing: spacing.space1,
            runSpacing: spacing.space1,
            alignment: WrapAlignment.end,
            children: attachments,
          ),
        if (hasText && attachments.isNotEmpty) SizedBox(height: spacing.space1),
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
        if (meta != null) ...<Widget>[
          SizedBox(height: spacing.spaceHalf),
          _MetaRow(meta: meta!, alignEnd: true),
        ],
      ],
    );
  }
}
