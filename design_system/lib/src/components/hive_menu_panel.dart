import 'package:design_system/src/components/hive_segmented_control.dart';
import 'package:design_system/src/components/hive_select.dart';
import 'package:design_system/src/components/hive_switch.dart';
import 'package:design_system/src/components/hive_text_field.dart';
import 'package:design_system/src/foundation/hive_interaction.dart';
import 'package:design_system/src/foundation/hive_spinner.dart';
import 'package:design_system/src/foundation/hive_tooltip.dart';
import 'package:design_system/src/icons/hive_icons.dart';
import 'package:design_system/src/tokens/hive_tokens_context.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Signature for building the trigger widget of a [HiveMenuPanel].
typedef HiveMenuTriggerBuilder = Widget Function(
  BuildContext context,
  bool open,
  VoidCallback toggle,
  FocusNode focusNode,
);

MenuStyle _transparentMenuStyle(BuildContext context) {
  final transparent = context.hiveColors.background.withValues(alpha: 0);
  return MenuStyle(
    backgroundColor: WidgetStatePropertyAll<Color>(transparent),
    surfaceTintColor: WidgetStatePropertyAll<Color>(transparent),
    shadowColor: WidgetStatePropertyAll<Color>(transparent),
    elevation: const WidgetStatePropertyAll<double>(0),
    padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(EdgeInsets.zero),
    shape: const WidgetStatePropertyAll<OutlinedBorder>(
      RoundedRectangleBorder(),
    ),
  );
}

ButtonStyle _menuItemStyle(BuildContext context) {
  final colors = context.hiveColors;
  final spacing = context.hiveSpacing;
  final typography = context.hiveTypography;
  final elevation = context.hiveElevation;
  final transparent = colors.background.withValues(alpha: 0);
  return ButtonStyle(
    backgroundColor: WidgetStateProperty.resolveWith<Color>((states) {
      return hiveStateLayer(
        base: colors.surface2,
        foreground: colors.onSurface,
        states: states.contains(WidgetState.focused)
            ? <WidgetState>{...states, WidgetState.hovered}
            : states,
        colors: colors,
      );
    }),
    foregroundColor: WidgetStatePropertyAll<Color>(colors.onSurface),
    iconColor: WidgetStatePropertyAll<Color>(colors.onSurface),
    overlayColor: WidgetStatePropertyAll<Color>(transparent),
    textStyle: WidgetStatePropertyAll<TextStyle>(typography.body),
    minimumSize: WidgetStatePropertyAll<Size>(Size(0, spacing.space5)),
    padding: WidgetStatePropertyAll<EdgeInsetsGeometry>(
      EdgeInsets.symmetric(
        horizontal: spacing.space2,
        vertical: spacing.space1,
      ),
    ),
    shape: WidgetStatePropertyAll<OutlinedBorder>(
      RoundedRectangleBorder(borderRadius: context.hiveRadii.control),
    ),
    side: WidgetStateProperty.resolveWith<BorderSide?>((states) {
      if (!states.contains(WidgetState.focused)) return null;
      return BorderSide(
        color: colors.focusRing,
        width: elevation.focusRingWidth,
      );
    }),
    mouseCursor: WidgetStateProperty.resolveWith<MouseCursor>((states) {
      return states.contains(WidgetState.disabled)
          ? SystemMouseCursors.basic
          : SystemMouseCursors.click;
    }),
  );
}

Widget _wrapDisabledReason({
  required Widget child,
  required bool disabled,
  required String? disabledReason,
}) {
  if (!disabled || disabledReason == null) return child;
  return HiveTooltip(
    message: disabledReason,
    child: Semantics(hint: disabledReason, child: child),
  );
}

class _HivePanelSurface extends StatelessWidget {
  const new({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final radii = context.hiveRadii;
    final elevation = context.hiveElevation;
    return ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: spacing.space8 * 4,
        maxWidth: spacing.space8 * 5,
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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: children,
          ),
        ),
      ),
    );
  }
}

/// A token-styled popover menu panel anchored to a trigger widget.
///
/// Opens only on click, Enter, or Space (never on hover), flips upward when
/// near the viewport bottom, focuses the first focusable row on open, and
/// returns focus to the trigger on close.
class HiveMenuPanel extends StatefulWidget {
  /// Creates a menu panel around [builder].
  const new({
    required this.children,
    required this.builder,
    this.controller,
    this.onOpen,
    this.onClose,
    super.key,
  });

