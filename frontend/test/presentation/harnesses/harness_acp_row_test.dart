import 'dart:ui' show SemanticsRole;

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
      'Gemini CLI and Antigravity hide ACP row even if adapterStatus is '
      'non-null',
      (tester) async {
        for (final entry in <(HarnessId, String)>[
          (HarnessId.geminiCli, 'Gemini CLI'),
          (HarnessId.antigravity, 'Antigravity'),
        ]) {
          await tester.pumpWidget(
            _wrap(
              HarnessCard(
                harness: _harness(
                  id: entry.$1,
                  displayName: entry.$2,
                  adapterStatus: HarnessAdapterStatus.notInstalled,
                ),
                isRefreshing: false,
                isGlobalRefreshing: false,
                onRecheck: () {},
                onCopyPath: (_) {},
              ),
            ),
          );

          expect(find.textContaining('Adapter'), findsNothing);
          expect(find.byType(HiveCodeBlock), findsNothing);
        }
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

  group('HarnessCard Antigravity account-risk banner', () {
    testWidgets(
      'shows permanent banner on Antigravity including notInstalled and '
      'outdated, and opens confirmed FAQ URL',
      (tester) async {
        Uri? openedUri;
        for (final status in <HarnessStatus>[
          HarnessStatus.ready,
          HarnessStatus.notInstalled,
          HarnessStatus.outdated,
        ]) {
          openedUri = null;
          await tester.pumpWidget(
            _wrap(
              HarnessCard(
                harness: _harness(
                  id: HarnessId.antigravity,
                  displayName: 'Antigravity',
                  status: status,
                  executablePath: status == HarnessStatus.notInstalled
                      ? null
                      : r'C:\tools\agy.exe',
                ),
                isRefreshing: false,
                isGlobalRefreshing: false,
                onRecheck: () {},
                onCopyPath: (_) {},
                onOpenUrl: (uri) => openedUri = uri,
              ),
            ),
          );

          final bannerFinder = find.byKey(
            const ValueKey<String>('harness_acp_risk_banner'),
          );
          expect(bannerFinder, findsOneWidget);
          expect(find.text('Account risk'), findsOneWidget);
          expect(
            find.text(
              'Google has not explicitly authorized using a consumer plan from '
              "Agentic Hive. It may suspend the account's Antigravity access, "
              'reportedly also for its family group.',
            ),
            findsOneWidget,
          );
          // No dismiss button on the permanent banner.
          expect(
            find.descendant(
              of: bannerFinder,
              matching: find.byType(HiveIconButton),
            ),
            findsNothing,
          );

          if (status == HarnessStatus.outdated) {
            expect(
              find.text(
                lookupAppLocalizations(const Locale('en'))
                    .harnessStatusOutdated,
              ),
              findsOneWidget,
            );
          }

          await tester.tap(
            find.byKey(const ValueKey<String>('harness_acp_risk_faq')),
          );
          await tester.pump();
          expect(openedUri, Uri.parse('https://antigravity.google/docs/faq/'));
        }
      },
    );

    testWidgets('null onOpenUrl leaves FAQ button disabled without crashing', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          HarnessCard(
            harness: _harness(
              id: HarnessId.antigravity,
              displayName: 'Antigravity',
            ),
            isRefreshing: false,
            isGlobalRefreshing: false,
            onRecheck: () {},
            onCopyPath: (_) {},
          ),
        ),
      );

      final button = tester.widget<HiveButton>(
        find.byKey(const ValueKey<String>('harness_acp_risk_faq')),
      );
      expect(button.onPressed, isNull);
    });

    testWidgets(
      'semantics: banner is a non-live warning region with Account risk and '
      'FAQ button has accessible name',
      (tester) async {
        final handle = tester.ensureSemantics();

        await tester.pumpWidget(
          _wrap(
            HarnessCard(
              harness: _harness(
                id: HarnessId.antigravity,
                displayName: 'Antigravity',
              ),
              isRefreshing: false,
              isGlobalRefreshing: false,
              onRecheck: () {},
              onCopyPath: (_) {},
              onOpenUrl: (_) {},
            ),
          ),
        );

        expect(
          tester.getSemantics(find.text('Read the FAQ')),
          isSemantics(
            isButton: true,
            isEnabled: true,
            hasTapAction: true,
            label: 'Read the FAQ',
          ),
        );
        expect(find.bySemanticsLabel('Account risk'), findsOneWidget);

        final region = find.semantics.byLabel('Warning');
        final data = region.evaluate().single.getSemanticsData();
        expect(data.role, SemanticsRole.region);
        expect(data.flagsCollection.isLiveRegion, isFalse);
        expect(
          find.semantics.descendant(
            of: region,
            matching: find.semantics.byLabel(RegExp('Account risk')),
          ),
          findsOne,
        );

        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        handle.dispose();
      },
    );

    testWidgets('large text (2.0x) causes no overflow on ACP and banner', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              HarnessCard(
                harness: _harness(
                  adapterStatus: HarnessAdapterStatus.notInstalled,
                ),
                isRefreshing: false,
                isGlobalRefreshing: false,
                onRecheck: () {},
                onCopyPath: (_) {},
              ),
              HarnessCard(
                harness: _harness(
                  id: HarnessId.antigravity,
                  displayName: 'Antigravity',
                ),
                isRefreshing: false,
                isGlobalRefreshing: false,
                onRecheck: () {},
                onCopyPath: (_) {},
                onOpenUrl: (_) {},
              ),
            ],
          ),
          textScale: 2,
        ),
      );

      expect(tester.takeException(), isNull);
    });

    testWidgets('focus order traverses header, path, and ACP / FAQ actions', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              HarnessCard(
                harness: _harness(
                  adapterStatus: HarnessAdapterStatus.notInstalled,
                ),
                isRefreshing: false,
                isGlobalRefreshing: false,
                onRecheck: () {},
                onCopyPath: (_) {},
              ),
              HarnessCard(
                harness: _harness(
                  id: HarnessId.antigravity,
                  displayName: 'Antigravity',
                ),
                isRefreshing: false,
                isGlobalRefreshing: false,
                onRecheck: () {},
                onCopyPath: (_) {},
                onOpenUrl: (_) {},
              ),
            ],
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

      // Second card: recheck -> Read the FAQ -> copy path
      await tab();
      final agyRecheckNode = FocusManager.instance.primaryFocus!;
      expect(
        find.ancestor(
          of: find.byWidget(agyRecheckNode.context!.widget),
          matching: find.byKey(
            const ValueKey<String>('harness_recheck_antigravity'),
          ),
        ),
        findsOneWidget,
      );

      await tab();
      final faqNode = FocusManager.instance.primaryFocus!;
      expect(
        find.ancestor(
          of: find.byWidget(faqNode.context!.widget),
          matching: find.byKey(const ValueKey<String>('harness_acp_risk_faq')),
        ),
        findsOneWidget,
      );
    });
  });

  group('ACP styling states', () {
    testWidgets('keyboard Enter activates FAQ button and copy install button', (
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

      Uri? openedUri;
      await tester.pumpWidget(
        _wrap(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              HarnessCard(
                harness: _harness(
                  id: HarnessId.antigravity,
                  displayName: 'Antigravity',
                ),
                isRefreshing: false,
                isGlobalRefreshing: false,
                onRecheck: () {},
                onCopyPath: (_) {},
                onOpenUrl: (uri) => openedUri = uri,
              ),
              HarnessCard(
                harness: _harness(
                  adapterStatus: HarnessAdapterStatus.notInstalled,
                ),
                isRefreshing: false,
                isGlobalRefreshing: false,
                onRecheck: () {},
                onCopyPath: (_) {},
              ),
            ],
          ),
        ),
      );

      Future<void> tab() async {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }

      // Antigravity card: recheck -> Read the FAQ
      await tab();
      await tab();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(openedUri, antigravityFaqUri);

      // Antigravity copy path -> Claude Code recheck -> copy path -> copy cmd
      await tab();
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

    testWidgets('FAQ and copy install buttons stay enabled while refreshing', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              HarnessCard(
                harness: _harness(
                  id: HarnessId.antigravity,
                  displayName: 'Antigravity',
                ),
                isRefreshing: true,
                isGlobalRefreshing: true,
                onRecheck: () {},
                onCopyPath: (_) {},
                onOpenUrl: (_) {},
              ),
              HarnessCard(
                harness: _harness(
                  adapterStatus: HarnessAdapterStatus.notInstalled,
                ),
                isRefreshing: true,
                isGlobalRefreshing: true,
                onRecheck: () {},
                onCopyPath: (_) {},
              ),
            ],
          ),
        ),
      );

      final faqButton = tester.widget<HiveButton>(
        find.byKey(const ValueKey<String>('harness_acp_risk_faq')),
      );
      expect(faqButton.onPressed, isNotNull);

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
