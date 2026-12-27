import 'package:design_system/design_system.dart';
import 'package:hive_widgetbook/src/showcase.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgetbook/widgetbook.dart';

void _noop() {}

/// `HiveMessageQueue`: interactive, paused, one message, short space and
/// disabled.
WidgetbookComponent messageQueueComponent() {
  return WidgetbookComponent(
    name: 'HiveMessageQueue',
    useCases: <WidgetbookUseCase>[
      WidgetbookUseCase(
        name: 'Queue · Interactive',
        builder: (context) => const UseCaseFrame(child: _InteractiveQueue()),
      ),
      WidgetbookUseCase(
        name: 'Queue · Paused',
        builder: (context) => UseCaseFrame(
          child: HiveMessageQueue(
            title: '2 queued messages',
            notice: 'Paused because you stopped the turn.',
            action: const HiveButton(
              label: 'Resume',
              icon: HiveIcons.play,
              variant: HiveButtonVariant.secondary,
              size: HiveButtonSize.small,
              onPressed: _noop,
            ),
            children: _rows(_samples.take(2).toList()),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Queue · One message',
        builder: (context) => UseCaseFrame(
          child: HiveMessageQueue(
            title: '1 queued message',
            children: _rows(_samples.take(1).toList()),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Queue · Short space',
        builder: (context) => UseCaseFrame(
          child: SizedBox(
            height: context.hiveSpacing.space8 * 2,
            child: HiveMessageQueue(
              title: '3 queued messages',
              children: _rows(_samples),
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Queue · Disabled',
        builder: (context) => const UseCaseFrame(
          child: HiveMessageQueue(
            title: '1 queued message',
            children: <Widget>[
              HiveQueuedMessage(
                position: 1,
                text: 'Open the pull request.',
                labels: _labels,
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

const List<(String, String?)> _samples = <(String, String?)>[
  ('Then run the affected tests and fix what fails.', null),
  (
    'Compare the result with the mockup, and list every difference in '
        'spacing, color and type before you change any of the widgets.',
    'login-mockup.png, spec.md',
  ),
  ('Open the pull request.', null),
];

const HiveQueuedMessageLabels _labels = HiveQueuedMessageLabels(
  edit: 'Edit message',
  moveUp: 'Move message up',
  moveDown: 'Move message down',
  remove: 'Remove message',
);

List<Widget> _rows(
  List<(String, String?)> messages, {
  void Function(int index, int delta)? onMove,
  ValueChanged<int>? onRemove,
}) => <Widget>[
  for (final (index, (text, attachments)) in messages.indexed)
    HiveQueuedMessage(
      key: ValueKey<String>(text),
      position: index + 1,
      text: text,
      attachments: attachments,
      labels: _labels,
      onEdit: _noop,
      onMoveUp: index == 0 ? null : () => onMove?.call(index, -1),
      onMoveDown: index == messages.length - 1
          ? null
          : () => onMove?.call(index, 1),
      onRemove: () => onRemove?.call(index),
    ),
];

class _InteractiveQueue extends StatefulWidget {
  const new();

  @override
  State<_InteractiveQueue> createState() => _InteractiveQueueState();
}

class _InteractiveQueueState extends State<_InteractiveQueue> {
  final List<(String, String?)> _messages = <(String, String?)>[..._samples];

  @override
  Widget build(BuildContext context) => HiveMessageQueue(
    title: '${_messages.length} queued messages',
    children: _rows(
      _messages,
      onMove: (index, delta) => setState(
        () => _messages.insert(index + delta, _messages.removeAt(index)),
      ),
      onRemove: (index) => setState(() => _messages.removeAt(index)),
    ),
  );
}