  /// Rows inside the panel.
  final List<Widget> children;

  /// Builds the trigger (for example a `HiveToolChip`).
  final HiveMenuTriggerBuilder builder;

  /// Optional external menu controller.
  final MenuController? controller;

  /// Called when the panel opens.
  final VoidCallback? onOpen;

  /// Called when the panel closes.
  final VoidCallback? onClose;

  @override
  State<HiveMenuPanel> createState() => _HiveMenuPanelState();
}

class _HiveMenuPanelState extends State<HiveMenuPanel> {
  final FocusNode _triggerFocus = FocusNode();
  final GlobalKey _contentKey = GlobalKey();
  MenuController? _ownController;

  MenuController get _controller =>
      widget.controller ?? (_ownController ??= MenuController());

  @override
  void dispose() {
    _triggerFocus.dispose();
    super.dispose();
  }

  void _toggle() {
    if (_controller.isOpen) {
      _controller.close();
      return;
    }
    _controller.open();
  }

  void _handleOpen() {
    widget.onOpen?.call();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.isOpen) return;
      final ctx = _contentKey.currentContext;
      if (ctx == null) return;
      FocusTraversalGroup.of(ctx)
          .findFirstFocus(FocusScope.of(ctx))
          ?.requestFocus();
    });
  }

  void _handleClose() {
    _triggerFocus.requestFocus();
    widget.onClose?.call();
  }

  @override
  Widget build(BuildContext context) {
    final spacing = context.hiveSpacing;
    return MenuAnchor(
      controller: _controller,
      childFocusNode: _triggerFocus,
      style: _transparentMenuStyle(context),
      alignmentOffset: Offset(0, spacing.spaceHalf),
      crossAxisUnconstrained: false,
      onOpen: _handleOpen,
      onClose: _handleClose,
      menuChildren: <Widget>[
        _HivePanelSurface(key: _contentKey, children: widget.children),
      ],
      builder: (context, controller, _) =>
          widget.builder(context, controller.isOpen, _toggle, _triggerFocus),
    );
  }
}

/// Non-focusable section header inside a [HiveMenuPanel].
class HiveMenuSectionHeader extends StatelessWidget {
  /// Creates a section header.
  const new(this.label, {super.key});

  /// Header text (consumers pass uppercase copy such as `MODEL`).
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    return Semantics(
      header: true,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: spacing.space2,
          vertical: spacing.space1,
        ),
        child: Text(
          label,
          style: typography.label.copyWith(color: colors.onSurfaceMuted),
        ),
      ),
    );
  }
}

/// Hairline divider between sections of a [HiveMenuPanel].
class HiveMenuDivider extends StatelessWidget {
  /// Creates a menu divider.
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final elevation = context.hiveElevation;
    return ExcludeSemantics(
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: spacing.spaceHalf),
        child: SizedBox(
          height: elevation.hairline,
          child: ColoredBox(color: colors.borderSubtle),
        ),
      ),
    );
  }
}

/// Action or option row inside a [HiveMenuPanel] or [HiveMenuSubmenu].
class HiveMenuItem extends StatelessWidget {
  /// Creates a menu item.
  const new({
    required this.label,
    this.icon,
    this.value,
    this.selected = false,
    this.onPressed,
    this.disabledReason,
    this.closeOnActivate = true,
    super.key,
  });

  /// Primary row label.
  final String label;

  /// Optional leading icon.
  final HiveIconData? icon;

  /// Optional trailing muted value.
  final String? value;

  /// Whether this row is currently selected (shows a check icon).
  final bool selected;

  /// Called when activated; null disables the row.
  final VoidCallback? onPressed;

  /// Tooltip and semantics hint shown while disabled.
  final String? disabledReason;

  /// Whether activating this row closes the menu.
  final bool closeOnActivate;

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final disabled = onPressed == null;

