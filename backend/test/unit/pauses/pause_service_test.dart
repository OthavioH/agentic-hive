import 'dart:async';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/engine/resume_input.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/domain/pauses/pause_repository.dart';
import 'package:agentic_hive_backend/src/domain/pauses/pause_service.dart';
import 'package:agentic_hive_backend/src/domain/result_contract/human_pause_gateway.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

void main() {
  late _FakePauseRepository repo;
  late InMemoryHumanPauseGateway gateway;
  late List<(String runId, ResumeInput input)> resumedCalls;
  late PauseService service;

  setUp(() {
    repo = _FakePauseRepository();
    gateway = InMemoryHumanPauseGateway();
    resumedCalls = <(String, ResumeInput)>[];
    service = PauseService(
      pauses: repo,
      pauseGateway: gateway,
      resumePausedRun: (runId, {required input}) async {
        resumedCalls.add((runId, input));
        return Success(
          Run(
            id: runId,
            workflowName: 'Flow',
            workflowDefinition: Workflow(
              id: 'wf-1',
              name: 'Flow',
              nodes: const [],
              edges: const [],
              createdAt: DateTime.utc(2026, 11, 21),
              updatedAt: DateTime.utc(2026, 11, 21),
            ),
            workspaceRoot: '/tmp/ws',
            status: RunStatus.running,
            startedAt: DateTime.utc(2026, 11, 21),
          ),
        );
      },
      now: () => DateTime.utc(2026, 11, 21, 12),
    );
  });

  tearDown(() {
    gateway.dispose();
  });

  group('PauseService', () {
    test('answers humanApproval pause and resumes GraphEngine', () async {
      await repo.create(
        Pause(
          id: 'p-app',
          runId: 'r-1',
          nodeId: 'gate',
          kind: PauseKind.humanApproval,
          status: PauseStatus.pending,
          workflowName: 'Flow',
          nodeLabel: 'Gate',
          instructions: 'Approve?',
          createdAt: DateTime.utc(2026, 11, 21, 11),
        ),
      );

      final result = await service.answerPause(
        'p-app',
        const AnswerPauseRequest(decision: 'approved', feedback: 'Looks good'),
      );
      expect(result.isSuccess, isTrue);
      final updated = result.valueOrNull!;
      expect(updated.status, PauseStatus.answered);
      expect(updated.decision, 'approved');
      expect(updated.feedback, 'Looks good');
      expect(resumedCalls, hasLength(1));
      expect(resumedCalls.single.$1, 'r-1');
      final input = resumedCalls.single.$2 as ApprovalDecisionInput;
      expect(input.nodeId, 'gate');
      expect(input.decision, HumanApprovalDecision.approved);
      expect(input.feedback, 'Looks good');
    });

    test(
      'rejects invalid decision or disallowed feedback on humanApproval',
      () async {
        await repo.create(
          Pause(
            id: 'p-app',
            runId: 'r-1',
            nodeId: 'gate',
            kind: PauseKind.humanApproval,
            status: PauseStatus.pending,
            workflowName: 'Flow',
            nodeLabel: 'Gate',
            allowFeedback: false,
            createdAt: DateTime.utc(2026, 11, 21, 11),
          ),
        );

        final badDecision = await service.answerPause(
          'p-app',
          const AnswerPauseRequest(decision: 'maybe'),
        );
        expect(badDecision.failureOrNull, isA<ValidationFailure>());

        final disallowedFeedback = await service.answerPause(
          'p-app',
          const AnswerPauseRequest(decision: 'approved', feedback: 'extra'),
        );
        expect(disallowedFeedback.failureOrNull, isA<ValidationFailure>());
      },
    );

    test(
      'unblocks live ask_human waiter without calling resumePausedRun',
      () async {
        final answerFuture = gateway.requestHumanAnswer(
          runId: 'r-live',
          nodeId: 'agent',
          attempt: 1,
          questions: const [Question(question: 'Which port?')],
        );
        final req = gateway.allPending.single;

        await repo.create(
          Pause(
            id: req.pauseId,
            runId: 'r-live',
            nodeId: 'agent',
            kind: PauseKind.askHuman,
            status: PauseStatus.pending,
            workflowName: 'Flow',
            nodeLabel: 'Agent',
            questions: req.questions,
            createdAt: req.createdAt,
          ),
        );

        final result = await service.answerPause(
          req.pauseId,
          const AnswerPauseRequest(answers: ['8080']),
        );
        expect(result.isSuccess, isTrue);
        expect(result.valueOrNull!.answers, const ['8080']);
        expect(resumedCalls, isEmpty);
        expect((await answerFuture).valueOrNull, '**Q1. Which port?**\n8080');
      },
    );

    test(
      'falls back to resumePausedRun when ask_human has no live waiter',
      () async {
        await repo.create(
          Pause(
            id: 'p-restarted',
            runId: 'r-dead',
            nodeId: 'agent',
            kind: PauseKind.askHuman,
            status: PauseStatus.pending,
            workflowName: 'Flow',
            nodeLabel: 'Agent',
            questions: const [Question(question: 'Which port?')],
            createdAt: DateTime.utc(2026, 11, 21, 11),
          ),
        );

        final result = await service.answerPause(
          'p-restarted',
          const AnswerPauseRequest(answers: ['9090']),
        );
        expect(result.isSuccess, isTrue);
        expect(resumedCalls, hasLength(1));
        expect(resumedCalls.single.$1, 'r-dead');
        final input = resumedCalls.single.$2 as HumanAnswerInput;
        expect(input.nodeId, 'agent');
        expect(input.answer, '**Q1. Which port?**\n9090');
      },
    );

    test(
      'returns 404 when missing, 400 on invalid answers, 409 when resolved',
      () async {
        final missing = await service.answerPause(
          'nope',
          const AnswerPauseRequest(answers: ['yes']),
        );
        expect(missing.failureOrNull, isA<NotFoundFailure>());

        final waiter = gateway.requestHumanAnswer(
          runId: 'r-1',
          nodeId: 'agent',
          attempt: 1,
          questions: const [Question(question: 'Q?')],
        );
        final req = gateway.allPending.single;
        await repo.create(
          Pause(
            id: req.pauseId,
            runId: 'r-1',
            nodeId: 'agent',
            kind: PauseKind.askHuman,
            status: PauseStatus.pending,
            workflowName: 'Flow',
            nodeLabel: 'Agent',
            questions: req.questions,
            createdAt: req.createdAt,
          ),
        );

        for (final invalid in const [
          AnswerPauseRequest(),
          AnswerPauseRequest(answers: []),
          AnswerPauseRequest(answers: ['   ']),
          AnswerPauseRequest(answers: ['a', 'b']),
        ]) {
          final failed = await service.answerPause(req.pauseId, invalid);
          expect(failed.failureOrNull, isA<ValidationFailure>());
          expect(gateway.pendingForRun('r-1'), hasLength(1));
          expect(resumedCalls, isEmpty);
          expect(
            (await repo.getById(req.pauseId)).valueOrNull?.status,
            PauseStatus.pending,
          );
        }

        await service.answerPause(
          req.pauseId,
          const AnswerPauseRequest(answers: ['ok']),
        );
        expect((await waiter).valueOrNull, '**Q1. Q?**\nok');
        final conflict = await service.answerPause(
          req.pauseId,
          const AnswerPauseRequest(answers: ['again']),
        );
        expect(conflict.failureOrNull, isA<ConflictFailure>());
      },
    );

    test(
      'accepts partial skipped answers when at least one is non-blank',
      () async {
        final waiter = gateway.requestHumanAnswer(
          runId: 'r-multi',
          nodeId: 'agent',
          attempt: 1,
          questions: const [
            Question(question: 'Q1?'),
            Question(question: 'Q2?'),
          ],
        );
        final req = gateway.allPending.single;
        await repo.create(
          Pause(
            id: req.pauseId,
            runId: 'r-multi',
            nodeId: 'agent',
            kind: PauseKind.askHuman,
            status: PauseStatus.pending,
            workflowName: 'Flow',
            nodeLabel: 'Agent',
            questions: req.questions,
            createdAt: req.createdAt,
          ),
        );

        final result = await service.answerPause(
          req.pauseId,
          const AnswerPauseRequest(answers: ['', ' b ']),
        );
        expect(result.isSuccess, isTrue);
        expect(result.valueOrNull!.answers, const ['', 'b']);
        expect(
          (await waiter).valueOrNull,
          '**Q1. Q1?**\n_(skipped)_\n\n**Q2. Q2?**\nb',
        );
      },
    );

    test(
      'keeps pause pending when resumePausedRun fails and succeeds on retry',
      () async {
        Failure? nextResumeFailure = const PersistenceFailure(
          'Snapshot rollback failed',
        );
        final failingService = PauseService(
          pauses: repo,
          pauseGateway: gateway,
          resumePausedRun: (runId, {required input}) async {
            if (nextResumeFailure != null) {
              return FailureResult(nextResumeFailure);
            }
            resumedCalls.add((runId, input));
            return Success(
              Run(
                id: runId,
                workflowName: 'Flow',
                workflowDefinition: Workflow(
                  id: 'wf-1',
                  name: 'Flow',
                  nodes: const [],
                  edges: const [],
                  createdAt: DateTime.utc(2026, 11, 21),
                  updatedAt: DateTime.utc(2026, 11, 21),
                ),
                workspaceRoot: '/tmp/ws',
                status: RunStatus.running,
                startedAt: DateTime.utc(2026, 11, 21),
              ),
            );
          },
          now: () => DateTime.utc(2026, 11, 21, 12),
        );

        await repo.create(
          Pause(
            id: 'p-rollback-fail',
            runId: 'r-1',
            nodeId: 'agent',
            kind: PauseKind.askHuman,
            status: PauseStatus.pending,
            workflowName: 'Flow',
            nodeLabel: 'Agent',
            questions: const [Question(question: 'Retry?')],
            createdAt: DateTime.utc(2026, 11, 21, 11),
          ),
        );

        final failed = await failingService.answerPause(
          'p-rollback-fail',
          const AnswerPauseRequest(answers: ['yes']),
        );
        expect(failed.failureOrNull, isA<PersistenceFailure>());
        expect(
          (await repo.getById('p-rollback-fail')).valueOrNull?.status,
          PauseStatus.pending,
        );

        nextResumeFailure = null;
        final retried = await failingService.answerPause(
          'p-rollback-fail',
          const AnswerPauseRequest(answers: ['yes']),
        );
        expect(retried.isSuccess, isTrue);
        expect(retried.valueOrNull?.status, PauseStatus.answered);
        expect(resumedCalls, hasLength(1));
      },
    );

    test(
      'never delivers an answer for a stale pause to another run with the same '
      'pauseId',
      () async {
        final collidingGateway = InMemoryHumanPauseGateway(
          generateId: () => 'fixed',
        );
        addTearDown(collidingGateway.dispose);

        final otherRunWaiter = collidingGateway.requestHumanAnswer(
          runId: 'run-live-other',
          nodeId: 'node-b',
          attempt: 1,
          questions: const [Question(question: 'Other run question?')],
        );
        final collidingId = collidingGateway.allPending.single.pauseId;

        await repo.create(
          Pause(
            id: collidingId,
            runId: 'run-restarted-stale',
            nodeId: 'node-a',
            kind: PauseKind.askHuman,
            status: PauseStatus.pending,
            workflowName: 'Flow',
            nodeLabel: 'Node A',
            questions: const [Question(question: 'Stale run question?')],
            createdAt: DateTime.utc(2026, 11, 21, 11),
          ),
        );

        final guardedService = PauseService(
          pauses: repo,
          pauseGateway: collidingGateway,
          resumePausedRun: (runId, {required input}) async {
            resumedCalls.add((runId, input));
            return Success(
              Run(
                id: runId,
                workflowName: 'Flow',
                workflowDefinition: Workflow(
                  id: 'wf-1',
                  name: 'Flow',
                  nodes: const [],
                  edges: const [],
                  createdAt: DateTime.utc(2026, 11, 21),
                  updatedAt: DateTime.utc(2026, 11, 21),
                ),
                workspaceRoot: '/tmp/ws',
                status: RunStatus.running,
                startedAt: DateTime.utc(2026, 11, 21),
              ),
            );
          },
        );

        final answered = await guardedService.answerPause(
          collidingId,
          const AnswerPauseRequest(answers: ['for-stale-run']),
        );
        expect(answered.isSuccess, isTrue);
        expect(resumedCalls, hasLength(1));
        expect(resumedCalls.single.$1, 'run-restarted-stale');
        expect(collidingGateway.pendingForRun('run-live-other'), hasLength(1));

        collidingGateway.cancelRun('run-live-other');
        await otherRunWaiter;
      },
    );

    group('proposals', () {
      Future<void> seedProposalPause({
        String id = 'p-prop',
        Object? proposal = const [
          {'id': 1},
        ],
        String? proposalSchema =
            '{"type":"array","items":{"type":"object","required":["id"]}}',
      }) => repo.create(
        Pause(
          id: id,
          runId: 'run-prop',
          nodeId: 'gate',
          kind: PauseKind.humanApproval,
          status: PauseStatus.pending,
          workflowName: 'Flow',
          nodeLabel: 'Gate',
          instructions: 'Review',
          proposal: proposal,
          proposalSchema: proposalSchema,
          proposalSource: 'Planner',
          createdAt: DateTime.utc(2026, 11, 21),
        ),
      );

      test('approve unchanged keeps original and edited=false', () async {
        await seedProposalPause();
        final res = await service.answerPause(
          'p-prop',
          const AnswerPauseRequest(decision: 'approved'),
        );
        expect(res.isSuccess, isTrue);
        expect(res.valueOrNull!.editedProposal, isNull);
        final input = resumedCalls.single.$2 as ApprovalDecisionInput;
        expect(input.proposal, [
          {'id': 1},
        ]);
        expect(input.edited, isFalse);
      });

      test('approve edited stores editedProposal and edited=true', () async {
        await seedProposalPause();
        final edit = [
          {'id': 2},
        ];
        final res = await service.answerPause(
          'p-prop',
          AnswerPauseRequest(decision: 'approved', proposal: edit),
        );
        expect(res.isSuccess, isTrue);
        expect(res.valueOrNull!.editedProposal, edit);
        final input = resumedCalls.single.$2 as ApprovalDecisionInput;
        expect(input.proposal, edit);
        expect(input.edited, isTrue);
      });

      test('approve echoing original yields edited=false', () async {
        await seedProposalPause();
        final res = await service.answerPause(
          'p-prop',
          const AnswerPauseRequest(
            decision: 'approved',
            proposal: [
              {'id': 1},
            ],
          ),
        );
        expect(res.isSuccess, isTrue);
        expect(res.valueOrNull!.editedProposal, isNull);
        final input = resumedCalls.single.$2 as ApprovalDecisionInput;
        expect(input.edited, isFalse);
      });

      test('reject passes original with edited=false', () async {
        await seedProposalPause();
        final res = await service.answerPause(
          'p-prop',
          const AnswerPauseRequest(decision: 'rejected'),
        );
        expect(res.isSuccess, isTrue);
        final input = resumedCalls.single.$2 as ApprovalDecisionInput;
        expect(input.proposal, [
          {'id': 1},
        ]);
        expect(input.edited, isFalse);
      });

      test('reject with proposal fails ValidationFailure', () async {
        await seedProposalPause();
        final res = await service.answerPause(
          'p-prop',
          const AnswerPauseRequest(decision: 'rejected', proposal: []),
        );
        expect(res.failureOrNull, isA<ValidationFailure>());
        expect(resumedCalls, isEmpty);
        expect(
          (await repo.getById('p-prop')).valueOrNull!.status,
          PauseStatus.pending,
        );
      });

      test(
        'proposal on pause without proposal fails ValidationFailure',
        () async {
          await seedProposalPause(proposal: null, proposalSchema: null);
          final res = await service.answerPause(
            'p-prop',
            const AnswerPauseRequest(decision: 'approved', proposal: {'a': 1}),
          );
          expect(res.failureOrNull, isA<ValidationFailure>());
          expect(resumedCalls, isEmpty);
        },
      );

      test('edit failing schema returns ValidationFailure', () async {
        await seedProposalPause();
        final res = await service.answerPause(
          'p-prop',
          const AnswerPauseRequest(
            decision: 'approved',
            proposal: [
              {'x': 1},
            ],
          ),
        );
        expect(res.failureOrNull, isA<ValidationFailure>());
        expect(
          res.failureOrNull!.message,
          contains('does not match the schema'),
        );
        expect(resumedCalls, isEmpty);
      });

      test(
        'unchanged original failing schema returns ValidationFailure',
        () async {
          await seedProposalPause(
            proposal: const [
              {'x': 1},
            ],
          );
          final res = await service.answerPause(
            'p-prop',
            const AnswerPauseRequest(decision: 'approved'),
          );
          expect(res.failureOrNull, isA<ValidationFailure>());
          expect(resumedCalls, isEmpty);
        },
      );

      test('uncompilable stored schema returns UnexpectedFailure', () async {
        await seedProposalPause(proposalSchema: '{"type":12}');
        final res = await service.answerPause(
          'p-prop',
          const AnswerPauseRequest(decision: 'approved'),
        );
        expect(res.failureOrNull, isA<UnexpectedFailure>());
        expect(resumedCalls, isEmpty);
      });
    });
  });

  group('permission request pauses (ADR 0034)', () {
    Pause pause(
      String id, {
      String runId = 'r-1',
      String nodeId = 'agent',
      PauseKind kind = PauseKind.permissionRequest,
    }) => Pause(
      id: id,
      runId: runId,
      nodeId: nodeId,
      kind: kind,
      status: PauseStatus.pending,
      workflowName: 'Flow',
      nodeLabel: 'Agent',
      permissionRequest: kind == PauseKind.permissionRequest
          ? const PermissionRequest(
              harness: HarnessId.antigravity,
              toolTitle: 'Edit a.txt',
              toolKind: 'edit',
              options: [
                PermissionOption(id: 'opt-y', label: 'Yes', kind: 'allow_once'),
              ],
            )
          : null,
      createdAt: DateTime.utc(2026, 11, 21, 11),
    );

    /// Opens a live gateway waiter and stores its pause.
    Future<(String, Future<Result<String>>)> openLive() async {
      final seen = gateway.requests.first;
      final request = pause('x').permissionRequest!;
      Future<Result<String>>? reply;
      scheduleMicrotask(() {
        reply = gateway.requestPermission(
          runId: 'r-1',
          nodeId: 'agent',
          attempt: 1,
          request: request,
        );
      });
      final id = (await seen).pauseId;
      await repo.create(pause(id));
      await pumpEventQueue();
      return (id, reply!);
    }

    test('delivers the chosen option to the live process', () async {
      final (id, reply) = await openLive();

      final result = await service.answerPause(
        id,
        const AnswerPauseRequest(optionId: 'opt-y'),
      );

      expect(result.valueOrNull?.status, PauseStatus.answered);
      expect(result.valueOrNull?.answer, 'opt-y');
      expect((await reply).valueOrNull, 'opt-y');
      expect(resumedCalls, isEmpty);

      final again = await service.answerPause(
        id,
        const AnswerPauseRequest(optionId: 'opt-y'),
      );
      expect(again.failureOrNull, isA<ConflictFailure>());
    });

    for (final optionId in <String?>[null, ' ', 'opt-other']) {
      test('rejects the option id "$optionId" and delivers nothing', () async {
        final (id, _) = await openLive();

        final result = await service.answerPause(
          id,
          AnswerPauseRequest(optionId: optionId),
        );

        expect(result.failureOrNull, isA<ValidationFailure>());
        expect(gateway.allPending, hasLength(1));
        expect(
          (await repo.getById(id)).valueOrNull!.status,
          PauseStatus.pending,
        );
      });
    }

    test('never resumes a run when the process is gone', () async {
      await repo.create(pause('p-gone'));

      final result = await service.answerPause(
        'p-gone',
        const AnswerPauseRequest(optionId: 'opt-y'),
      );

      expect(result.failureOrNull, isA<ConflictFailure>());
      expect(resumedCalls, isEmpty);
    });

    test('expiry closes the requests and retries their nodes by run', () async {
      await repo.create(pause('p-1'));
      await repo.create(pause('p-2', nodeId: 'other'));
      await repo.create(pause('p-3', runId: 'r-2'));
      await repo.create(
        pause('p-ask', nodeId: 'asker', kind: PauseKind.askHuman),
      );

      final result = await service.expirePermissionRequests();

      expect(result.valueOrNull, 2);
      for (final id in ['p-1', 'p-2', 'p-3']) {
        expect(
          (await repo.getById(id)).valueOrNull!.status,
          PauseStatus.cancelled,
        );
      }
      expect(
        (await repo.getById('p-ask')).valueOrNull!.status,
        PauseStatus.pending,
      );
      expect(
        {
          for (final (runId, input) in resumedCalls)
            runId: (input as PermissionRequestsExpiredInput).nodeIds,
        },
        {
          'r-1': {'agent', 'other'},
          'r-2': {'agent'},
        },
      );
    });

    test('expiry pages through every pending pause', () async {
      for (var i = 0; i < 201; i++) {
        await repo.create(pause('p-$i', runId: 'r-$i'));
      }

      // Cancelling while paging would skip rows, so it reads everything first.
      final result = await service.expirePermissionRequests();

      expect(result.valueOrNull, 201);
    });

    test('expiry skips a run that cannot be resumed', () async {
      await repo.create(pause('p-1', runId: 'bad'));
      await repo.create(pause('p-2', runId: 'good'));
      final failing = PauseService(
        pauses: repo,
        pauseGateway: gateway,
        resumePausedRun: (runId, {required input}) async {
          resumedCalls.add((runId, input));
          return const FailureResult(ConflictFailure('busy'));
        },
      );

      final result = await failing.expirePermissionRequests();

      expect(result.valueOrNull, 0);
      expect(resumedCalls.map((c) => c.$1), ['bad', 'good']);
    });

    test('expiry does not resume a run whose pause cannot be closed', () async {
      await repo.create(pause('p-1'));
      repo.cancelFailure = const PersistenceFailure('locked');

      final result = await service.expirePermissionRequests();

      expect(result.valueOrNull, 0);
      expect(resumedCalls, isEmpty);
    });

    test('expiry returns the listing failure', () async {
      repo.listFailure = const PersistenceFailure('no db');

      final result = await service.expirePermissionRequests();

      expect(result.failureOrNull?.message, 'no db');
    });
  });
}

