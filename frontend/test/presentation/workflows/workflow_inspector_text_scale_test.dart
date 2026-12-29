// Not bundled by very_good test: the real Geist loaded here would leak
// into other tests' text metrics and contrast checks.
@Tags(<String>['skip_very_good_optimization'])
library;

import 'dart:async';

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/agents/agent_providers.dart';
import 'package:agentic_hive_frontend/domain/agents/agent_repository.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/workflows/controllers/workflow_editor_controller.dart';
import 'package:agentic_hive_frontend/presentation/workflows/node_visuals.dart';
import 'package:agentic_hive_frontend/presentation/workflows/widgets/workflow_inspector_panel.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final class _FakeAgentRepository implements AgentRepository {
  final StreamController<AgentsChangedPayload> _changes =
      StreamController<AgentsChangedPayload>.broadcast();

  Future<void> dispose() => _changes.close();

  @override
  Future<Result<List<AgentSummary>>> listAgents({
    DefinitionScope scope = const GlobalScope(),
  }) async => const Success<List<AgentSummary>>(<AgentSummary>[]);

  @override
  Future<Result<AgentDetail>> getAgent(
    String id, {
    DefinitionScope scope = const GlobalScope(),
  }) async => const FailureResult(NotFoundFailure('unused'));

  @override
  Future<Result<AgentDetail>> createAgent(
    CreateAgentRequest request, {
    DefinitionScope scope = const GlobalScope(),
  }) async => const FailureResult(NotFoundFailure('unused'));

  @override
  Future<Result<AgentDetail>> updateAgent(
    String id,
    UpdateAgentRequest request, {
    DefinitionScope scope = const GlobalScope(),
  }) async => const FailureResult(NotFoundFailure('unused'));

  @override
  Future<Result<void>> deleteAgent(
    String id, {
    DefinitionScope scope = const GlobalScope(),
  }) async => const Success<void>(null);

  @override
  Stream<AgentsChangedPayload> watchAgentChanges() => _changes.stream;
}

Future<void> _loadFonts() async {
  const fonts = <String, String>{
    'BricolageGrotesque':
        'assets/fonts/bricolage_grotesque/BricolageGrotesque-Variable.ttf',
    'Geist': 'assets/fonts/geist/Geist-Variable.ttf',
    'GeistMono': 'assets/fonts/geist_mono/GeistMono-Variable.ttf',
  };
  for (final entry in fonts.entries) {
    final data = rootBundle.load('packages/design_system/${entry.value}');
    final loader = FontLoader('packages/design_system/${entry.key}')
      ..addFont(data);
    await loader.load();
  }
}

void main() {
  setUpAll(_loadFonts);

  late _FakeAgentRepository agentRepo;

  setUp(() {
    agentRepo = _FakeAgentRepository();
  });

  tearDown(() async {
    await agentRepo.dispose();
  });

  testWidgets(
    'inspector action button labels do not truncate at 2x text scale',
    (tester) async {
      final now = DateTime.utc(2026, 12, 28);
      const node = WorkflowNode(
        id: 'n1',
        type: NodeTypeId.claudeCode,
        label: 'Coder',
        position: WorkflowPosition(x: 0, y: 0),
      );
      final workflow = Workflow(
        id: 'wf-1',
        name: 'Test Flow',
        nodes: const <WorkflowNode>[node],
        edges: const <WorkflowEdge>[],
        createdAt: now,
        updatedAt: now,
      );
      final state = WorkflowEditorState(
        workflow: workflow,
        savedWorkflow: workflow,
        validation: const WorkflowValidationResult(isValid: true),
        revision: 'rev-1',
        selectedNodeId: node.id,
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: ProviderContainer.test(
            overrides: [agentRepositoryProvider.overrideWithValue(agentRepo)],
          ),
          child: MaterialApp(
            theme: HiveTheme.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: NodeVisualScope(
                registry: createNodeVisualRegistry(),
                child: Scaffold(
                  body: Align(
                    alignment: Alignment.topRight,
                    child: WorkflowInspectorPanel(
                      state: state,
                      onUpdateMetadata: ({name, description}) {},
                      onUpdateNodeLabel: (_, _) {},
                      onUpdateNodeConfig: (_, _) {},
                      onChangeNodeType: (_, _) async => Success(
                        WorkflowResponse(
                          workflow: workflow,
                          validation: const WorkflowValidationResult(
                            isValid: true,
                          ),
                          revision: 'rev-1',
                        ),
                      ),
                      onToggleEntryNode: (_, {required isEntry}) {},
                      onDeleteNode: (_) {},
                      onUpdateEdge: (
                        _, {
                        sourceOutput,
                        maxRetries,
                        clearMaxRetries = false,
                      }) {},
                      onDeleteEdge: (_) {},
                      onFocusIssue: (_) {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      for (final label in <String>['Change harness', 'Delete node']) {
        final paragraph = tester.renderObject<RenderParagraph>(
          find.text(label),
        );
        expect(
          paragraph.didExceedMaxLines,
          isFalse,
          reason: '"$label" must not truncate at 2x text scale',
        );
      }
      expect(tester.takeException(), isNull);
    },
  );
}