    Widget? trailing;
    if (value != null || selected) {
      trailing = Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (value case final text?)
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: spacing.space8 * 2),
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: typography.bodySmall.copyWith(
                  color: colors.onSurfaceMuted,
                ),
              ),
            ),
          if (value != null && selected) SizedBox(width: spacing.space1),
          if (selected)
            HiveIcon(
              HiveIcons.check,
              size: spacing.space2,
              color: colors.onSurface,
            ),
        ],
      );
    }

    final item = Opacity(
      opacity: disabled ? colors.disabledOpacity : 1,
      child: MenuItemButton(
        style: _menuItemStyle(context),
        closeOnActivate: closeOnActivate,
        onPressed: onPressed,
        leadingIcon: icon == null
            ? null
            : HiveIcon(icon!, size: spacing.space2),
        trailingIcon: trailing,
        child: Semantics(
          selected: selected,
          hint: disabled ? disabledReason : null,
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ),
    );

    return _wrapDisabledReason(
      child: item,
      disabled: disabled,
      disabledReason: disabledReason,
    );
  }
}

/// Switch row inside a [HiveMenuPanel].
class HiveMenuSwitchRow extends StatelessWidget {
  /// Creates a switch row.
  const new({
    required this.label,
    required this.value,
    required this.onChanged,
    this.disabledReason,
    super.key,
  });

  /// Visible switch label.
  final String label;

  /// Current toggle state.
  final bool value;

  /// Called with the new value; null disables the switch.
  final ValueChanged<bool>? onChanged;

  /// Tooltip and semantics hint shown while disabled.
  final String? disabledReason;

  @override
  Widget build(BuildContext context) {
    final spacing = context.hiveSpacing;
    final row = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: spacing.space2,
        vertical: spacing.space1,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: spacing.space5 - spacing.space1),
        child: HiveSwitch(label: label, value: value, onChanged: onChanged),
      ),
    );
    return _wrapDisabledReason(
      child: row,
      disabled: onChanged == null,
      disabledReason: disabledReason,
    );
  }
}

/// Labelled segmented control row inside a [HiveMenuPanel].
class HiveMenuSegmentedRow<T> extends StatelessWidget {
  /// Creates a segmented row.
  const new({
    required this.label,
    required this.segments,
    required this.selected,
    required this.onChanged,
    this.disabledReason,
    super.key,
  });

  /// Label above the segmented control.
  final String label;

  /// Segments to display.
  final List<HiveSegment<T>> segments;

  /// Currently selected segment value.
  final T selected;

  /// Called when a segment is chosen; null disables the control.
  final ValueChanged<T>? onChanged;

  /// Tooltip and semantics hint shown while disabled.
  final String? disabledReason;

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final row = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: spacing.space2,
        vertical: spacing.space1,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            label,
            style: typography.label.copyWith(color: colors.onSurface),
          ),
          SizedBox(height: spacing.space1),
          HiveSegmentedControl<T>(
            semanticLabel: label,
            segments: segments,
            selected: selected,
            onChanged: onChanged,
          ),
        ],
      ),
    );
    return _wrapDisabledReason(
      child: row,
      disabled: onChanged == null,
      disabledReason: disabledReason,
    );
  }
}

/// What a list of menu options shows: the options themselves, an optional
/// search, loading, error + retry, empty search, and free-text entry.
///
/// [HiveMenuOptions] lists them directly inside a [HiveMenuPanel] and
/// [HiveMenuSubmenu] behind a row.
abstract class HiveMenuChoices<T> extends StatelessWidget {
  /// Creates the shared option configuration.
  const new({
    this.options = const <Never>[],
    this.selected,
    this.onSelected,
    this.closeOnActivate = true,
    this.searchHint,
    this.loading = false,
    this.loadingLabel,
    this.updatingLabel,
    this.errorText,
    this.onRetry,
    this.retryLabel,
    this.emptyLabel,
    this.onFreeText,
    this.freeTextLabel,
    super.key,
  });

  /// Whether choosing an option or submitting free text closes the whole menu.
  final bool closeOnActivate;

  /// Available options.
  final List<HiveSelectOption<T>> options;

  /// Currently selected option value.
  final T? selected;

  /// Called when an option is chosen; null disables the options.
  final ValueChanged<T>? onSelected;

  /// Non-null shows a search input above the options.
  final String? searchHint;

  /// Shows a spinner and [loadingLabel] instead of options.
  final bool loading;

  /// Text shown beside the spinner while [loading] is true.
  final String? loadingLabel;

  /// Non-blocking footer label with a spinner shown below options while
  /// refreshing in the background.
  final String? updatingLabel;

