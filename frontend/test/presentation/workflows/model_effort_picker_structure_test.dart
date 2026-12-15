import 'dart:async';

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/agents/agent_providers.dart';
import 'package:agentic_hive_frontend/data/harnesses/model_catalog_repository_impl.dart';
import 'package:agentic_hive_frontend/domain/agents/agent_repository.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/harnesses/controllers/harnesses_controller.dart';
import 'package:agentic_hive_frontend/presentation/workflows/node_visuals.dart';
import 'package:agentic_hive_frontend/presentation/workflows/widgets/node_config_forms/fallback_list_editor.dart';
import 'package:agentic_hive_frontend/presentation/workflows/widgets/node_config_forms/harness_config_form.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_model_catalog_repository.dart';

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
  }) async => const FailureResult<AgentDetail>(NotFoundFailure('unused'));

  @override
  Future<Result<AgentDetail>> createAgent(
    CreateAgentRequest request, {
    DefinitionScope scope = const GlobalScope(),
  }) async => const FailureResult<AgentDetail>(NotFoundFailure('unused'));

  @override
  Future<Result<AgentDetail>> updateAgent(
    String id,
    UpdateAgentRequest request, {
    DefinitionScope scope = const GlobalScope(),
  }) async => const FailureResult<AgentDetail>(NotFoundFailure('unused'));

  @override
  Future<Result<void>> deleteAgent(
    String id, {
    DefinitionScope scope = const GlobalScope(),
  }) async => const Success<void>(null);

  @override
  Stream<AgentsChangedPayload> watchAgentChanges() => _changes.stream;
}

WorkflowNode _nodeOf(String type, [JsonMap extra = const <String, dynamic>{}]) {
  return WorkflowNode(
    id: 'n1',
    type: type,
    label: 'N',
    config: <String, dynamic>{
      ...NodeDescriptors.of(type)!.defaultConfig(),
      ...extra,
    },
    position: const WorkflowPosition(x: 0, y: 0),
  );
}

