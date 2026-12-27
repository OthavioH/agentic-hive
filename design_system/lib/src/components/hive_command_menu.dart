import 'package:design_system/src/foundation/hive_interaction.dart';
import 'package:design_system/src/foundation/hive_spinner.dart';
import 'package:design_system/src/icons/hive_icons.dart';
import 'package:design_system/src/tokens/hive_tokens_context.dart';
import 'package:material_ui/material_ui.dart';

/// One selectable entry inside a [HiveCommandMenu].
@immutable
final class HiveCommandItem {
  /// Creates a command menu item.
  const new({
    required this.id,
    required this.label,
    this.description,
    this.inputHint,
    this.icon,
  });

  /// Stable identifier for this item.
  final String id;

  /// Primary command label (for example `'/model'` or `'/compact'`).
  final String label;

  /// Optional muted description shown beside [label].
  final String? description;

  /// Optional argument hint shown inline after [label].
  final String? inputHint;

  /// Optional leading icon.
  final HiveIconData? icon;
}

/// A titled group of [HiveCommandItem]s inside a [HiveCommandMenu].
@immutable
final class HiveCommandGroup {
  /// Creates a command group.
  const new({required this.label, required this.items});

  /// Uppercase header displayed above [items].
  final String label;

  /// Items belonging to this group.
  final List<HiveCommandItem> items;
}

/// Floating grouped command picker designed to sit above a chat composer for
/// slash commands (and reusable for `@` mentions).
///
/// The caller keeps keyboard focus on its text input and drives
/// [selectedIndex] (a flat index across every item in [groups]).
class HiveCommandMenu extends StatefulWidget {
  /// Creates a [HiveCommandMenu].
  const new({
    required this.groups,
    required this.selectedIndex,
    required this.onSelected,
    this.onHighlightChanged,
    this.loading = false,
    this.loadingLabel,
    this.emptyLabel,
    this.semanticLabel,
    this.maxHeight,
    super.key,
  });

  /// Ordered groups to display; empty groups are skipped.
  final List<HiveCommandGroup> groups;

  /// Flat index of the highlighted item across all non-empty [groups].
  final int selectedIndex;

  /// Called when the user clicks an item.
  final ValueChanged<HiveCommandItem> onSelected;

  /// Called when the pointer hovers an item, so keyboard and mouse share the
  /// highlight.
  final ValueChanged<int>? onHighlightChanged;

  /// Shows a loading row with [loadingLabel] when additional commands are
  /// still arriving.
  final bool loading;

  /// Muted text shown beside the spinner while [loading] is true.
  final String? loadingLabel;

  /// Muted text shown when there are no items and [loading] is false.
  final String? emptyLabel;

  /// Accessibility label for the menu panel.
  final String? semanticLabel;

  /// Optional height cap; defaults to `space8 * 6`.
  final double? maxHeight;

  @override
  State<HiveCommandMenu> createState() => _HiveCommandMenuState();
}

class _HiveCommandMenuState extends State<HiveCommandMenu> {
  final Map<String, GlobalKey> _itemKeys = <String, GlobalKey>{};

  GlobalKey _keyFor(String id) => _itemKeys.putIfAbsent(id, GlobalKey.new);

