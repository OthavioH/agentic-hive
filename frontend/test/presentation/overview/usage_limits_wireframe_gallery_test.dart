import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:agentic_hive_frontend/core/backend/backend_connection.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/harnesses/usage_limits_repository_impl.dart';
import 'package:agentic_hive_frontend/data/overview/overview_providers.dart';
import 'package:agentic_hive_frontend/data/pauses/pause_providers.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/overview/controllers/overview_controller.dart';
import 'package:agentic_hive_frontend/presentation/overview/pages/overview_page.dart';
import 'package:agentic_hive_frontend/presentation/overview/widgets/overview_usage_limits_section.dart';
import 'package:agentic_hive_frontend/presentation/workflows/node_visuals.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../support/fake_backend_session.dart';
import '../pauses/fake_pause_repository.dart';
import 'fake_overview_repository.dart';
import 'fake_usage_limits_repository.dart';

const String _captureDir = String.fromEnvironment('HIVE_CAPTURE_DIR');
const int _tooltipHoverSeconds = 1;
const Duration _tooltipHoverDelay = Duration(seconds: _tooltipHoverSeconds);

Future<void> _loadFonts() async {
  const fonts = <String, String>{
    'BricolageGrotesque':
        'assets/fonts/bricolage_grotesque/BricolageGrotesque-Variable.ttf',
    'Geist': 'assets/fonts/geist/Geist-Variable.ttf',
    'GeistMono': 'assets/fonts/geist_mono/GeistMono-Variable.ttf',
  };
  for (final entry in fonts.entries) {
    final bytes = await File('../design_system/${entry.value}').readAsBytes();
    final loader = FontLoader('packages/design_system/${entry.key}')
      ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
    await loader.load();
  }
}

Future<void> _capture(WidgetTester tester, Key key, String name) async {
  if (_captureDir.isEmpty) return;
  Directory(_captureDir).createSync(recursive: true);
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  });
  File(p.join(_captureDir, '$name.png')).writeAsBytesSync(bytes!);
}