  /// Error message shown instead of options when [options] is empty, or below
  /// [options] when non-empty.
  final String? errorText;

  /// Retry callback shown below [errorText].
  final VoidCallback? onRetry;

  /// Label for the retry action.
  final String? retryLabel;

  /// Muted message shown when search matches no options.
  final String? emptyLabel;

  /// Called with trimmed non-empty query on submit or free-text row tap.
  final ValueChanged<String>? onFreeText;

  /// Builds the label for the free-text action row.
  final String Function(String query)? freeTextLabel;
}

/// Options listed directly inside a [HiveMenuPanel], for a menu that holds a
/// single setting.
class HiveMenuOptions<T> extends HiveMenuChoices<T> {
  /// Creates an option list.
  const new({
    super.options,
    super.selected,
    super.onSelected,
    super.closeOnActivate,
    super.searchHint,
    super.loading,
    super.loadingLabel,
    super.updatingLabel,
    super.errorText,
    super.onRetry,
    super.retryLabel,
    super.emptyLabel,
    super.onFreeText,
    super.freeTextLabel,
    super.key,
  });

  @override
  Widget build(BuildContext context) => _OptionList<T>(
    choices: this,
    onClose: () => MenuController.maybeOf(context)?.close(),
  );
}

/// Value row that opens a cascading submenu to the right with the options.
class HiveMenuSubmenu<T> extends HiveMenuChoices<T> {
  /// Creates a submenu row.
  const new({
    required this.label,
    this.icon,
    this.value,
    this.disabledReason,
    super.options,
    super.selected,
    super.onSelected,
    super.closeOnActivate,
    super.searchHint,
    super.loading,
    super.loadingLabel,
    super.updatingLabel,
    super.errorText,
    super.onRetry,
    super.retryLabel,
    super.emptyLabel,
    super.onFreeText,
    super.freeTextLabel,
    super.key,
  });

  /// Row label.
  final String label;

  /// Optional leading icon.
  final HiveIconData? icon;

  /// Current value displayed on the trailing side before the chevron.
  final String? value;

  /// Tooltip and semantics hint shown while disabled.
  final String? disabledReason;

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final disabled =
        onSelected == null &&
        !loading &&
        errorText == null &&
        onFreeText == null;

