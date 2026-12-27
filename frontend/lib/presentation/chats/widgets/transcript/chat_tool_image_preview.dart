import 'dart:math' as math;

import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Opens [image] in a large modal preview dialog with zoom/pan, a close
/// button, Escape dismissal, and a file-name fallback when decoding fails.
Future<void> showChatToolImagePreview(
  BuildContext context, {
  required String fileName,
  required ImageProvider image,
}) {
  final l10n = AppLocalizations.of(context)!;
  return HiveDialog.show<void>(
    context: context,
    barrierLabel: l10n.dialogDismissLabel,
    builder: (dialogContext) => _ChatToolImagePreviewDialog(
      fileName: fileName,
      closeLabel: l10n.chatToolImageClose,
      unavailableLabel: l10n.chatToolImageUnavailable(fileName),
      image: image,
    ),
  );
}

class _ChatToolImagePreviewDialog extends StatelessWidget {
  const new({
    required this.fileName,
    required this.closeLabel,
    required this.unavailableLabel,
    required this.image,
  });

  final String fileName;
  final String closeLabel;
  final String unavailableLabel;
  final ImageProvider image;

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final elevation = context.hiveElevation;
    final size = MediaQuery.sizeOf(context);
    final maxWidth = math.max(
      spacing.space8 * 4,
      size.width - spacing.space4 * 2,
    );
    final maxHeight = math.max(
      spacing.space8 * 4,
      size.height - spacing.space4 * 2,
    );

    return Center(
      child: Padding(
        padding: EdgeInsets.all(spacing.space4),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: maxHeight),
          child: Semantics(
            scopesRoute: true,
            namesRoute: true,
            explicitChildNodes: true,
            label: fileName,
            child: Material(
              type: MaterialType.transparency,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surface2,
                  borderRadius: context.hiveRadii.panel,
                  border: Border.all(
                    color: colors.borderSubtle,
                    width: elevation.hairline,
                  ),
                  boxShadow: elevation.shadowMedium,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Padding(
                      padding: EdgeInsetsDirectional.fromSTEB(
                        spacing.space3,
                        spacing.space2,
                        spacing.space2,
                        spacing.space2,
                      ),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Semantics(
                              header: true,
                              child: HiveTooltip(
                                message: fileName,
                                child: Text(
                                  fileName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: typography.titleSmall.copyWith(
                                    color: colors.onSurface,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(width: spacing.space2),
                          HiveTooltip(
                            message: closeLabel,
                            child: HiveIconButton(
                              icon: HiveIcons.close,
                              size: HiveButtonSize.small,
                              semanticLabel: closeLabel,
                              autofocus: true,
                              onPressed: () => Navigator.of(context).pop(),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Divider(
                      height: elevation.hairline,
                      thickness: elevation.hairline,
                      color: colors.borderSubtle,
                    ),
                    Flexible(
                      child: Padding(
                        padding: EdgeInsets.all(spacing.space2),
                        child: ClipRRect(
                          borderRadius: context.hiveRadii.card,
                          child: ColoredBox(
                            color: colors.background,
                            child: InteractiveViewer(
                              child: Center(
                                child: Image(
                                  image: image,
                                  fit: BoxFit.contain,
                                  semanticLabel: fileName,
                                  frameBuilder: (context, child, frame, _) =>
                                      frame == null
                                      ? Padding(
                                          padding: EdgeInsets.all(
                                            spacing.space6,
                                          ),
                                          child: HiveIcon(
                                            HiveIcons.image,
                                            size: spacing.space4,
                                            color: colors.onSurfaceMuted,
                                          ),
                                        )
                                      : child,
                                  errorBuilder: (_, _, _) => Semantics(
                                    label: unavailableLabel,
                                    child: Padding(
                                      padding: EdgeInsets.all(spacing.space6),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: <Widget>[
                                          HiveIcon(
                                            HiveIcons.imageBroken,
                                            size: spacing.space3,
                                            color: colors.onSurfaceMuted,
                                          ),
                                          SizedBox(width: spacing.space1),
                                          Flexible(
                                            child: ExcludeSemantics(
                                              child: Text(
                                                fileName,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: typography.label
                                                    .copyWith(
                                                      color: colors.onSurface,
                                                    ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
