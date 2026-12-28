import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Parsed form of an ACP `elicitation/create` request.
sealed class ParsedChatElicitation {
  const new();
}

/// An elicitation this client cannot render (such as `mode: "url"` or a
/// schema with no fields). Declined immediately so the turn never hangs.
final class ParsedUnsupportedElicitation extends ParsedChatElicitation {
  /// Creates an unsupported elicitation marker.
  const new();
}

/// Metadata for one question inside a [ParsedNativeQuestions] request.
final class NativeQuestionSpec {
  /// Creates a native question spec.
  const new({
    required this.fieldKey,
    required this.label,
    required this.isMultiSelect,
    required this.options,
    required this.sensitive,
    this.customKey,
    this.noneOfTheAboveValue,
  });

  /// JSON Schema property name of the primary field (e.g. `question_0`, `q1`).
  final String fieldKey;

  /// Optional companion free-text property name (`_custom`, `_other`, `_note`).
  final String? customKey;

  /// Human-readable label recorded in `ChatBlockFormResponse`.
  final String label;

  /// Whether the schema expects a list of option values.
  final bool isMultiSelect;

  /// Selectable options (excluding Codex's "None of the above" sentinel).
  final List<ChatFormOption> options;

  /// Wire value of a "None of the above" sentinel option, if present.
  final String? noneOfTheAboveValue;

  /// Whether answers to this question must be hidden in persisted records.
  final bool sensitive;
}

/// An `elicitation/create` request emitted by a harness's native question tool
/// (`AskUserQuestion`, `ask_question`, `request_user_input`), rendered with the
/// same question UI as `ask_human`.
final class ParsedNativeQuestions extends ParsedChatElicitation {
  /// Creates a parsed native question batch.
  const new({
    required this.message,
    required this.questions,
    required this.specs,
    required this.isAsync,
  });

  /// Top-level prompt message from the elicitation request.
  final String message;

  /// Questions in the shared `ask_human` format.
  final List<Question> questions;

  /// Per-question encoding specs, 1:1 with [questions].
  final List<NativeQuestionSpec> specs;

  /// Whether the adapter delivers the answer asynchronously after the turn ends
  /// (e.g. Codex `_meta.codex.delivery == "async"`).
  final bool isAsync;

  /// Encodes user [answers] into the ACP `content` map and a persisted
  /// [ChatFormAnswerEntry] record (with sensitive values hidden).
  ({Map<String, Object?> content, List<ChatFormAnswerEntry> record})
  encodeAnswers(List<String> answers) {
    final content = <String, Object?>{};
    final record = <ChatFormAnswerEntry>[];

    for (var i = 0; i < specs.length && i < answers.length; i++) {
      final spec = specs[i];
      final raw = answers[i].trim();
      if (raw.isEmpty) continue;

      if (spec.isMultiSelect) {
        final tokens = raw
            .split(RegExp(r'[\n,]+'))
            .map((t) => t.trim())
            .where((t) => t.isNotEmpty)
            .toList();
        final matchedValues = <String>[];
        final matchedLabels = <String>[];
        final customParts = <String>[];

        for (final token in tokens) {
          final option = _matchOption(spec.options, token);
          if (option != null) {
            if (!matchedValues.contains(option.value)) {
              matchedValues.add(option.value);
              matchedLabels.add(option.label);
            }
          } else {
            customParts.add(token);
          }
        }
        if (matchedValues.isNotEmpty) {
          content[spec.fieldKey] = matchedValues;
        }
        if (customParts.isNotEmpty) {
          final customText = customParts.join(', ');
          if (spec.customKey != null) {
            content[spec.customKey!] = customText;
          } else if (matchedValues.isEmpty) {
            content[spec.fieldKey] = <String>[customText];
          }
        }
        final display = <String>[...matchedLabels, ...customParts].join(', ');
        record.add(
          ChatFormAnswerEntry(
            label: spec.label,
            value: spec.sensitive ? '' : display,
            sensitive: spec.sensitive,
          ),
        );
      } else {
        final option = _matchOption(spec.options, raw);
        if (option != null) {
          content[spec.fieldKey] = option.value;
          record.add(
            ChatFormAnswerEntry(
              label: spec.label,
              value: spec.sensitive ? '' : option.label,
              sensitive: spec.sensitive,
            ),
          );
        } else if (spec.customKey != null) {
          if (spec.noneOfTheAboveValue != null) {
            content[spec.fieldKey] = spec.noneOfTheAboveValue;
          }
          content[spec.customKey!] = raw;
          record.add(
            ChatFormAnswerEntry(
              label: spec.label,
              value: spec.sensitive ? '' : raw,
              sensitive: spec.sensitive,
            ),
          );
        } else {
          content[spec.fieldKey] = raw;
          record.add(
            ChatFormAnswerEntry(
              label: spec.label,
              value: spec.sensitive ? '' : raw,
              sensitive: spec.sensitive,
            ),
          );
        }
      }
    }

    return (content: content, record: record);
  }
}