    final trailing = Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (value case final text?) ...<Widget>[
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: spacing.space8 * 2),
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: typography.bodySmall.copyWith(
                color: colors.onSurfaceMuted,
              ),
            ),
          ),
          SizedBox(width: spacing.space1),
        ],
        HiveIcon(
          HiveIcons.chevronRight,
          size: spacing.space2,
          color: colors.onSurfaceMuted,
        ),
      ],
    );

    final submenu = Opacity(
      opacity: disabled ? colors.disabledOpacity : 1,
      child: SubmenuButton(
        style: _menuItemStyle(context),
        leadingIcon: icon == null
            ? null
            : HiveIcon(icon!, size: spacing.space2),
        submenuIcon: WidgetStatePropertyAll<Widget>(trailing),
        menuStyle: _transparentMenuStyle(context),
        menuChildren: disabled
            ? const <Widget>[]
            : <Widget>[
                Builder(
                  builder: (submenuContext) => Actions(
                    actions: <Type, Action<Intent>>{
                      DismissIntent: CallbackAction<DismissIntent>(
                        onInvoke: (_) {
                          MenuController.maybeOf(submenuContext)?.close();
                          return null;
                        },
                      ),
                    },
                    child: _HivePanelSurface(
                      children: <Widget>[
                        _OptionList<T>(
                          choices: this,
                          onClose: () =>
                              MenuController.maybeOf(context)?.close(),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
        child: Semantics(
          hint: disabled ? disabledReason : null,
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ),
    );

    return _wrapDisabledReason(
      child: submenu,
      disabled: disabled,
      disabledReason: disabledReason,
    );
  }
}

class _OptionList<T> extends StatefulWidget {
  const new({required this.choices, required this.onClose});

  final HiveMenuChoices<T> choices;

  /// Closes the whole menu.
  final VoidCallback onClose;

  @override
  State<_OptionList<T>> createState() => _OptionListState<T>();
}

class _OptionListState<T> extends State<_OptionList<T>> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _submitFreeText(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return;
    widget.choices.onFreeText?.call(trimmed);
    if (!mounted) return;
    if (widget.choices.closeOnActivate) {
      widget.onClose();
    } else {
      setState(_searchController.clear);
      // Submitting drops the focus, which Escape and the arrow keys need.
      _searchFocus.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final choices = widget.choices;

    final query = _searchController.text.trim();
    final lowerQuery = query.toLowerCase();
    final filtered = query.isEmpty
        ? choices.options
        : choices.options
              .where((o) => o.label.toLowerCase().contains(lowerQuery))
              .toList(growable: false);
    final hasExactMatch = choices.options.any(
      (o) => o.label.toLowerCase() == lowerQuery,
    );

    final showSearch =
        choices.searchHint != null &&
        !choices.loading &&
        (choices.errorText == null ||
            choices.onFreeText != null ||
            choices.options.isNotEmpty);

    final rows = <Widget>[
      if (showSearch)
        Padding(
          padding: EdgeInsets.all(spacing.space1),
          child: Shortcuts(
            shortcuts: const <ShortcutActivator, Intent>{
              SingleActivator(LogicalKeyboardKey.arrowLeft):
                  DoNothingAndStopPropagationTextIntent(),
              SingleActivator(LogicalKeyboardKey.arrowRight):
                  DoNothingAndStopPropagationTextIntent(),
              SingleActivator(LogicalKeyboardKey.space):
                  DoNothingAndStopPropagationTextIntent(),
              SingleActivator(LogicalKeyboardKey.home):
                  DoNothingAndStopPropagationTextIntent(),
              SingleActivator(LogicalKeyboardKey.end):
                  DoNothingAndStopPropagationTextIntent(),
            },
            child: HiveTextField(
              controller: _searchController,
              focusNode: _searchFocus,
              leadingIcon: HiveIcons.search,
              hint: choices.searchHint,
              semanticLabel: choices.searchHint,
              showLabel: false,
              onChanged: (_) => setState(() {}),
              onSubmitted: choices.onFreeText != null ? _submitFreeText : null,
            ),
          ),
        ),
      if (choices.loading)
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
                if (choices.loadingLabel case final text?) ...<Widget>[
                  SizedBox(width: spacing.space1),
                  Flexible(
                    child: Text(
                      text,
                      style: typography.bodySmall.copyWith(
                        color: colors.onSurfaceMuted,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        )
      else ...<Widget>[
        if (choices.options.isNotEmpty ||
            choices.errorText == null) ...<Widget>[
          for (final option in filtered)
            HiveMenuItem(
              label: option.label,
              icon: option.icon,
              selected: option.value == choices.selected,
              closeOnActivate: choices.closeOnActivate,
              onPressed: choices.onSelected == null
                  ? null
                  : () => choices.onSelected!(option.value),
            ),
          if (filtered.isEmpty && query.isNotEmpty)
            if (choices.emptyLabel case final empty?)
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: spacing.space2,
                  vertical: spacing.space1,
                ),
                child: Text(
                  empty,
                  style: typography.bodySmall.copyWith(
                    color: colors.onSurfaceMuted,
                  ),
                ),
              ),
        ],
        if (choices.errorText case final error?) ...<Widget>[
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: spacing.space2,
              vertical: spacing.space1,
            ),
            child: Text(
              error,
              style: typography.bodySmall.copyWith(
                color: colors.onSurfaceMuted,
              ),
            ),
          ),
          if (choices.onRetry != null)
            HiveMenuItem(
              label: choices.retryLabel ?? '',
              icon: HiveIcons.refresh,
              closeOnActivate: false,
              onPressed: choices.onRetry,
            ),
        ],
        if (choices.updatingLabel case final updating?)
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
                  HiveSpinner(
                    size: spacing.space2,
                    color: colors.onSurfaceMuted,
                  ),
                  SizedBox(width: spacing.space1),
                  Flexible(
                    child: Text(
                      updating,
                      style: typography.bodySmall.copyWith(
                        color: colors.onSurfaceMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
      if (choices.onFreeText != null &&
          choices.freeTextLabel != null &&
          query.isNotEmpty &&
          !hasExactMatch)
        HiveMenuItem(
          label: choices.freeTextLabel!(query),
          closeOnActivate: choices.closeOnActivate,
          onPressed: () => _submitFreeText(query),
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: rows,
    );
  }
}
