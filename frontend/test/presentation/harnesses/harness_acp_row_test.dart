import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/harnesses/widgets/harness_card.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _wrap(Widget child, {double textScale = 1.0}) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: HiveTheme.dark(),
  home: MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
    child: Scaffold(
      body: Builder(
        builder: (context) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: context.hiveSpacing.space8 * 9,
            ),
            child: child,
          ),
        ),
      ),
    ),
  ),
);

HarnessInfo _harness({
  HarnessId id = HarnessId.claudeCode,
  String displayName = 'Claude Code',
  HarnessStatus status = HarnessStatus.ready,
  String? executablePath = r'C:\tools\claude.exe',
  HarnessAdapterStatus? adapterStatus,
  String? adapterMinVersion,
}) => HarnessInfo(
  id: id,
  displayName: displayName,
  status: status,
  version: status == HarnessStatus.notInstalled ? null : '1.0.0',
  executablePath: executablePath,
  checkedAt: DateTime.utc(2026, 12),
  adapterStatus: adapterStatus,
  adapterMinVersion: adapterMinVersion,
);

void main() {
  for (final (id, status, shown) in [
    (HarnessId.geminiCli, HarnessStatus.ready, true),
    (HarnessId.geminiCli, HarnessStatus.notInstalled, false),
    (HarnessId.antigravity, HarnessStatus.ready, false),
  ]) {
    testWidgets('${id.name} ${status.name}: the question limit notice is '
        '${shown ? 'shown' : 'hidden'}', (tester) async {
      await tester.pumpWidget(
        _wrap(
          HarnessCard(
            harness: _harness(id: id, displayName: 'CLI', status: status),
            isRefreshing: false,
            isGlobalRefreshing: false,
            onRecheck: () {},
            onCopyPath: (_) {},
          ),
        ),
      );

      expect(
        find.textContaining('CLI stops waiting for your answer'),
        shown ? findsOneWidget : findsNothing,
      );
    });
  }

  group('HarnessCard ACP section', () {
    testWidgets('ACP in use renders success badge without code block', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          HarnessCard(
            harness: _harness(adapterStatus: HarnessAdapterStatus.acpInUse),
            isRefreshing: false,
            isGlobalRefreshing: false,
            onRecheck: () {},
            onCopyPath: (_) {},
          ),
        ),
      );

      expect(find.text('ACP in use'), findsOneWidget);
      expect(find.byType(HiveCodeBlock), findsNothing);
      final acpBadge = tester.widget<HiveBadge>(
        find.widgetWithText(HiveBadge, 'ACP in use'),
      );
      expect(acpBadge.tone, HiveBadgeTone.success);
      expect(acpBadge.icon, HiveIcons.check);
    });

    testWidgets(
      'Adapter not installed shows neutral badge, Node guidance, and Claude '
      'command',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            HarnessCard(
              harness: _harness(
                adapterStatus: HarnessAdapterStatus.notInstalled,
              ),
              isRefreshing: false,
              isGlobalRefreshing: false,
              onRecheck: () {},
              onCopyPath: (_) {},
            ),
          ),
        );

        expect(find.text('Adapter not installed: headless'), findsOneWidget);
        expect(find.textContaining('Needs Node'), findsOneWidget);
        expect(
          find.text('npm i -g @agentclientprotocol/claude-agent-acp'),
          findsOneWidget,
        );
        expect(find.byType(HiveCodeBlock), findsOneWidget);
        // No install button inside the ACP section.
        expect(
          find.descendant(
            of: find.widgetWithText(
              HiveInsetPanel,
              'Adapter not installed: headless',
            ),
            matching: find.byType(HiveButton),
          ),
          findsNothing,
        );
      },
    );

    testWidgets('Codex adapter not installed shows codex-acp npm command', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          HarnessCard(
            harness: _harness(
              id: HarnessId.codex,
              displayName: 'Codex',
              executablePath: r'C:\tools\codex.exe',
              adapterStatus: HarnessAdapterStatus.notInstalled,
            ),
            isRefreshing: false,
            isGlobalRefreshing: false,
            onRecheck: () {},
            onCopyPath: (_) {},
          ),
        ),
      );

      expect(
        find.text('npm i -g @agentclientprotocol/codex-acp'),
        findsOneWidget,
      );
      expect(
        find.text('npm i -g @agentclientprotocol/claude-agent-acp'),
        findsNothing,
      );
    });

    testWidgets(
      'Adapter outdated with adapterMinVersion shows warning badge and update '
      'version',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            HarnessCard(
              harness: _harness(
                adapterStatus: HarnessAdapterStatus.outdated,
                adapterMinVersion: '0.113.0',
              ),
              isRefreshing: false,
              isGlobalRefreshing: false,
              onRecheck: () {},
              onCopyPath: (_) {},
            ),
          ),
        );

        expect(find.text('Adapter outdated: headless'), findsOneWidget);
        expect(find.text('Update to 0.113.0 or later.'), findsOneWidget);
        expect(
          find.text('npm i -g @agentclientprotocol/claude-agent-acp'),
          findsOneWidget,
        );
        final acpBadge = tester.widget<HiveBadge>(
          find.widgetWithText(HiveBadge, 'Adapter outdated: headless'),
        );
        expect(acpBadge.tone, HiveBadgeTone.warning);
        expect(acpBadge.icon, HiveIcons.alert);
      },
    );

    testWidgets(
      'Adapter outdated with null adapterMinVersion falls back to Recommended '
      'line',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            HarnessCard(
              harness: _harness(adapterStatus: HarnessAdapterStatus.outdated),
              isRefreshing: false,
              isGlobalRefreshing: false,
              onRecheck: () {},
              onCopyPath: (_) {},
            ),
          ),
        );

        expect(find.text('Adapter outdated: headless'), findsOneWidget);
        expect(find.textContaining('Needs Node'), findsOneWidget);
        expect(find.textContaining('Update to'), findsNothing);
      },
    );

    testWidgets('Not detected (adapterStatus null) hides ACP row', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          HarnessCard(
            harness: _harness(
              status: HarnessStatus.notInstalled,
              executablePath: null,
            ),
            isRefreshing: false,
            isGlobalRefreshing: false,
            onRecheck: () {},
            onCopyPath: (_) {},
          ),
        ),
      );

      expect(find.textContaining('ACP'), findsNothing);
      expect(find.textContaining('Adapter'), findsNothing);
      expect(find.byType(HiveCodeBlock), findsNothing);
    });

    testWidgets(
      'Gemini CLI hides the ACP row because it has no adapter status',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            HarnessCard(
              harness: _harness(
                id: HarnessId.geminiCli,
                displayName: 'Gemini CLI',
              ),
              isRefreshing: false,
              isGlobalRefreshing: false,
              onRecheck: () {},
              onCopyPath: (_) {},
            ),
          ),
        );

        expect(find.textContaining('ACP'), findsNothing);
        expect(find.textContaining('Adapter'), findsNothing);
      },
    );

    testWidgets('Antigravity shows ACP in use without an install command', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          HarnessCard(
            harness: _harness(
              id: HarnessId.antigravity,
              displayName: 'Antigravity',
              adapterStatus: HarnessAdapterStatus.acpInUse,
            ),
            isRefreshing: false,
            isGlobalRefreshing: false,
            onRecheck: () {},
            onCopyPath: (_) {},
          ),
        ),
      );

      expect(find.text('ACP in use'), findsOneWidget);
      expect(find.byType(HiveCodeBlock), findsNothing);
    });

    testWidgets(
      'Antigravity below the ACP minimum shows update guidance only',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            HarnessCard(
              harness: _harness(
                id: HarnessId.antigravity,
                displayName: 'Antigravity',
                adapterStatus: HarnessAdapterStatus.outdated,
                adapterMinVersion: '1.5.0',
              ),
              isRefreshing: false,
              isGlobalRefreshing: false,
              onRecheck: () {},
              onCopyPath: (_) {},
            ),
          ),
        );

        expect(find.text('Update to 1.5.0 or later.'), findsOneWidget);
        expect(find.byType(HiveCodeBlock), findsNothing);
      },
    );

    testWidgets('Copy install command writes npm command to clipboard', (
      tester,
    ) async {
      String? copiedText;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copiedText =
                (call.arguments as Map<dynamic, dynamic>)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      await tester.pumpWidget(
        _wrap(
          HarnessCard(
            harness: _harness(adapterStatus: HarnessAdapterStatus.notInstalled),
            isRefreshing: false,
            isGlobalRefreshing: false,
            onRecheck: () {},
            onCopyPath: (_) {},
          ),
        ),
      );

      await tester.tap(find.bySemanticsLabel('Copy install command'));
      await tester.pump();

      expect(copiedText, 'npm i -g @agentclientprotocol/claude-agent-acp');
    });
  });

  group('HarnessCard ACP accessibility', () {
    testWidgets('large text (2.0x) causes no overflow on the ACP section', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          HarnessCard(
            harness: _harness(adapterStatus: HarnessAdapterStatus.notInstalled),
            isRefreshing: false,
            isGlobalRefreshing: false,
            onRecheck: () {},
            onCopyPath: (_) {},
          ),
          textScale: 2,
        ),
      );

      expect(tester.takeException(), isNull);
    });

    testWidgets('focus order traverses header, path, and ACP actions', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          HarnessCard(
            harness: _harness(adapterStatus: HarnessAdapterStatus.notInstalled),
            isRefreshing: false,
            isGlobalRefreshing: false,
            onRecheck: () {},
            onCopyPath: (_) {},
          ),
        ),
      );

      Future<void> tab() async {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }

      // First card: recheck -> copy path -> copy install command
      await tab();
      expect(FocusManager.instance.primaryFocus?.context?.widget, isNotNull);
      final recheckNode = FocusManager.instance.primaryFocus!;
      expect(
        find.ancestor(
          of: find.byWidget(recheckNode.context!.widget),
          matching: find.byKey(
            const ValueKey<String>('harness_recheck_claude_code'),
          ),
        ),
        findsOneWidget,
      );

      await tab();
      final copyPathNode = FocusManager.instance.primaryFocus!;
      expect(
        find.ancestor(
          of: find.byWidget(copyPathNode.context!.widget),
          matching: find.byKey(
            const ValueKey<String>('harness_copy_claude_code'),
          ),
        ),
        findsOneWidget,
      );

      await tab();
      final copyAcpNode = FocusManager.instance.primaryFocus!;
      expect(
        find.ancestor(
          of: find.byWidget(copyAcpNode.context!.widget),
          matching: find.bySemanticsLabel('Copy install command'),
        ),
        findsOneWidget,
      );
    });
  });

  group('ACP styling states', () {
    testWidgets('keyboard Enter activates the copy install button', (
      tester,
    ) async {
      final previousStrategy = FocusManager.instance.highlightStrategy;
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      addTearDown(
        () => FocusManager.instance.highlightStrategy = previousStrategy,
      );

      String? copiedText;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copiedText =
                (call.arguments as Map<dynamic, dynamic>)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      await tester.pumpWidget(
        _wrap(
          HarnessCard(
            harness: _harness(adapterStatus: HarnessAdapterStatus.notInstalled),
            isRefreshing: false,
            isGlobalRefreshing: false,
            onRecheck: () {},
            onCopyPath: (_) {},
          ),
        ),
      );

      Future<void> tab() async {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }

      // Recheck -> copy path -> copy install command
      await tab();
      await tab();
      await tab();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(copiedText, 'npm i -g @agentclientprotocol/claude-agent-acp');
    });

    testWidgets('ACP guidance and install command use expected token roles', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          HarnessCard(
            harness: _harness(adapterStatus: HarnessAdapterStatus.notInstalled),
            isRefreshing: false,
            isGlobalRefreshing: false,
            onRecheck: () {},
            onCopyPath: (_) {},
          ),
        ),
      );

      final context = tester.element(find.byType(HarnessCard));
      final colors = context.hiveColors;
      final typography = context.hiveTypography;

      final guidanceWidget = tester.widget<Text>(
        find.textContaining('Needs Node'),
      );
      expect(guidanceWidget.style?.color, colors.onSurfaceMuted);

      final commandWidget = tester.widget<SelectableText>(
        find.byType(SelectableText),
      );
      expect(commandWidget.style?.color, colors.onSurface);
      expect(commandWidget.style?.fontFamily, typography.mono.fontFamily);
      expect(commandWidget.style?.fontSize, typography.mono.fontSize);
    });

    testWidgets('copy install button stays enabled while refreshing', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          HarnessCard(
            harness: _harness(adapterStatus: HarnessAdapterStatus.notInstalled),
            isRefreshing: true,
            isGlobalRefreshing: true,
            onRecheck: () {},
            onCopyPath: (_) {},
          ),
        ),
      );

      final copyButton = tester.widget<HiveIconButton>(
        find.ancestor(
          of: find.bySemanticsLabel('Copy install command'),
          matching: find.byType(HiveIconButton),
        ),
      );
      expect(copyButton.onPressed, isNotNull);
    });
  });
}