/// A generic MCP or harness form request rendered in place of the composer.
final class ParsedChatForm extends ParsedChatElicitation {
  /// Creates a parsed chat form.
  const new({
    required this.message,
    required this.fields,
    required this.isAsync,
    this.description,
  });

  /// Prompt message shown as the form title.
  final String message;

  /// Optional schema description shown under the title.
  final String? description;

  /// Ordered fields to render.
  final List<ChatFormField> fields;

  /// Whether the adapter delivers the answer asynchronously after the turn
  /// ends.
  final bool isAsync;

  /// Validates [values] against [fields] and encodes them into the ACP
  /// `content` map and a persisted [ChatFormAnswerEntry] record (with sensitive
  /// values hidden).
  ///
  /// Error messages never quote a submitted value, which may be a secret.
  Result<({Map<String, Object?> content, List<ChatFormAnswerEntry> record})>
  validateAndEncode(Map<String, Object?> values) {
    final content = <String, Object?>{};
    final record = <ChatFormAnswerEntry>[];

    for (final field in fields) {
      final raw = values[field.name];
      switch (field.type) {
        case ChatFormFieldType.boolean:
          final fallback = field.defaultValue;
          final boolValue = raw is bool ? raw : (fallback is bool && fallback);
          content[field.name] = boolValue;
          record.add(
            ChatFormAnswerEntry(
              label: field.label,
              value: boolValue ? 'Yes' : 'No',
            ),
          );

        case ChatFormFieldType.text:
          final str = raw is String ? raw : (raw?.toString() ?? '');
          final trimmed = str.trim();
          if (trimmed.isEmpty) {
            if (field.required) {
              return FailureResult(
                ValidationFailure('Field "${field.label}" is required.'),
              );
            }
            continue;
          }
          if (field.minLength != null && str.length < field.minLength!) {
            return FailureResult(
              ValidationFailure(
                'Field "${field.label}" must be at least '
                '${field.minLength} characters.',
              ),
            );
          }
          if (field.maxLength != null && str.length > field.maxLength!) {
            return FailureResult(
              ValidationFailure(
                'Field "${field.label}" must be at most '
                '${field.maxLength} characters.',
              ),
            );
          }
          content[field.name] = str;
          record.add(
            ChatFormAnswerEntry(
              label: field.label,
              value: field.sensitive ? '' : str,
              sensitive: field.sensitive,
            ),
          );

        case ChatFormFieldType.integer:
        case ChatFormFieldType.number:
          final isInt = field.type == ChatFormFieldType.integer;
          if (raw == null || (raw is String && raw.trim().isEmpty)) {
            if (field.required) {
              return FailureResult(
                ValidationFailure('Field "${field.label}" is required.'),
              );
            }
            continue;
          }
          final num? parsed;
          if (raw is int) {
            parsed = raw;
          } else if (raw is double) {
            if (isInt && raw != raw.truncateToDouble()) {
              return FailureResult(
                ValidationFailure(
                  'Field "${field.label}" must be a whole number.',
                ),
              );
            }
            parsed = isInt ? raw.toInt() : raw;
          } else if (raw is String) {
            parsed = isInt
                ? int.tryParse(raw.trim())
                : num.tryParse(raw.trim());
          } else {
            parsed = null;
          }
          if (parsed == null) {
            return FailureResult(
              ValidationFailure(
                isInt
                    ? 'Field "${field.label}" must be a whole number.'
                    : 'Field "${field.label}" must be a valid number.',
              ),
            );
          }
          if (field.minimum != null && parsed < field.minimum!) {
            return FailureResult(
              ValidationFailure(
                'Field "${field.label}" must be at least ${field.minimum}.',
              ),
            );
          }
          if (field.maximum != null && parsed > field.maximum!) {
            return FailureResult(
              ValidationFailure(
                'Field "${field.label}" must be at most ${field.maximum}.',
              ),
            );
          }
          content[field.name] = parsed;
          record.add(
            ChatFormAnswerEntry(
              label: field.label,
              value: field.sensitive ? '' : '$parsed',
              sensitive: field.sensitive,
            ),
          );

        case ChatFormFieldType.choice:
          final selected = raw is String ? raw : '';
          if (selected.isEmpty) {
            if (field.required) {
              return FailureResult(
                ValidationFailure('Field "${field.label}" is required.'),
              );
            }
            continue;
          }
          final option = _matchOptionByValue(field.options, selected);
          if (option == null) {
            return FailureResult(
              ValidationFailure(
                'Field "${field.label}" has an invalid choice.',
              ),
            );
          }
          content[field.name] = option.value;
          record.add(
            ChatFormAnswerEntry(
              label: field.label,
              value: field.sensitive ? '' : option.label,
              sensitive: field.sensitive,
            ),
          );

        case ChatFormFieldType.multiChoice:
          final selectedList = <String>[
            if (raw is List<Object?>)
              for (final item in raw)
                if (item is String && item.isNotEmpty) item,
          ];
          if (selectedList.isEmpty) {
            if (field.required) {
              return FailureResult(
                ValidationFailure('Field "${field.label}" is required.'),
              );
            }
            continue;
          }
          final labels = <String>[];
          for (final value in selectedList) {
            final option = _matchOptionByValue(field.options, value);
            if (option == null) {
              return FailureResult(
                ValidationFailure(
                  'Field "${field.label}" has an invalid choice.',
                ),
              );
            }
            labels.add(option.label);
          }
          content[field.name] = selectedList;
          record.add(
            ChatFormAnswerEntry(
              label: field.label,
              value: field.sensitive ? '' : labels.join(', '),
              sensitive: field.sensitive,
            ),
          );
      }
    }

    return Success((content: content, record: record));
  }
}

