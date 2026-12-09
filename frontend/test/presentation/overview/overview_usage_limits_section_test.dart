import 'package:agentic_hive_frontend/core/result/failure.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/overview/utils/usage_limits_l10n.dart';
import 'package:agentic_hive_frontend/presentation/overview/widgets/overview_usage_limits_section.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final baseNow = DateTime.utc(2026, 12, 4, 12);

  Future<void> pumpSection(
    WidgetTester tester,
    AsyncValue<HarnessUsageReport> report, {
    double textScale = 1.0,
    Size size = const Size(800, 700),
    bool isOnline = true,
    ValueChanged<HarnessId>? onRefreshHarness,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: HiveTheme.dark(),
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
        home: Scaffold(
          body: SingleChildScrollView(
            child: OverviewUsageLimitsSection(
              report: report,
              now: baseNow,
              isOnline: isOnline,
              onRefreshHarness: onRefreshHarness ?? (_) {},
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('loading state shows section header and HiveSpinner', (
    tester,
  ) async {
    await pumpSection(tester, const AsyncLoading<HarnessUsageReport>());

    expect(find.text('Usage limits'), findsOneWidget);
    expect(find.byType(HiveSpinner), findsOneWidget);
  });

  testWidgets('empty report hides section', (tester) async {
    await pumpSection(
      tester,
      const AsyncData<HarnessUsageReport>(
        HarnessUsageReport(harnesses: <HarnessUsage>[]),
      ),
    );

    expect(find.text('Usage limits'), findsNothing);
    expect(find.byType(HiveCard), findsNothing);
  });

  testWidgets('error state hides section', (tester) async {
    await pumpSection(
      tester,
      const AsyncError<HarnessUsageReport>(
        NetworkFailure('offline'),
        StackTrace.empty,
      ),
    );

    expect(find.text('Usage limits'), findsNothing);
    expect(find.byType(HiveCard), findsNothing);
  });

  testWidgets('success renders neutral 62% window with relative reset', (
    tester,
  ) async {
    final report = HarnessUsageReport(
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
              ],
            ),
          ],
        ),
      ],
    );

    await pumpSection(tester, AsyncData<HarnessUsageReport>(report));

    expect(find.text('Usage limits'), findsOneWidget);
    expect(find.text('Codex'), findsOneWidget);
    expect(find.text('5-hour'), findsOneWidget);
    expect(find.text('62% used · resets in 2 h'), findsOneWidget);

    final meter = tester.widget<HiveMeter>(
      find.byKey(const Key('usage_limits_meter_codex_5h')),
    );
    expect(meter.tone, isNull);
  });

  testWidgets('warning and danger thresholds and 100% cap', (tester) async {
    final report = HarnessUsageReport(
      harnesses: <HarnessUsage>[
        HarnessUsage(
          harnessId: HarnessId.claudeCode,
          checkedAt: baseNow,
          groups: const <UsageLimitGroup>[
            UsageLimitGroup(
              windows: <UsageLimitWindow>[
                UsageLimitWindow(
                  id: 'warn',
                  durationMinutes: 300,
                  usedFraction: 0.74,
                ),
                UsageLimitWindow(
                  id: 'danger',
                  durationMinutes: 10080,
                  usedFraction: 1.3,
                ),
              ],
            ),
          ],
        ),
      ],
    );

    await pumpSection(tester, AsyncData<HarnessUsageReport>(report));

    final warnMeter = tester.widget<HiveMeter>(
      find.byKey(const Key('usage_limits_meter_claude_code_warn')),
    );
    expect(warnMeter.tone, HiveFeedbackTone.warning);
    expect(find.text('74% used'), findsOneWidget);

    final dangerMeter = tester.widget<HiveMeter>(
      find.byKey(const Key('usage_limits_meter_claude_code_danger')),
    );
    expect(dangerMeter.tone, HiveFeedbackTone.danger);
    expect(find.text('100% used'), findsOneWidget);
  });

  testWidgets('antigravity groups render sub-headings and disabled note', (
    tester,
  ) async {
    final report = HarnessUsageReport(
      harnesses: <HarnessUsage>[
        HarnessUsage(
          harnessId: HarnessId.antigravity,
          checkedAt: baseNow,
          groups: <UsageLimitGroup>[
            UsageLimitGroup(
              name: 'Gemini Models',
              windows: <UsageLimitWindow>[
                UsageLimitWindow(
                  id: 'g-5h',
                  durationMinutes: 300,
                  usedFraction: 0.4,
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
    );

    await pumpSection(tester, AsyncData<HarnessUsageReport>(report));

    expect(find.text('Antigravity'), findsOneWidget);
    expect(find.text('Gemini Models'), findsOneWidget);
    expect(find.text('Claude and GPT models'), findsOneWidget);
    expect(find.text('Paused until the weekly limit resets'), findsOneWidget);

    final disabledMeter = tester.widget<HiveMeter>(
      find.byKey(const Key('usage_limits_meter_antigravity_3p-5h')),
    );
    expect(disabledMeter.disabled, isTrue);
  });

  testWidgets('unparsed reset shows raw text without HiveTooltip', (
    tester,
  ) async {
    final report = HarnessUsageReport(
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
                  usedFraction: 0.25,
                  resetText: 'Dec 2, 2:50pm (America/Sao_Paulo)',
                ),
              ],
            ),
          ],
        ),
      ],
    );

    await pumpSection(tester, AsyncData<HarnessUsageReport>(report));

    expect(
      find.text('25% used · resets Dec 2, 2:50pm (America/Sao_Paulo)'),
      findsOneWidget,
    );
    expect(
      find.ancestor(
        of: find.byKey(const Key('usage_limits_meter_claude_code_5h')),
        matching: find.byType(HiveTooltip),
      ),
      findsNothing,
    );
  });

  testWidgets('resetsAt wraps meter in focusable HiveTooltip', (tester) async {
    final resetsAt = DateTime.utc(2026, 12, 4, 14);
    final report = HarnessUsageReport(
      harnesses: <HarnessUsage>[
        HarnessUsage(
          harnessId: HarnessId.codex,
          checkedAt: baseNow,
          groups: <UsageLimitGroup>[
            UsageLimitGroup(
              windows: <UsageLimitWindow>[
                UsageLimitWindow(
                  id: '30d',
                  durationMinutes: 43200,
                  usedFraction: 0.62,
                  resetsAt: resetsAt,
                ),
              ],
            ),
          ],
        ),
      ],
    );

    await pumpSection(tester, AsyncData<HarnessUsageReport>(report));

    final tooltipFinder = find.ancestor(
      of: find.byKey(const Key('usage_limits_meter_codex_30d')),
      matching: find.byType(HiveTooltip),
    );
    expect(tooltipFinder, findsOneWidget);
    final tooltip = tester.widget<HiveTooltip>(tooltipFinder);
    expect(tooltip.message, UsageLimitsL10n.resetAbsolute(resetsAt));
    expect(
      find.ancestor(of: tooltipFinder, matching: find.byType(Focus)),
      findsWidgets,
    );
  });

  testWidgets('partial report renders only reported harnesses', (tester) async {
    final report = HarnessUsageReport(
      harnesses: <HarnessUsage>[
        HarnessUsage(
          harnessId: HarnessId.geminiCli,
          checkedAt: baseNow,
          groups: const <UsageLimitGroup>[
            UsageLimitGroup(
              windows: <UsageLimitWindow>[
                UsageLimitWindow(
                  id: 'daily',
                  durationMinutes: 1440,
                  usedFraction: 0.1,
                ),
              ],
            ),
          ],
        ),
      ],
    );

    await pumpSection(tester, AsyncData<HarnessUsageReport>(report));

    expect(find.text('Gemini CLI'), findsOneWidget);
    expect(find.text('Codex'), findsNothing);
    expect(find.text('Claude Code'), findsNothing);
    expect(find.text('Antigravity'), findsNothing);
  });

  testWidgets('semantics label matches expected format', (tester) async {
    final handle = tester.ensureSemantics();
    try {
      final report = HarnessUsageReport(
        harnesses: <HarnessUsage>[
          HarnessUsage(
            harnessId: HarnessId.codex,
            checkedAt: baseNow,
            groups: <UsageLimitGroup>[
              UsageLimitGroup(
                windows: <UsageLimitWindow>[
                  UsageLimitWindow(
                    id: '30d',
                    durationMinutes: 43200,
                    usedFraction: 0.62,
                    resetsAt: DateTime.utc(2026, 12, 4, 14),
                  ),
                ],
              ),
            ],
          ),
        ],
      );

      await pumpSection(tester, AsyncData<HarnessUsageReport>(report));

      final semantics = tester.getSemantics(
        find.byKey(const Key('usage_limits_meter_codex_30d')),
      );
      expect(semantics.label, 'Codex 30-day: 62% used, resets in 2 h');
    } finally {
      handle.dispose();
    }
  });

  testWidgets('large text at 800px width renders without overflow', (
    tester,
  ) async {
    final report = HarnessUsageReport(
      harnesses: <HarnessUsage>[
        HarnessUsage(
          harnessId: HarnessId.claudeCode,
          checkedAt: baseNow,
          groups: <UsageLimitGroup>[
            UsageLimitGroup(
              windows: <UsageLimitWindow>[
                UsageLimitWindow(
                  id: '5h',
                  durationMinutes: 300,
                  usedFraction: 0.74,
                  resetsAt: DateTime.utc(2026, 12, 4, 14),
                ),
              ],
            ),
          ],
        ),
      ],
    );

    await pumpSection(
      tester,
      AsyncData<HarnessUsageReport>(report),
      textScale: 2,
    );

    expect(tester.takeException(), isNull);
  });

  testWidgets('keyboard focus shows focus ring on tooltip meter', (
    tester,
  ) async {
    final previousStrategy = FocusManager.instance.highlightStrategy;
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    addTearDown(() {
      FocusManager.instance.highlightStrategy = previousStrategy;
    });

    final report = HarnessUsageReport(
      harnesses: <HarnessUsage>[
        HarnessUsage(
          harnessId: HarnessId.codex,
          checkedAt: baseNow,
          groups: <UsageLimitGroup>[
            UsageLimitGroup(
              windows: <UsageLimitWindow>[
                UsageLimitWindow(
                  id: '30d',
                  durationMinutes: 43200,
                  usedFraction: 0.62,
                  resetsAt: DateTime.utc(2026, 12, 4, 14),
                ),
              ],
            ),
          ],
        ),
      ],
    );

    await pumpSection(tester, AsyncData<HarnessUsageReport>(report));

    final meterFinder = find.byKey(const Key('usage_limits_meter_codex_30d'));
    final ringFinder = find.ancestor(
      of: meterFinder,
      matching: find.byType(HiveFocusRing),
    );
    expect(ringFinder, findsOneWidget);
    expect(tester.widget<HiveFocusRing>(ringFinder).focused, isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();

    expect(tester.widget<HiveFocusRing>(ringFinder).focused, isTrue);
  });

  testWidgets(
    'focus ring clears meter content without shifting horizontal alignment',
    (tester) async {
      final report = HarnessUsageReport(
        harnesses: <HarnessUsage>[
          HarnessUsage(
            harnessId: HarnessId.codex,
            checkedAt: baseNow,
            groups: <UsageLimitGroup>[
              UsageLimitGroup(
                name: 'Primary Models',
                windows: <UsageLimitWindow>[
                  UsageLimitWindow(
                    id: 'focusable',
                    durationMinutes: 300,
                    usedFraction: 0.35,
                    resetsAt: DateTime.utc(2026, 12, 4, 15),
                  ),
                  const UsageLimitWindow(
                    id: 'plain',
                    durationMinutes: 10080,
                    usedFraction: 0.5,
                  ),
                ],
              ),
            ],
          ),
        ],
      );

      await pumpSection(tester, AsyncData<HarnessUsageReport>(report));

      final context = tester.element(find.byType(OverviewUsageLimitsSection));
      final spacing = context.hiveSpacing;

      final focusableMeterFinder = find.byKey(
        const Key('usage_limits_meter_codex_focusable'),
      );
      final plainMeterFinder = find.byKey(
        const Key('usage_limits_meter_codex_plain'),
      );
      final ringFinder = find.ancestor(
        of: focusableMeterFinder,
        matching: find.byType(HiveFocusRing),
      );

      final focusableRect = tester.getRect(focusableMeterFinder);
      final plainRect = tester.getRect(plainMeterFinder);
      final headingRect = tester.getRect(find.text('Primary Models'));
      final ringRect = tester.getRect(ringFinder);

      // Meter stays aligned with the group heading and non-focusable rows.
      expect(focusableRect.left, plainRect.left);
      expect(focusableRect.right, plainRect.right);
      expect(focusableRect.left, headingRect.left);

      // Focus ring extends beyond the meter bounds so rounded corners clear
      // the glyphs and progress track.
      expect(
        focusableRect.left - ringRect.left,
        greaterThanOrEqualTo(spacing.space1),
      );
      expect(
        ringRect.right - focusableRect.right,
        greaterThanOrEqualTo(spacing.space1),
      );
      expect(
        focusableRect.top - ringRect.top,
        greaterThanOrEqualTo(spacing.spaceHalf),
      );
      expect(
        ringRect.bottom - focusableRect.bottom,
        greaterThanOrEqualTo(spacing.spaceHalf),
      );
    },
  );

  testWidgets('text roles follow hierarchy', (tester) async {
    final report = HarnessUsageReport(
      harnesses: <HarnessUsage>[
        HarnessUsage(
          harnessId: HarnessId.codex,
          checkedAt: baseNow,
          groups: <UsageLimitGroup>[
            UsageLimitGroup(
              name: 'Primary Models',
              windows: <UsageLimitWindow>[
                UsageLimitWindow(
                  id: '5h',
                  durationMinutes: 300,
                  usedFraction: 1,
                  resetsAt: DateTime.utc(2026, 12, 4, 14),
                  disabled: true,
                ),
              ],
            ),
          ],
        ),
      ],
    );

    await pumpSection(tester, AsyncData<HarnessUsageReport>(report));

    final context = tester.element(find.byType(OverviewUsageLimitsSection));
    final colors = context.hiveColors;
    final typography = context.hiveTypography;

    final titleStyle = tester.widget<Text>(find.text('Codex')).style;
    expect(titleStyle?.fontSize, typography.labelLarge.fontSize);
    expect(titleStyle?.color, colors.onSurface);

    final groupStyle = tester.widget<Text>(find.text('Primary Models')).style;
    expect(groupStyle?.fontSize, typography.label.fontSize);
    expect(groupStyle?.color, colors.onSurfaceMuted);

    final l10n = AppLocalizations.of(context)!;
    final disabledStyle = tester
        .widget<Text>(find.text(l10n.usageLimitDisabledNote))
        .style;
    expect(disabledStyle?.fontSize, typography.bodySmall.fontSize);
    expect(disabledStyle?.color, colors.onSurfaceMuted);
  });

  testWidgets('empty report with anyRefreshing shows spinner', (tester) async {
    await pumpSection(
      tester,
      const AsyncData<HarnessUsageReport>(
        HarnessUsageReport(harnesses: <HarnessUsage>[], anyRefreshing: true),
      ),
    );

    expect(
      find.byKey(const Key('overview_usage_limits_section')),
      findsOneWidget,
    );
    expect(find.byType(HiveSpinner), findsOneWidget);
  });

  testWidgets(
    'progressive report with 1 card and anyRefreshing renders card without '
    'spinner',
    (tester) async {
      final report = HarnessUsageReport(
        anyRefreshing: true,
        harnesses: <HarnessUsage>[
          HarnessUsage(
            harnessId: HarnessId.codex,
            checkedAt: baseNow,
            groups: const <UsageLimitGroup>[],
          ),
        ],
      );
      await pumpSection(tester, AsyncData<HarnessUsageReport>(report));

      expect(find.byKey(const Key('usage_limits_card_codex')), findsOneWidget);
      expect(find.byType(HiveSpinner), findsNothing);
    },
  );

  testWidgets('fresh card shows relative age and tooltip', (tester) async {
    final checkedAt = DateTime.utc(2026, 12, 4, 11, 58);
    final report = HarnessUsageReport(
      harnesses: <HarnessUsage>[
        HarnessUsage(
          harnessId: HarnessId.codex,
          checkedAt: checkedAt,
          groups: const <UsageLimitGroup>[],
        ),
      ],
    );
    await pumpSection(tester, AsyncData<HarnessUsageReport>(report));

    expect(find.text('Updated 2m ago'), findsOneWidget);
    final tooltip = tester.widget<HiveTooltip>(
      find.ancestor(
        of: find.text('Updated 2m ago'),
        matching: find.byType(HiveTooltip),
      ),
    );
    expect(
      tooltip.message,
      'Updated ${UsageLimitsL10n.updatedAbsolute(checkedAt)}',
    );
  });

  testWidgets('refreshing card shows loading button and refreshing semantics', (
    tester,
  ) async {
    final report = HarnessUsageReport(
      harnesses: <HarnessUsage>[
        HarnessUsage(
          harnessId: HarnessId.codex,
          checkedAt: baseNow,
          isRefreshing: true,
          groups: const <UsageLimitGroup>[],
        ),
      ],
    );
    await pumpSection(tester, AsyncData<HarnessUsageReport>(report));

    final button = tester.widget<HiveIconButton>(
      find.byKey(const Key('usage_limits_refresh_codex')),
    );
    expect(button.loading, isTrue);
    expect(button.semanticLabel, 'Refreshing Codex usage');
  });

  testWidgets('stale card shows Stale badge, tooltip, and enabled button', (
    tester,
  ) async {
    final report = HarnessUsageReport(
      harnesses: <HarnessUsage>[
        HarnessUsage(
          harnessId: HarnessId.claudeCode,
          checkedAt: DateTime.utc(2026, 12, 4, 11, 31),
          isStale: true,
          groups: const <UsageLimitGroup>[],
        ),
      ],
    );
    await pumpSection(tester, AsyncData<HarnessUsageReport>(report));

    expect(find.text('Stale'), findsOneWidget);
    final badge = tester.widget<HiveBadge>(find.byType(HiveBadge));
    expect(badge.tone, HiveBadgeTone.warning);
    expect(
      badge.semanticLabel,
      'Stale: last refresh failed, showing cached limits',
    );

    final tooltip = tester.widget<HiveTooltip>(
      find.ancestor(
        of: find.byType(HiveBadge),
        matching: find.byType(HiveTooltip),
      ),
    );
    expect(tooltip.message, 'Last refresh failed. Showing cached limits.');

    final button = tester.widget<HiveIconButton>(
      find.byKey(const Key('usage_limits_refresh_claude_code')),
    );
    expect(button.onPressed, isNotNull);
  });

  testWidgets('offline disables card refresh button with disabledReason', (
    tester,
  ) async {
    final report = HarnessUsageReport(
      harnesses: <HarnessUsage>[
        HarnessUsage(
          harnessId: HarnessId.codex,
          checkedAt: baseNow,
          groups: const <UsageLimitGroup>[],
        ),
      ],
    );
    await pumpSection(
      tester,
      AsyncData<HarnessUsageReport>(report),
      isOnline: false,
    );

    final button = tester.widget<HiveIconButton>(
      find.byKey(const Key('usage_limits_refresh_codex')),
    );
    expect(button.onPressed, isNull);
    expect(button.disabledReason, 'Backend is offline.');
  });

  testWidgets('tapping card refresh button calls onRefreshHarness', (
    tester,
  ) async {
    HarnessId? refreshed;
    final report = HarnessUsageReport(
      harnesses: <HarnessUsage>[
        HarnessUsage(
          harnessId: HarnessId.codex,
          checkedAt: baseNow,
          groups: const <UsageLimitGroup>[],
        ),
      ],
    );
    await pumpSection(
      tester,
      AsyncData<HarnessUsageReport>(report),
      onRefreshHarness: (id) => refreshed = id,
    );

    await tester.tap(find.byKey(const Key('usage_limits_refresh_codex')));
    expect(refreshed, HarnessId.codex);
  });

  testWidgets(
    'no overflow at 800x700 with 1.3x text for stale and multi-group',
    (tester) async {
      final report = HarnessUsageReport(
        harnesses: <HarnessUsage>[
          HarnessUsage(
            harnessId: HarnessId.claudeCode,
            checkedAt: DateTime.utc(2026, 12, 4, 11, 31),
            isStale: true,
            groups: const <UsageLimitGroup>[],
          ),
          HarnessUsage(
            harnessId: HarnessId.antigravity,
            checkedAt: DateTime.utc(2026, 12, 4, 11, 31),
            groups: <UsageLimitGroup>[
              UsageLimitGroup(
                name: 'Claude and GPT models',
                windows: <UsageLimitWindow>[
                  UsageLimitWindow(
                    id: '5h',
                    durationMinutes: 300,
                    usedFraction: 0.4,
                    resetsAt: DateTime.utc(2026, 12, 4, 14),
                    disabled: true,
                  ),
                ],
              ),
            ],
          ),
        ],
      );
      await pumpSection(
        tester,
        AsyncData<HarnessUsageReport>(report),
        textScale: 1.3,
      );

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'refresh button tap target is >= 32x32 and precedes meters in tab order',
    (tester) async {
      final report = HarnessUsageReport(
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
                    usedFraction: 0.5,
                    resetsAt: DateTime.utc(2026, 12, 4, 14),
                  ),
                ],
              ),
            ],
          ),
        ],
      );
      await pumpSection(tester, AsyncData<HarnessUsageReport>(report));

      final refreshFinder = find.byKey(const Key('usage_limits_refresh_codex'));
      final size = tester.getSize(refreshFinder);
      expect(size.width, greaterThanOrEqualTo(32));
      expect(size.height, greaterThanOrEqualTo(32));

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final buttonFocus = FocusScope.of(tester.element(refreshFinder))
          .focusedChild;
      expect(buttonFocus, isNotNull);
      expect(
        find.descendant(
          of: refreshFinder,
          matching: find.byElementPredicate(
            (element) => element == buttonFocus!.context,
          ),
        ),
        findsOneWidget,
      );
    },
  );
}
