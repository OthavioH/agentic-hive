import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/pauses/pause_providers.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/pauses/controllers/pauses_controller.dart';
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

import '../../support/shell_page_asserts.dart';
import 'fake_pause_repository.dart';

final class _FakePeriodicTimer implements Timer {
  new(this._callback);

  final void Function(Timer) _callback;
  int _tick = 0;
  bool _active = true;

  void fire() {
    if (!_active) return;
    _tick++;
    _callback(this);
  }

  @override
  void cancel() {
    _active = false;
  }

  @override
  bool get isActive => _active;

  @override
  int get tick => _tick;
}

void main() {
  const desktopSize = Size(1440, 900);

  void configureDesktop(WidgetTester tester) {
    tester.view.physicalSize = desktopSize;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  Future<void> pumpPausesPage(
    WidgetTester tester,
    FakePauseRepository repo, {
    PausesClockConfig? clockConfig,
  }) {
    return tester.pumpWidget(
      ProviderScope(
        overrides: [
          pauseRepositoryProvider.overrideWithValue(repo),
          if (clockConfig != null)
            pausesClockConfigProvider.overrideWithValue(clockConfig),
        ],
        child: MaterialApp(
          theme: HiveTheme.dark(),
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: PausesPage()),
        ),
      ),
    );
  }

  Pause makeApproval({DateTime? createdAt}) => Pause(
    id: 'pause-approval',
    runId: 'run-42',
    nodeId: 'node-approve',
    kind: PauseKind.humanApproval,
    status: PauseStatus.pending,
    workflowName: 'Release Workflow',
    nodeLabel: 'Manual Gate',
    createdAt: createdAt ?? DateTime.utc(2026, 11, 21, 10),
    title: 'Proceed with release?',
    instructions: 'Verify all artifacts before approving.',
  );

  Pause makeQuestion({DateTime? createdAt}) => Pause(
    id: 'pause-question',
    runId: 'run-99',
    nodeId: 'node-ask',
    kind: PauseKind.askHuman,
    status: PauseStatus.pending,
    workflowName: 'Migration Assistant',
    nodeLabel: 'Choose Strategy',
    createdAt: createdAt ?? DateTime.utc(2026, 11, 21, 11),
    questions: const <Question>[
      Question(
        question: 'Which database migration strategy should be used?',
        suggestions: <String>['Blue-Green', 'Rolling'],
      ),
    ],
  );

  Pause makeMultiQuestion({DateTime? createdAt}) => Pause(
    id: 'pause-multi',
    runId: 'run-100',
    nodeId: 'node-ask-multi',
    kind: PauseKind.askHuman,
    status: PauseStatus.pending,
    workflowName: 'Release Checklist',
    nodeLabel: 'Confirm Details',
    createdAt: createdAt ?? DateTime.utc(2026, 11, 21, 12),
    questions: const <Question>[
      Question(
        question: 'Which database migration strategy should be used?',
        suggestions: <String>['Blue-Green', 'Rolling'],
      ),
      Question(question: 'Any downtime window constraints?'),
      Question(
        question: 'Who should be notified on completion?',
        suggestions: <String>['Ops channel', 'Release lead'],
      ),
    ],
  );

  testWidgets('renders empty state when no pending pauses exist', (
    tester,
  ) async {
    configureDesktop(tester);
    final repo = FakePauseRepository();
    addTearDown(repo.dispose);

    await pumpPausesPage(tester, repo);
    await tester.pumpAndSettle();

    expect(find.text('No pending pauses'), findsOneWidget);
    expect(
      find.text('Runs waiting for your approval or answer will appear here.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'renders localized error state without raw backend message and retries',
    (tester) async {
      configureDesktop(tester);
      final repo = FakePauseRepository();
      addTearDown(repo.dispose);

      var failNext = true;
      repo.onListPendingPauses = () async {
        if (failNext) {
          failNext = false;
          return const FailureResult(NetworkFailure('Raw socket error text'));
        }
        return Success(<Pause>[makeApproval()]);
      };

      await pumpPausesPage(tester, repo);
      await tester.pumpAndSettle();

      expect(find.text('Unable to load pauses'), findsOneWidget);
      expect(
        find.text(
          'Could not reach the local backend. '
          'Check the connection and try again.',
        ),
        findsOneWidget,
      );
      expect(find.text('Raw socket error text'), findsNothing);

      await tester.tap(find.byKey(const Key('pauses_retry_button')));
      await tester.pumpAndSettle();

      expect(find.text('Release Workflow'), findsWidgets);
    },
  );

  testWidgets(
    'approves and rejects humanApproval pause with optional feedback',
    (tester) async {
      configureDesktop(tester);
      final approval1 = makeApproval();
      final approval2 = approval1.copyWith(
        id: 'pause-approval-2',
        nodeLabel: 'Second Gate',
      );
      final repo = FakePauseRepository(initial: <Pause>[approval1, approval2]);
      addTearDown(repo.dispose);

      await pumpPausesPage(tester, repo);
      await tester.pumpAndSettle();

      expect(find.text('Proceed with release?'), findsOneWidget);
      expect(
        find.text('Verify all artifacts before approving.'),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const Key('pauses_feedback_field')),
        'Ship it',
      );
      await tester.tap(find.byKey(const Key('pauses_approve_button')));
      await tester.pumpAndSettle();

      expect(repo.recordedAnswers.first.id, 'pause-approval');
      expect(repo.recordedAnswers.first.request.decision, 'approved');
      expect(repo.recordedAnswers.first.request.feedback, 'Ship it');

      await tester.tap(find.byKey(const Key('pauses_reject_button')));
      await tester.pumpAndSettle();

      expect(repo.recordedAnswers[1].id, 'pause-approval-2');
      expect(repo.recordedAnswers[1].request.decision, 'rejected');
      expect(repo.recordedAnswers[1].request.feedback, isNull);
      expect(find.text('No pending pauses'), findsOneWidget);
    },
  );

  testWidgets('ask_human suggestion pre-fills answer and validates blank', (
    tester,
  ) async {
    configureDesktop(tester);
    final repo = FakePauseRepository(initial: <Pause>[makeQuestion()]);
    addTearDown(repo.dispose);

    await pumpPausesPage(tester, repo);
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<Text>(find.byKey(const Key('pauses_question_label_0')))
          .data,
      'Question 1',
    );
    expect(find.textContaining('of 1'), findsNothing);

    await tester.tap(find.byKey(const Key('pauses_submit_answer_button')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('pauses_answer_required_error')),
      findsOneWidget,
    );
    expect(
      find.text('Answer at least one question before submitting.'),
      findsOneWidget,
    );
    expect(repo.recordedAnswers, isEmpty);

    await tester.tap(find.byKey(const Key('pauses_suggestion_0_0')));
    await tester.pumpAndSettle();
    expect(repo.recordedAnswers, isEmpty);
    expect(
      tester
          .widget<HiveTextField>(find.byKey(const Key('pauses_answer_field_0')))
          .controller
          ?.text,
      'Blue-Green',
    );
    expect(find.byKey(const Key('pauses_answer_required_error')), findsNothing);

    await tester.enterText(
      find.byKey(const Key('pauses_answer_field_0')),
      'Blue-Green with canary',
    );
    await tester.tap(find.byKey(const Key('pauses_submit_answer_button')));
    await tester.pumpAndSettle();

    expect(repo.recordedAnswers.single.id, 'pause-question');
    expect(repo.recordedAnswers.single.request.answers, const <String>[
      'Blue-Green with canary',
    ]);
  });

  testWidgets(
    'ask_human multi-question isolates suggestions and submits ordered list',
    (tester) async {
      configureDesktop(tester);
      final handle = tester.ensureSemantics();
      final repo = FakePauseRepository(initial: <Pause>[makeMultiQuestion()]);
      addTearDown(repo.dispose);

      await pumpPausesPage(tester, repo);
      await tester.pumpAndSettle();

      for (var i = 0; i < 3; i++) {
        expect(find.byKey(Key('pauses_answer_field_$i')), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(Key('pauses_question_label_$i'))).data,
          'Question ${i + 1} of 3',
        );
      }
      expect(find.byKey(const Key('pauses_suggestion_1_0')), findsNothing);

      await tester.enterText(
        find.byKey(const Key('pauses_answer_field_0')),
        'First answer',
      );
      await tester.tap(find.byKey(const Key('pauses_suggestion_2_1')));
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<HiveTextField>(
              find.byKey(const Key('pauses_answer_field_0')),
            )
            .controller
            ?.text,
        'First answer',
      );
      expect(
        tester
            .widget<HiveTextField>(
              find.byKey(const Key('pauses_answer_field_2')),
            )
            .controller
            ?.text,
        'Release lead',
      );

      await tester.tap(find.byKey(const Key('pauses_suggestion_2_0')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<HiveTextField>(
              find.byKey(const Key('pauses_answer_field_2')),
            )
            .controller
            ?.text,
        'Ops channel',
      );

      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

      await tester.ensureVisible(
        find.byKey(const Key('pauses_submit_answer_button')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pauses_submit_answer_button')));
      await tester.pumpAndSettle();

      expect(repo.recordedAnswers.single.id, 'pause-multi');
      expect(repo.recordedAnswers.single.request.answers, const <String>[
        'First answer',
        '',
        'Ops channel',
      ]);
      handle.dispose();
    },
  );

  testWidgets('ask_human disables fields and suggestions while submitting', (
    tester,
  ) async {
    configureDesktop(tester);
    final completer = Completer<Result<Pause>>();
    final repo = FakePauseRepository(initial: <Pause>[makeMultiQuestion()])
      ..onAnswerPause = (_, _) => completer.future;
    addTearDown(repo.dispose);

    await pumpPausesPage(tester, repo);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('pauses_answer_field_0')),
      'Draft',
    );
    await tester.ensureVisible(
      find.byKey(const Key('pauses_submit_answer_button')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pauses_submit_answer_button')));
    await tester.pump();

    expect(find.text('Submitting...'), findsOneWidget);
    final submitButton = tester.widget<HiveButton>(
      find.byKey(const Key('pauses_submit_answer_button')),
    );
    expect(submitButton.loading, isTrue);
    expect(submitButton.onPressed, isNull);

    for (var i = 0; i < 3; i++) {
      final field = tester.widget<HiveTextField>(
        find.byKey(Key('pauses_answer_field_$i')),
      );
      expect(field.enabled, isFalse);
    }
    final suggestion = tester.widget<HiveSuggestionButton>(
      find.byKey(const Key('pauses_suggestion_0_0')),
    );
    expect(suggestion.onPressed, isNull);
  });

  testWidgets(
    'ask_human shows submit error banner and preserves drafts on failure',
    (tester) async {
      configureDesktop(tester);
      final repo = FakePauseRepository(initial: <Pause>[makeMultiQuestion()])
        ..onAnswerPause = (_, _) async =>
            const FailureResult<Pause>(NetworkFailure('offline'));
      addTearDown(repo.dispose);

      await pumpPausesPage(tester, repo);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('pauses_answer_field_0')),
        'Preserved draft',
      );
      await tester.ensureVisible(
        find.byKey(const Key('pauses_submit_answer_button')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pauses_submit_answer_button')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('pauses_submit_error_banner')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<HiveTextField>(
              find.byKey(const Key('pauses_answer_field_0')),
            )
            .controller
            ?.text,
        'Preserved draft',
      );
    },
  );

  testWidgets(
    'ask_human exposes question semantics, hints, and live-region error',
    (tester) async {
      configureDesktop(tester);
      final handle = tester.ensureSemantics();
      final repo = FakePauseRepository(initial: <Pause>[makeQuestion()]);
      addTearDown(repo.dispose);

      await pumpPausesPage(tester, repo);
      await tester.pumpAndSettle();

      final fieldSemantics = tester.getSemantics(
        find.descendant(
          of: find.byKey(const Key('pauses_answer_field_0')),
          matching: find.byType(TextField),
        ),
      );
      expect(
        fieldSemantics.label,
        contains(
          'Question 1: Which database migration strategy should be used?',
        ),
      );

      final suggestionSemantics = tester.getSemantics(
        find.byKey(const Key('pauses_suggestion_0_0')),
      );
      final suggestionData = suggestionSemantics.getSemanticsData();
      expect(suggestionData.flagsCollection.isButton, isTrue);
      expect(suggestionData.hint, 'Fill answer for question 1');

      await tester.tap(find.byKey(const Key('pauses_submit_answer_button')));
      await tester.pumpAndSettle();

      final errorSemantics = tester.getSemantics(
        find.byKey(const Key('pauses_answer_required_error')),
      );
      expect(
        errorSemantics.getSemanticsData().flagsCollection.isLiveRegion,
        isTrue,
      );
      handle.dispose();
    },
  );

  testWidgets('ask_human focuses in widget order and Enter keeps newline', (
    tester,
  ) async {
    configureDesktop(tester);
    final repo = FakePauseRepository(initial: <Pause>[makeMultiQuestion()]);
    addTearDown(repo.dispose);

    await pumpPausesPage(tester, repo);
    await tester.pumpAndSettle();

    final expectedKeys = <Key>[
      const Key('pauses_suggestion_0_0'),
      const Key('pauses_suggestion_0_1'),
      const Key('pauses_answer_field_0'),
      const Key('pauses_answer_field_1'),
      const Key('pauses_suggestion_2_0'),
      const Key('pauses_suggestion_2_1'),
      const Key('pauses_answer_field_2'),
      const Key('pauses_submit_answer_button'),
    ];

    bool hasDescendantFocus(Key key) {
      final element = tester.element(find.byKey(key));
      final focusNode = Focus.of(element, scopeOk: true);
      return focusNode.hasFocus;
    }

    // Advance Tab until the first suggestion has focus.
    for (var step = 0; step < 20; step++) {
      if (hasDescendantFocus(expectedKeys.first)) break;
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(hasDescendantFocus(expectedKeys.first), isTrue);

    for (var i = 1; i < expectedKeys.length; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(
        hasDescendantFocus(expectedKeys[i]),
        isTrue,
        reason: 'Expected focus on ${expectedKeys[i]} at step $i',
      );
    }

    // Focus field 0, enter multiline text, and send newline action -> no
    // submit.
    await tester.tap(find.byKey(const Key('pauses_answer_field_0')));
    await tester.pump();
    await tester.enterText(
      find.byKey(const Key('pauses_answer_field_0')),
      'Line 1\nLine 2',
    );
    await tester.testTextInput.receiveAction(TextInputAction.newline);
    await tester.pump();

    expect(repo.recordedAnswers, isEmpty);
    expect(
      tester
          .widget<HiveTextField>(find.byKey(const Key('pauses_answer_field_0')))
          .controller
          ?.text,
      'Line 1\nLine 2',
    );
  });

  testWidgets('displays 409 conflict banner and auto-refreshes inbox', (
    tester,
  ) async {
    configureDesktop(tester);
    final repo = FakePauseRepository(initial: <Pause>[makeApproval()]);
    addTearDown(repo.dispose);

    repo.onAnswerPause = (_, _) async =>
        const FailureResult(ConflictFailure('Already resolved'));

    await pumpPausesPage(tester, repo);
    await tester.pumpAndSettle();
    final beforeCalls = repo.listCallCount;

    await tester.tap(find.byKey(const Key('pauses_approve_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('pauses_conflict_banner')), findsOneWidget);
    expect(
      find.text('This pause was already resolved or cancelled.'),
      findsOneWidget,
    );
    expect(repo.listCallCount, greaterThan(beforeCalls));
  });

  testWidgets('periodic timer refreshes waiting-time labels', (tester) async {
    configureDesktop(tester);
    final createdAt = DateTime.utc(2026, 11, 21, 10);
    var currentNow = DateTime.utc(2026, 11, 21, 10);
    _FakePeriodicTimer? timer;

    final repo = FakePauseRepository(
      initial: <Pause>[makeApproval(createdAt: createdAt)],
    );
    addTearDown(repo.dispose);

    await pumpPausesPage(
      tester,
      repo,
      clockConfig: PausesClockConfig(
        now: () => currentNow,
        createPeriodicTimer: (_, callback) =>
            timer = _FakePeriodicTimer(callback),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Just now'), findsWidgets);

    currentNow = DateTime.utc(2026, 11, 21, 10, 5);
    timer!.fire();
    await tester.pumpAndSettle();

    expect(find.text('5m ago'), findsWidgets);
  });

  testWidgets(
    'exposes selected semantics, keeps drafts, and notices remote resolution',
    (tester) async {
      configureDesktop(tester);
      final approval = makeApproval();
      final question = makeQuestion();
      final repo = FakePauseRepository(initial: <Pause>[approval, question]);
      addTearDown(repo.dispose);

      await pumpPausesPage(tester, repo);
      await tester.pumpAndSettle();

      final approvalSemantics = tester.getSemantics(
        find.byKey(const Key('pause_list_item_pause-approval')),
      );
      final questionSemantics = tester.getSemantics(
        find.byKey(const Key('pause_list_item_pause-question')),
      );
      expect(
        approvalSemantics.getSemanticsData().flagsCollection.isSelected,
        Tristate.isTrue,
      );
      expect(
        questionSemantics.getSemanticsData().flagsCollection.isSelected,
        Tristate.isFalse,
      );

      // Enter draft feedback on approval pause, switch to question pause, enter
      // draft answer, and switch back: both drafts are preserved.
      await tester.enterText(
        find.byKey(const Key('pauses_feedback_field')),
        'Hold until metrics settle',
      );
      await tester.tap(find.byKey(const Key('pause_list_item_pause-question')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('pauses_answer_field_0')),
        'Blue-Green migration',
      );
      await tester.tap(find.byKey(const Key('pause_list_item_pause-approval')));
      await tester.pumpAndSettle();

      expect(find.text('Hold until metrics settle'), findsOneWidget);

      // Remote resolution of currently selected pause shows notice banner and
      // switches to the remaining pause with its preserved draft intact.
      repo.emitResolved(approval.copyWith(status: PauseStatus.answered));
      await tester.pump();
      await tester.pump();

      final liveRegion = tester.widget<Semantics>(
        find.byKey(const Key('pauses_live_region')),
      );
      expect(liveRegion.properties.label, 'Pause resolved: Manual Gate');

      await tester.pumpAndSettle();
      final clearedLiveRegion = tester.widget<Semantics>(
        find.byKey(const Key('pauses_live_region')),
      );
      expect(clearedLiveRegion.properties.label, isEmpty);

      // Identical consecutive announcement fires again after clearing.
      repo.emitCreated(approval.copyWith(id: 'pause-approval-dup'));
      await tester.pump();
      await tester.pump();
      expect(
        tester
            .widget<Semantics>(find.byKey(const Key('pauses_live_region')))
            .properties
            .label,
        'New pause waiting: Manual Gate',
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Semantics>(find.byKey(const Key('pauses_live_region')))
            .properties
            .label,
        isEmpty,
      );

      expect(
        find.byKey(const Key('pauses_remote_resolved_banner')),
        findsOneWidget,
      );
      expect(
        find.text('Pause "Manual Gate" was resolved or cancelled externally.'),
        findsOneWidget,
      );
      expect(find.text('Blue-Green migration'), findsOneWidget);
    },
  );

  testWidgets('PausesPage wraps in HivePage with space3 inset', (tester) async {
    configureDesktop(tester);
    final repo = FakePauseRepository();
    await pumpPausesPage(tester, repo);
    await tester.pumpAndSettle();

    expectHivePageInset(tester, find.byType(HivePageHeader));
  });
}