Future<void> _pumpForm(
  WidgetTester tester, {
  required FakeModelCatalogRepository catalogRepo,
  required WorkflowNode node,
  ValueChanged<JsonMap>? onConfigChanged,
}) async {
  tester.view.physicalSize = const Size(900, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final agentRepo = _FakeAgentRepository();
  addTearDown(agentRepo.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        agentRepositoryProvider.overrideWithValue(agentRepo),
        modelCatalogRepositoryProvider.overrideWithValue(catalogRepo),
        harnessStatusByTypeIdProvider.overrideWithValue(null),
      ],
      child: NodeVisualScope(
        registry: createNodeVisualRegistry(),
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: HiveTheme.dark(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: HarnessConfigForm(
                node: node,
                onConfigChanged: onConfigChanged ?? (_) {},
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> _pumpFallback(
  WidgetTester tester, {
  required FakeModelCatalogRepository catalogRepo,
  required String nodeType,
  required List<FallbackEntry> entries,
  ValueChanged<List<FallbackEntry>>? onChanged,
}) async {
  tester.view.physicalSize = const Size(900, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        modelCatalogRepositoryProvider.overrideWithValue(catalogRepo),
        harnessStatusByTypeIdProvider.overrideWithValue(null),
      ],
      child: NodeVisualScope(
        registry: createNodeVisualRegistry(),
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: HiveTheme.dark(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: FallbackListEditor(
                nodeType: nodeType,
                entries: entries,
                onChanged: onChanged ?? (_) {},
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets(
    '1. loading state disables selects, shows live status, disables refresh',
    (tester) async {
      final completer = Completer<ModelCatalogResponse>();
      final repo = FakeModelCatalogRepository(
        pendingCompleters: <String, Completer<ModelCatalogResponse>>{
          NodeTypeId.antigravity: completer,
        },
      );

      await _pumpForm(
        tester,
        catalogRepo: repo,
        node: _nodeOf(NodeTypeId.antigravity, const <String, dynamic>{
          'model': 'saved-model',
          'effort': 'saved-effort',
        }),
      );
      await tester.pump();

      final modelSelect = tester.widget<HiveSelect<String?>>(
        find.byKey(const Key('config_harness_model')),
      );
      final effortSelect = tester.widget<HiveSelect<String?>>(
        find.byKey(const Key('config_harness_effort')),
      );
      final refreshButton = tester.widget<HiveIconButton>(
        find.byKey(const Key('config_harness_model_refresh')),
      );

      expect(modelSelect.onChanged, isNull);
      expect(effortSelect.onChanged, isNull);
      expect(modelSelect.value, 'saved-model');
      expect(effortSelect.value, 'saved-effort');
      expect(refreshButton.onPressed, isNull);

      final statusFinder = find.byKey(const Key('config_harness_model_status'));
      expect(statusFinder, findsOneWidget);
      expect(
        find.descendant(
          of: statusFinder,
          matching: find.text('Reading models from Antigravity…'),
        ),
        findsOneWidget,
      );
      final semantics = tester.getSemantics(statusFinder);
      expect(semantics.flagsCollection.isLiveRegion, isTrue);

      completer.complete(
        FakeModelCatalogRepository.defaultResponses()[NodeTypeId.antigravity]!,
      );
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    '2. success default shows Harness default + catalog options and default '
    'levels',
    (tester) async {
      final repo = FakeModelCatalogRepository();

      await _pumpForm(
        tester,
        catalogRepo: repo,
        node: _nodeOf(NodeTypeId.antigravity),
      );
      await tester.pumpAndSettle();

      final modelSelect = tester.widget<HiveSelect<String?>>(
        find.byKey(const Key('config_harness_model')),
      );
      expect(modelSelect.options.map((o) => o.label).toList(), <String>[
        'Harness default',
        'Gemini 4 Neon',
        'Gemini 4 Hydrogen',
        'Agy Orchestrator',
      ]);
      expect(modelSelect.value, isNull);

      final effortSelect = tester.widget<HiveSelect<String?>>(
        find.byKey(const Key('config_harness_effort')),
      );
      expect(effortSelect.options.map((o) => o.label).toList(), <String>[
        'Harness default',
        'Low',
        'Medium',
        'High',
      ]);
      expect(effortSelect.value, isNull);
    },
  );

  testWidgets(
    '3. picking model clears incompatible effort and keeps compatible effort',
    (tester) async {
      final repo = FakeModelCatalogRepository();
      final emitted = <JsonMap>[];

      await _pumpForm(
        tester,
        catalogRepo: repo,
        node: _nodeOf(NodeTypeId.antigravity, const <String, dynamic>{
          'model': 'gemini-4-neon',
          'effort': 'high',
        }),
        onConfigChanged: emitted.add,
      );
      await tester.pumpAndSettle();

      // Pick gemini-4-hydrogen (only has low/medium): high must be cleared.
      await tester.tap(find.byKey(const Key('config_harness_model')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gemini 4 Hydrogen').last);
      await tester.pumpAndSettle();

      expect(emitted.last['model'], 'gemini-4-hydrogen');
      expect(emitted.last['effort'], isNull);

      // Pick low effort, then switch back to gemini-4-neon (supports low).
      await tester.tap(find.byKey(const Key('config_harness_effort')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Low').last);
      await tester.pumpAndSettle();

      expect(emitted.last['model'], 'gemini-4-hydrogen');
      expect(emitted.last['effort'], 'low');

      await tester.tap(find.byKey(const Key('config_harness_model')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gemini 4 Neon').last);
      await tester.pumpAndSettle();

      expect(emitted.last['model'], 'gemini-4-neon');
      expect(emitted.last['effort'], 'low');
    },
  );

  testWidgets('4. orchestrator model disables effort with no-levels helper', (
    tester,
  ) async {
    final repo = FakeModelCatalogRepository();
    final emitted = <JsonMap>[];

    await _pumpForm(
      tester,
      catalogRepo: repo,
      node: _nodeOf(NodeTypeId.antigravity, const <String, dynamic>{
        'model': 'gemini-4-neon',
        'effort': 'high',
      }),
      onConfigChanged: emitted.add,
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('config_harness_model')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Agy Orchestrator').last);
    await tester.pumpAndSettle();

    expect(emitted.last['model'], 'agy-orchestrator');
    expect(emitted.last['effort'], isNull);

    final effortSelect = tester.widget<HiveSelect<String?>>(
      find.byKey(const Key('config_harness_effort')),
    );
    expect(effortSelect.onChanged, isNull);
    expect(effortSelect.helperText, 'This model has no effort levels.');
  });

  testWidgets('5. not-offered values render warning without emitting on open', (
    tester,
  ) async {
    final repo = FakeModelCatalogRepository();
    final emitted = <JsonMap>[];

    await _pumpForm(
      tester,
      catalogRepo: repo,
      node: _nodeOf(NodeTypeId.antigravity, const <String, dynamic>{
        'model': 'gemini-3-old',
        'effort': 'ultra',
      }),
      onConfigChanged: emitted.add,
    );
    await tester.pumpAndSettle();

    // AC3: opening never changes the workflow.
    expect(emitted, isEmpty);

    final modelSelect = tester.widget<HiveSelect<String?>>(
      find.byKey(const Key('config_harness_model')),
    );
    final effortSelect = tester.widget<HiveSelect<String?>>(
      find.byKey(const Key('config_harness_effort')),
    );

    expect(modelSelect.value, 'gemini-3-old');
    expect(
      modelSelect.errorText,
      'gemini-3-old is not offered by this harness. '
      'It will fail at run time; pick another value.',
    );
    expect(
      modelSelect.options.any(
        (o) =>
            o.value == 'gemini-3-old' &&
            o.label == 'gemini-3-old (not offered by this harness)' &&
            o.icon == HiveIcons.alert,
      ),
      isTrue,
    );

    expect(effortSelect.value, 'ultra');
    expect(
      effortSelect.errorText,
      'ultra is not offered by this harness. '
      'It will be ignored at run time; pick another value.',
    );
    expect(effortSelect.onChanged, isNotNull);

    // Picking another model replaces both.
    await tester.tap(find.byKey(const Key('config_harness_model')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gemini 4 Neon').last);
    await tester.pumpAndSettle();

    expect(emitted.single['model'], 'gemini-4-neon');
    expect(emitted.single['effort'], isNull);
  });

  testWidgets(
    '6. no-catalog states show free-text fields, exact copy, and emit on edit',
    (tester) async {
      final cases =
          <
            ({
              ModelCatalogResponse? response,
              Failure? failure,
              String expectedCopy,
            })
          >[
            (
              response: const ModelCatalogResponse.unavailable(
                nodeType: NodeTypeId.antigravity,
                reason: ModelCatalogUnavailableReason.adapterMissing,
              ),
              failure: null,
              expectedCopy:
                  "Antigravity can't share its model list right now. Type the "
                  'model and effort.',
            ),
            (
              response: const ModelCatalogResponse.unavailable(
                nodeType: NodeTypeId.antigravity,
                reason: ModelCatalogUnavailableReason.notSignedIn,
              ),
              failure: null,
              expectedCopy:
                  'Model list unavailable: sign in to Antigravity, '
                  'then refresh.',
            ),
            (
              response: const ModelCatalogResponse.unavailable(
                nodeType: NodeTypeId.antigravity,
                reason: ModelCatalogUnavailableReason.probeFailed,
                message:
                    '  Antigravity did not answer within 60 seconds. Refresh '
                    'to try again.  ',
              ),
              failure: null,
              expectedCopy:
                  'Antigravity did not answer within 60 seconds. Refresh to '
                  'try again.',
            ),
            (
              response: const ModelCatalogResponse.unavailable(
                nodeType: NodeTypeId.antigravity,
                reason: ModelCatalogUnavailableReason.probeFailed,
              ),
              failure: null,
              expectedCopy:
                  'The Antigravity model list is unavailable right now. '
                  'Refresh to try again, or type the model and effort.',
            ),
            (
              response: const ModelCatalogResponse.unavailable(
                nodeType: NodeTypeId.antigravity,
                reason: ModelCatalogUnavailableReason.empty,
              ),
              failure: null,
              expectedCopy:
                  'Antigravity reported no models. Type the model and effort.',
            ),
            (
              response: const ModelCatalogResponse.available(
                catalog: ModelCatalog(
                  nodeType: NodeTypeId.antigravity,
                  models: <CatalogModel>[],
                ),
              ),
              failure: null,
              expectedCopy:
                  'Antigravity reported no models. Type the model and effort.',
            ),
            (
              response: null,
              failure: const NetworkFailure('Backend disconnected'),
              expectedCopy:
                  'The Antigravity model list is unavailable right now. '
                  'Refresh to try again, or type the model and effort.',
            ),
          ];

      for (final testCase in cases) {
        final emitted = <JsonMap>[];
        final repo = FakeModelCatalogRepository(
          responses: testCase.response != null
              ? <String, ModelCatalogResponse>{
                  NodeTypeId.antigravity: testCase.response!,
                }
              : null,
          failure: testCase.failure,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await _pumpForm(
          tester,
          catalogRepo: repo,
          node: _nodeOf(NodeTypeId.antigravity),
          onConfigChanged: emitted.add,
        );
        await tester.pumpAndSettle();

        expect(find.byType(HiveTextField), findsWidgets);
        expect(
          find.descendant(
            of: find.byKey(const Key('config_harness_model_unavailable')),
            matching: find.text(testCase.expectedCopy),
          ),
          findsOneWidget,
        );

        await tester.enterText(
          find.byKey(const Key('config_harness_model')),
          'custom-model',
        );
        await tester.pump();
        expect(emitted.last['model'], 'custom-model');
      }
    },
  );

  testWidgets(
    '7. refresh calls repo with refresh=true, keeps selects enabled during '
    'refetch, disables refresh',
    (tester) async {
      final repo = FakeModelCatalogRepository();

      await _pumpForm(
        tester,
        catalogRepo: repo,
        node: _nodeOf(NodeTypeId.antigravity),
      );
      await tester.pumpAndSettle();

      expect(repo.calls, <(String, bool)>[(NodeTypeId.antigravity, false)]);

      final refreshCompleter = Completer<ModelCatalogResponse>();
      repo.pendingCompleters[NodeTypeId.antigravity] = refreshCompleter;

      await tester.tap(find.byKey(const Key('config_harness_model_refresh')));
      await tester.pump();

      expect(repo.calls, <(String, bool)>[
        (NodeTypeId.antigravity, false),
        (NodeTypeId.antigravity, true),
      ]);

      final modelSelectDuring = tester.widget<HiveSelect<String?>>(
        find.byKey(const Key('config_harness_model')),
      );
      final refreshDuring = tester.widget<HiveIconButton>(
        find.byKey(const Key('config_harness_model_refresh')),
      );
      expect(modelSelectDuring.onChanged, isNotNull);
      expect(refreshDuring.onPressed, isNull);
      expect(find.text('Updating models…'), findsOneWidget);

      refreshCompleter.complete(
        FakeModelCatalogRepository.defaultResponses()[NodeTypeId.antigravity]!,
      );
      await tester.pumpAndSettle();

      final modelSelectAfter = tester.widget<HiveSelect<String?>>(
        find.byKey(const Key('config_harness_model')),
      );
      expect(modelSelectAfter.onChanged, isNotNull);
    },
  );

  testWidgets(
    '8. form plus two antigravity fallback rows share one catalog fetch',
    (tester) async {
      final repo = FakeModelCatalogRepository();
      await _pumpForm(
        tester,
        catalogRepo: repo,
        node: _nodeOf(NodeTypeId.antigravity, <String, dynamic>{
          'fallback': <JsonMap>[
            const FallbackEntry(harness: NodeTypeId.antigravity).toJson(),
            const FallbackEntry(harness: NodeTypeId.antigravity).toJson(),
          ],
        }),
      );
      await tester.pumpAndSettle();

      expect(repo.calls.where((c) => c.$1 == NodeTypeId.antigravity).length, 1);
    },
  );

  testWidgets(
    '9. gemini_cli form and fallback row keep free-text model with zero repo '
    'calls',
    (tester) async {
      final repo = FakeModelCatalogRepository();
      await _pumpForm(
        tester,
        catalogRepo: repo,
        node: _nodeOf(NodeTypeId.geminiCli),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('config_harness_model')), findsOneWidget);
      expect(find.byType(HiveTextField), findsWidgets);
      expect(find.byKey(const Key('config_harness_effort')), findsNothing);
      expect(repo.calls, isEmpty);

      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpFallback(
        tester,
        catalogRepo: repo,
        nodeType: NodeTypeId.antigravity,
        entries: const <FallbackEntry>[
          FallbackEntry(harness: NodeTypeId.geminiCli),
        ],
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('config_fallback_0_model')), findsOneWidget);
      expect(find.byKey(const Key('config_fallback_0_effort')), findsNothing);
      expect(repo.calls, isEmpty);
    },
  );

  testWidgets('10. keyboard focus order and selection via Enter/arrows/Esc', (
    tester,
  ) async {
    final repo = FakeModelCatalogRepository();
    final emitted = <JsonMap>[];

    await _pumpForm(
      tester,
      catalogRepo: repo,
      node: _nodeOf(NodeTypeId.antigravity),
      onConfigChanged: emitted.add,
    );
    await tester.pumpAndSettle();

    // Focus the Model select trigger.
    final modelFinder = find.byKey(const Key('config_harness_model'));
    await tester.ensureVisible(modelFinder);
    Focus.of(
      tester.element(
        find.descendant(of: modelFinder, matching: find.byType(Text)).first,
      ),
    ).requestFocus();
    await tester.pump();

    // Open with Enter, close with Escape, then reopen and pick with Enter.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(emitted, isEmpty);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(emitted.last['model'], 'gemini-4-neon');

    // Tab moves to Effort select.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final effortFinder = find.byKey(const Key('config_harness_effort'));
    expect(
      Focus.of(
        tester.element(
          find.descendant(of: effortFinder, matching: find.byType(Text)).first,
        ),
      ).hasFocus,
      isTrue,
    );

    // Tab moves to refresh button.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final refreshFinder = find.byKey(const Key('config_harness_model_refresh'));
    expect(
      Focus.of(
        tester.element(
          find.descendant(of: refreshFinder, matching: find.byType(HiveIcon)),
        ),
      ).hasFocus,
      isTrue,
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(repo.calls.last, (NodeTypeId.antigravity, true));
  });

  testWidgets('11. semantics labels on refresh button and selects', (
    tester,
  ) async {
    final repo = FakeModelCatalogRepository();
    await _pumpForm(
      tester,
      catalogRepo: repo,
      node: _nodeOf(NodeTypeId.antigravity),
    );
    await tester.pumpAndSettle();

    expect(
      find.bySemanticsLabel('Refresh model list for Antigravity'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Model'), findsOneWidget);
    expect(find.bySemanticsLabel('Effort'), findsOneWidget);
  });

  group('long model names at minimum window', () {
    const longId = 'claude-opus-5-5-thinking-extended';
    const longLabel = 'Claude Opus 5.5 (Thinking) extended context preview';
    const longCatalog = ModelCatalog(
      nodeType: NodeTypeId.claudeCode,
      defaultModelId: 'claude-opus-5-5-thinking',
      models: <CatalogModel>[
        CatalogModel(
          id: 'claude-opus-5-5-thinking',
          label: 'Claude Opus 5.5 (Thinking)',
        ),
        CatalogModel(id: longId, label: longLabel),
      ],
    );

    for (final surface in <String>['harness', 'fallback']) {
      for (final scale in <double>[1, 1.5]) {
        testWidgets('$surface at 1280x720 textScale $scale', (tester) async {
          tester.view.physicalSize = const Size(1280, 720);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          final repo = FakeModelCatalogRepository(
            responses: <String, ModelCatalogResponse>{
              NodeTypeId.claudeCode: const ModelCatalogResponse.available(
                catalog: longCatalog,
              ),
            },
          );
          final agentRepo = _FakeAgentRepository();
          addTearDown(agentRepo.dispose);

          final keyPrefix = surface == 'harness'
              ? 'config_harness'
              : 'config_fallback_0';

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                agentRepositoryProvider.overrideWithValue(agentRepo),
                modelCatalogRepositoryProvider.overrideWithValue(repo),
                harnessStatusByTypeIdProvider.overrideWithValue(null),
              ],
              child: NodeVisualScope(
                registry: createNodeVisualRegistry(),
                child: MaterialApp(
                  localizationsDelegates:
                      AppLocalizations.localizationsDelegates,
                  supportedLocales: AppLocalizations.supportedLocales,
                  theme: HiveTheme.dark(),
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: TextScaler.linear(scale)),
                    child: child!,
                  ),
                  home: Scaffold(
                    body: Align(
                      alignment: Alignment.topRight,
                      child: SizedBox(
                        width: HiveSpacing.standard.space8 * 5,
                        child: SingleChildScrollView(
                          child: surface == 'harness'
                              ? HarnessConfigForm(
                                  node: _nodeOf(
                                    NodeTypeId.claudeCode,
                                    const <String, dynamic>{'model': longId},
                                  ),
                                  onConfigChanged: (_) {},
                                )
                              : FallbackListEditor(
                                  nodeType: NodeTypeId.antigravity,
                                  entries: const <FallbackEntry>[
                                    FallbackEntry(
                                      harness: NodeTypeId.claudeCode,
                                      model: longId,
                                    ),
                                  ],
                                  onChanged: (_) {},
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final modelKey = Key('${keyPrefix}_model');
          await tester.ensureVisible(find.byKey(modelKey));
          await tester.pumpAndSettle();

          final closedText = tester.widget<Text>(
            find.descendant(
              of: find.byKey(modelKey),
              matching: find.text(longLabel),
            ),
          );
          expect(closedText.maxLines, 1);
          expect(closedText.overflow, TextOverflow.ellipsis);

          await tester.tap(find.byKey(modelKey));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final shortRender = tester.renderObject<RenderParagraph>(
            find.text('Harness default').last,
          );
          final longRender = tester.renderObject<RenderParagraph>(
            find.text(longLabel).last,
          );
          expect(longRender.size.height, greaterThan(shortRender.size.height));

          final menuPanel = find.ancestor(
            of: find.text(longLabel).last,
            matching: find.byType(Material),
          );
          final menuRect = tester.getRect(menuPanel.first);
          expect(menuRect.right, lessThanOrEqualTo(1280.0));
          expect(menuRect.left, greaterThanOrEqualTo(0.0));
        });
      }
    }

    testWidgets(
      'updating state keeps selects enabled and shows Updating models… status',
      (tester) async {
        final repo = FakeModelCatalogRepository(
          responses: <String, ModelCatalogResponse>{
            NodeTypeId.claudeCode: const ModelCatalogResponse.available(
              stale: true,
              refreshing: true,
              catalog: ModelCatalog(
                nodeType: NodeTypeId.claudeCode,
                defaultModelId: 'claude-sonnet-4-6',
                models: <CatalogModel>[
                  CatalogModel(
                    id: 'claude-sonnet-4-6',
                    label: 'Claude Sonnet 4.6',
                    levels: <EffortLevel>[EffortLevel(id: 'low', label: 'Low')],
                  ),
                ],
              ),
            ),
          },
        );
        String? pickedModel;
        await _pumpForm(
          tester,
          catalogRepo: repo,
          node: _nodeOf(NodeTypeId.claudeCode),
          onConfigChanged: (cfg) => pickedModel = cfg['model'] as String?,
        );
        await tester.pump();
        await tester.pump();
        await tester.pump(HiveMotionTokens.standard.short);

        expect(find.text('Updating models…'), findsOneWidget);

        // Select remains usable while updating.
        await tester.tap(find.byKey(const Key('config_harness_model')));
        await tester.pump();
        await tester.pump(HiveMotionTokens.standard.short);
        await tester.tap(find.text('Claude Sonnet 4.6').last);
        await tester.pump();
        expect(pickedModel, 'claude-sonnet-4-6');
      },
    );

    testWidgets(
      'unknown levels shows loading status while efforts load, then levels, '
      'and free text on failure',
      (tester) async {
        final completer = Completer<ModelEffortsResponse>();
        final repo = FakeModelCatalogRepository(
          responses: <String, ModelCatalogResponse>{
            NodeTypeId.codex: const ModelCatalogResponse.available(
              catalog: ModelCatalog(
                nodeType: NodeTypeId.codex,
                defaultModelId: 'gpt-5',
                models: <CatalogModel>[
                  CatalogModel(id: 'gpt-5', label: 'GPT-5', levelsKnown: false),
                ],
              ),
            ),
          },
          effortsCompleters:
              <(String, String), Completer<ModelEffortsResponse>>{
                (NodeTypeId.codex, 'gpt-5'): completer,
              },
        );
        await _pumpForm(
          tester,
          catalogRepo: repo,
          node: _nodeOf(NodeTypeId.codex, const <String, dynamic>{
            'model': 'gpt-5',
          }),
        );
        await tester.pump();
        await tester.pump();
        await tester.pump(HiveMotionTokens.standard.short);

        expect(
          find.byKey(const Key('config_harness_model_status')),
          findsOneWidget,
        );
        expect(repo.effortsCalls, <(String, String)>[
          (NodeTypeId.codex, 'gpt-5'),
        ]);

        completer.complete(
          const ModelEffortsResponse.unavailable(
            nodeType: NodeTypeId.codex,
            modelId: 'gpt-5',
            reason: ModelCatalogUnavailableReason.probeFailed,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('config_harness_effort')), findsOneWidget);
        expect(
          tester.widget(find.byKey(const Key('config_harness_effort'))),
          isA<HiveTextField>(),
        );
        expect(
          find.byKey(const Key('config_harness_model_unavailable')),
          findsOneWidget,
        );
      },
    );
  });
}