final RegExp _nativeQuestionKeyPattern = RegExp(r'^(?:question_\d+|q\d+)$');
final RegExp _sensitiveNamePattern = RegExp(
  '(?:^|[^a-z0-9])'
  '(password|passwd|secret|token|api[_-]?key|credential|private[_-]?key'
  r'|passphrase)(?:$|[^a-z0-9])',
  caseSensitive: false,
);

/// Parses an ACP [AcpQuestionRequest] into either [ParsedNativeQuestions],
/// [ParsedChatForm], or [ParsedUnsupportedElicitation].
ParsedChatElicitation parseChatElicitation(AcpQuestionRequest request) {
  if (request.mode != null && request.mode != 'form') {
    return const ParsedUnsupportedElicitation();
  }
  final schema = request.requestedSchema;
  if (schema == null) return const ParsedUnsupportedElicitation();
  final rawProperties = schema['properties'];
  if (rawProperties is! Map<String, Object?> || rawProperties.isEmpty) {
    return const ParsedUnsupportedElicitation();
  }

  final isAsync = _isCodexAsync(request.meta);

  final native = _tryParseNativeQuestions(
    message: request.message,
    properties: rawProperties,
    isAsync: isAsync,
  );
  if (native != null) return native;

  final requiredKeys = <String>{
    if (schema['required'] case final List<Object?> list)
      for (final item in list)
        if (item is String) item,
  };

  final fields = <ChatFormField>[];
  for (final entry in rawProperties.entries) {
    final prop = entry.value;
    if (prop is! Map<String, Object?>) continue;
    fields.add(
      _parseFormField(
        name: entry.key,
        prop: prop,
        required: requiredKeys.contains(entry.key),
      ),
    );
  }
  if (fields.isEmpty) return const ParsedUnsupportedElicitation();

  final description = schema['description'] is String
      ? (schema['description']! as String).trim()
      : null;

  return ParsedChatForm(
    message: request.message,
    description: description != null && description.isNotEmpty
        ? description
        : null,
    fields: fields,
    isAsync: isAsync,
  );
}

