part of '../hive_transcript_view.dart';

class _PathLine extends StatelessWidget {
  const new({required this.path, required this.color});

  final String path;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final typography = context.hiveTypography;
    return HiveTooltip(
      message: path,
      child: Text(
        path,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: typography.mono.copyWith(
          fontSize: typography.bodySmall.fontSize,
          height: typography.bodySmall.height,
          color: color,
        ),
      ),
    );
  }
}
