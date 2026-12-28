import 'package:design_system/design_system.dart';
import 'package:hive_widgetbook/src/showcase.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgetbook/widgetbook.dart';

/// `HiveTaskList`: collapsed, expanded, all completed, long text, and short
/// space.
WidgetbookComponent taskListComponent() {
  return WidgetbookComponent(
    name: 'HiveTaskList',
    useCases: <WidgetbookUseCase>[
      WidgetbookUseCase(
        name: 'Task list · Interactive',
        builder: (context) => const UseCaseFrame(
          child: HiveTaskList(
            currentTask: 'Patch cancellation handling in scheduler',
            currentStatus: HiveTaskStatus.inProgress,
            progress: '1/3',
            items: _sampleItems,
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Task list · Expanded',
        builder: (context) => const UseCaseFrame(
          child: HiveTaskList(
            currentTask: 'Patch cancellation handling in scheduler',
            currentStatus: HiveTaskStatus.inProgress,
            progress: '1/3',
            items: _sampleItems,
            initiallyExpanded: true,
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Task list · All completed',
        builder: (context) => const UseCaseFrame(
          child: HiveTaskList(
            currentTask: 'Run scheduler and cancellation tests',
            currentStatus: HiveTaskStatus.completed,
            progress: '3/3',
            items: <HiveTaskItem>[
              HiveTaskItem(
                text: 'Inspect scheduler loop and exit path',
                status: HiveTaskStatus.completed,
                statusLabel: 'Completed',
              ),
              HiveTaskItem(
                text: 'Patch cancellation handling in scheduler',
                status: HiveTaskStatus.completed,
                statusLabel: 'Completed',
              ),
              HiveTaskItem(
                text: 'Run scheduler and cancellation tests',
                status: HiveTaskStatus.completed,
                statusLabel: 'Completed',
              ),
            ],
            initiallyExpanded: true,
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Task list · Long task text',
        builder: (context) => const UseCaseFrame(
          child: HiveTaskList(
            currentTask:
                'Verify every platform-specific process-tree cancellation '
                'handler on Windows and Linux before updating the test suite',
            currentStatus: HiveTaskStatus.inProgress,
            progress: '1/2',
            items: <HiveTaskItem>[
              HiveTaskItem(
                text: 'Review process tree teardown logs',
                status: HiveTaskStatus.completed,
                statusLabel: 'Completed',
              ),
              HiveTaskItem(
                text:
                    'Verify every platform-specific process-tree cancellation '
                    'handler on Windows and Linux before updating the test '
                    'suite',
                status: HiveTaskStatus.inProgress,
                statusLabel: 'In progress',
              ),
            ],
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Task list · Short space',
        builder: (context) => UseCaseFrame(
          child: SizedBox(
            height: context.hiveSpacing.space8 * 2,
            child: const HiveTaskList(
              currentTask: 'Patch cancellation handling in scheduler',
              currentStatus: HiveTaskStatus.inProgress,
              progress: '2/6',
              initiallyExpanded: true,
              items: <HiveTaskItem>[
                HiveTaskItem(
                  text: 'Inspect scheduler loop',
                  status: HiveTaskStatus.completed,
                  statusLabel: 'Completed',
                ),
                HiveTaskItem(
                  text: 'Read cancellation tests',
                  status: HiveTaskStatus.completed,
                  statusLabel: 'Completed',
                ),
                HiveTaskItem(
                  text: 'Patch cancellation handling in scheduler',
                  status: HiveTaskStatus.inProgress,
                  statusLabel: 'In progress',
                ),
                HiveTaskItem(
                  text: 'Update backend integration test',
                  status: HiveTaskStatus.pending,
                  statusLabel: 'Pending',
                ),
                HiveTaskItem(
                  text: 'Run analyzer and formatter',
                  status: HiveTaskStatus.pending,
                  statusLabel: 'Pending',
                ),
                HiveTaskItem(
                  text: 'Summarize changes',
                  status: HiveTaskStatus.pending,
                  statusLabel: 'Pending',
                ),
              ],
            ),
          ),
        ),
      ),
    ],
  );
}

const List<HiveTaskItem> _sampleItems = <HiveTaskItem>[
  HiveTaskItem(
    text: 'Inspect scheduler loop and exit path',
    status: HiveTaskStatus.completed,
    statusLabel: 'Completed',
  ),
  HiveTaskItem(
    text: 'Patch cancellation handling in scheduler',
    status: HiveTaskStatus.inProgress,
    statusLabel: 'In progress',
  ),
  HiveTaskItem(
    text: 'Run scheduler and cancellation tests',
    status: HiveTaskStatus.pending,
    statusLabel: 'Pending',
  ),
];