ParsedNativeQuestions? _tryParseNativeQuestions({
  required String message,
  required Map<String, Object?> properties,
  required bool isAsync,
}) {
  final questionKeys = <String>[];
  final companionKeys = <String, String>{};

  for (final key in properties.keys) {
    if (_nativeQuestionKeyPattern.hasMatch(key)) {
      questionKeys.add(key);
      continue;
    }
    final companionOf = _companionBaseKey(key, properties);
    if (companionOf != null) {
      companionKeys[companionOf] = key;
      continue;
    }
    // Any other property key means this is a general form, not a native
    // harness question batch.
    return null;
  }

  if (questionKeys.isEmpty) return null;

  final questions = <Question>[];
  final specs = <NativeQuestionSpec>[];

  for (final key in questionKeys) {
    final prop = properties[key];
    if (prop is! Map<String, Object?>) return null;
    final type = prop['type'];
    final isArray = type == 'array';
    if (type != 'string' && !isArray) return null;

    final rawOptions = isArray
        ? _extractArrayOptions(prop)
        : _extractStringOptions(prop);
    if (isArray && rawOptions.isEmpty) return null;

    String? noneOfTheAboveValue;
    final visibleOptions = <ChatFormOption>[];
    for (final option in rawOptions) {
      if (option.value.toLowerCase() == 'none of the above' ||
          option.label.toLowerCase() == 'none of the above') {
        noneOfTheAboveValue = option.value;
      } else {
        visibleOptions.add(option);
      }
    }

    final title = _nonEmptyString(prop['title']);
    final description = _nonEmptyString(prop['description']);
    // Claude Code puts a short header in `title` ("Color") and the actual
    // question in `description` ("Which color?"). Antigravity and Codex put
    // the question in `title`.
    final questionText = description ?? title ?? message;
    final label = description ?? title ?? key;

    final customKey = companionKeys[key];
    final customProp = customKey != null ? properties[customKey] : null;
    final sensitive =
        _isSensitiveProperty(key, prop) ||
        (customProp is Map<String, Object?> &&
            _isSensitiveProperty(customKey!, customProp));

    questions.add(
      Question(
        question: questionText,
        suggestions: [for (final o in visibleOptions) o.label],
      ),
    );
    specs.add(
      NativeQuestionSpec(
        fieldKey: key,
        customKey: customKey,
        label: label,
        isMultiSelect: isArray,
        options: visibleOptions,
        noneOfTheAboveValue: noneOfTheAboveValue,
        sensitive: sensitive,
      ),
    );
  }

  return ParsedNativeQuestions(
    message: message,
    questions: questions,
    specs: specs,
    isAsync: isAsync,
  );
}

String? _companionBaseKey(String key, Map<String, Object?> properties) {
  for (final suffix in const ['_custom', '_other', '_note']) {
    if (key.endsWith(suffix)) {
      final base = key.substring(0, key.length - suffix.length);
      if (_nativeQuestionKeyPattern.hasMatch(base) &&
          properties.containsKey(base)) {
        return base;
      }
    }
  }
  return null;
}

ChatFormField _parseFormField({
  required String name,
  required Map<String, Object?> prop,
  required bool required,
}) {
  final label = _nonEmptyString(prop['title']) ?? _humanizeKey(name);
  final description = _nonEmptyString(prop['description']);
  final rawType = prop['type'];
  final sensitive = _isSensitiveProperty(name, prop);

  if (rawType == 'boolean') {
    return ChatFormField(
      name: name,
      label: label,
      type: ChatFormFieldType.boolean,
      description: description,
      required: required,
      defaultValue: prop['default'] is bool ? prop['default'] : false,
    );
  }

  if (rawType == 'integer' || rawType == 'number') {
    return ChatFormField(
      name: name,
      label: label,
      type: rawType == 'integer'
          ? ChatFormFieldType.integer
          : ChatFormFieldType.number,
      description: description,
      required: required,
      sensitive: sensitive,
      defaultValue: prop['default'] is num ? prop['default'] : null,
      minimum: prop['minimum'] is num ? prop['minimum']! as num : null,
      maximum: prop['maximum'] is num ? prop['maximum']! as num : null,
    );
  }

  if (rawType == 'array') {
    final options = _extractArrayOptions(prop);
    if (options.isNotEmpty) {
      return ChatFormField(
        name: name,
        label: label,
        type: ChatFormFieldType.multiChoice,
        description: description,
        required: required,
        sensitive: sensitive,
        defaultValue: prop['default'] is List<Object?>
            ? [
                for (final item in prop['default']! as List<Object?>)
                  if (item is String) item,
              ]
            : null,
        options: options,
      );
    }
  }

  final stringOptions = _extractStringOptions(prop);
  if (stringOptions.isNotEmpty) {
    return ChatFormField(
      name: name,
      label: label,
      type: ChatFormFieldType.choice,
      description: description,
      required: required,
      sensitive: sensitive,
      defaultValue: prop['default'] is String ? prop['default'] : null,
      options: stringOptions,
    );
  }

  return ChatFormField(
    name: name,
    label: label,
    type: ChatFormFieldType.text,
    description: description,
    required: required,
    sensitive: sensitive,
    defaultValue: prop['default'] is String ? prop['default'] : null,
    minLength: prop['minLength'] is num
        ? (prop['minLength']! as num).toInt()
        : null,
    maxLength: prop['maxLength'] is num
        ? (prop['maxLength']! as num).toInt()
        : null,
  );
}

