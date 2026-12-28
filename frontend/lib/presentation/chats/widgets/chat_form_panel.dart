import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// A form an MCP server or harness asked for, shown in place of the composer
/// (ADR 0048).
class ChatFormPanel extends StatefulWidget {
  /// Creates a [ChatFormPanel].
  const new({
    required this.event,
    required this.onSubmit,
    required this.onDismiss,
    this.busy = false,
    super.key,
  });

  /// The pending form request.
  final ChatEventFormRequested event;

  /// Called with the values keyed by field name; null disables Submit.
  final ValueChanged<Map<String, Object?>>? onSubmit;

  /// Called when the user declines the form; null disables Dismiss.
  final VoidCallback? onDismiss;

  /// Whether an answer is in flight.
  final bool busy;

  @override
  State<ChatFormPanel> createState() => _ChatFormPanelState();
}

class _ChatFormPanelState extends State<ChatFormPanel> {
  late final Map<String, TextEditingController> _text =
      <String, TextEditingController>{
        for (final field in widget.event.fields)
          if (_isTyped(field))
            field.name: TextEditingController(
              text: field.defaultValue?.toString() ?? '',
            ),
      };

  late final Map<String, Object?> _picked = <String, Object?>{
    for (final field in widget.event.fields)
      if (!_isTyped(field))
        field.name: switch (field.type) {
          ChatFormFieldType.boolean => field.defaultValue == true,
          ChatFormFieldType.multiChoice => <String>{
            ...?(field.defaultValue as List<Object?>?)?.whereType<String>(),
          },
          _ => field.defaultValue,
        },
  };

  Map<String, String> _errors = const <String, String>{};

  static bool _isTyped(ChatFormField field) => switch (field.type) {
    ChatFormFieldType.text ||
    ChatFormFieldType.number ||
    ChatFormFieldType.integer => true,
    ChatFormFieldType.boolean ||
    ChatFormFieldType.choice ||
    ChatFormFieldType.multiChoice => false,
  };

  @override
  void dispose() {
    for (final controller in _text.values) {
      controller.dispose();
    }
    super.dispose();
  }

  /// Validates the fields and returns their values, or null after showing
  /// the errors.
  Map<String, Object?>? _collect(AppLocalizations l10n) {
    final values = <String, Object?>{};
    final errors = <String, String>{};
    for (final field in widget.event.fields) {
      final name = field.name;
      switch (field.type) {
        case ChatFormFieldType.text:
          final text = _text[name]!.text;
          if (text.trim().isEmpty) {
            if (field.required) errors[name] = l10n.chatFormRequired;
          } else {
            values[name] = text;
          }
        case ChatFormFieldType.number || ChatFormFieldType.integer:
          final text = _text[name]!.text.trim();
          if (text.isEmpty) {
            if (field.required) errors[name] = l10n.chatFormRequired;
            continue;
          }
          final isInteger = field.type == ChatFormFieldType.integer;
          final number = isInteger ? int.tryParse(text) : num.tryParse(text);
          if (number == null) {
            errors[name] = isInteger
                ? l10n.chatFormInvalidInteger
                : l10n.chatFormInvalidNumber;
          } else {
            values[name] = number;
          }
        case ChatFormFieldType.boolean:
          values[name] = _picked[name];
        case ChatFormFieldType.choice:
          final choice = _picked[name];
          if (choice == null) {
            if (field.required) errors[name] = l10n.chatFormRequired;
          } else {
            values[name] = choice;
          }
        case ChatFormFieldType.multiChoice:
          final chosen = _picked[name]! as Set<String>;
          if (chosen.isEmpty) {
            if (field.required) errors[name] = l10n.chatFormRequired;
          } else {
            values[name] = chosen.toList();
          }
      }
    }
    setState(() => _errors = errors);
    return errors.isEmpty ? values : null;
  }

  String _label(ChatFormField field) =>
      field.required ? '${field.label} *' : field.label;

