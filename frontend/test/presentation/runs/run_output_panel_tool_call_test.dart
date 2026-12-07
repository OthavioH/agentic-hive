import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/runs/controllers/run_detail_controller.dart';
import 'package:agentic_hive_frontend/presentation/runs/widgets/run_output_panel.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('RunOutputPanel expands tool call to show paths and Edit diff', (
    tester,
  ) async {
    final now = DateTime.utc(2026, 12, 7, 10);
    final run = Run(
      id: 'r1',
      workflowId: 'wf1',
      workflowName: 'Test WF',
      workspaceId: 'ws1',
      status: RunStatus.running,
      workspaceRoot: '/tmp/ws1',
      startedAt: now,
      workflowDefinition: Workflow(
        id: 'wf1',
        name: 'Test WF',
        entryNodeId: 'n1',
        createdAt: now,
        updatedAt: now,
        nodes: const <WorkflowNode>[
          WorkflowNode(
            id: 'n1',
            type: NodeTypeId.claudeCode,
            label: 'Claude',
            position: WorkflowPosition(x: 0, y: 0),
          ),
        ],
        edges: const <WorkflowEdge>[],
      ),
    );

    final state = RunDetailState(
      run: run,
      events: const <RunEvent>[],
      checkpoints: const <Checkpoint>[],
      activeNodeId: 'n1',
      inspectedNodeId: 'n1',
      availableAttempts: const <int>[1],
      selectedAttempt: 1,
      transcriptEntries: const <TranscriptEntry>[
        TranscriptToolCall(
          id: 'tc1',
          firstOffset: 0,
          lastOffset: 1,
          name: 'Edit',
          input: <String, Object?>{
            'file_path': 'lib/app.dart',
            'old_string': 'oldLine()',
            'new_string': 'newLine()',
          },
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: HiveTheme.dark(),
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SizedBox(
              width: HiveSpacing.standard.space8 * 28,
              height: HiveSpacing.standard.space8 * 18,
              child: RunOutputPanel(runId: 'r1', detailState: state),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('lib/app.dart'), findsNothing);

    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();

    expect(find.text('lib/app.dart'), findsWidgets);
    expect(find.textContaining('- oldLine()'), findsOneWidget);
    expect(find.textContaining('+ newLine()'), findsOneWidget);
  });

  testWidgets('RunOutputPanel expands tool call via keyboard Enter', (
    tester,
  ) async {
    final now = DateTime.utc(2026, 12, 7, 10);
    final run = Run(
      id: 'r1',
      workflowId: 'wf1',
      workflowName: 'Test WF',
      workspaceId: 'ws1',
      status: RunStatus.running,
      workspaceRoot: '/tmp/ws1',
      startedAt: now,
      workflowDefinition: Workflow(
        id: 'wf1',
        name: 'Test WF',
        entryNodeId: 'n1',
        createdAt: now,
        updatedAt: now,
        nodes: const <WorkflowNode>[
          WorkflowNode(
            id: 'n1',
            type: NodeTypeId.claudeCode,
            label: 'Claude',
            position: WorkflowPosition(x: 0, y: 0),
          ),
        ],
        edges: const <WorkflowEdge>[],
      ),
    );

    final state = RunDetailState(
      run: run,
      events: const <RunEvent>[],
      checkpoints: const <Checkpoint>[],
      activeNodeId: 'n1',
      inspectedNodeId: 'n1',
      availableAttempts: const <int>[1],
      selectedAttempt: 1,
      transcriptEntries: const <TranscriptEntry>[
        TranscriptToolCall(
          id: 'tc1',
          firstOffset: 0,
          lastOffset: 1,
          name: 'Edit',
          input: <String, Object?>{
            'file_path': 'lib/app.dart',
            'old_string': 'oldLine()',
            'new_string': 'newLine()',
          },
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: HiveTheme.dark(),
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SizedBox(
              width: HiveSpacing.standard.space8 * 28,
              height: HiveSpacing.standard.space8 * 18,
              child: RunOutputPanel(runId: 'r1', detailState: state),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Focus.of(tester.element(find.text('Edit'))).requestFocus();
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(find.textContaining('- oldLine()'), findsOneWidget);
    expect(find.textContaining('+ newLine()'), findsOneWidget);
  });
}
