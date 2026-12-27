part of '../hive_transcript_view.dart';

class _PathLine extends StatelessWidget {
  const new({required this.path, required this.color});

  final String path;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return HiveTooltip(
      message: path,
      child: Text(
        path,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: _smallMono(context.hiveTypography).copyWith(color: color),
      ),
    );
  }
}

/// The mono role at the size of `bodySmall`, for paths and commands.
TextStyle _smallMono(HiveTypography typography) => typography.mono.copyWith(
  fontSize: typography.bodySmall.fontSize,
  height: typography.bodySmall.height,
);
