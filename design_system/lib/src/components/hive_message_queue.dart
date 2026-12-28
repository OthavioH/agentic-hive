import 'package:design_system/src/components/hive_button.dart';
import 'package:design_system/src/components/hive_icon_button.dart';
import 'package:design_system/src/foundation/hive_tooltip.dart';
import 'package:design_system/src/icons/hive_icons.dart';
import 'package:design_system/src/tokens/hive_tokens_context.dart';
import 'package:material_ui/material_ui.dart';

/// A `surface1` card above the chat composer listing the messages that wait
/// for the current turn to end.
///
/// Give it a bounded height: the whole card scrolls when it does not fit.
class HiveMessageQueue extends StatelessWidget {
  /// Creates a message queue card.
  const new({
    required this.title,
    required this.children,
    this.notice,
    this.action,
    super.key,
  });

  /// Heading with the number of messages; announced when it changes.
  final String title;

  /// Why the queue is paused, announced when it appears; null while it runs.
  final String? notice;

  /// Trailing header control, typically a small Resume [HiveButton].
  final Widget? action;

  /// The [HiveQueuedMessage] rows, or an editor in place of one. Give each a
  /// key, so a row keeps its focus when it moves.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final notice = this.notice;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface1,
        borderRadius: context.hiveRadii.card,
        border: Border.all(
          color: colors.borderSubtle,
          width: context.hiveElevation.hairline,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: spacing.space2,
            vertical: spacing.space1,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ConstrainedBox(
                constraints: BoxConstraints(minHeight: spacing.space4),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Semantics(
                            container: true,
                            header: true,
                            liveRegion: true,
                            child: Text(
                              title,
                              style: typography.label.copyWith(
                                color: colors.onSurfaceMuted,
                              ),
                            ),
                          ),
                          if (notice != null) ...<Widget>[
                            SizedBox(height: spacing.spaceHalf),
                            Semantics(
                              container: true,
                              liveRegion: true,
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  HiveIcon(
                                    HiveIcons.pause,
                                    size: spacing.space2,
                                    color: colors.warning,
                                  ),
                                  SizedBox(width: spacing.space1),
                                  Expanded(
                                    child: Text(
                                      notice,
                                      style: typography.bodySmall.copyWith(
                                        color: colors.onSurface,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (action case final action?) ...<Widget>[
                      SizedBox(width: spacing.space2),
                      action,
                    ],
                  ],
                ),
              ),
              SizedBox(height: spacing.spaceHalf),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

/// Localized labels of the buttons of a [HiveQueuedMessage]. Name the message
/// in each, for example "Move message 2 up".
class HiveQueuedMessageLabels {
  /// Creates the labels.
  const new({
    required this.edit,
    required this.moveUp,
    required this.moveDown,
    required this.remove,
    this.steer,
  });

  /// Label of the button that turns this queued message into a steer; omitted
  /// when steering is not available.
  final String? steer;

  /// Label of the edit button.
  final String edit;

  /// Label of the button that moves the message one place earlier.
  final String moveUp;

  /// Label of the button that moves the message one place later.
  final String moveDown;

  /// Label of the remove button.
  final String remove;
}

/// One waiting message of a [HiveMessageQueue]: its place, its text cut at two
/// lines, and buttons to edit, move and remove it.
class HiveQueuedMessage extends StatefulWidget {
  /// Creates a queued message row. A null callback disables its button; both
  /// move buttons are left out when neither has one.
  const new({
    required this.position,
    required this.text,
    required this.labels,
    this.attachments,
    this.onSteer,
    this.onEdit,
    this.onMoveUp,
    this.onMoveDown,
    this.onRemove,
    this.editFocusNode,
    super.key,
  });

  /// Place in the queue, starting at 1.
  final int position;

  /// The message.
  final String text;

  /// Names of the attached files, shown on a second line; null for none.
  final String? attachments;

  /// Labels of the buttons.
  final HiveQueuedMessageLabels labels;

  /// Called by the steer button; omitted when null or when
  /// [HiveQueuedMessageLabels.steer] is null.
  final VoidCallback? onSteer;

  /// Called by the edit button.
  final VoidCallback? onEdit;

  /// Called by the move up button; null for the first message.
  final VoidCallback? onMoveUp;

  /// Called by the move down button; null for the last message.
  final VoidCallback? onMoveDown;

  /// Called by the remove button.
  final VoidCallback? onRemove;

  /// Focus node of the edit button, to return to it after editing.
  final FocusNode? editFocusNode;

  @override
  State<HiveQueuedMessage> createState() => _HiveQueuedMessageState();
}

class _HiveQueuedMessageState extends State<HiveQueuedMessage> {
  final FocusNode _moveUpFocus = FocusNode();
  final FocusNode _moveDownFocus = FocusNode();

  @override
  void didUpdateWidget(HiveQueuedMessage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final up = _moveUpFocus.hasFocus;
    if (widget.position == oldWidget.position ||
        !(up || _moveDownFocus.hasFocus)) {
      return;
    }
    // At either end the pressed button turns off, so the other takes the focus.
    final end = up ? widget.onMoveUp == null : widget.onMoveDown == null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (end) (up ? _moveDownFocus : _moveUpFocus).requestFocus();
      context.findRenderObject()?.showOnScreen();
    });
  }

  @override
  void dispose() {
    _moveUpFocus.dispose();
    _moveDownFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final labels = widget.labels;
    final muted = typography.bodySmall.copyWith(color: colors.onSurfaceMuted);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: spacing.spaceHalf),
      child: Row(
        children: <Widget>[
          Expanded(
            child: MergeSemantics(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: <Widget>[
                  Text(
                    '${widget.position}',
                    style: muted.copyWith(
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                  SizedBox(width: spacing.space1),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          widget.text,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: typography.body.copyWith(
                            color: colors.onSurface,
                          ),
                        ),
                        if (widget.attachments case final attachments?)
                          Text(
                            attachments,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: muted,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(width: spacing.space1),
          if (widget.onSteer != null && labels.steer != null)
            _RowButton(
              icon: HiveIcons.send,
              label: labels.steer!,
              onPressed: widget.onSteer,
            ),
          _RowButton(
            icon: HiveIcons.edit,
            label: labels.edit,
            onPressed: widget.onEdit,
            focusNode: widget.editFocusNode,
          ),
          if (widget.onMoveUp != null || widget.onMoveDown != null) ...<Widget>[
            _RowButton(
              icon: HiveIcons.moveUp,
              label: labels.moveUp,
              onPressed: widget.onMoveUp,
              focusNode: _moveUpFocus,
            ),
            _RowButton(
              icon: HiveIcons.moveDown,
              label: labels.moveDown,
              onPressed: widget.onMoveDown,
              focusNode: _moveDownFocus,
            ),
          ],
          _RowButton(
            icon: HiveIcons.close,
            label: labels.remove,
            onPressed: widget.onRemove,
          ),
        ],
      ),
    );
  }
}

class _RowButton extends StatelessWidget {
  const new({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.focusNode,
  });

  final HiveIconData icon;
  final String label;
  final VoidCallback? onPressed;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => HiveTooltip(
    message: label,
    child: HiveIconButton(
      icon: icon,
      semanticLabel: label,
      size: HiveButtonSize.small,
      onPressed: onPressed,
      focusNode: focusNode,
    ),
  );
}