final class _FakePauseRepository implements PauseRepository {
  final Map<String, Pause> _items = <String, Pause>{};

  Failure? listFailure;
  Failure? cancelFailure;

  @override
  Future<Result<Pause>> create(Pause pause) async {
    _items[pause.id] = pause;
    return Success(pause);
  }

  @override
  Future<Result<Pause>> getById(String id) async {
    final found = _items[id];
    if (found == null) return FailureResult(NotFoundFailure('Missing $id'));
    return Success(found);
  }

  @override
  Future<Result<({List<Pause> items, int total})>> list({
    PauseStatus? status,
    String? runId,
    int limit = 50,
    int offset = 0,
  }) async {
    if (listFailure != null) return FailureResult(listFailure!);
    final filtered =
        _items.values
            .where((p) => status == null || p.status == status)
            .where((p) => runId == null || p.runId == runId)
            .toList()
          ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return Success((
      items: filtered.skip(offset).take(limit).toList(),
      total: filtered.length,
    ));
  }

  @override
  Future<Result<List<Pause>>> listPendingForRun(String runId) async => Success(
    _items.values
        .where((p) => p.runId == runId && p.status == PauseStatus.pending)
        .toList(),
  );

  @override
  Future<Result<Pause>> markAnswered(
    String id, {
    required DateTime answeredAt,
    String? decision,
    String? feedback,
    String? answer,
    List<String>? answers,
    Object? editedProposal,
  }) async {
    final existing = _items[id];
    if (existing == null) return FailureResult(NotFoundFailure('Missing $id'));
    if (existing.status != PauseStatus.pending) {
      return const FailureResult(ConflictFailure('Already resolved'));
    }
    final updated = existing.copyWith(
      status: PauseStatus.answered,
      decision: decision,
      feedback: feedback,
      answer: answer,
      answers: answers,
      editedProposal: editedProposal,
      answeredAt: answeredAt,
    );
    _items[id] = updated;
    return Success(updated);
  }

  @override
  Future<Result<List<Pause>>> cancelPendingForRun(
    String runId, {
    required DateTime cancelledAt,
  }) async => const Success(<Pause>[]);

  @override
  Future<Result<List<Pause>>> cancelPendingForNode(
    String runId,
    String nodeId, {
    required DateTime cancelledAt,
    Set<String> except = const <String>{},
  }) async {
    if (cancelFailure != null) return FailureResult(cancelFailure!);
    final cancelled = <Pause>[
      for (final pause in _items.values)
        if (pause.runId == runId &&
            pause.nodeId == nodeId &&
            !except.contains(pause.id) &&
            pause.status == PauseStatus.pending)
          pause.copyWith(
            status: PauseStatus.cancelled,
            answeredAt: cancelledAt,
          ),
    ];
    for (final pause in cancelled) {
      _items[pause.id] = pause;
    }
    return Success(cancelled);
  }
}
