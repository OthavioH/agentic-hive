import 'package:agentic_hive_shared/src/json_fields.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'chat_form.freezed.dart';
part 'chat_form.g.dart';

/// Input kind for one field in a chat form request.
enum ChatFormFieldType {
  /// Single-line or free text input.
  @JsonValue('text')
  text,

  /// Floating-point numeric input.
  @JsonValue('number')
  number,

  /// Whole-number input.
  @JsonValue('integer')
  integer,

  /// On/off toggle switch.
  @JsonValue('boolean')
  boolean,

  /// Single choice from a list of options.
  @JsonValue('choice')
  choice,

  /// Multiple choices from a list of options.
  @JsonValue('multi_choice')
  multiChoice,
}

/// One selectable option for a [ChatFormFieldType.choice] or
/// [ChatFormFieldType.multiChoice] field.
@freezed
sealed class ChatFormOption with _$ChatFormOption {
  /// Creates a form option.
  const factory({
    required String value,
    required String label,
    String? description,
  }) = _ChatFormOption;

  /// Decodes a form option; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$ChatFormOptionFromJson);
}

/// One field rendered in a chat form request.
@freezed
sealed class ChatFormField with _$ChatFormField {
  /// Creates a form field.
  const factory({
    required String name,
    required String label,
    required ChatFormFieldType type,
    String? description,
    @Default(false) bool required,
    @Default(false) bool sensitive,
    Object? defaultValue,
    num? minimum,
    num? maximum,
    int? minLength,
    int? maxLength,
    @Default(<ChatFormOption>[]) List<ChatFormOption> options,
  }) = _ChatFormField;

  /// Decodes a form field; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$ChatFormFieldFromJson);
}

/// Outcome of a user's response to a chat form or native question.
enum ChatFormAction {
  /// The user submitted values.
  @JsonValue('submitted')
  submitted,

  /// The user dismissed the form without submitting.
  @JsonValue('dismissed')
  dismissed,
}

/// One recorded answer entry persisted in a `ChatBlockFormResponse`.
///
/// When [sensitive] is true, [value] is always empty so secrets are never
/// stored or broadcast.
@freezed
sealed class ChatFormAnswerEntry with _$ChatFormAnswerEntry {
  /// Creates a recorded answer entry.
  const factory({
    required String label,
    required String value,
    @Default(false) bool sensitive,
  }) = _ChatFormAnswerEntry;

  /// Decodes a recorded answer entry; throws a [FormatException] on a bad
  /// shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$ChatFormAnswerEntryFromJson);
}

/// Request body for `POST /api/v1/chats/:id/forms/:formId/answer`.
@freezed
sealed class AnswerChatFormRequest with _$AnswerChatFormRequest {
  /// Creates an answer-chat-form request.
  const factory({
    required ChatFormAction action,
    @Default(<String, Object?>{}) Map<String, Object?> values,
  }) = _AnswerChatFormRequest;

  /// Decodes an answer-chat-form request; throws a [FormatException] on a bad
  /// shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$AnswerChatFormRequestFromJson);
}
