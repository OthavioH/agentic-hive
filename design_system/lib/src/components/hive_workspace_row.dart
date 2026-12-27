import 'dart:math' as math;

import 'package:design_system/src/foundation/hive_interaction.dart';
import 'package:design_system/src/foundation/hive_tooltip.dart';
import 'package:design_system/src/icons/hive_icons.dart';
import 'package:design_system/src/tokens/hive_tokens_context.dart';
import 'package:material_ui/material_ui.dart';

/// Borderless, background-less button for the workspace row below a
/// `HiveChatComposer`.
///
/// Displays a leading [workspaceIcon] and [workspaceName], optionally followed
/// by a git branch icon, [branch], and muted [branchDetail] (for example
/// `from main`). Keeps no border and no background at rest; its attached
/// `HiveMenuPanel` keeps both. When [onPressed] is null the button renders
/// read-only without a chevron or hover highlight.
class HiveWorkspaceButton extends StatelessWidget {
  /// Creates a workspace row button.
  const new({
    required this.workspaceIcon,
    required this.workspaceName,
    required this.semanticLabel,
    this.branch,
    this.branchDetail,
    this.tooltip,
    this.onPressed,
    this.showChevron = true,
    this.open = false,
    this.focusNode,
    this.statesController,
    this.autofocus = false,
    super.key,
  });

  /// Leading workspace icon (for example `HiveIcons.folder` or
  /// `HiveIcons.global`).
  final HiveIconData workspaceIcon;

  /// Visible workspace name (or fallback label when no workspace is selected).
  final String workspaceName;

  /// Optional git branch name; omitted with its icon when null or empty.
  final String? branch;

  /// Optional muted text right after [branch] (for example `from main`).
  /// Shown only when [branch] is non-empty.
  final String? branchDetail;

  /// Accessibility label for the button.
  final String semanticLabel;

  /// Optional tooltip shown on hover and used as the semantics hint when
  /// different from [semanticLabel].
  final String? tooltip;

  /// Called on tap, Enter or Space; null makes the button read-only.
  final VoidCallback? onPressed;

  /// Whether to show the trailing chevron when interactive.
  final bool showChevron;

  /// Whether the attached menu is open.
  final bool open;

  /// Optional focus node for the interactive trigger.
  final FocusNode? focusNode;

  /// Optional external states controller for static previews.
  final WidgetStatesController? statesController;

  /// Whether to request focus when first built.
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final motion = context.hiveMotion;
    final interactive = onPressed != null;
    final hasBranch = branch != null && branch!.isNotEmpty;
    final hasDetail =
        hasBranch && branchDetail != null && branchDetail!.isNotEmpty;
    final hasChevron = interactive && showChevron;

    final semanticParts = <String>[
      workspaceName,
      if (hasBranch) branch!,
      if (hasDetail) branchDetail!,
    ];
    final combinedValue = semanticParts.join(', ');
    final semanticValue = combinedValue == semanticLabel ? null : combinedValue;
    final semanticHint = tooltip == semanticLabel ? null : tooltip;

    Widget buildVisual(Set<WidgetState> states) {
      final active =
          interactive &&
          (open ||
              states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.pressed) ||
              states.contains(WidgetState.focused));
      final foreground = active ? colors.onSurface : colors.onSurfaceMuted;
      final transparent = colors.background.withValues(alpha: 0);
      final shape = RoundedRectangleBorder(
        borderRadius: context.hiveRadii.control,
      );
      final background = interactive
          ? hiveStateLayer(
              base: transparent,
              foreground: colors.onSurface,
              states: open
                  ? <WidgetState>{...states, WidgetState.hovered}
                  : states,
              colors: colors,
            )
          : transparent;

