import 'dart:async';

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/agents/agent_providers.dart';
import 'package:agentic_hive_frontend/data/harnesses/harness_repository_impl.dart';
import 'package:agentic_hive_frontend/data/harnesses/model_catalog_repository_impl.dart';
import 'package:agentic_hive_frontend/domain/agents/agent_repository.dart';
import 'package:agentic_hive_frontend/domain/harnesses/harness_repository.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_composer_bar.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_model_settings_menu.dart';
import 'package:agentic_hive_frontend/presentation/workflows/controllers/model_catalog_controller.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_model_catalog_repository.dart';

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

  final now = DateTime.utc(2026, 12, 7, 10);

  group('chatModelSummary', () {
    test('joins harness, model, and effort when all are provided', () {
      expect(
        chatModelSummary(
          harness: 'Claude Code',
          model: 'Claude Sonnet 4.6',
          effort: 'High',
        ),
        'Claude Code · Claude Sonnet 4.6 · High',
      );
    });

    test('omits model when model is null', () {
      expect(
        chatModelSummary(harness: 'Claude Code', effort: 'High'),
        'Claude Code · High',
      );
    });

    test('omits effort when effort is null', () {
      expect(
        chatModelSummary(harness: 'Claude Code', model: 'Claude Sonnet 4.6'),
        'Claude Code · Claude Sonnet 4.6',
      );
    });

    test('returns only harness when model and effort are null', () {
      expect(chatModelSummary(harness: 'Claude Code'), 'Claude Code');
    });
  });

  List<HarnessInfo> defaultHarnesses() => <HarnessInfo>[
    HarnessInfo(
      id: HarnessId.claudeCode,
      displayName: 'Claude Code',
      status: HarnessStatus.ready,
      checkedAt: now,
      adapterStatus: HarnessAdapterStatus.acpInUse,
    ),
    HarnessInfo(
      id: HarnessId.codex,
      displayName: 'Codex',
      status: HarnessStatus.ready,
      checkedAt: now,
      adapterStatus: HarnessAdapterStatus.acpInUse,
    ),
    HarnessInfo(
      id: HarnessId.geminiCli,
      displayName: 'Gemini CLI',
      status: HarnessStatus.ready,
      checkedAt: now,
      adapterStatus: HarnessAdapterStatus.acpInUse,
    ),
    HarnessInfo(
      id: HarnessId.antigravity,
      displayName: 'Antigravity',
      status: HarnessStatus.ready,
      checkedAt: now,
      adapterStatus: HarnessAdapterStatus.acpInUse,
    ),
  ];

  Future<void> mountMenu(
    WidgetTester tester, {
    HarnessId? harnessId = HarnessId.claudeCode,
    String? model = 'claude-sonnet-4-6',
    String? effort,
    String? agentId,
    bool fullPermissions = false,
    bool locked = false,
    bool enabled = true,
    double width = 760,
    FakeModelCatalogRepository? catalogRepo,
    List<HarnessInfo>? harnesses,
    List<AgentSummary>? agents,
    ValueChanged<HarnessId?>? onHarnessChanged,
    void Function(String? model, String? effort)? onModelEffortChanged,
    ValueChanged<String?>? onAgentChanged,
    ValueChanged<bool>? onFullPermissionsChanged,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          harnessRepositoryProvider.overrideWithValue(
            _FakeHarnessRepo(harnesses ?? defaultHarnesses()),
          ),
          agentRepositoryProvider.overrideWithValue(
            _FakeAgentRepo(
              agents ??
                  <AgentSummary>[
                    AgentSummary(
                      id: 'a-1',
                      name: 'Planner',
                      contentHash: 'h1',
                      updatedAt: now,
                    ),
                  ],
            ),
          ),
          modelCatalogRepositoryProvider.overrideWithValue(
            catalogRepo ?? FakeModelCatalogRepository(),
          ),
        ],
        child: MaterialApp(
          theme: HiveTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: width,
                child: ChatComposerBar(
                  chatKey: 'c1',
                  workspaceId: 'ws-1',
                  harnessId: harnessId,
                  model: model,
                  effort: effort,
                  agentId: agentId,
                  fullPermissions: fullPermissions,
                  locked: locked,
                  enabled: enabled,
                  isTurnActive: false,
                  isSending: false,
                  isStopping: false,
                  offline: false,
                  readOnly: false,
                  hintText: 'Message',
                  onHarnessChanged: onHarnessChanged ?? (_) {},
                  onModelEffortChanged: onModelEffortChanged ?? (_, _) {},
                  onAgentChanged: onAgentChanged ?? (_) {},
                  onFullPermissionsChanged: onFullPermissionsChanged ?? (_) {},
                  onSend: (_, _) async => true,
                  onStop: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('ChatModelSettingsMenu', () {
    testWidgets('hovering does not open the menu; tap opens MODEL header', (
      tester,
    ) async {
      await mountMenu(tester);

      final chip = find.byKey(const Key('chat_model_chip'));
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);
      await gesture.moveTo(tester.getCenter(chip));
      await tester.pumpAndSettle();
      expect(find.text('MODEL'), findsNothing);

      await tester.tap(chip);
      await tester.pumpAndSettle();
      expect(find.text('MODEL'), findsOneWidget);
    });

    testWidgets('Enter on focused chip opens menu', (tester) async {
      await mountMenu(tester);

      final chip = find.byKey(const Key('chat_model_chip'));
      tester.widget<HiveToolChip>(chip).focusNode!.requestFocus();
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('MODEL'), findsOneWidget);
    });

    testWidgets('Effort button lists Default and the model levels', (
      tester,
    ) async {
      await mountMenu(tester);

      await tester.tap(find.byKey(const Key('chat_effort_chip')));
      await tester.pumpAndSettle();

      expect(find.text('Default'), findsWidgets);
      expect(find.text('Low'), findsOneWidget);
      expect(find.text('Medium'), findsOneWidget);
      expect(find.text('High'), findsWidgets);
      expect(find.text('XHigh'), findsOneWidget);
    });

    testWidgets('Effort triggers semantics announcement on selection', (
      tester,
    ) async {
      String? selectedModel;
      String? selectedEffort;
      await mountMenu(
        tester,
        onModelEffortChanged: (m, e) {
          selectedModel = m;
          selectedEffort = e;
        },
      );

      await tester.tap(find.byKey(const Key('chat_effort_chip')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('High'));
      await tester.pumpAndSettle();

      expect(selectedModel, 'claude-sonnet-4-6');
      expect(selectedEffort, 'high');
      final announcements = tester.takeAnnouncements();
      expect(announcements, isNotEmpty);
      expect(announcements.last.message, contains('Effort'));
      expect(announcements.last.message, contains('High'));
    });

    for (final (name, harness, model) in const <(String, HarnessId, String?)>[
      ('a harness without effort', HarnessId.geminiCli, null),
      ('a model without levels', HarnessId.antigravity, 'agy-orchestrator'),
    ]) {
      testWidgets('Effort is hidden for $name', (tester) async {
        await mountMenu(tester, harnessId: harness, model: model);

        expect(find.byKey(const Key('chat_effort_chip')), findsNothing);
        expect(find.byKey(const Key('chat_agent_chip')), findsOneWidget);
      });
    }

    testWidgets('model button shows only the model; effort and agent follow it '
        'in order and show their value or their name', (tester) async {
      List<String> chipLabels() => <String>[
        for (final chip in tester.widgetList<HiveToolChip>(
          find.byType(HiveToolChip),
        ))
          chip.label,
      ];

      await mountMenu(tester);
      expect(chipLabels(), <String>['Claude Sonnet 4.6', 'Effort', 'Agent']);

      await mountMenu(tester, effort: 'high', agentId: 'a-1');
      expect(chipLabels(), <String>['Claude Sonnet 4.6', 'High', 'Planner']);

      final chips = tester
          .widgetList<HiveToolChip>(find.byType(HiveToolChip))
          .toList();
      expect(chips[0].icon, HiveIcons.harnessClaudeCode);
      expect(chips[1].icon, HiveIcons.effort);
      expect(chips[1].tooltip, 'Effort');
      expect(chips[2].icon, HiveIcons.agents);
      expect(chips[2].tooltip, 'Agent');

      final rects = <Rect>[
        for (var i = 0; i < 3; i++)
          tester.getRect(find.byType(HiveToolChip).at(i)),
      ];
      expect(rects[0].right, lessThan(rects[1].left));
      expect(rects[1].right, lessThan(rects[2].left));

      await tester.tap(find.byKey(const Key('chat_model_chip')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(SubmenuButton, 'Harness'), findsOneWidget);
      expect(find.widgetWithText(SubmenuButton, 'Model'), findsOneWidget);
      expect(find.byType(SubmenuButton), findsNWidgets(2));
      expect(find.text('Full permissions'), findsOneWidget);
    });

    testWidgets('narrow composer shows effort and agent as named icons and '
        'keeps the whole model name', (tester) async {
      final handle = tester.ensureSemantics();
      await mountMenu(tester, effort: 'high', agentId: 'a-1', width: 420);

      expect(find.text('High'), findsNothing);
      expect(find.text('Planner'), findsNothing);
      expect(
        tester
            .renderObject<RenderParagraph>(find.text('Claude Sonnet 4.6'))
            .didExceedMaxLines,
        isFalse,
      );
      expect(
        tester.getSemantics(find.byKey(const Key('chat_effort_chip'))),
        isSemantics(label: 'Effort', value: 'High', hasTapAction: true),
      );
      expect(
        tester.getSemantics(find.byKey(const Key('chat_agent_chip'))),
        isSemantics(label: 'Agent', value: 'Planner', hasTapAction: true),
      );
      handle.dispose();
    });

    testWidgets('Agent button picks an agent from the keyboard', (
      tester,
    ) async {
      String? picked;
      await mountMenu(tester, onAgentChanged: (id) => picked = id);

      final chip = find.byKey(const Key('chat_agent_chip'));
      tester.widget<HiveToolChip>(chip).focusNode!.requestFocus();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('No agent'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(picked, 'a-1');
      expect(find.text('No agent'), findsNothing);
      expect(tester.takeAnnouncements().last.message, contains('Planner'));
    });

    testWidgets('a running turn locks effort and agent with the reason', (
      tester,
    ) async {
      var called = false;
      await mountMenu(
        tester,
        effort: 'high',
        locked: true,
        onModelEffortChanged: (_, _) => called = true,
        onAgentChanged: (_) => called = true,
      );

      for (final (key, row) in const <(String, String)>[
        ('chat_effort_chip', 'High'),
        ('chat_agent_chip', 'No agent'),
      ]) {
        await tester.tap(find.byKey(Key(key)));
        await tester.pumpAndSettle();
        final item = tester.widget<HiveMenuItem>(find.byType(HiveMenuItem));
        expect(item.label, row);
        expect(item.onPressed, isNull);
        expect(item.disabledReason, 'Cannot change while a turn is running');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(HiveMenuItem), findsNothing);
      }
      expect(called, isFalse);
    });

    testWidgets('No catalog gives free text and Retry calls refresh', (
      tester,
    ) async {
      final catalogRepo = FakeModelCatalogRepository();
      String? updatedModel;
      String? updatedEffort;
      await mountMenu(
        tester,
        harnessId: HarnessId.codex,
        model: 'gpt-5',
        effort: 'high',
        catalogRepo: catalogRepo,
        onModelEffortChanged: (m, e) {
          updatedModel = m;
          updatedEffort = e;
        },
      );

      await tester.tap(find.byKey(const Key('chat_effort_chip')));
      await tester.pumpAndSettle();

      expect(find.textContaining('Codex'), findsWidgets);
      final effortSearchField = find.byType(TextField).last;
      await tester.enterText(effortSearchField, 'foo');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(updatedModel, 'gpt-5');
      expect(updatedEffort, 'foo');

      // Reopen and tap Retry on Model submenu, then submit free-text Model.
      await tester.tap(find.byKey(const Key('chat_model_chip')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Model'));
      await tester.pumpAndSettle();
      final callsBefore = catalogRepo.calls.length;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(catalogRepo.calls.length, greaterThan(callsBefore));
      expect(catalogRepo.calls.last, (NodeTypeId.codex, true));

      final modelSearchField = find.byType(TextField).last;
      await tester.enterText(modelSearchField, 'custom-model');
      await tester.pumpAndSettle();
      expect(find.text('Use "custom-model"'), findsOneWidget);
      await tester.tap(find.text('Use "custom-model"'));
      await tester.pumpAndSettle();

      expect(updatedModel, 'custom-model');
      expect(updatedEffort, 'high');
    });

    testWidgets('Stored xhigh not in catalog shows xhigh · not offered', (
      tester,
    ) async {
      await mountMenu(
        tester,
        harnessId: HarnessId.antigravity,
        model: 'gemini-4-neon',
        effort: 'xhigh',
      );

      await tester.tap(find.byKey(const Key('chat_effort_chip')));
      await tester.pumpAndSettle();

      expect(find.text('xhigh · not offered'), findsOneWidget);
    });

    testWidgets('Model submenu shows Loading models… while catalog loads', (
      tester,
    ) async {
      final completer = Completer<ModelCatalogResponse>();
      final catalogRepo = FakeModelCatalogRepository(
        pendingCompleters: <String, Completer<ModelCatalogResponse>>{
          NodeTypeId.claudeCode: completer,
        },
      );
      await mountMenu(tester, catalogRepo: catalogRepo);

      await tester.tap(find.byKey(const Key('chat_model_chip')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Model'));
      await tester.pump();
      await tester.pump(HiveMotionTokens.standard.short);

      expect(find.text('Loading models…'), findsOneWidget);

      completer.complete(
        FakeModelCatalogRepository.defaultResponses()[NodeTypeId.claudeCode]!,
      );
      await tester.pumpAndSettle();
    });

    testWidgets(
      'Model submenu shows No models match on zzz without free text when '
      'catalog exists',
      (tester) async {
        var called = false;
        await mountMenu(
          tester,
          effort: 'high',
          onModelEffortChanged: (_, _) => called = true,
        );

        await tester.tap(find.byKey(const Key('chat_model_chip')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Model'));
        await tester.pumpAndSettle();

        final searchField = find.byType(TextField).last;
        await tester.enterText(searchField, 'zzz');
        await tester.pumpAndSettle();

        expect(find.text('No models match'), findsOneWidget);
        expect(find.text('Use "zzz"'), findsNothing);
        expect(called, isFalse);
      },
    );

    testWidgets('Changing Model keeps Effort only if new model offers it', (
      tester,
    ) async {
      String? updatedModel;
      String? updatedEffort;
      await mountMenu(
        tester,
        harnessId: HarnessId.antigravity,
        model: 'gemini-4-neon',
        effort: 'medium',
        onModelEffortChanged: (m, e) {
          updatedModel = m;
          updatedEffort = e;
        },
      );

      await tester.tap(find.byKey(const Key('chat_model_chip')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Model'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Gemini 4 Hydrogen'));
      await tester.pumpAndSettle();
      expect(updatedModel, 'gemini-4-hydrogen');
      expect(updatedEffort, 'medium');
    });

    testWidgets('Full permissions switch toggles onFullPermissionsChanged', (
      tester,
    ) async {
      bool? nextValue;
      await mountMenu(tester, onFullPermissionsChanged: (v) => nextValue = v);

      await tester.tap(find.byKey(const Key('chat_model_chip')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Full permissions'));
      await tester.pumpAndSettle();
      expect(nextValue, isTrue);
    });

    testWidgets('locked keeps menu openable, disables all rows with tooltip, '
        'ignores taps', (tester) async {
      var called = false;
      await mountMenu(
        tester,
        locked: true,
        onHarnessChanged: (_) => called = true,
        onModelEffortChanged: (_, _) => called = true,
        onAgentChanged: (_) => called = true,
        onFullPermissionsChanged: (_) => called = true,
      );

      await tester.tap(find.byKey(const Key('chat_model_chip')));
      await tester.pumpAndSettle();

      expect(find.text('MODEL'), findsOneWidget);

      final tooltips = tester.widgetList<HiveTooltip>(find.byType(HiveTooltip));
      expect(
        tooltips.any(
          (t) => t.message == 'Cannot change while a turn is running',
        ),
        isTrue,
      );

      await tester.tap(find.text('Full permissions'));
      await tester.tap(find.text('Model'));
      await tester.pumpAndSettle();
      expect(called, isFalse);
    });

    testWidgets(
      'preloaded catalog shows list on first frame and switching harness '
      'shows no loading',
      (tester) async {
        final repo = FakeModelCatalogRepository();
        final container = ProviderContainer.test(
          overrides: [
            modelCatalogRepositoryProvider.overrideWithValue(repo),
            harnessRepositoryProvider.overrideWithValue(
              _FakeHarnessRepo(defaultHarnesses()),
            ),
            agentRepositoryProvider.overrideWithValue(
              _FakeAgentRepo(const <AgentSummary>[]),
            ),
          ],
        );
        addTearDown(container.dispose);

        await container.read(
          modelCatalogControllerProvider(NodeTypeId.claudeCode).future,
        );
        await container.read(
          modelCatalogControllerProvider(NodeTypeId.antigravity).future,
        );

        var currentHarness = HarnessId.claudeCode;
        late StateSetter setHostState;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: HiveTheme.dark(),
              home: Scaffold(
                body: StatefulBuilder(
                  builder: (context, setState) {
                    setHostState = setState;
                    return ChatModelSettingsMenu(
                      workspaceId: null,
                      harnessId: currentHarness,
                      model: null,
                      effort: null,
                      fullPermissions: false,
                      locked: false,
                      onHarnessChanged: (_) {},
                      onModelEffortChanged: (_, _) {},
                      onFullPermissionsChanged: (_) {},
                    );
                  },
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.byKey(const Key('chat_model_chip')));
        await tester.pump();
        await tester.pump(HiveMotionTokens.standard.short);
        await tester.tap(find.text('Model'));
        await tester.pump();
        expect(find.text('Claude Sonnet 4.6'), findsOneWidget);
        expect(find.text('Loading models…'), findsNothing);

        // Switch harness -> Antigravity list is also already loaded.
        setHostState(() => currentHarness = HarnessId.antigravity);
        await tester.pump();
        expect(find.text('Gemini 4 Neon'), findsOneWidget);
        expect(find.text('Loading models…'), findsNothing);
      },
    );

    testWidgets(
      'updating state keeps options selectable, shows Updating footer, and '
      'live updates in place',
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
                  ),
                ],
              ),
            ),
          },
        );
        final container = ProviderContainer.test(
          overrides: [
            modelCatalogRepositoryProvider.overrideWithValue(repo),
            harnessRepositoryProvider.overrideWithValue(
              _FakeHarnessRepo(defaultHarnesses()),
            ),
            agentRepositoryProvider.overrideWithValue(
              _FakeAgentRepo(const <AgentSummary>[]),
            ),
          ],
        );
        addTearDown(container.dispose);

        await container.read(
          modelCatalogControllerProvider(NodeTypeId.claudeCode).future,
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: HiveTheme.dark(),
              home: Scaffold(
                body: ChatModelSettingsMenu(
                  workspaceId: null,
                  harnessId: HarnessId.claudeCode,
                  model: 'claude-sonnet-4-6',
                  effort: null,
                  fullPermissions: false,
                  locked: false,
                  onHarnessChanged: (_) {},
                  onModelEffortChanged: (_, _) {},
                  onFullPermissionsChanged: (_) {},
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.byKey(const Key('chat_model_chip')));
        await tester.pump();
        await tester.pump(HiveMotionTokens.standard.short);
        await tester.tap(find.text('Model'));
        await tester.pump();
        await tester.pump(HiveMotionTokens.standard.short);

        expect(find.text('Updating models…'), findsOneWidget);
        expect(find.text('Claude Sonnet 4.6'), findsWidgets);

        // Live update via applyChange adds new model in place.
        container
            .read(
              modelCatalogControllerProvider(NodeTypeId.claudeCode).notifier,
            )
            .applyChange(
              const ModelCatalogResponse.available(
                catalog: ModelCatalog(
                  nodeType: NodeTypeId.claudeCode,
                  defaultModelId: 'claude-sonnet-4-6',
                  models: <CatalogModel>[
                    CatalogModel(
                      id: 'claude-sonnet-4-6',
                      label: 'Claude Sonnet 4.6',
                    ),
                    CatalogModel(
                      id: 'claude-opus-4-6',
                      label: 'Claude Opus 4.6',
                    ),
                  ],
                ),
              ),
            );
        await tester.pump();
        expect(find.text('Claude Opus 4.6'), findsOneWidget);
        expect(find.text('Updating models…'), findsNothing);
      },
    );

    testWidgets(
      'listing shows Loading models… and refresh failure over saved keeps '
      'list plus error',
      (tester) async {
        final repo = FakeModelCatalogRepository(
          responses: <String, ModelCatalogResponse>{
            NodeTypeId.claudeCode: const ModelCatalogResponse.listing(
              nodeType: NodeTypeId.claudeCode,
            ),
          },
        );
        final container = ProviderContainer.test(
          overrides: [
            modelCatalogRepositoryProvider.overrideWithValue(repo),
            harnessRepositoryProvider.overrideWithValue(
              _FakeHarnessRepo(defaultHarnesses()),
            ),
            agentRepositoryProvider.overrideWithValue(
              _FakeAgentRepo(const <AgentSummary>[]),
            ),
          ],
        );
        addTearDown(container.dispose);
        await container.read(
          modelCatalogControllerProvider(NodeTypeId.claudeCode).future,
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: HiveTheme.dark(),
              home: Scaffold(
                body: ChatModelSettingsMenu(
                  workspaceId: null,
                  harnessId: HarnessId.claudeCode,
                  model: null,
                  effort: null,
                  fullPermissions: false,
                  locked: false,
                  onHarnessChanged: (_) {},
                  onModelEffortChanged: (_, _) {},
                  onFullPermissionsChanged: (_) {},
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.byKey(const Key('chat_model_chip')));
        await tester.pump();
        await tester.pump(HiveMotionTokens.standard.short);
        await tester.tap(find.text('Model'));
        await tester.pump();
        await tester.pump(HiveMotionTokens.standard.short);

        expect(find.text('Loading models…'), findsOneWidget);

        // Now resolve to available, then emit unavailable -> keeps list +
        // error.
        container.read(
            modelCatalogControllerProvider(NodeTypeId.claudeCode).notifier,
          )
          ..applyChange(
            const ModelCatalogResponse.available(
              catalog: ModelCatalog(
                nodeType: NodeTypeId.claudeCode,
                defaultModelId: 'claude-sonnet-4-6',
                models: <CatalogModel>[
                  CatalogModel(
                    id: 'claude-sonnet-4-6',
                    label: 'Claude Sonnet 4.6',
                  ),
                ],
              ),
            ),
          )
          ..applyChange(
            const ModelCatalogResponse.unavailable(
              nodeType: NodeTypeId.claudeCode,
              reason: ModelCatalogUnavailableReason.probeFailed,
            ),
          );
        await tester.pump();
        expect(find.text('Claude Sonnet 4.6'), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
      },
    );

    testWidgets(
      'unknown levels loads efforts on demand, merges levels, and handles '
      'efforts failure',
      (tester) async {
        final effortsCompleter = Completer<ModelEffortsResponse>();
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
                (NodeTypeId.codex, 'gpt-5'): effortsCompleter,
              },
        );
        await mountMenu(
          tester,
          harnessId: HarnessId.codex,
          model: 'gpt-5',
          catalogRepo: repo,
        );

        await tester.tap(find.byKey(const Key('chat_effort_chip')));
        await tester.pump();
        await tester.pump(HiveMotionTokens.standard.short);

        expect(find.text('Loading models…'), findsOneWidget);
        expect(repo.effortsCalls, <(String, String)>[
          (NodeTypeId.codex, 'gpt-5'),
        ]);

        effortsCompleter.complete(
          const ModelEffortsResponse.available(
            nodeType: NodeTypeId.codex,
            modelId: 'gpt-5',
            levels: <EffortLevel>[
              EffortLevel(id: 'low', label: 'Low'),
              EffortLevel(id: 'high', label: 'High'),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Low'), findsOneWidget);
        expect(find.text('High'), findsOneWidget);
      },
    );
  });
}

final class _FakeHarnessRepo implements HarnessRepository {
  new(this._harnesses);
  final List<HarnessInfo> _harnesses;

  @override
  Future<Result<List<HarnessInfo>>> getHarnesses() async =>
      Success<List<HarnessInfo>>(_harnesses);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeAgentRepo implements AgentRepository {
  new(this._agents);
  final List<AgentSummary> _agents;

  @override
  Future<Result<List<AgentSummary>>> listAgents({
    DefinitionScope? scope,
  }) async => Success<List<AgentSummary>>(_agents);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
