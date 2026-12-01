import 'dart:async';

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/pauses/pause_providers.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/pauses/pages/pauses_page.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_pause_repository.dart';

void main() {
  const desktopSize = Size(1280, 800);

  void configureSize(WidgetTester tester, [Size size = desktopSize]) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  Future<void> pumpPausesPage(
    WidgetTester tester,
    FakePauseRepository repo, {
    double textScale = 1.0,
  }) {
    return tester.pumpWidget(
      ProviderScope(
        overrides: [pauseRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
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
          home: const Scaffold(body: PausesPage()),
        ),
      ),
    );
  }

  Pause permissionPause({
    String id = 'pause-perm',
    String? details = 'rm -rf build/\n(cwd: /repo)',
    List<PermissionOption>? options,
    String toolTitle = 'Run shell command',
    String toolKind = 'execute',
    HarnessId harness = HarnessId.claudeCode,
    bool omitRequest = false,
  }) => Pause(
    id: id,
    runId: 'run-7',
    nodeId: 'node-impl',
    kind: PauseKind.permissionRequest,
    status: PauseStatus.pending,
    workflowName: 'Ship feature',
    nodeLabel: 'Implementer',
    createdAt: DateTime.utc(2026, 11, 30, 10),
    permissionRequest: omitRequest
        ? null
        : PermissionRequest(
            harness: harness,
            toolTitle: toolTitle,
            toolKind: toolKind,
            details: details,
            options:
                options ??
                const <PermissionOption>[
                  PermissionOption(
                    id: 'reject-1',
                    label: 'Reject',
                    kind: 'reject_once',
                  ),
                  PermissionOption(
                    id: 'allow-1',
                    label: 'Allow once',
                    kind: 'allow_once',
                  ),
                  PermissionOption(
                    id: 'allow-always',
                    label: 'Always allow',
                    kind: 'allow_always',
                  ),
                ],
          ),
  );

  testWidgets('renders list row badge and detail with primary on first allow', (
    tester,
  ) async {
    configureSize(tester);
    final repo = FakePauseRepository(initial: <Pause>[permissionPause()]);
    addTearDown(repo.dispose);

    await pumpPausesPage(tester, repo);
    await tester.pumpAndSettle();

    // List row and detail both show Permission request badge.
    expect(find.text('Permission request'), findsNWidgets(2));
    expect(find.text('Claude Code wants to use a tool'), findsOneWidget);
    expect(find.text('Run shell command'), findsOneWidget);
    expect(find.text('Tool kind: execute'), findsOneWidget);
    expect(find.byKey(const Key('pauses_permission_details')), findsOneWidget);
    expect(find.textContaining('rm -rf build/'), findsWidgets);

    // No free-text fields in permission detail.
    expect(find.byType(HiveTextField), findsNothing);
    expect(find.byType(HiveTextArea), findsNothing);

    // First allow option is primary; reject and second allow are secondary.
    final rejectBtn = tester.widget<HiveButton>(
      find.byKey(const Key('pauses_permission_option_reject-1')),
    );
    final allowOnceBtn = tester.widget<HiveButton>(
      find.byKey(const Key('pauses_permission_option_allow-1')),
    );
    final allowAlwaysBtn = tester.widget<HiveButton>(
      find.byKey(const Key('pauses_permission_option_allow-always')),
    );
    expect(rejectBtn.variant, HiveButtonVariant.secondary);
    expect(allowOnceBtn.variant, HiveButtonVariant.primary);
    expect(allowAlwaysBtn.variant, HiveButtonVariant.secondary);
  });

  testWidgets('renders no-details text when details are null or blank', (
    tester,
  ) async {
    configureSize(tester);
    final repo = FakePauseRepository(
      initial: <Pause>[permissionPause(details: null)],
    );
    addTearDown(repo.dispose);

    await pumpPausesPage(tester, repo);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('pauses_permission_no_details')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('pauses_permission_details')), findsNothing);
    expect(find.text('No details provided by the harness.'), findsOneWidget);

    // Whitespace-only details also render no-details state.
    final blankRepo = FakePauseRepository(
      initial: <Pause>[permissionPause(details: '   \n\t  ')],
    );
    addTearDown(blankRepo.dispose);

    await pumpPausesPage(tester, blankRepo);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('pauses_permission_no_details')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('pauses_permission_details')), findsNothing);
  });

  testWidgets(
    'shows submitting spinner on clicked option and disables others',
    (tester) async {
      configureSize(tester);
      final completer = Completer<Result<Pause>>();
      final repo = FakePauseRepository(initial: <Pause>[permissionPause()])
        ..onAnswerPause = (_, _) => completer.future;
      addTearDown(repo.dispose);

      await pumpPausesPage(tester, repo);
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const Key('pauses_permission_option_allow-1')),
      );
      await tester.pump();

      // No confirm dialog is opened.
      expect(find.byType(HiveConfirmDialog), findsNothing);
      expect(find.byType(HiveDialog), findsNothing);

      final rejectBtn = tester.widget<HiveButton>(
        find.byKey(const Key('pauses_permission_option_reject-1')),
      );
      final allowOnceBtn = tester.widget<HiveButton>(
        find.byKey(const Key('pauses_permission_option_allow-1')),
      );
      final allowAlwaysBtn = tester.widget<HiveButton>(
        find.byKey(const Key('pauses_permission_option_allow-always')),
      );
      expect(allowOnceBtn.loading, isTrue);
      expect(allowOnceBtn.onPressed, isNull);
      expect(rejectBtn.loading, isFalse);
      expect(rejectBtn.onPressed, isNull);
      expect(allowAlwaysBtn.loading, isFalse);
      expect(allowAlwaysBtn.onPressed, isNull);

      completer.complete(
        Success<Pause>(
          permissionPause().copyWith(status: PauseStatus.answered),
        ),
      );
      await tester.pumpAndSettle();
    },
  );

  testWidgets('shows submit error banner and re-enables option buttons', (
    tester,
  ) async {
    configureSize(tester);
    final repo = FakePauseRepository(initial: <Pause>[permissionPause()])
      ..onAnswerPause = (_, _) async =>
          const FailureResult<Pause>(NetworkFailure('offline'));
    addTearDown(repo.dispose);

    await pumpPausesPage(tester, repo);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('pauses_permission_option_allow-1')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('pauses_submit_error_banner')), findsOneWidget);
    final allowOnceBtn = tester.widget<HiveButton>(
      find.byKey(const Key('pauses_permission_option_allow-1')),
    );
    expect(allowOnceBtn.loading, isFalse);
    expect(allowOnceBtn.onPressed, isNotNull);
  });

  testWidgets('shows conflict banner on 409 and reloads away expired pause', (
    tester,
  ) async {
    configureSize(tester);
    var listCalls = 0;
    final repo = FakePauseRepository(initial: <Pause>[permissionPause()])
      ..onListPendingPauses = () async {
        listCalls++;
        return Success<List<Pause>>(
          listCalls == 1 ? <Pause>[permissionPause()] : const <Pause>[],
        );
      }
      ..onAnswerPause = (_, _) async =>
          const FailureResult<Pause>(ConflictFailure('expired'));
    addTearDown(repo.dispose);

    await pumpPausesPage(tester, repo);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('pauses_permission_option_allow-1')));
    await tester.pumpAndSettle();

    // After reload removes the last pause, empty state is displayed.
    expect(find.text('No pending pauses'), findsOneWidget);
  });

  testWidgets('shows conflict banner when another pause remains after 409', (
    tester,
  ) async {
    configureSize(tester);
    final second = permissionPause(id: 'pause-perm-2');
    var listCalls = 0;
    final repo =
        FakePauseRepository(initial: <Pause>[permissionPause(), second])
          ..onListPendingPauses = () async {
            listCalls++;
            return Success<List<Pause>>(
              listCalls == 1
                  ? <Pause>[permissionPause(), second]
                  : <Pause>[second],
            );
          }
          ..onAnswerPause = (_, _) async =>
              const FailureResult<Pause>(ConflictFailure('expired'));
    addTearDown(repo.dispose);

    await pumpPausesPage(tester, repo);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('pauses_permission_option_allow-1')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('pauses_conflict_banner')), findsOneWidget);
  });

  testWidgets('renders empty state when no pauses exist', (tester) async {
    configureSize(tester);
    final repo = FakePauseRepository();
    addTearDown(repo.dispose);

    await pumpPausesPage(tester, repo);
    await tester.pumpAndSettle();

    expect(find.text('No pending pauses'), findsOneWidget);
  });

  testWidgets('renders load error state when offline', (tester) async {
    configureSize(tester);
    final repo = FakePauseRepository()
      ..onListPendingPauses = () async =>
          const FailureResult<List<Pause>>(NetworkFailure('offline'));
    addTearDown(repo.dispose);

    await pumpPausesPage(tester, repo);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('pauses_retry_button')), findsOneWidget);
  });

  testWidgets(
    'handles null permissionRequest, empty options, and remote resolve',
    (tester) async {
      configureSize(tester);
      final missing = permissionPause(id: 'p-missing', omitRequest: true);
      final emptyOpts = permissionPause(
        id: 'p-empty-opts',
        options: const <PermissionOption>[],
      );
      final repo = FakePauseRepository(initial: <Pause>[missing, emptyOpts]);
      addTearDown(repo.dispose);

      await pumpPausesPage(tester, repo);
      await tester.pumpAndSettle();

      expect(
        find.text('This permission request has no details from the backend.'),
        findsOneWidget,
      );

      // Remote resolve moves to second pause and shows notice.
      repo.emitResolved(missing.copyWith(status: PauseStatus.answered));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('pauses_remote_resolved_banner')),
        findsOneWidget,
      );
      expect(find.text('The harness offered no options.'), findsOneWidget);
    },
  );

  testWidgets('keeps labels verbatim, ellipsizes long title with tooltip, '
      'scrolls long details, wraps 6 options, and handles 2x text', (
    tester,
  ) async {
    configureSize(tester);
    final longTitle = 'Run ${'very_long_command_segment_' * 12}end';
    final longDetails = List<String>.generate(
      200,
      (i) => 'line $i: detail output',
    ).join('\n');
    const sixOptions = <PermissionOption>[
      PermissionOption(
        id: 'opt-1',
        label: 'Reject  once!',
        kind: 'reject_once',
      ),
      PermissionOption(
        id: 'opt-2',
        label: 'Reject  always?',
        kind: 'reject_always',
      ),
      PermissionOption(id: 'opt-3', label: 'Allow [once]', kind: 'allow_once'),
      PermissionOption(
        id: 'opt-4',
        label: 'Allow (session)',
        kind: 'allow_always',
      ),
      PermissionOption(
        id: 'opt-5',
        label: 'Allow: workspace',
        kind: 'allow_always',
      ),
      PermissionOption(
        id: 'opt-6',
        label: 'Allow — all tools',
        kind: 'allow_always',
      ),
    ];

    final repo = FakePauseRepository(
      initial: <Pause>[
        permissionPause(
          toolTitle: longTitle,
          details: longDetails,
          options: sixOptions,
        ),
      ],
    );
    addTearDown(repo.dispose);

    await pumpPausesPage(tester, repo);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);

    // Verbatim option labels.
    for (final opt in sixOptions) {
      expect(find.text(opt.label), findsOneWidget);
    }

    // Tooltip holds full long title.
    final tooltip = tester.widget<Tooltip>(
      find.ancestor(
        of: find.byKey(const Key('pauses_permission_tool_title')),
        matching: find.byType(Tooltip),
      ),
    );
    expect(tooltip.message, longTitle);

    // Code block scroll body is bounded by maxHeight (space8 * 5 = 320).
    final codeScrollBox = tester.getSize(
      find
          .descendant(
            of: find.byKey(const Key('pauses_permission_details')),
            matching: find.byType(SingleChildScrollView),
          )
          .first,
    );
    expect(codeScrollBox.height, lessThanOrEqualTo(320));

    // Six options wrap onto more than one row at 1280 width.
    final dyValues = <double>{
      for (final opt in sixOptions)
        tester
            .getTopLeft(find.byKey(Key('pauses_permission_option_${opt.id}')))
            .dy
            .roundToDouble(),
    };
    expect(dyValues.length, greaterThan(1));

    // 2x text scale produces no overflow exception.
    await pumpPausesPage(tester, repo, textScale: 2);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'focus order is details copy then options in order, Enter activates, '
    'nothing pre-focused, and new requests announce',
    (tester) async {
      configureSize(tester);
      final repo = FakePauseRepository(initial: <Pause>[permissionPause()]);
      addTearDown(repo.dispose);

      await pumpPausesPage(tester, repo);
      await tester.pumpAndSettle();

      // Nothing is pre-focused on an option button.
      final primaryFocus = FocusManager.instance.primaryFocus;
      for (final id in const <String>['reject-1', 'allow-1', 'allow-always']) {
        final btnContext = tester.element(
          find.byKey(Key('pauses_permission_option_$id')),
        );
        expect(
          primaryFocus?.context == btnContext ||
              (primaryFocus?.ancestors.any((a) => a.context == btnContext) ??
                  false),
          isFalse,
        );
      }

      // Tab until focus lands on the HiveCodeBlock copy button, then tab
      // through the offered options in order.
      final copyFinder = find.descendant(
        of: find.byKey(const Key('pauses_permission_details')),
        matching: find.byType(HiveIconButton),
      );
      expect(copyFinder, findsOneWidget);

      var landedOnCopy = false;
      for (var i = 0; i < 20; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final current = FocusManager.instance.primaryFocus;
        if (current != null &&
            find
                .ancestor(
                  of: find.byWidget(current.context!.widget),
                  matching: copyFinder,
                )
                .evaluate()
                .isNotEmpty) {
          landedOnCopy = true;
          break;
        }
      }
      expect(landedOnCopy, isTrue);

      final focusedKeys = <Key?>[];
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final current = FocusManager.instance.primaryFocus;
        Key? matchedKey;
        for (final id in const <String>[
          'reject-1',
          'allow-1',
          'allow-always',
        ]) {
          final key = Key('pauses_permission_option_$id');
          final btnFinder = find.byKey(key);
          if (current != null &&
              find
                  .ancestor(
                    of: find.byWidget(current.context!.widget),
                    matching: btnFinder,
                  )
                  .evaluate()
                  .isNotEmpty) {
            matchedKey = key;
          } else if (current?.context == tester.element(btnFinder)) {
            matchedKey = key;
          }
        }
        focusedKeys.add(matchedKey);
      }

      expect(focusedKeys, const <Key?>[
        Key('pauses_permission_option_reject-1'),
        Key('pauses_permission_option_allow-1'),
        Key('pauses_permission_option_allow-always'),
      ]);

      // Move focus back one stop (Shift+Tab) to option 2 ('allow-1') and
      // press Enter.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(repo.recordedAnswers, hasLength(1));
      expect(repo.recordedAnswers.single.request.optionId, 'allow-1');

      // Announcement on new permission pause created.
      repo.emitCreated(permissionPause(id: 'pause-perm-new'));
      await tester.pump();
      await tester.pump();
      final liveRegion = tester.widget<Semantics>(
        find.byKey(const Key('pauses_live_region')),
      );
      expect(liveRegion.properties.label, 'New pause waiting: Implementer');
    },
  );
}
