import 'dart:math' as math;

import 'package:design_system/src/components/hive_attachment_card.dart';
import 'package:design_system/src/components/hive_button.dart';
import 'package:design_system/src/components/hive_icon_button.dart';
import 'package:design_system/src/components/hive_tool_chip.dart';
import 'package:design_system/src/foundation/hive_interaction.dart';
import 'package:design_system/src/foundation/hive_tooltip.dart';
import 'package:design_system/src/icons/hive_icons.dart';
import 'package:design_system/src/tokens/hive_tokens_context.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

/// Trailing round action of a [HiveChatComposer].
///
/// Subclasses ([HiveChatComposerSend] and [HiveChatComposerStop]) supply the
/// icon while the caller supplies localized labels, tooltips, and callbacks.
abstract class HiveChatComposerAction {
  /// Creates an action configuration.
  const new({
    required this.semanticLabel,
    required this.tooltip,
    this.onPressed,
    this.busy = false,
    this.disabledReason,
  });

  /// Icon displayed inside the trailing round button.
  HiveIconData get icon;

  /// Localized accessibility label, e.g. `'Send'` or `'Stop'`.
  final String semanticLabel;

  /// Localized tooltip shown on hover while enabled and not [busy].
  final String tooltip;

  /// Called on activation; null disables the action button.
  final VoidCallback? onPressed;

  /// Shows a spinner in place of [icon] and ignores activation.
  final bool busy;

  /// Tooltip and semantics hint shown while [onPressed] is null.
  final String? disabledReason;
}

/// Primary Send action for [HiveChatComposer].
class HiveChatComposerSend extends HiveChatComposerAction {
  /// Creates a Send action.
  const new({
    required super.semanticLabel,
    required super.tooltip,
    super.onPressed,
    super.busy,
    super.disabledReason,
  });

  @override
  HiveIconData get icon => HiveIcons.send;
}

/// Primary Stop action for [HiveChatComposer] during an active turn.
class HiveChatComposerStop extends HiveChatComposerAction {
  /// Creates a Stop action.
  const new({
    required super.semanticLabel,
    required super.tooltip,
    super.onPressed,
    super.busy,
    super.disabledReason,
  });

  @override
  HiveIconData get icon => HiveIcons.stop;
}

/// Centered `surface1` chat composer card with a growing borderless text area,
/// optional attachment cards, a single-row toolbar, and a trailing action
/// button.
///
/// State mapping:
/// - **Send disabled (empty)**:
///   `HiveChatComposerSend(onPressed: null, disabledReason: ...)`
/// - **Ready**: `HiveChatComposerSend(onPressed: send)`
/// - **Sending**: `HiveChatComposerSend(onPressed: send, busy: true)`,
///   optionally `enabled: false`
/// - **Stop (active turn)**: `HiveChatComposerStop(onPressed: stop)`
/// - **Stopping**: `HiveChatComposerStop(onPressed: stop, busy: true)`
/// - **Offline**: `HiveChatComposerSend` with `onPressed: null` and
///   `disabledReason: 'Backend offline…'`
class HiveChatComposer extends StatefulWidget {
  /// Creates a chat composer.
  const new({
    required this.controller,
    required this.semanticLabel,
    required this.action,
    this.hintText,
    this.focusNode,
    this.enabled = true,
    this.attachments = const <HiveAttachmentCard>[],
    this.mentions = const <Widget>[],
    this.toolbar = const <Widget>[],
    this.footer,
    this.overlay,
    this.onOverlayDismissed,
    super.key,
  });

  /// Controller for the message text area (owned by the caller).
  final TextEditingController controller;

  /// Accessibility label for the text area.
  final String semanticLabel;

  /// Trailing Send or Stop action configuration.
  final HiveChatComposerAction action;

  /// Placeholder text shown when the text area is empty.
  final String? hintText;

  /// Optional focus node for the text area; one is created internally if null.
  final FocusNode? focusNode;

  /// Whether the text area accepts input.
  final bool enabled;

  /// Attached files, shown above the text area.
  final List<HiveAttachmentCard> attachments;

  /// Removable mention chips, shown above the text area.
  final List<Widget> mentions;

