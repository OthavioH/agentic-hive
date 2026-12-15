import 'package:agentic_hive_shared/src/json_fields.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'question.freezed.dart';
part 'question.g.dart';

/// One question of an `ask_human` pause.
@freezed
sealed class Question with _$Question {
  /// Creates a question.
  const factory({
    /// Prompt text shown to the human.
    required String question,

    /// Suggested answers offered to the human.
    @Default(<String>[]) List<String> suggestions,
  }) = _Question;

  /// Decodes a question; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$QuestionFromJson);
}