  @override
  void didUpdateWidget(HiveCommandMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    final activeIds = <String>{
      for (final group in widget.groups)
        for (final item in group.items) item.id,
    };
    _itemKeys.removeWhere((id, _) => !activeIds.contains(id));

    if (oldWidget.selectedIndex != widget.selectedIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _ensureSelectedVisible();
      });
    }
  }

  void _ensureSelectedVisible() {
    var flatIndex = 0;
    for (final group in widget.groups) {
      for (final item in group.items) {
        if (flatIndex == widget.selectedIndex) {
          final ctx = _itemKeys[item.id]?.currentContext;
          if (ctx != null) {
            Scrollable.ensureVisible(
              ctx,
              alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
            );
          }
          return;
        }
        flatIndex++;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final radii = context.hiveRadii;
    final elevation = context.hiveElevation;
    final typography = context.hiveTypography;

    final nonEmptyGroups = <HiveCommandGroup>[
      for (final group in widget.groups)
        if (group.items.isNotEmpty) group,
    ];
    final hasItems = nonEmptyGroups.isNotEmpty;

    final rows = <Widget>[];
    var flatIndex = 0;
    for (final (groupPos, group) in nonEmptyGroups.indexed) {
      if (groupPos > 0) {
        rows.add(
          ExcludeSemantics(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: spacing.spaceHalf),
              child: SizedBox(
                height: elevation.hairline,
                child: ColoredBox(color: colors.borderSubtle),
              ),
            ),
          ),
        );
      }
      rows.add(
        Semantics(
          header: true,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: spacing.space2,
              vertical: spacing.space1,
            ),
            child: Text(
              group.label,
              style: typography.label.copyWith(color: colors.onSurfaceMuted),
            ),
          ),
        ),
      );
      for (final item in group.items) {
        final index = flatIndex++;
        rows.add(
          _CommandRow(
            key: _keyFor(item.id),
            item: item,
            selected: index == widget.selectedIndex,
            onTap: () => widget.onSelected(item),
            onHover: widget.onHighlightChanged == null
                ? null
                : () => widget.onHighlightChanged!(index),
          ),
        );
      }
    }

    if (!hasItems && !widget.loading && widget.emptyLabel != null) {
      rows.add(
        Semantics(
          liveRegion: true,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: spacing.space2,
              vertical: spacing.space1,
            ),
            child: Text(
              widget.emptyLabel!,
              style: typography.bodySmall.copyWith(
                color: colors.onSurfaceMuted,
              ),
            ),
          ),
        ),
      );
    }

    if (widget.loading) {
      rows.add(
        Semantics(
          liveRegion: true,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: spacing.space2,
              vertical: spacing.space1,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                HiveSpinner(size: spacing.space2, color: colors.onSurfaceMuted),
                if (widget.loadingLabel case final label?) ...<Widget>[
                  SizedBox(width: spacing.space1),
                  Flexible(
                    child: Text(
                      label,
                      style: typography.bodySmall.copyWith(
                        color: colors.onSurfaceMuted,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    return Semantics(
      container: true,
      label: widget.semanticLabel,
      child: Material(
        type: MaterialType.transparency,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: widget.maxHeight ?? spacing.space8 * 6,
          ),
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: colors.surface2,
              shape: RoundedRectangleBorder(
                borderRadius: radii.card,
                side: BorderSide(
                  color: colors.borderSubtle,
                  width: elevation.hairline,
                ),
              ),
              shadows: elevation.shadowMedium,
            ),
            child: Padding(
              padding: EdgeInsets.all(spacing.spaceHalf),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: rows,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CommandRow extends StatefulWidget {
  const new({
    required this.item,
    required this.selected,
    required this.onTap,
    this.onHover,
    super.key,
  });

  final HiveCommandItem item;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onHover;

  @override
  State<_CommandRow> createState() => _CommandRowState();
}

class _CommandRowState extends State<_CommandRow> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final radii = context.hiveRadii;
    final typography = context.hiveTypography;

    final states = <WidgetState>{
      if (widget.selected || _hovered) WidgetState.hovered,
      if (_pressed) WidgetState.pressed,
    };
    final bg = hiveStateLayer(
      base: colors.surface2,
      foreground: colors.onSurface,
      states: states,
      colors: colors,
    );

    final item = widget.item;
    final semanticParts = <String>[
      item.label,
      if (item.inputHint != null && item.inputHint!.isNotEmpty) item.inputHint!,
      if (item.description != null && item.description!.isNotEmpty)
        item.description!,
    ];

    return Semantics(
      button: true,
      selected: widget.selected,
      label: semanticParts.join(', '),
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) {
          setState(() => _hovered = true);
          widget.onHover?.call();
        },
        onExit: (_) => setState(() {
          _hovered = false;
          _pressed = false;
        }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.onTap,
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: bg,
              shape: RoundedRectangleBorder(borderRadius: radii.control),
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: spacing.space2,
                vertical: spacing.space1,
              ),
              child: Row(
                children: <Widget>[
                  if (item.icon case final icon?) ...<Widget>[
                    HiveIcon(
                      icon,
                      size: spacing.space2,
                      color: colors.onSurfaceMuted,
                    ),
                    SizedBox(width: spacing.space1),
                  ],
                  Flexible(
                    flex: 0,
                    child: Text(
                      item.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: typography.mono.copyWith(color: colors.onSurface),
                    ),
                  ),
                  if (item.inputHint case final hint?
                      when hint.isNotEmpty) ...<Widget>[
                    SizedBox(width: spacing.space1),
                    Flexible(
                      flex: 0,
                      child: Text(
                        hint,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: typography.bodySmall.copyWith(
                          color: colors.onSurfaceMuted,
                        ),
                      ),
                    ),
                  ],
                  if (item.description case final description?
                      when description.isNotEmpty) ...<Widget>[
                    SizedBox(width: spacing.space2),
                    Expanded(
                      child: Text(
                        description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        style: typography.bodySmall.copyWith(
                          color: colors.onSurfaceMuted,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