      return HiveFocusRing(
        focused: interactive && states.contains(WidgetState.focused),
        shape: shape,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: spacing.space4),
          child: AnimatedContainer(
            duration: motion.resolve(context, motion.short),
            curve: motion.standardCurve,
            padding: EdgeInsets.symmetric(vertical: spacing.spaceHalf),
            decoration: ShapeDecoration(color: background, shape: shape),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                HiveIcon(
                  workspaceIcon,
                  size: spacing.space2,
                  color: foreground,
                ),
                SizedBox(width: spacing.spaceHalf),
                Flexible(
                  child: Text(
                    workspaceName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    softWrap: false,
                    style: typography.label.copyWith(color: foreground),
                  ),
                ),
                if (hasBranch) ...<Widget>[
                  SizedBox(width: spacing.space2),
                  HiveIcon(
                    HiveIcons.branch,
                    size: spacing.space2,
                    color: foreground,
                  ),
                  SizedBox(width: spacing.spaceHalf),
                  Flexible(
                    child: Text(
                      branch!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      softWrap: false,
                      style: typography.label.copyWith(color: foreground),
                    ),
                  ),
                  if (hasDetail) ...<Widget>[
                    SizedBox(width: spacing.spaceHalf),
                    Flexible(
                      child: Text(
                        branchDetail!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        softWrap: false,
                        style: typography.bodySmall.copyWith(
                          color: colors.onSurfaceMuted,
                        ),
                      ),
                    ),
                  ],
                ],
                if (hasChevron) ...<Widget>[
                  SizedBox(width: spacing.spaceHalf),
                  AnimatedRotation(
                    turns: open ? 0.5 : 0,
                    duration: motion.resolve(context, motion.short),
                    curve: motion.standardCurve,
                    child: HiveIcon(
                      HiveIcons.chevronDown,
                      size: spacing.space2,
                      color: foreground,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    Widget wrapTooltip(Widget child) {
      if (tooltip == null || tooltip!.isEmpty) return child;
      return HiveTooltip(message: tooltip!, child: child);
    }

    if (interactive) {
      return wrapTooltip(
        HiveInteraction(
          semanticLabel: semanticLabel,
          semanticValue: semanticValue,
          semanticHint: semanticHint,
          expanded: open,
          onPressed: onPressed,
          focusNode: focusNode,
          statesController: statesController,
          autofocus: autofocus,
          builder: (context, states) => buildVisual(states),
        ),
      );
    }

    return wrapTooltip(
      Semantics(
        container: true,
        label: semanticLabel,
        value: semanticValue,
        hint: semanticHint,
        child: ExcludeSemantics(
          child: MouseRegion(
            cursor: SystemMouseCursors.basic,
            child: buildVisual(const <WidgetState>{}),
          ),
        ),
      ),
    );
  }
}

/// Borderless row placed below a `HiveChatComposer` card, keeping [leading]
/// flush left and an optional start-truncated [path] flush right.
///
/// The full path is always shown in a [HiveTooltip] and exposed to screen
/// readers. When space is short, [path] reserves up to 45% of the row (or its
/// natural width when shorter) and uses any space left over by [leading].
class HiveWorkspaceRow extends StatelessWidget {
  /// Creates a workspace row.
  const new({
    required this.leading,
    this.path,
    this.pathTooltip,
    this.pathSemanticLabel,
    super.key,
  });

  /// Left-aligned workspace and branch control (typically a
  /// [HiveWorkspaceButton] or a `HiveMenuPanel` wrapping one).
  final Widget leading;

  /// Optional folder path or fallback text aligned to the right edge.
  final String? path;

  /// Tooltip shown on hover over [path]; defaults to [path].
  final String? pathTooltip;

  /// Screen-reader label for [path]; defaults to [path].
  final String? pathSemanticLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final text = path;
    final hasPath = text != null && text.isNotEmpty;
    final gap = spacing.space2;

    if (!hasPath) {
      return Align(alignment: AlignmentDirectional.centerStart, child: leading);
    }

    final pathStyle = DefaultTextStyle.of(context).style.merge(
      typography.mono.copyWith(
        fontSize: typography.bodySmall.fontSize,
        height: typography.bodySmall.height,
        color: colors.onSurfaceMuted,
      ),
    );
    final textScaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 0.0;
        final desiredPathWidth = _measureTextWidth(
          text,
          pathStyle,
          textDirection,
          textScaler,
        );
        final available = math.max<double>(0, maxWidth - gap);
        final minPathWidth = math.min<double>(
          desiredPathWidth,
          available * 0.45,
        );
        final rowHeight = spacing.space4;

        return SizedBox(
          height: rowHeight,
          child: CustomMultiChildLayout(
            delegate: _WorkspaceRowLayout(gap: gap, minPathWidth: minPathWidth),
            children: <Widget>[
              LayoutId(id: _Slot.leading, child: leading),
              LayoutId(
                id: _Slot.path,
                child: _StartEllipsisText(
                  text: text,
                  style: pathStyle,
                  tooltip: pathTooltip ?? text,
                  semanticLabel: pathSemanticLabel ?? text,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

enum _Slot { leading, path }

class _WorkspaceRowLayout extends MultiChildLayoutDelegate {
  new({required this.gap, required this.minPathWidth});

  final double gap;
  final double minPathWidth;

  @override
  void performLayout(Size size) {
    final available = math.max<double>(0, size.width - gap);
    final leadingMax = math.max<double>(0, available - minPathWidth);
    final leadingSize = layoutChild(
      _Slot.leading,
      BoxConstraints.loose(Size(leadingMax, size.height)),
    );
    final pathMax = math.max<double>(0, available - leadingSize.width);
    final pathSize = layoutChild(
      _Slot.path,
      BoxConstraints.loose(Size(pathMax, size.height)),
    );
    positionChild(
      _Slot.leading,
      Offset(0, (size.height - leadingSize.height) / 2),
    );
    positionChild(
      _Slot.path,
      Offset(
        math.max<double>(0, size.width - pathSize.width),
        (size.height - pathSize.height) / 2,
      ),
    );
  }

  @override
  bool shouldRelayout(_WorkspaceRowLayout oldDelegate) =>
      gap != oldDelegate.gap || minPathWidth != oldDelegate.minPathWidth;
}

class _StartEllipsisText extends StatelessWidget {
  const new({
    required this.text,
    required this.style,
    required this.tooltip,
    required this.semanticLabel,
  });

  final String text;
  final TextStyle style;
  final String tooltip;
  final String semanticLabel;

  static const String _ellipsis = '…';

  @override
  Widget build(BuildContext context) {
    final textDirection = Directionality.of(context);
    final textScaler = MediaQuery.textScalerOf(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        final displayed = _fitStartEllipsis(
          text,
          style,
          maxWidth,
          textDirection,
          textScaler,
        );
        return HiveTooltip(
          message: tooltip,
          child: Semantics(
            label: semanticLabel,
            child: ExcludeSemantics(
              child: Text(
                displayed,
                maxLines: 1,
                softWrap: false,
                textAlign: TextAlign.end,
                overflow: TextOverflow.clip,
                style: style,
              ),
            ),
          ),
        );
      },
    );
  }

  static String _fitStartEllipsis(
    String text,
    TextStyle style,
    double maxWidth,
    TextDirection textDirection,
    TextScaler textScaler,
  ) {
    if (!maxWidth.isFinite) return text;
    final budget = math.max<double>(0, maxWidth - 1);
    if (budget <= 0) return '';
    if (_measureTextWidth(text, style, textDirection, textScaler) <= budget) {
      return text;
    }
    if (_measureTextWidth(_ellipsis, style, textDirection, textScaler) >
        budget) {
      return _ellipsis;
    }

    var low = 0;
    var high = text.length;
    var best = _ellipsis;
    while (low <= high) {
      final mid = (low + high) ~/ 2;
      final candidate = '$_ellipsis${text.substring(mid)}';
      if (_measureTextWidth(candidate, style, textDirection, textScaler) <=
          budget) {
        best = candidate;
        high = mid - 1;
      } else {
        low = mid + 1;
      }
    }
    return best;
  }
}

double _measureTextWidth(
  String text,
  TextStyle style,
  TextDirection textDirection,
  TextScaler textScaler,
) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    maxLines: 1,
    textDirection: textDirection,
    textScaler: textScaler,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}
