import 'package:design_system/src/foundation/hive_feedback_tone.dart';
import 'package:design_system/src/icons/hive_icons.dart';
import 'package:design_system/src/tokens/hive_tokens_context.dart';
import 'package:material_ui/material_ui.dart';

/// A horizontal meter showing a bounded fraction used (for example a quota or
/// rate-limit bar) with a label, optional trailing text, and optional tone.
///
/// The bar uses `surface3` as its track and `accentMuted` (or [tone] when set,
/// or `borderStrong` when [disabled]) as its fill, clamped to `[0, 1]` with
/// `NaN` drawn empty. When [tone] is non-null, a leading [HiveIcon] is shown
/// before [label] so status is never conveyed by color alone; text roles stay
/// `onSurface` / `onSurfaceMuted` so contrast holds across both themes.
class HiveMeter extends StatelessWidget {
  /// Creates a meter.
  const new({
    required this.value,
    required this.label,
    required this.semanticLabel,
    this.trailing,
    this.tone,
    this.disabled = false,
    super.key,
  });

  /// Fraction used in `[0, 1]`; values outside `[0, 1]` are clamped and `NaN`
  /// draws empty.
  final double value;

  /// Primary label shown above the bar, for example `5-hour`.
  final String label;

  /// Full accessibility label for the single merged semantics node.
  final String semanticLabel;

  /// Optional trailing text shown beside [label], for example
  /// `72% · resets in 2 h`.
  final String? trailing;

  /// Optional status tone; colors the fill and adds a leading tone icon.
  final HiveFeedbackTone? tone;

  /// Whether the meter is disabled.
  final bool disabled;

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final radii = context.hiveRadii;
    final typography = context.hiveTypography;
    final tone = this.tone;
    final trailing = this.trailing;

    final fraction = value.isNaN ? 0.0 : value.clamp(0.0, 1.0);
    final fillColor = disabled
        ? colors.borderStrong
        : (tone?.color(colors) ?? colors.accentMuted);

    final Widget content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: spacing.spaceHalf,
      children: <Widget>[
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: spacing.space1,
            runSpacing: spacing.spaceHalf,
            children: <Widget>[
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: spacing.spaceHalf,
                children: <Widget>[
                  if (tone != null)
                    HiveIcon(
                      tone.icon,
                      size: spacing.space2,
                      color: disabled
                          ? colors.onSurfaceMuted
                          : tone.color(colors),
                    ),
                  Flexible(
                    child: Text(
                      label,
                      softWrap: true,
                      style: typography.label.copyWith(color: colors.onSurface),
                    ),
                  ),
                ],
              ),
              if (trailing != null)
                Text(
                  trailing,
                  softWrap: true,
                  style: typography.label.copyWith(
                    color: colors.onSurfaceMuted,
                  ),
                ),
            ],
          ),
        ),
        SizedBox(
          height: spacing.space1,
          child: ClipRRect(
            borderRadius: radii.pill,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.surface3,
                borderRadius: radii.pill,
              ),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: FractionallySizedBox(
                  alignment: AlignmentDirectional.centerStart,
                  widthFactor: fraction,
                  heightFactor: 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: fillColor,
                      borderRadius: radii.pill,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );

    return Semantics(
      container: true,
      label: disabled ? '$semanticLabel, disabled' : semanticLabel,
      child: ExcludeSemantics(
        child: disabled
            ? Opacity(opacity: colors.disabledOpacity, child: content)
            : content,
      ),
    );
  }
}
