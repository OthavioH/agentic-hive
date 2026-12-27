import 'dart:async';

import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Edits the text of a queued message in place of its row. Enter saves,
/// Shift+Enter adds a line and Escape cancels.
class ChatQueuedMessageEditor extends StatefulWidget {
  /// Creates a [ChatQueuedMessageEditor].
  const new({
    required this.initialText,
    required this.allowEmpty,
    required this.gone,
    required this.enabled,
    required this.onSave,
    required this.onCancel,
    super.key,
  });

  /// Text of the message when editing started.
  final String initialText;

  /// Whether the message has attachments, so it can do without text.
  final bool allowEmpty;

  /// Whether the message left the queue while it was being edited. Saving then
  /// queues the text as a new message, so what the user wrote is not lost.
  final bool gone;

  /// Whether the backend is connected.
  final bool enabled;

  /// Saves the text.
  final Future<void> Function(String text) onSave;

  /// Closes the editor without saving.
  final VoidCallback onCancel;

  @override
  State<ChatQueuedMessageEditor> createState() =>
      _ChatQueuedMessageEditorState();
}

class _ChatQueuedMessageEditorState extends State<ChatQueuedMessageEditor> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialText,
  )..addListener(() => setState(() {}));
  late final FocusNode _focusNode = FocusNode(onKeyEvent: _onKeyEvent);
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  bool get _canSave =>
      widget.enabled &&
      !_saving &&
      (_controller.text.trim().isNotEmpty ||
          (widget.allowEmpty && !widget.gone));

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || _controller.value.composing.isValid) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      widget.onCancel();
      return KeyEventResult.handled;
    }
    final isEnter =
        event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter;
    if (!isEnter || HardwareKeyboard.instance.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    unawaited(_save());
    return KeyEventResult.handled;
  }

  Future<void> _save() async {
    if (!_canSave) return;
    setState(() => _saving = true);
    await widget.onSave(_controller.text);
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: spacing.space1),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (widget.gone) ...<Widget>[
            HiveBanner(
              tone: HiveFeedbackTone.warning,
              density: HiveBannerDensity.compact,
              title: l10n.chatQueueEditorGone,
            ),
            SizedBox(height: spacing.space1),
          ],
          HiveTextArea(
            semanticLabel: l10n.chatQueueEditorLabel,
            controller: _controller,
            focusNode: _focusNode,
            minLines: 1,
            maxLines: 6,
          ),
          SizedBox(height: spacing.space1),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: <Widget>[
              HiveButton(
                label: l10n.chatQueueEditorCancel,
                variant: HiveButtonVariant.ghost,
                size: HiveButtonSize.small,
                onPressed: widget.onCancel,
              ),
              SizedBox(width: spacing.space1),
              HiveButton(
                label: widget.gone
                    ? l10n.chatQueueEditorSaveNew
                    : l10n.chatQueueEditorSave,
                variant: HiveButtonVariant.secondary,
                size: HiveButtonSize.small,
                loading: _saving,
                onPressed: _canSave || _saving
                    ? () => unawaited(_save())
                    : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