  /// Leading toolbar controls (typically [HiveToolChip]), laid out in one row.
  ///
  /// When space is short, the controls wrapped in [HiveToolbarCollapsible]
  /// shrink before any other control truncates its label.
  final List<Widget> toolbar;

  /// Optional borderless row rendered below the card, aligned horizontally
  /// with the text field.
  final Widget? footer;

  /// Optional floating picker (such as `HiveCommandMenu`) anchored above the
  /// composer card without shifting the conversation layout.
  final Widget? overlay;

  /// Called when the user taps outside both the composer card and [overlay].
  final VoidCallback? onOverlayDismissed;

  @override
  State<HiveChatComposer> createState() => _HiveChatComposerState();
}

class _HiveChatComposerState extends State<HiveChatComposer> {
  final LayerLink _overlayLink = LayerLink();
  final OverlayPortalController _overlayController = OverlayPortalController();
  final Object _overlayTapGroup = Object();
  final GlobalKey _cardKey = GlobalKey();
  FocusNode? _ownFocusNode;
  double _cardWidth = 0;
  double _availableAbove = 0;

  FocusNode get _focusNode =>
      widget.focusNode ?? (_ownFocusNode ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChanged);
    _syncOverlay();
  }

  @override
  void didUpdateWidget(HiveChatComposer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      (oldWidget.focusNode ?? _ownFocusNode)?.removeListener(_onFocusChanged);
      _focusNode.addListener(_onFocusChanged);
    }
    if ((oldWidget.overlay == null) != (widget.overlay == null)) {
      _syncOverlay();
    } else if (widget.overlay != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _measureCard();
      });
    }
  }

  void _syncOverlay() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.overlay != null) {
        _measureCard();
        if (!_overlayController.isShowing) {
          _overlayController.show();
        }
      } else if (_overlayController.isShowing) {
        _overlayController.hide();
      }
    });
  }

  void _measureCard() {
    final renderObject = _cardKey.currentContext?.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return;
    final top = renderObject.localToGlobal(Offset.zero).dy;
    final width = renderObject.size.width;
    if (width != _cardWidth || top != _availableAbove) {
      setState(() {
        _cardWidth = width;
        _availableAbove = top;
      });
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    _ownFocusNode?.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final radii = context.hiveRadii;
    final elevation = context.hiveElevation;
    final typography = context.hiveTypography;

    final maxCardWidth = spacing.space8 * 12 + spacing.space4;
    final cardShape = RoundedRectangleBorder(
      borderRadius: radii.card,
      side: BorderSide(color: colors.borderSubtle, width: elevation.hairline),
    );

    final card = TapRegion(
      groupId: _overlayTapGroup,
      onTapOutside: widget.overlay == null
          ? null
          : (_) => widget.onOverlayDismissed?.call(),
      child: CompositedTransformTarget(
        link: _overlayLink,
        child: OverlayPortal(
          controller: _overlayController,
          overlayChildBuilder: (overlayContext) {
            final overlay = widget.overlay;
            if (overlay == null) return const SizedBox.shrink();
            final topInset = MediaQuery.paddingOf(context).top;
            final maxHeight = math.max<double>(
              spacing.space8,
              (_availableAbove > 0 ? _availableAbove : spacing.space8 * 5) -
                  topInset -
                  spacing.space2,
            );
            final width = _cardWidth > 0 ? _cardWidth : maxCardWidth;
            return Align(
              alignment: Alignment.topLeft,
              child: CompositedTransformFollower(
                link: _overlayLink,
                followerAnchor: Alignment.bottomLeft,
                offset: Offset(
                  0,
                  -(spacing.space1 + elevation.focusRingWidth * 2),
                ),
                child: TapRegion(
                  groupId: _overlayTapGroup,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minWidth: width,
                      maxWidth: width,
                      maxHeight: maxHeight,
                    ),
                    child: overlay,
                  ),
                ),
              ),
            );
          },
          child: KeyedSubtree(
            key: _cardKey,
            child: HiveFocusRing(
              focused: _focusNode.hasFocus,
              shape: RoundedRectangleBorder(borderRadius: radii.card),
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: colors.surface1,
                  shape: cardShape,
                ),
                child: Padding(
                  padding: EdgeInsets.all(spacing.space2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (widget.attachments.isNotEmpty) ...<Widget>[
                        Wrap(
                          spacing: spacing.space1,
                          runSpacing: spacing.space1,
                          children: widget.attachments,
                        ),
                        SizedBox(height: spacing.space2),
                      ],
                      if (widget.mentions.isNotEmpty) ...<Widget>[
                        Wrap(
                          spacing: spacing.space1,
                          runSpacing: spacing.space1,
                          children: widget.mentions,
                        ),
                        SizedBox(height: spacing.space1),
                      ],
                      MergeSemantics(
                        child: Semantics(
                          label: widget.semanticLabel,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: spacing.space8,
                            ),
                            child: Align(
                              alignment: Alignment.topLeft,
                              child: TextField(
                                controller: widget.controller,
                                focusNode: _focusNode,
                                enabled: widget.enabled,
                                minLines: 1,
                                // Keeps max 8 lines so the bottom-pinned
                                // composer never pushes the transcript away.
                                maxLines: 8,
                                keyboardType: TextInputType.multiline,
                                textInputAction: TextInputAction.newline,
                                cursorColor: colors.onSurface,
                                style: typography.body.copyWith(
                                  color: colors.onSurface,
                                ),
                                decoration: InputDecoration.collapsed(
                                  hintText: widget.hintText,
                                  hintStyle: typography.body.copyWith(
                                    color: colors.onSurfaceMuted,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(height: spacing.space1),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: SizedBox(
                              height: spacing.space5,
                              child: CustomMultiChildLayout(
                                delegate: _ToolbarLayout(
                                  collapsible: <bool>[
                                    for (final tool in widget.toolbar)
                                      tool is HiveToolbarCollapsible,
                                  ],
                                  gap: spacing.space1,
                                  iconWidth: spacing.space4,
                                ),
                                children: <Widget>[
                                  for (final (i, tool)
                                      in widget.toolbar.indexed)
                                    LayoutId(id: i, child: tool),
                                ],
                              ),
                            ),
                          ),
                          SizedBox(width: spacing.space2),
                          _ActionButton(action: widget.action),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final footer = widget.footer;
    return Material(
      type: MaterialType.transparency,
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxCardWidth),
          child: FocusTraversalGroup(
            child: footer == null
                ? card
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      card,
                      SizedBox(height: spacing.space1),
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: spacing.space2,
                        ),
                        child: footer,
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// Lays the toolbar out in one row, giving the collapsible controls only the
/// width the others leave.
class _ToolbarLayout extends MultiChildLayoutDelegate {
  new({required this.collapsible, required this.gap, required this.iconWidth});

  final List<bool> collapsible;
  final double gap;

  /// Width of a control reduced to its icon, kept for every control.
  final double iconWidth;

  @override
  void performLayout(Size size) {
    final count = collapsible.length;
    final sizes = List<Size>.filled(count, Size.zero);
    var free = math.max<double>(0, size.width - iconWidth * count);
    final fittedGap = math.min(gap, free / math.max(1, count - 1));
    free -= fittedGap * (count - 1);
    for (final collapses in const <bool>[false, true]) {
      for (var i = 0; i < count; i++) {
        if (collapsible[i] != collapses) continue;
        sizes[i] = layoutChild(
          i,
          BoxConstraints.loose(Size(iconWidth + free, size.height)),
        );
        free -= sizes[i].width - iconWidth;
      }
    }
    var x = 0.0;
    for (final (i, child) in sizes.indexed) {
      positionChild(i, Offset(x, (size.height - child.height) / 2));
      x += child.width + fittedGap;
    }
  }

  @override
  bool shouldRelayout(_ToolbarLayout oldDelegate) =>
      !listEquals(collapsible, oldDelegate.collapsible) ||
      gap != oldDelegate.gap ||
      iconWidth != oldDelegate.iconWidth;
}

class _ActionButton extends StatelessWidget {
  const new({required this.action});

  final HiveChatComposerAction action;

  @override
  Widget build(BuildContext context) {
    final button = HiveIconButton(
      variant: HiveButtonVariant.primary,
      icon: action.icon,
      semanticLabel: action.semanticLabel,
      onPressed: action.onPressed,
      loading: action.busy,
      disabledReason: action.disabledReason,
    );
    if (action.onPressed != null && !action.busy) {
      return HiveTooltip(message: action.tooltip, child: button);
    }
    return button;
  }
}
