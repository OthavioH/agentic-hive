import 'package:design_system/src/foundation/hive_remove_button.dart';
import 'package:design_system/src/foundation/hive_tooltip.dart';
import 'package:design_system/src/icons/hive_icons.dart';
import 'package:design_system/src/tokens/hive_tokens_context.dart';
import 'package:material_ui/material_ui.dart';

/// A file attached to a message, `space6` high.
///
/// One subclass per kind of file: [HiveAttachmentCard.image] shows only a
/// thumbnail, [HiveAttachmentCard.video] and [HiveAttachmentCard.file] an icon
/// and the name. The name is always the accessible label and the tooltip.
abstract class HiveAttachmentCard extends StatelessWidget {
  /// Creates a card.
  const new({
    required this.fileName,
    this.removeSemanticLabel = '',
    this.onRemoved,
    this.onPressed,
    super.key,
  }) : assert(
         onRemoved == null || removeSemanticLabel != '',
         'A removable card needs a label for its remove button.',
       );

  /// A thumbnail of [image].
  const factory image({
    required String fileName,
    required ImageProvider image,
    String removeSemanticLabel,
    VoidCallback? onRemoved,
    Key? key,
  }) = HiveImageAttachmentCard;

  /// A video icon and the name.
  const factory video({
    required String fileName,
    String removeSemanticLabel,
    VoidCallback? onRemoved,
    Key? key,
  }) = HiveVideoAttachmentCard;

  /// A document icon and the name, for every other file.
  const factory file({
    required String fileName,
    String removeSemanticLabel,
    VoidCallback? onRemoved,
    VoidCallback? onPressed,
    Key? key,
  }) = HiveFileAttachmentCard;

  /// Name of the file.
  final String fileName;

  /// Semantics label of the remove button, for example "Remove spec.md".
  final String removeSemanticLabel;

  /// Called when the remove button is activated; null hides it.
  final VoidCallback? onRemoved;

  /// Called when the card itself is activated; null makes it inert.
  final VoidCallback? onPressed;

  /// Whether screen readers announce the card as an image.
  bool get _isImage => false;

  /// Builds the content, with [remove] placed where this kind wants it.
  Widget _buildContent(BuildContext context, Widget? remove);

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final shape = RoundedRectangleBorder(
      borderRadius: context.hiveRadii.control,
    );
    final remove = onRemoved;
    final content = _buildContent(
      context,
      remove == null
          ? null
          : HiveRemoveButton(
              semanticLabel: removeSemanticLabel,
              onPressed: remove,
            ),
    );
    return HiveTooltip(
      message: fileName,
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        image: _isImage,
        label: fileName,
        child: Container(
          height: context.hiveSpacing.space6,
          clipBehavior: Clip.antiAlias,
          decoration: ShapeDecoration(color: colors.surface2, shape: shape),
          foregroundDecoration: ShapeDecoration(
            shape: shape.copyWith(
              side: BorderSide(
                color: colors.borderSubtle,
                width: context.hiveElevation.hairline,
              ),
            ),
          ),
          child: onPressed == null
              ? content
              : Material(
                  type: MaterialType.transparency,
                  child: InkWell(onTap: onPressed, child: content),
                ),
        ),
      ),
    );
  }
}

/// The image variant of [HiveAttachmentCard].
class HiveImageAttachmentCard extends HiveAttachmentCard {
  /// Creates a thumbnail card.
  const new({
    required super.fileName,
    required this.image,
    super.removeSemanticLabel,
    super.onRemoved,
    super.key,
  });

  /// The full image; it is decoded near the thumbnail's size.
  final ImageProvider image;

  @override
  bool get _isImage => true;

  @override
  Widget _buildContent(BuildContext context, Widget? remove) {
    final spacing = context.hiveSpacing;
    final width = spacing.space8 + spacing.space1;
    // shortcut: 3x leaves room for the cropped side; an image longer than
    // about 3:1 looks slightly soft, raise it if that is noticed.
    final side = (width * 3 * MediaQuery.devicePixelRatioOf(context)).round();
    return SizedBox(
      width: width,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Image(
            image: ResizeImage(
              image,
              width: side,
              height: side,
              policy: ResizeImagePolicy.fit,
            ),
            fit: BoxFit.cover,
            excludeFromSemantics: true,
            frameBuilder: (context, child, frame, _) =>
                frame == null ? const _Placeholder(HiveIcons.image) : child,
            errorBuilder: (_, _, _) =>
                const _Placeholder(HiveIcons.imageBroken),
          ),
          if (remove != null)
            PositionedDirectional(
              top: spacing.spaceHalf,
              end: spacing.spaceHalf,
              child: remove,
            ),
        ],
      ),
    );
  }
}

/// An attachment shown as an icon and its name.
abstract class _NamedAttachmentCard extends HiveAttachmentCard {
  const new({
    required super.fileName,
    super.removeSemanticLabel,
    super.onRemoved,
    super.onPressed,
    super.key,
  });

  /// Icon of this kind of file.
  HiveIconData get _icon;

  @override
  Widget _buildContent(BuildContext context, Widget? remove) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: spacing.space8 * 3 + spacing.space1,
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.only(
          start: spacing.space1,
          end: remove == null ? spacing.space2 : spacing.space1,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            HiveIcon(_icon, size: spacing.space3, color: colors.onSurfaceMuted),
            SizedBox(width: spacing.space1),
            Flexible(
              child: ExcludeSemantics(
                child: Text(
                  fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.hiveTypography.label.copyWith(
                    color: colors.onSurface,
                  ),
                ),
              ),
            ),
            if (remove != null) ...<Widget>[
              SizedBox(width: spacing.space1),
              remove,
            ],
          ],
        ),
      ),
    );
  }
}

/// The video variant of [HiveAttachmentCard].
class HiveVideoAttachmentCard extends _NamedAttachmentCard {
  /// Creates a video card.
  const new({
    required super.fileName,
    super.removeSemanticLabel,
    super.onRemoved,
    super.key,
  });

  @override
  HiveIconData get _icon => HiveIcons.video;
}

/// The variant of [HiveAttachmentCard] for every other file.
class HiveFileAttachmentCard extends _NamedAttachmentCard {
  /// Creates a file card.
  const new({
    required super.fileName,
    super.removeSemanticLabel,
    super.onRemoved,
    super.onPressed,
    super.key,
  });

  @override
  HiveIconData get _icon => HiveIcons.file;
}

class _Placeholder extends StatelessWidget {
  const new(this.icon);

  final HiveIconData icon;

  @override
  Widget build(BuildContext context) => Center(
    child: HiveIcon(
      icon,
      size: context.hiveSpacing.space3,
      color: context.hiveColors.onSurfaceMuted,
    ),
  );
}
