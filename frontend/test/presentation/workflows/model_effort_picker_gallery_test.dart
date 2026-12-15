@Tags(<String>['skip_very_good_optimization'])
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/agents/agent_providers.dart';
import 'package:agentic_hive_frontend/data/harnesses/model_catalog_repository_impl.dart';
import 'package:agentic_hive_frontend/domain/agents/agent_repository.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/harnesses/controllers/harnesses_controller.dart';
import 'package:agentic_hive_frontend/presentation/workflows/controllers/workflow_editor_controller.dart';
import 'package:agentic_hive_frontend/presentation/workflows/node_visuals.dart';
import 'package:agentic_hive_frontend/presentation/workflows/widgets/workflow_inspector_panel.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../support/fake_model_catalog_repository.dart';

const String _captureDir = String.fromEnvironment('HIVE_CAPTURE_DIR');

final class _FakeAgentRepository implements AgentRepository {
  final StreamController<AgentsChangedPayload> _changes =
      StreamController<AgentsChangedPayload>.broadcast();

  Future<void> dispose() => _changes.close();

  @override
  Future<Result<List<AgentSummary>>> listAgents({
    DefinitionScope scope = const GlobalScope(),
  }) async => Success<List<AgentSummary>>(<AgentSummary>[
    AgentSummary(
      id: 'code-reviewer',
      name: 'Code Reviewer',
      contentHash: 'h1',
      updatedAt: DateTime.utc(2026, 11, 21),
    ),
  ]);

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

Future<void> _loadFonts() async {
  const fonts = <String, String>{
    'BricolageGrotesque':
        'assets/fonts/bricolage_grotesque/BricolageGrotesque-Variable.ttf',
    'Geist': 'assets/fonts/geist/Geist-Variable.ttf',
    'GeistMono': 'assets/fonts/geist_mono/GeistMono-Variable.ttf',
  };
  for (final entry in fonts.entries) {
    final candidates = <String>[
      'design_system/${entry.value}',
      '../design_system/${entry.value}',
    ];
    for (final path in candidates) {
      final file = File(path);
      if (!file.existsSync()) continue;
      final bytes = await file.readAsBytes();
      final loader = FontLoader('packages/design_system/${entry.key}')
        ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
      await loader.load();
      break;
    }
  }
}

WorkflowNode _nodeOf(String type, [JsonMap extra = const <String, dynamic>{}]) {
  return WorkflowNode(
    id: 'n1',
    type: type,
    label: 'Code Review',
    config: <String, dynamic>{
      ...NodeDescriptors.of(type)!.defaultConfig(),
      ...extra,
    },
    position: const WorkflowPosition(x: 0, y: 0),
  );
}

WorkflowEditorState _stateWith(WorkflowNode node) {
  final now = DateTime.utc(2026, 11, 21, 4);
  final workflow = Workflow(
    id: 'wf-1',
    name: 'Test Flow',
    nodes: <WorkflowNode>[node],
    edges: const <WorkflowEdge>[],
    entryNodeId: node.id,
    createdAt: now,
    updatedAt: now,
  );
  return WorkflowEditorState(
    workflow: workflow,
    savedWorkflow: workflow,
    validation: const WorkflowValidationResult(isValid: true),
    selectedNodeId: node.id,
  );
}

Future<void> _scrollToPicker(WidgetTester tester, String surface) async {
  final targetKey = surface == 'harness'
      ? const Key('config_harness_model_refresh')
      : const Key('config_fallback_0_model_refresh');
  if (find.byKey(targetKey).evaluate().isNotEmpty) {
    await tester.ensureVisible(find.byKey(targetKey));
  }
}

Future<void> _capture(
  WidgetTester tester, {
  required String fileName,
  required Size size,
  required WorkflowNode node,
  required FakeModelCatalogRepository catalogRepo,
  required String surface,
  bool animated = false,
  Future<void> Function(WidgetTester tester)? drive,
  double textScale = 1.0,
  ThemeData? theme,
}) async {
  final handle = tester.ensureSemantics();
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));

  await tester.pumpWidget(const SizedBox.shrink());
  final agentRepo = _FakeAgentRepository();
  addTearDown(agentRepo.dispose);

  final boundaryKey = GlobalKey();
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
          debugShowCheckedModeBanner: false,
          theme: theme ?? HiveTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: WorkflowInspectorPanel(
                key: ValueKey<String>(fileName),
                state: _stateWith(node),
                onUpdateMetadata: ({name, description}) {},
                onUpdateNodeLabel: (_, _) {},
                onUpdateNodeConfig: (_, _) {},
                onChangeNodeType: (_, _) async =>
                    const FailureResult<WorkflowResponse>(
                      UnexpectedFailure('unused'),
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
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: RepaintBoundary(key: boundaryKey, child: child),
          ),
        ),
      ),
    ),
  );

  if (animated) {
    await tester.pump();
    await tester.pump(HiveMotionTokens.standard.short);
  } else {
    await tester.pumpAndSettle();
  }

  await _scrollToPicker(tester, surface);
  if (animated) {
    await tester.pump(HiveMotionTokens.standard.short);
  } else {
    await tester.pumpAndSettle();
  }

  if (drive != null) {
    await drive(tester);
  }

  expect(tester.takeException(), isNull);

  Directory(_captureDir).createSync(recursive: true);
  final outPath = p.join(_captureDir, '$fileName.png');
  await tester.runAsync(() async {
    final boundary =
        boundaryKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final image = await boundary.toImage();
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    File(outPath).writeAsBytesSync(byteData!.buffer.asUint8List());
  });
  expect(File(outPath).existsSync(), isTrue);

  handle.dispose();
}

