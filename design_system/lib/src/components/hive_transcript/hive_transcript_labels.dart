part of '../hive_transcript_view.dart';

/// Localized labels required by [HiveTranscriptView].
@immutable
class HiveTranscriptLabels {
  /// Creates a set of labels for a transcript view.
  const new({
    required this.semanticLabel,
    required this.jumpToBottom,
    required this.thinking,
    required this.toolResult,
    required this.error,
    required this.stderr,
    required this.showLess,
    required this.showAll,
    this.emptyLabel,
    this.copyCode,
    this.mermaid,
  });

  /// Localized name of the transcript region, such as `Transcript`.
  final String semanticLabel;

  /// Localized label of the jump button, such as `Jump to bottom`.
  final String jumpToBottom;

  /// Title for thinking blocks, such as `Thinking`.
  final String thinking;

  /// Title for tool result blocks, such as `Tool result`.
  final String toolResult;

  /// Title for error banners, such as `Error`.
  final String error;

  /// Semantics prefix announced before `stderr` lines, such as `Error`.
  final String stderr;

  /// Button label to collapse a long block back to [hiveTranscriptCutLines].
  final String showLess;

  /// Builds the button label to expand a cut block, given its total line count.
  final String Function(int lines) showAll;

  /// Muted text shown while there are no entries.
  final String? emptyLabel;

  /// Label of the copy button of fenced code, such as `Copy code`; null
  /// hides the button.
  final String? copyCode;

  /// Labels that draw closed `mermaid` fences as diagrams; null keeps them as
  /// code blocks.
  final HiveMermaidLabels? mermaid;
}