List<ChatFormOption> _extractStringOptions(Map<String, Object?> prop) {
  final oneOf = prop['oneOf'];
  if (oneOf is List<Object?>) {
    final options = _parseOptionObjects(oneOf);
    if (options.isNotEmpty) return options;
  }
  final enumValues = prop['enum'];
  if (enumValues is List<Object?>) {
    final enumNames = prop['enumNames'];
    final namesList = enumNames is List<Object?> ? enumNames : null;
    final options = <ChatFormOption>[];
    for (var i = 0; i < enumValues.length; i++) {
      final raw = enumValues[i];
      if (raw is! String) continue;
      final label =
          (namesList != null && i < namesList.length && namesList[i] is String)
          ? namesList[i]! as String
          : raw;
      options.add(ChatFormOption(value: raw, label: label));
    }
    return options;
  }
  return const <ChatFormOption>[];
}

List<ChatFormOption> _extractArrayOptions(Map<String, Object?> prop) {
  final items = prop['items'];
  if (items is! Map<String, Object?>) return const <ChatFormOption>[];
  for (final key in const ['anyOf', 'oneOf']) {
    final list = items[key];
    if (list is List<Object?>) {
      final options = _parseOptionObjects(list);
      if (options.isNotEmpty) return options;
    }
  }
  return _extractStringOptions(items);
}

List<ChatFormOption> _parseOptionObjects(List<Object?> list) {
  final options = <ChatFormOption>[];
  for (final item in list) {
    if (item is! Map<String, Object?>) continue;
    final value = item['const'];
    if (value is! String) continue;
    final title = _nonEmptyString(item['title']) ?? value;
    final description = _nonEmptyString(item['description']);
    options.add(
      ChatFormOption(value: value, label: title, description: description),
    );
  }
  return options;
}

bool _isCodexAsync(Map<String, Object?>? meta) {
  final codex = meta?['codex'];
  return codex is Map<String, Object?> && codex['delivery'] == 'async';
}

bool _isSensitiveProperty(String name, Map<String, Object?> prop) {
  if (prop['format'] == 'password') return true;
  if (prop['writeOnly'] == true) return true;
  if (prop['x-sensitive'] == true) return true;
  final meta = prop['_meta'];
  if (meta is Map<String, Object?>) {
    final codex = meta['codex'];
    if (codex is Map<String, Object?> && codex['isSecret'] == true) return true;
  }
  if (_sensitiveNamePattern.hasMatch(name)) return true;
  final title = prop['title'];
  if (title is String && _sensitiveNamePattern.hasMatch(title)) return true;
  return false;
}

ChatFormOption? _matchOption(List<ChatFormOption> options, String answer) {
  final lower = answer.toLowerCase();
  for (final option in options) {
    if (option.label.toLowerCase() == lower ||
        option.value.toLowerCase() == lower) {
      return option;
    }
  }
  return null;
}

ChatFormOption? _matchOptionByValue(
  List<ChatFormOption> options,
  String value,
) {
  for (final option in options) {
    if (option.value == value) return option;
  }
  return null;
}

String? _nonEmptyString(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

String _humanizeKey(String key) {
  final spaced = key
      .replaceAllMapped(
        RegExp('([a-z0-9])([A-Z])'),
        (m) => '${m.group(1)} ${m.group(2)}',
      )
      .replaceAll(RegExp('[_-]+'), ' ')
      .trim();
  if (spaced.isEmpty) return key;
  return '${spaced[0].toUpperCase()}${spaced.substring(1)}';
}
