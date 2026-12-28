import 'package:material_ui/material_ui.dart';

/// Corner radius by role. Two components with the same role share one radius.
@immutable
class HiveRadii extends ThemeExtension<HiveRadii> {
  /// Creates the radii. Prefer [HiveRadii.standard].
  const new({
    required this.radiusControl,
    required this.radiusPill,
    required this.radiusCard,
    required this.radiusPanel,
  });

  /// Control 8, card 12, panel 16, pill 999 (full).
  static const HiveRadii standard = HiveRadii(
    radiusControl: 8,
    radiusPill: 999,
    radiusCard: 12,
    radiusPanel: 16,
  );

  /// Controls that hold text: text buttons, inputs, chips, badges, tooltips,
  /// navigation and menu items, inline code.
  final double radiusControl;

  /// Full pill or circle: only shapes around a lone icon, avatars, switches,
  /// status dots, and thin bars such as meter tracks.
  final double radiusPill;

  /// Cards, menus and toasts.
  final double radiusCard;

  /// Large containers, dialogs and the side rail.
  final double radiusPanel;

  /// [radiusControl] as a [BorderRadius].
  BorderRadius get control => BorderRadius.circular(radiusControl);

  /// [radiusPill] as a [BorderRadius].
  BorderRadius get pill => BorderRadius.circular(radiusPill);

  /// [radiusCard] as a [BorderRadius].
  BorderRadius get card => BorderRadius.circular(radiusCard);

  /// [radiusPanel] as a [BorderRadius].
  BorderRadius get panel => BorderRadius.circular(radiusPanel);

  /// Every role by token name.
  Map<String, double> get roles => <String, double>{
    'radiusControl': radiusControl,
    'radiusCard': radiusCard,
    'radiusPanel': radiusPanel,
    'radiusPill': radiusPill,
  };

  @override
  HiveRadii copyWith({
    double? radiusControl,
    double? radiusPill,
    double? radiusCard,
    double? radiusPanel,
  }) {
    return HiveRadii(
      radiusControl: radiusControl ?? this.radiusControl,
      radiusPill: radiusPill ?? this.radiusPill,
      radiusCard: radiusCard ?? this.radiusCard,
      radiusPanel: radiusPanel ?? this.radiusPanel,
    );
  }

  @override
  HiveRadii lerp(covariant HiveRadii? other, double t) {
    if (other == null) return this;
    double d(double a, double b) => a + (b - a) * t;
    return HiveRadii(
      radiusControl: d(radiusControl, other.radiusControl),
      radiusPill: d(radiusPill, other.radiusPill),
      radiusCard: d(radiusCard, other.radiusCard),
      radiusPanel: d(radiusPanel, other.radiusPanel),
    );
  }
}
