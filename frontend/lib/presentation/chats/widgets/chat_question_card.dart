import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Inline card rendering a pending [ChatEventQuestionRequested].
class ChatQuestionCard extends StatefulWidget {
  /// Creates a [ChatQuestionCard].
  const new({required this.event, super.key});

  /// Question request payload from the harness.
  final ChatEventQuestionRequested event;

  @override
  State<ChatQuestionCard> createState() => _ChatQuestionCardState();
}

class _ChatQuestionCardState extends State<ChatQuestionCard> {
  late final List<TextEditingController> _controllers = <TextEditingController>[
    for (var i = 0; i < widget.event.questions.length; i++)
      TextEditingController(),
  ];

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;

    return HiveCard(
      key: ValueKey<String>('chat_question_card_${widget.event.questionId}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(l10n.chatQuestionFromAgent, style: typography.title),
          for (var i = 0; i < widget.event.questions.length; i++) ...<Widget>[
            SizedBox(height: spacing.space2),
            Text(widget.event.questions[i].question, style: typography.body),
            if (widget.event.questions[i].suggestions.isNotEmpty) ...<Widget>[
              SizedBox(height: spacing.space1),
              Wrap(
                spacing: spacing.space1,
                runSpacing: spacing.space1,
                children: <Widget>[
                  for (final suggestion
                      in widget.event.questions[i].suggestions)
                    HiveSuggestionButton(
                      label: suggestion,
                      onPressed: () {
                        _controllers[i].text = suggestion;
                      },
                    ),
                ],
              ),
            ],
            SizedBox(height: spacing.space1),
            HiveTextArea(
              controller: _controllers[i],
              semanticLabel: widget.event.questions[i].question,
              minLines: 2,
              maxLines: 4,
            ),
          ],
          SizedBox(height: spacing.space2),
          Align(
            alignment: Alignment.centerLeft,
            child: HiveButton(
              key: ValueKey<String>(
                'chat_question_submit_${widget.event.questionId}',
              ),
              label: l10n.chatSubmit,
              // shortcut: answer endpoints land in #506
              onPressed: null,
            ),
          ),
        ],
      ),
    );
  }
}