void main() {
  setUpAll(_loadFonts);

  final baseNow = DateTime.utc(2026, 12, 4, 12);

  final snapshot = OverviewSnapshot(
    metrics: const OverviewMetrics(
      activeRunsCount: 1,
      activeNodesCount: 1,
      pendingPausesCount: 0,
      succeededLast24hCount: 4,
      failedLast24hCount: 0,
    ),
    activeRuns: <ActiveRunSummary>[
      ActiveRunSummary(
        runId: 'run-1',
        workflowName: 'Spec #399',
        status: RunStatus.running,
        startedAt: DateTime.utc(2026, 12, 4, 11, 57),
        activeNodeCount: 1,
      ),
    ],
    activeNodes: <ActiveNodeSummary>[
      ActiveNodeSummary(
        runId: 'run-1',
        workflowName: 'Spec #399',
        nodeId: 'implement',
        nodeType: 'harness.codex',
        nodeLabel: 'Implement',
        status: ActiveNodeStatus.running,
        startedAt: DateTime.utc(2026, 12, 4, 11, 59),
      ),
    ],
    pendingPauses: const <PendingPauseSummary>[],
    recentRuns: const <RunSummary>[],
  );

  // A null report keeps the repository pending (loading state).
  final cells = <String, HarnessUsageReport?>{
    'loading': null,
    'progressive-partial': HarnessUsageReport(
      anyRefreshing: true,
      harnesses: <HarnessUsage>[
        HarnessUsage(
          harnessId: HarnessId.codex,
          checkedAt: baseNow,
          groups: <UsageLimitGroup>[
            UsageLimitGroup(
              windows: <UsageLimitWindow>[
                UsageLimitWindow(
                  id: '5h',
                  durationMinutes: 300,
                  usedFraction: 0.42,
                  resetsAt: DateTime.utc(2026, 12, 4, 14),
                ),
              ],
            ),
          ],
        ),
      ],
    ),
    'fresh-multi': HarnessUsageReport(
      harnesses: <HarnessUsage>[
        HarnessUsage(
          harnessId: HarnessId.claudeCode,
          checkedAt: DateTime.utc(2026, 12, 4, 11, 58),
          groups: <UsageLimitGroup>[
            UsageLimitGroup(
              windows: <UsageLimitWindow>[
                UsageLimitWindow(
                  id: '5h',
                  durationMinutes: 300,
                  usedFraction: 0.35,
                  resetsAt: DateTime.utc(2026, 12, 4, 15),
                ),
              ],
            ),
          ],
        ),
        HarnessUsage(
          harnessId: HarnessId.codex,
          checkedAt: baseNow,
          groups: <UsageLimitGroup>[
            UsageLimitGroup(
              windows: <UsageLimitWindow>[
                UsageLimitWindow(
                  id: '5h',
                  durationMinutes: 300,
                  usedFraction: 0.62,
                  resetsAt: DateTime.utc(2026, 12, 4, 14),
                ),
              ],
            ),
          ],
        ),
        HarnessUsage(
          harnessId: HarnessId.antigravity,
          checkedAt: DateTime.utc(2026, 12, 4, 11, 31),
          groups: <UsageLimitGroup>[
            UsageLimitGroup(
              name: 'Gemini Models',
              windows: <UsageLimitWindow>[
                UsageLimitWindow(
                  id: 'gemini-5h',
                  durationMinutes: 300,
                  usedFraction: 0.25,
                  resetsAt: DateTime.utc(2026, 12, 4, 15),
                ),
              ],
            ),
            UsageLimitGroup(
              name: 'Claude and GPT models',
              windows: <UsageLimitWindow>[
                UsageLimitWindow(
                  id: '3p-5h',
                  durationMinutes: 300,
                  usedFraction: 0.80,
                  resetsAt: DateTime.utc(2026, 12, 4, 16),
                ),
              ],
            ),
          ],
        ),
      ],
    ),
    'card-refreshing': HarnessUsageReport(
      harnesses: <HarnessUsage>[
        HarnessUsage(
          harnessId: HarnessId.codex,
          checkedAt: DateTime.utc(2026, 12, 4, 11, 56),
          isRefreshing: true,
          groups: <UsageLimitGroup>[
            UsageLimitGroup(
              windows: <UsageLimitWindow>[
                UsageLimitWindow(
                  id: '5h',
                  durationMinutes: 300,
                  usedFraction: 0.62,
                  resetsAt: DateTime.utc(2026, 12, 4, 14),
                ),
              ],
            ),
          ],
        ),
      ],
    ),
    'stale': HarnessUsageReport(
      harnesses: <HarnessUsage>[
        HarnessUsage(
          harnessId: HarnessId.claudeCode,
          checkedAt: DateTime.utc(2026, 12, 4, 11, 31),
          isStale: true,
          groups: <UsageLimitGroup>[
            UsageLimitGroup(
              windows: <UsageLimitWindow>[
                UsageLimitWindow(
                  id: '5h',
                  durationMinutes: 300,
                  usedFraction: 0.55,
                  resetsAt: DateTime.utc(2026, 12, 4, 14),
                ),
              ],
            ),
          ],
        ),
      ],
    ),
    'success-neutral-warning-danger': HarnessUsageReport(
      harnesses: <HarnessUsage>[
        HarnessUsage(
          harnessId: HarnessId.codex,
          checkedAt: baseNow,
          groups: <UsageLimitGroup>[
            UsageLimitGroup(
              windows: <UsageLimitWindow>[
                UsageLimitWindow(
                  id: '5h',
                  durationMinutes: 300,
                  usedFraction: 0.62,
                  resetsAt: DateTime.utc(2026, 12, 4, 14),
                ),
                UsageLimitWindow(
                  id: 'weekly',
                  durationMinutes: 10080,
                  usedFraction: 0.74,
                  resetsAt: DateTime.utc(2026, 12, 7, 12),
                ),
              ],
            ),
          ],
        ),
        HarnessUsage(
          harnessId: HarnessId.claudeCode,
          checkedAt: baseNow,
          groups: <UsageLimitGroup>[
            UsageLimitGroup(
              windows: <UsageLimitWindow>[
                UsageLimitWindow(
                  id: '5h',
                  durationMinutes: 300,
                  usedFraction: 1,
                  resetsAt: DateTime.utc(2026, 12, 4, 12, 45),
                ),
              ],
            ),
          ],
        ),
      ],
    ),
    'antigravity-groups-disabled': HarnessUsageReport(
      harnesses: <HarnessUsage>[
        HarnessUsage(
          harnessId: HarnessId.antigravity,
          checkedAt: baseNow,
          groups: <UsageLimitGroup>[
            UsageLimitGroup(
              name: 'Gemini Models',
              windows: <UsageLimitWindow>[
                UsageLimitWindow(
                  id: 'gemini-5h',
                  durationMinutes: 300,
                  usedFraction: 0.35,
                  resetsAt: DateTime.utc(2026, 12, 4, 15),
                ),
              ],
            ),
            UsageLimitGroup(
              name: 'Claude and GPT models',
              windows: <UsageLimitWindow>[
                UsageLimitWindow(
                  id: '3p-5h',
                  durationMinutes: 300,
                  usedFraction: 1,
                  resetsAt: DateTime.utc(2026, 12, 6, 12),
                  disabled: true,
                ),
              ],
            ),
          ],
        ),
      ],
    ),
    'unparsed-claude-reset': HarnessUsageReport(
      harnesses: <HarnessUsage>[
        HarnessUsage(
          harnessId: HarnessId.claudeCode,
          checkedAt: baseNow,
          groups: const <UsageLimitGroup>[
            UsageLimitGroup(
              windows: <UsageLimitWindow>[
                UsageLimitWindow(
                  id: '5h',
                  durationMinutes: 300,
                  usedFraction: 0.28,
                  resetText: 'Dec 2, 2:50pm (America/Sao_Paulo)',
                ),
              ],
            ),
          ],
        ),
      ],
    ),
    'offline': HarnessUsageReport(
      harnesses: <HarnessUsage>[
        HarnessUsage(
          harnessId: HarnessId.codex,
          checkedAt: DateTime.utc(2026, 12, 4, 11, 48),
          groups: <UsageLimitGroup>[
            UsageLimitGroup(
              windows: <UsageLimitWindow>[
                UsageLimitWindow(
                  id: '5h',
                  durationMinutes: 300,
                  usedFraction: 0.62,
                  resetsAt: DateTime.utc(2026, 12, 4, 14),
                ),
              ],
            ),
          ],
        ),
      ],
    ),
  };

  final themes = <String, ThemeData>{
    'light': HiveTheme.light(),
    'dark': HiveTheme.dark(),
  };

  Future<void> pumpCell(
    WidgetTester tester, {
    required Size size,
    required double textScale,
    required ThemeData theme,
    required String name,
    required HarnessUsageReport? report,
    bool isOnline = true,
    Future<void> Function(WidgetTester tester)? afterScroll,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final overviewRepo = FakeOverviewRepository(
      initialResult: Success<OverviewSnapshot>(snapshot),
    );
    final pauseRepo = FakePauseRepository();
    final session = FakeBackendSession();
    final completer = report == null
        ? Completer<Result<HarnessUsageReport>>()
        : null;
    final usageRepo = FakeUsageLimitsRepository(
      nextResult: report != null
          ? Success<HarnessUsageReport>(report)
          : const Success<HarnessUsageReport>(
              HarnessUsageReport(harnesses: <HarnessUsage>[]),
            ),
      pendingCompleter: completer,
    );
    addTearDown(() async {
      await session.close();
      await overviewRepo.dispose();
      await pauseRepo.dispose();
    });

    final boundaryKey = UniqueKey();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          overviewRepositoryProvider.overrideWithValue(overviewRepo),
          pauseRepositoryProvider.overrideWithValue(pauseRepo),
          usageLimitsRepositoryProvider.overrideWithValue(usageRepo),
          if (isOnline)
            backendConnectionProvider.overrideWith(
              () => FakeBackendConnection(session),
            ),
          overviewClockConfigProvider.overrideWithValue(
            OverviewClockConfig(now: () => baseNow),
          ),
        ],
        child: NodeVisualScope(
          registry: createNodeVisualRegistry(),
          child: RepaintBoundary(
            key: boundaryKey,
            child: MaterialApp(
              theme: theme,
              debugShowCheckedModeBanner: false,
              localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(textScale)),
                child: child!,
              ),
              home: const Scaffold(body: OverviewPage()),
            ),
          ),
        ),
      ),
    );

    final hasSpinner =
        report == null || report.harnesses.any((h) => h.isRefreshing);
    if (hasSpinner) {
      await tester.pump();
      await tester.pump();
    } else {
      await tester.pumpAndSettle();
    }

    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -600),
    );
    await tester.pump();

    if (afterScroll != null) {
      await afterScroll(tester);
    }

    expect(tester.takeException(), isNull);
    await _capture(tester, boundaryKey, name);
  }

  Future<void> hoverStaleBadge(WidgetTester tester) async {
    final badge = find.descendant(
      of: find.byType(OverviewUsageLimitsSection),
      matching: find.byType(HiveBadge),
    );
    expect(badge, findsOneWidget);
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(gesture.removePointer);
    await gesture.addPointer(location: Offset.zero);
    await tester.pump();
    await gesture.moveTo(tester.getCenter(badge));
    await tester.pump(_tooltipHoverDelay);
    await tester.pumpAndSettle();
    expect(
      find.text('Last refresh failed. Showing cached limits.'),
      findsOneWidget,
    );
  }

  for (final size in const <Size>[
    Size(800, 700),
    Size(1280, 800),
    Size(1440, 900),
  ]) {
    for (final theme in themes.entries) {
      for (final cell in cells.entries) {
        final name =
            '${cell.key}_${size.width.toInt()}x${size.height.toInt()}_'
            '${theme.key}';
        testWidgets(name, (tester) async {
          await pumpCell(
            tester,
            size: size,
            textScale: 1,
            theme: theme.value,
            name: name,
            report: cell.value,
            isOnline: cell.key != 'offline',
            afterScroll: cell.key == 'stale' ? hoverStaleBadge : null,
          );
        });
      }
    }
  }

  for (final entry in <({String cell, Size size, String themeKey})>[
    (cell: 'fresh-multi', size: const Size(1280, 800), themeKey: 'light'),
    (cell: 'fresh-multi', size: const Size(1280, 800), themeKey: 'dark'),
    (cell: 'stale', size: const Size(1280, 800), themeKey: 'light'),
    (cell: 'stale', size: const Size(1280, 800), themeKey: 'dark'),
    (cell: 'stale', size: const Size(800, 700), themeKey: 'light'),
  ]) {
    final name =
        '${entry.cell}_large-text_${entry.size.width.toInt()}x'
        '${entry.size.height.toInt()}_${entry.themeKey}';
    testWidgets(name, (tester) async {
      await pumpCell(
        tester,
        size: entry.size,
        textScale: 1.3,
        theme: themes[entry.themeKey]!,
        name: name,
        report: cells[entry.cell],
        afterScroll: entry.cell == 'stale' ? hoverStaleBadge : null,
      );
    });
  }

  for (final theme in themes.entries) {
    final hoverName = 'fresh-multi_refresh-hover_1280x800_${theme.key}';
    testWidgets(hoverName, (tester) async {
      final previousStrategy = FocusManager.instance.highlightStrategy;
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      addTearDown(() {
        FocusManager.instance.highlightStrategy = previousStrategy;
      });

      await pumpCell(
        tester,
        size: const Size(1280, 800),
        textScale: 1,
        theme: theme.value,
        name: hoverName,
        report: cells['fresh-multi'],
        afterScroll: (tester) async {
          final refresh = find.byKey(const Key('usage_limits_refresh_codex'));
          final gesture = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
          );
          addTearDown(gesture.removePointer);
          await gesture.addPointer(location: Offset.zero);
          await tester.pump();
          await gesture.moveTo(tester.getCenter(refresh));
          await tester.pumpAndSettle();
        },
      );
    });

    final pressedName = 'fresh-multi_refresh-pressed_1280x800_${theme.key}';
    testWidgets(pressedName, (tester) async {
      await pumpCell(
        tester,
        size: const Size(1280, 800),
        textScale: 1,
        theme: theme.value,
        name: pressedName,
        report: cells['fresh-multi'],
        afterScroll: (tester) async {
          final refresh = find.byKey(const Key('usage_limits_refresh_codex'));
          final gesture = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
          );
          addTearDown(gesture.removePointer);
          addTearDown(gesture.up);
          await gesture.addPointer(location: Offset.zero);
          await gesture.down(tester.getCenter(refresh));
          await tester.pumpAndSettle();
        },
      );
    });

    final focusedName = 'fresh-multi_refresh-focused_1280x800_${theme.key}';
    testWidgets(focusedName, (tester) async {
      final previousStrategy = FocusManager.instance.highlightStrategy;
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      addTearDown(() {
        FocusManager.instance.highlightStrategy = previousStrategy;
      });

      await pumpCell(
        tester,
        size: const Size(1280, 800),
        textScale: 1,
        theme: theme.value,
        name: focusedName,
        report: cells['fresh-multi'],
        afterScroll: (tester) async {
          final ringFinder = find.descendant(
            of: find.byKey(const Key('usage_limits_refresh_codex')),
            matching: find.byType(HiveFocusRing),
          );
          for (var i = 0; i < 40; i++) {
            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.pump();
            if (tester.widget<HiveFocusRing>(ringFinder).focused) {
              break;
            }
          }
          expect(tester.widget<HiveFocusRing>(ringFinder).focused, isTrue);
        },
      );
    });

    final offlineHoverName = 'offline-reason-hover_1280x800_${theme.key}';
    testWidgets(offlineHoverName, (tester) async {
      await pumpCell(
        tester,
        size: const Size(1280, 800),
        textScale: 1,
        theme: theme.value,
        name: offlineHoverName,
        report: cells['offline'],
        isOnline: false,
        afterScroll: (tester) async {
          final refresh = find.byKey(const Key('usage_limits_refresh_codex'));
          final gesture = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
          );
          addTearDown(gesture.removePointer);
          await gesture.addPointer(location: Offset.zero);
          await tester.pump();
          await gesture.moveTo(tester.getCenter(refresh));
          await tester.pump(_tooltipHoverDelay);
          await tester.pumpAndSettle();
          expect(find.text('Backend is offline.'), findsOneWidget);
        },
      );
    });
  }

  for (final theme in themes.entries) {
    final name = 'antigravity-groups-disabled_focused_1280x800_${theme.key}';
    testWidgets(name, (tester) async {
      final previousStrategy = FocusManager.instance.highlightStrategy;
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      addTearDown(() {
        FocusManager.instance.highlightStrategy = previousStrategy;
      });

      await pumpCell(
        tester,
        size: const Size(1280, 800),
        textScale: 1,
        theme: theme.value,
        name: name,
        report: cells['antigravity-groups-disabled'],
        afterScroll: (tester) async {
          final ringFinder = find.ancestor(
            of: find.byKey(
              const Key('usage_limits_meter_antigravity_gemini-5h'),
            ),
            matching: find.byType(HiveFocusRing),
          );
          for (var i = 0; i < 40; i++) {
            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.pump();
            if (tester.widget<HiveFocusRing>(ringFinder).focused) {
              break;
            }
          }
          expect(tester.widget<HiveFocusRing>(ringFinder).focused, isTrue);
        },
      );
    });
  }
}