WorkflowNode _nodeForSurface(
  String surface,
  String harnessType, [
  JsonMap fields = const <String, dynamic>{},
]) {
  if (surface == 'harness') {
    return _nodeOf(harnessType, fields);
  }
  return _nodeOf(NodeTypeId.claudeCode, <String, dynamic>{
    'fallback': <JsonMap>[
      FallbackEntry(
        harness: harnessType,
        model: fields['model'] as String?,
        effort: fields['effort'] as String?,
      ).toJson(),
    ],
  });
}

void main() {
  if (_captureDir.isEmpty) {
    test(
      'capture skipped without HIVE_CAPTURE_DIR',
      () {},
      skip: 'set --dart-define=HIVE_CAPTURE_DIR=<dir>',
    );
    return;
  }

  setUpAll(_loadFonts);

  const sizes = <Size>[Size(1280, 720), Size(1440, 900)];
  const surfaces = <String>['harness', 'fallback'];

  for (final surface in surfaces) {
    for (final size in sizes) {
      final dims = '${size.width.toInt()}x${size.height.toInt()}';

      testWidgets('loading $surface $dims', (tester) async {
        final completer = Completer<ModelCatalogResponse>();
        final repo = FakeModelCatalogRepository(
          pendingCompleters: <String, Completer<ModelCatalogResponse>>{
            NodeTypeId.antigravity: completer,
          },
        );
        await _capture(
          tester,
          fileName: 'loading_${surface}_$dims',
          size: size,
          node: _nodeForSurface(surface, NodeTypeId.antigravity),
          catalogRepo: repo,
          surface: surface,
          animated: true,
        );
        completer.complete(
          FakeModelCatalogRepository.defaultResponses()[NodeTypeId
              .antigravity]!,
        );
        await tester.pumpAndSettle();
      });

      testWidgets('success-default $surface $dims', (tester) async {
        await _capture(
          tester,
          fileName: 'success-default_${surface}_$dims',
          size: size,
          node: _nodeForSurface(surface, NodeTypeId.antigravity),
          catalogRepo: FakeModelCatalogRepository(),
          surface: surface,
        );
      });

      testWidgets('success-with-levels $surface $dims', (tester) async {
        await _capture(
          tester,
          fileName: 'success-with-levels_${surface}_$dims',
          size: size,
          node: _nodeForSurface(
            surface,
            NodeTypeId.antigravity,
            const <String, dynamic>{'model': 'gemini-4-neon', 'effort': 'high'},
          ),
          catalogRepo: FakeModelCatalogRepository(),
          surface: surface,
        );
      });

      testWidgets('orchestrator-no-levels $surface $dims', (tester) async {
        await _capture(
          tester,
          fileName: 'orchestrator-no-levels_${surface}_$dims',
          size: size,
          node: _nodeForSurface(
            surface,
            NodeTypeId.antigravity,
            const <String, dynamic>{'model': 'agy-orchestrator'},
          ),
          catalogRepo: FakeModelCatalogRepository(),
          surface: surface,
        );
      });

      testWidgets('effort-cleared $surface $dims', (tester) async {
        final keyPrefix = surface == 'harness'
            ? 'config_harness'
            : 'config_fallback_0';
        await _capture(
          tester,
          fileName: 'effort-cleared_${surface}_$dims',
          size: size,
          node: _nodeForSurface(
            surface,
            NodeTypeId.antigravity,
            const <String, dynamic>{'model': 'gemini-4-neon', 'effort': 'high'},
          ),
          catalogRepo: FakeModelCatalogRepository(),
          surface: surface,
          drive: (tester) async {
            await tester.tap(find.byKey(Key('${keyPrefix}_model')));
            await tester.pumpAndSettle();
            await tester.tap(find.text('Gemini 4 Hydrogen').last);
            await tester.pumpAndSettle();
          },
        );
      });

      testWidgets('not-offered $surface $dims', (tester) async {
        await _capture(
          tester,
          fileName: 'not-offered_${surface}_$dims',
          size: size,
          node: _nodeForSurface(
            surface,
            NodeTypeId.antigravity,
            const <String, dynamic>{'model': 'gemini-3-old', 'effort': 'ultra'},
          ),
          catalogRepo: FakeModelCatalogRepository(),
          surface: surface,
        );
      });

      testWidgets('adapter-missing $surface $dims', (tester) async {
        await _capture(
          tester,
          fileName: 'adapter-missing_${surface}_$dims',
          size: size,
          node: _nodeForSurface(surface, NodeTypeId.codex),
          catalogRepo: FakeModelCatalogRepository(),
          surface: surface,
        );
      });

      testWidgets('not-signed-in $surface $dims', (tester) async {
        final repo = FakeModelCatalogRepository(
          responses: <String, ModelCatalogResponse>{
            NodeTypeId.antigravity: const ModelCatalogResponse.unavailable(
              nodeType: NodeTypeId.antigravity,
              reason: ModelCatalogUnavailableReason.notSignedIn,
            ),
          },
        );
        await _capture(
          tester,
          fileName: 'not-signed-in_${surface}_$dims',
          size: size,
          node: _nodeForSurface(surface, NodeTypeId.antigravity),
          catalogRepo: repo,
          surface: surface,
        );
      });

      testWidgets('probe-failed $surface $dims', (tester) async {
        final repo = FakeModelCatalogRepository(
          responses: <String, ModelCatalogResponse>{
            NodeTypeId.antigravity: const ModelCatalogResponse.unavailable(
              nodeType: NodeTypeId.antigravity,
              reason: ModelCatalogUnavailableReason.probeFailed,
              message:
                  'Antigravity did not answer within 60 seconds. Refresh to '
                  'try again.',
            ),
          },
        );
        await _capture(
          tester,
          fileName: 'probe-failed_${surface}_$dims',
          size: size,
          node: _nodeForSurface(surface, NodeTypeId.antigravity),
          catalogRepo: repo,
          surface: surface,
        );
      });

      testWidgets('empty $surface $dims', (tester) async {
        final repo = FakeModelCatalogRepository(
          responses: <String, ModelCatalogResponse>{
            NodeTypeId.antigravity: const ModelCatalogResponse.unavailable(
              nodeType: NodeTypeId.antigravity,
              reason: ModelCatalogUnavailableReason.empty,
            ),
          },
        );
        await _capture(
          tester,
          fileName: 'empty_${surface}_$dims',
          size: size,
          node: _nodeForSurface(surface, NodeTypeId.antigravity),
          catalogRepo: repo,
          surface: surface,
        );
      });

      testWidgets('refreshing $surface $dims', (tester) async {
        final repo = FakeModelCatalogRepository();
        final refreshCompleter = Completer<ModelCatalogResponse>();
        final keyPrefix = surface == 'harness'
            ? 'config_harness'
            : 'config_fallback_0';
        await _capture(
          tester,
          fileName: 'refreshing_${surface}_$dims',
          size: size,
          node: _nodeForSurface(surface, NodeTypeId.antigravity),
          catalogRepo: repo,
          surface: surface,
          drive: (tester) async {
            repo.pendingCompleters[NodeTypeId.antigravity] = refreshCompleter;
            await tester.tap(find.byKey(Key('${keyPrefix}_model_refresh')));
            await tester.pump();
            await tester.pump(HiveMotionTokens.standard.short);
          },
        );
        refreshCompleter.complete(
          FakeModelCatalogRepository.defaultResponses()[NodeTypeId
              .antigravity]!,
        );
        await tester.pumpAndSettle();
      });

      testWidgets('disconnected $surface $dims', (tester) async {
        final repo = FakeModelCatalogRepository(
          failure: const NetworkFailure('Backend disconnected'),
        );
        await _capture(
          tester,
          fileName: 'disconnected_${surface}_$dims',
          size: size,
          node: _nodeForSurface(surface, NodeTypeId.antigravity),
          catalogRepo: repo,
          surface: surface,
        );
      });
    }
  }

  testWidgets('large-text 1.5x long label 1280x720', (tester) async {
    final repo = FakeModelCatalogRepository(
      responses: <String, ModelCatalogResponse>{
        NodeTypeId.claudeCode: const ModelCatalogResponse.available(
          catalog: ModelCatalog(
            nodeType: NodeTypeId.claudeCode,
            defaultModelId: 'claude-opus-5-5-thinking',
            models: <CatalogModel>[
              CatalogModel(
                id: 'claude-opus-5-5-thinking',
                label: 'Claude Opus 5.5 (Thinking)',
                levels: <EffortLevel>[
                  EffortLevel(id: 'low', label: 'Low'),
                  EffortLevel(id: 'high', label: 'High'),
                  EffortLevel(id: 'xhigh', label: 'XHigh'),
                ],
              ),
            ],
          ),
        ),
      },
    );
    await _capture(
      tester,
      fileName: 'success-with-levels_harness_1280x720_large_text',
      size: const Size(1280, 720),
      node: _nodeOf(NodeTypeId.claudeCode, const <String, dynamic>{
        'model': 'claude-opus-5-5-thinking',
        'effort': 'xhigh',
      }),
      catalogRepo: repo,
      surface: 'harness',
      textScale: 1.5,
    );
  });

  for (final surface in surfaces) {
    testWidgets('long-name-menu-open $surface 1280x720', (tester) async {
      final repo = FakeModelCatalogRepository(
        responses: <String, ModelCatalogResponse>{
          NodeTypeId.claudeCode: const ModelCatalogResponse.available(
            catalog: ModelCatalog(
              nodeType: NodeTypeId.claudeCode,
              defaultModelId: 'claude-opus-5-5-thinking',
              models: <CatalogModel>[
                CatalogModel(
                  id: 'claude-opus-5-5-thinking',
                  label: 'Claude Opus 5.5 (Thinking) extended context preview',
                  levels: <EffortLevel>[
                    EffortLevel(id: 'low', label: 'Low'),
                    EffortLevel(id: 'high', label: 'High'),
                  ],
                ),
              ],
            ),
          ),
        },
      );
      final keyPrefix = surface == 'harness'
          ? 'config_harness'
          : 'config_fallback_0';
      await _capture(
        tester,
        fileName: 'long-name-menu-open_${surface}_1280x720',
        size: const Size(1280, 720),
        node: _nodeForSurface(
          surface,
          NodeTypeId.claudeCode,
          const <String, dynamic>{
            'model': 'claude-opus-5-5-thinking',
            'effort': 'high',
          },
        ),
        catalogRepo: repo,
        surface: surface,
        drive: (tester) async {
          await tester.tap(find.byKey(Key('${keyPrefix}_model')));
          await tester.pumpAndSettle();
        },
      );
    });
  }

  testWidgets('focus harness 1280x720', (tester) async {
    await _capture(
      tester,
      fileName: 'focus_harness_1280x720',
      size: const Size(1280, 720),
      node: _nodeForSurface('harness', NodeTypeId.antigravity),
      catalogRepo: FakeModelCatalogRepository(),
      surface: 'harness',
      drive: (tester) async {
        final prev = FocusManager.instance.highlightStrategy;
        FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.alwaysTraditional;
        addTearDown(() => FocusManager.instance.highlightStrategy = prev);

        final modelFinder = find.byKey(const Key('config_harness_model'));
        final focusNode = Focus.of(
          tester.element(
            find.descendant(of: modelFinder, matching: find.byType(Text)).first,
          ),
        )..requestFocus();
        await tester.pump();
        // Trigger traditional keyboard focus highlight mode via Tab, then
        // return focus to Model so the focus ring renders in the capture.
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        focusNode.requestFocus();
        await tester.pumpAndSettle();
      },
    );
  });

  testWidgets('hover harness 1280x720', (tester) async {
    await _capture(
      tester,
      fileName: 'hover_harness_1280x720',
      size: const Size(1280, 720),
      node: _nodeForSurface('harness', NodeTypeId.antigravity),
      catalogRepo: FakeModelCatalogRepository(),
      surface: 'harness',
      drive: (tester) async {
        final prev = FocusManager.instance.highlightStrategy;
        FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.alwaysTraditional;
        addTearDown(() => FocusManager.instance.highlightStrategy = prev);

        final modelFinder = find.byKey(const Key('config_harness_model'));
        await tester.ensureVisible(modelFinder);
        await tester.pumpAndSettle();
        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: Offset.zero);
        addTearDown(gesture.removePointer);
        await tester.pump();
        await gesture.moveTo(
          tester.getCenter(
            find.descendant(
              of: modelFinder,
              matching: find.byType(AnimatedContainer),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final container = tester.widget<AnimatedContainer>(
          find.descendant(
            of: modelFinder,
            matching: find.byType(AnimatedContainer),
          ),
        );
        expect(
          (container.decoration! as ShapeDecoration).color,
          isNot(HiveColors.dark.surface3),
        );
      },
    );
  });

  group('catalog matrix states', () {
    for (final entry in <(String, ThemeData)>[
      ('dark', HiveTheme.dark()),
      ('light', HiveTheme.light()),
    ]) {
      for (final scale in <double>[1, 1.5]) {
        final suffix = '${entry.$1}_1280x720_${scale == 1 ? '1x' : '1_5x'}';
        testWidgets('matrix states $suffix', (tester) async {
          // 1. Fresh
          await _capture(
            tester,
            fileName: 'matrix_fresh_$suffix',
            size: const Size(1280, 720),
            node: _nodeForSurface('harness', NodeTypeId.antigravity),
            catalogRepo: FakeModelCatalogRepository(),
            surface: 'harness',
            theme: entry.$2,
            textScale: scale,
          );

          // 2. Updating
          await _capture(
            tester,
            fileName: 'matrix_updating_$suffix',
            size: const Size(1280, 720),
            node: _nodeForSurface('harness', NodeTypeId.claudeCode),
            catalogRepo: FakeModelCatalogRepository(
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
                        levels: <EffortLevel>[
                          EffortLevel(id: 'low', label: 'Low'),
                          EffortLevel(id: 'high', label: 'High'),
                        ],
                      ),
                    ],
                  ),
                ),
              },
            ),
            surface: 'harness',
            animated: true,
            theme: entry.$2,
            textScale: scale,
          );

          // 3. Listing
          await _capture(
            tester,
            fileName: 'matrix_listing_$suffix',
            size: const Size(1280, 720),
            node: _nodeForSurface('harness', NodeTypeId.codex),
            catalogRepo: FakeModelCatalogRepository(
              responses: <String, ModelCatalogResponse>{
                NodeTypeId.codex: const ModelCatalogResponse.listing(
                  nodeType: NodeTypeId.codex,
                ),
              },
            ),
            surface: 'harness',
            animated: true,
            theme: entry.$2,
            textScale: scale,
          );

          // 4. Failed with nothing saved
          await _capture(
            tester,
            fileName: 'matrix_failed_$suffix',
            size: const Size(1280, 720),
            node: _nodeForSurface('harness', NodeTypeId.codex),
            catalogRepo: FakeModelCatalogRepository(),
            surface: 'harness',
            theme: entry.$2,
            textScale: scale,
          );

          // 5. Refresh failed with saved catalog
          final failRefreshCompleter = Completer<ModelCatalogResponse>();
          final refreshFailRepo = FakeModelCatalogRepository();
          await _capture(
            tester,
            fileName: 'matrix_refresh_failed_$suffix',
            size: const Size(1280, 720),
            node: _nodeForSurface('harness', NodeTypeId.antigravity),
            catalogRepo: refreshFailRepo,
            surface: 'harness',
            theme: entry.$2,
            textScale: scale,
            drive: (tester) async {
              refreshFailRepo.pendingCompleters[NodeTypeId.antigravity] =
                  failRefreshCompleter;
              await tester.tap(
                find.byKey(const Key('config_harness_model_refresh')),
              );
              await tester.pump();
              refreshFailRepo.pendingCompleters.remove(NodeTypeId.antigravity);
              failRefreshCompleter.complete(
                const ModelCatalogResponse.unavailable(
                  nodeType: NodeTypeId.antigravity,
                  reason: ModelCatalogUnavailableReason.probeFailed,
                ),
              );
              await tester.pumpAndSettle();
            },
          );

          // 6. Unknown levels (Effort loading)
          final effortsCompleter = Completer<ModelEffortsResponse>();
          await _capture(
            tester,
            fileName: 'matrix_unknown_levels_$suffix',
            size: const Size(1280, 720),
            node: _nodeForSurface('harness', NodeTypeId.codex),
            catalogRepo: FakeModelCatalogRepository(
              responses: <String, ModelCatalogResponse>{
                NodeTypeId.codex: const ModelCatalogResponse.available(
                  catalog: ModelCatalog(
                    nodeType: NodeTypeId.codex,
                    defaultModelId: 'gpt-5',
                    models: <CatalogModel>[
                      CatalogModel(
                        id: 'gpt-5',
                        label: 'GPT-5',
                        levelsKnown: false,
                      ),
                    ],
                  ),
                ),
              },
              effortsCompleters:
                  <(String, String), Completer<ModelEffortsResponse>>{
                    (NodeTypeId.codex, 'gpt-5'): effortsCompleter,
                  },
            ),
            surface: 'harness',
            animated: true,
            theme: entry.$2,
            textScale: scale,
          );
        });
      }
    }
  });
}