  Widget _field(ChatFormField field) {
    final enabled = !widget.busy;
    final error = _errors[field.name];
    final helper = field.description;
    switch (field.type) {
      case ChatFormFieldType.text ||
          ChatFormFieldType.number ||
          ChatFormFieldType.integer:
        return HiveTextField(
          key: ValueKey<String>('chat_form_field_${field.name}'),
          label: _label(field),
          controller: _text[field.name],
          helperText: helper,
          errorText: error,
          enabled: enabled,
          obscureText: field.sensitive,
        );
      case ChatFormFieldType.boolean:
        return HiveSwitch(
          key: ValueKey<String>('chat_form_field_${field.name}'),
          label: field.label,
          helperText: helper,
          value: _picked[field.name]! as bool,
          onChanged: enabled
              ? (value) => setState(() => _picked[field.name] = value)
              : null,
        );
      case ChatFormFieldType.choice:
        return HiveSelect<String>(
          key: ValueKey<String>('chat_form_field_${field.name}'),
          label: _label(field),
          helperText: helper,
          errorText: error,
          value: _picked[field.name] as String?,
          options: <HiveSelectOption<String>>[
            for (final option in field.options)
              HiveSelectOption<String>(
                value: option.value,
                label: option.label,
              ),
          ],
          onChanged: enabled
              ? (value) => setState(() => _picked[field.name] = value)
              : null,
        );
      case ChatFormFieldType.multiChoice:
        final chosen = _picked[field.name]! as Set<String>;
        return _ChoiceGroup(
          key: ValueKey<String>('chat_form_field_${field.name}'),
          label: _label(field),
          error: error ?? helper,
          isError: error != null,
          children: <Widget>[
            for (final option in field.options)
              HiveFilterChip(
                label: option.label,
                selected: chosen.contains(option.value),
                onSelected: enabled
                    ? (selected) => setState(
                        () => selected
                            ? chosen.add(option.value)
                            : chosen.remove(option.value),
                      )
                    : null,
              ),
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final colors = context.hiveColors;
    final event = widget.event;
    final onSubmit = widget.onSubmit;
    final onDismiss = widget.onDismiss;

    return HiveCard(
      key: ValueKey<String>('chat_form_panel_${event.formId}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(event.message, style: typography.title),
          if (event.description case final description?) ...<Widget>[
            SizedBox(height: spacing.space1),
            Text(
              description,
              style: typography.body.copyWith(color: colors.onSurfaceMuted),
            ),
          ],
          for (final field in event.fields) ...<Widget>[
            SizedBox(height: spacing.space3),
            _field(field),
          ],
          SizedBox(height: spacing.space3),
          Row(
            children: <Widget>[
              HiveButton(
                key: ValueKey<String>('chat_form_submit_${event.formId}'),
                label: l10n.chatSubmit,
                loading: widget.busy,
                onPressed: onSubmit == null || widget.busy
                    ? null
                    : () {
                        final values = _collect(l10n);
                        if (values != null) onSubmit(values);
                      },
              ),
              SizedBox(width: spacing.space2),
              HiveButton(
                key: ValueKey<String>('chat_form_dismiss_${event.formId}'),
                label: l10n.chatFormDismiss,
                variant: HiveButtonVariant.ghost,
                onPressed: onDismiss == null || widget.busy ? null : onDismiss,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A labelled group of filter chips with an optional message below.
class _ChoiceGroup extends StatelessWidget {
  const new({
    required this.label,
    required this.children,
    this.error,
    this.isError = false,
    super.key,
  });

  final String label;
  final String? error;
  final bool isError;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final colors = context.hiveColors;
    final message = error;
    return Semantics(
      container: true,
      label: label,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(label, style: typography.label),
          SizedBox(height: spacing.space1),
          Wrap(
            spacing: spacing.space1,
            runSpacing: spacing.space1,
            children: children,
          ),
          if (message != null) ...<Widget>[
            SizedBox(height: spacing.space1),
            Text(
              message,
              style: typography.bodySmall.copyWith(
                color: isError ? colors.danger : colors.onSurfaceMuted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
