import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/core/shell/side_rail_expanded_store.dart';
import 'package:agentic_hive_frontend/core/shell/side_rail_pin_store.dart';
import 'package:agentic_hive_frontend/data/chats/chat_providers.dart';
import 'package:agentic_hive_frontend/data/harnesses/harness_repository_impl.dart';
import 'package:agentic_hive_frontend/data/pauses/pause_providers.dart';
import 'package:agentic_hive_frontend/data/runs/run_providers.dart';
import 'package:agentic_hive_frontend/data/skills/file_outdated_banner_store.dart';
import 'package:agentic_hive_frontend/data/skills/skill_notice_repository_impl.dart';
import 'package:agentic_hive_frontend/data/workspace/workspace_providers.dart';
import 'package:agentic_hive_frontend/data/workspace/workspace_tree_changes_providers.dart';
import 'package:agentic_hive_frontend/domain/pauses/pause_event.dart';
import 'package:agentic_hive_frontend/domain/pauses/pause_repository.dart';
import 'package:agentic_hive_frontend/domain/runs/run_repository.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_selection_store.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_tree_changes_source.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/shell/widgets/app_shell.dart';
import 'package:agentic_hive_frontend/presentation/workspace/controllers/side_rail_tree_controller.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_chat_repository.dart';
import '../harnesses/scripted_harness_repository.dart';
import '../skills/memory_outdated_banner_store.dart';
import '../skills/scripted_skill_notice_repository.dart';
import '../workspace/fake_workspace_repository.dart';

final class _FakePinStore implements SideRailPinStore {
  @override
  Future<bool> load() async => false;

  @override
  Future<void> save(bool next) async {}
}

final class _FakeExpandedStore implements SideRailExpandedStore {
  new({required this.expanded});

  final bool expanded;

  @override
  Future<bool> load() async => expanded;

  @override
  Future<void> save(bool next) async {}
}

final class _FakeSelectionStore implements WorkspaceSelectionStore {
  @override
  Future<String?> load() async => null;

  @override
  Future<void> save(String? workspaceId) async {}
}

final class _NoChangesSource implements WorkspaceTreeChangesSource {
  @override
  Stream<WorkspaceTreeChange> get changes =>
      const Stream<WorkspaceTreeChange>.empty();
}

final class _FakeRunsRepo implements RunRepository {
  new(this.runs);

  final List<RunSummary> runs;

  @override
  Future<Result<RunsListResponse>> listRuns({
    RunStatus? status,
    String? workflowId,
    String? workspaceId,
    int? limit,
    int? offset,
  }) async {
    final filtered = workspaceId == null
        ? runs
        : runs.where((r) => r.workspaceId == workspaceId).toList();
    return Success<RunsListResponse>(
      RunsListResponse(items: filtered, total: filtered.length),
    );
  }

  @override
  Future<Result<Run>> cancelRun(String id) => throw UnimplementedError();

  @override
  Future<Result<void>> deleteRun(String id) => throw UnimplementedError();

  @override
  Future<Result<RunNodeLogsResponse>> getNodeLogs(
    String id,
    String nodeId, {
    int? attempt,
    int? tail,
  }) => throw UnimplementedError();

  @override
  Future<Result<Run>> getRun(String id) => throw UnimplementedError();

  @override
  Future<Result<List<Checkpoint>>> getRunCheckpoints(String id) =>
      throw UnimplementedError();

  @override
  Future<Result<RunEventsResponse>> getRunEvents(
    String id, {
    int? afterSequence,
    int? limit,
  }) => throw UnimplementedError();

  @override
  Future<Result<Run>> resumeRun(String id) => throw UnimplementedError();

  @override
  Future<Result<Run>> startRun(StartRunRequest request) =>
      throw UnimplementedError();
}

final class _FakePauseRepo implements PauseRepository {
  new(this.pauses);

  final List<Pause> pauses;

  @override
  Future<Result<List<Pause>>> listPendingPauses() async =>
      Success<List<Pause>>(pauses);

  @override
  Future<Result<Pause>> answerPause(String id, AnswerPauseRequest request) =>
      throw UnimplementedError();

  @override
  Stream<PauseEvent> watchPauseEvents() => const Stream<PauseEvent>.empty();

  @override
  Stream<int> watchPendingPausesCount() => Stream<int>.value(pauses.length);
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

String _galleryPath(String name) {
  final inFrontend = Directory('test/presentation/shell').existsSync();
  final dir = inFrontend
      ? 'test/presentation/shell/gallery_rail'
      : 'frontend/test/presentation/shell/gallery_rail';
  Directory(dir).createSync(recursive: true);
  return '$dir/$name.png';
}

Future<void> _capture(
  WidgetTester tester, {
  required String name,
  required Size size,
  required ThemeData theme,
  required bool expanded,
  required String location,
  required FakeWorkspaceRepository workspaceRepo,
  required _FakeRunsRepo runsRepo,
  required _FakePauseRepo pauseRepo,
  required DateTime fixedNow,
  Future<void> Function(WidgetTester tester)? before,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));

  final boundaryKey = GlobalKey();
  final harnessRepo = ScriptedHarnessRepository();
  final noticeRepo = ScriptedSkillNoticeRepository();
  addTearDown(harnessRepo.dispose);
  addTearDown(noticeRepo.dispose);

  final container = ProviderContainer.test(
    overrides: [
      sideRailPinStoreProvider.overrideWithValue(_FakePinStore()),
      sideRailExpandedStoreProvider.overrideWithValue(
        _FakeExpandedStore(expanded: expanded),
      ),
      workspaceRepositoryProvider.overrideWithValue(workspaceRepo),
      workspaceSelectionStoreProvider.overrideWithValue(_FakeSelectionStore()),
      runRepositoryProvider.overrideWithValue(runsRepo),
      pauseRepositoryProvider.overrideWithValue(pauseRepo),
      sideRailTreeClockProvider.overrideWithValue(() => fixedNow),
      workspaceTreeChangesSourceProvider.overrideWithValue(_NoChangesSource()),
      sideRailTreeDebounceProvider.overrideWithValue(Duration.zero),
      harnessRepositoryProvider.overrideWithValue(harnessRepo),
      skillNoticeRepositoryProvider.overrideWithValue(noticeRepo),
      chatRepositoryProvider.overrideWithValue(FakeChatRepository()),
      outdatedBannerStoreProvider.overrideWithValue(
        MemoryOutdatedBannerStore(),
      ),
    ],
  );

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        key: ValueKey<String>(name),
        debugShowCheckedModeBanner: false,
        theme: theme,
        themeAnimationDuration: Duration.zero,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: RepaintBoundary(
          key: boundaryKey,
          child: AppShell(
            location: location,
            child: Center(child: Text('Route $location')),
          ),
        ),
      ),
    ),
  );

  await tester.pump();
  await tester.pump(HiveMotionTokens.standard.long);
  await tester.pump();

  if (before != null) {
    await before(tester);
  }

  expect(tester.takeException(), isNull);

  if (const bool.fromEnvironment('HIVE_UPDATE_GALLERY')) {
    await tester.runAsync(() async {
      final boundary =
          boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      final bytes = byteData!.buffer.asUint8List();
      File(_galleryPath(name)).writeAsBytesSync(bytes);
    });
  }
}

void main() {
  final fixedNow = DateTime.utc(2026, 11, 25, 10);

  setUpAll(_loadFonts);

  testWidgets('captures AppShell rail gallery in light and dark', (
    tester,
  ) async {
    final ws = makeWorkspace(name: 'hive-core', rootPath: '/repos/hive-core');
    final wt = makeWorktree(id: 'wt-1', name: 'main', path: '/repos/hive-core');
    final workspaceRepo = FakeWorkspaceRepository(workspaces: <Workspace>[ws])
      ..worktreesByWorkspaceId = <String, List<Worktree>>{
        ws.id: <Worktree>[wt],
      };

    final runsRepo = _FakeRunsRepo(
      List<RunSummary>.generate(
        105,
        (i) => RunSummary(
          id: 'run-$i',
          workflowName: 'Workflow $i',
          status: RunStatus.running,
          startedAt: fixedNow,
          checkpointCount: 1,
          workspaceId: ws.id,
          worktreePath: wt.path,
        ),
      ),
    );
    final pauseRepo = _FakePauseRepo(
      List<Pause>.generate(
        3,
        (i) => Pause(
          id: 'pause-$i',
          runId: 'run-$i',
          nodeId: 'n-$i',
          kind: PauseKind.humanApproval,
          workflowName: 'Review',
          nodeLabel: 'Approve',
          status: PauseStatus.pending,
          createdAt: fixedNow,
        ),
      ),
    );

    final themes = <String, ThemeData>{
      'light': HiveTheme.light(),
      'dark': HiveTheme.dark(),
    };

    for (final entry in themes.entries) {
      await _capture(
        tester,
        name: '01_collapsed_1280x800_${entry.key}',
        size: const Size(1280, 800),
        theme: entry.value,
        expanded: false,
        location: '/overview',
        workspaceRepo: workspaceRepo,
        runsRepo: runsRepo,
        pauseRepo: pauseRepo,
        fixedNow: fixedNow,
      );

      await _capture(
        tester,
        name: '02_expanded_1280x800_${entry.key}',
        size: const Size(1280, 800),
        theme: entry.value,
        expanded: true,
        location: '/settings',
        workspaceRepo: workspaceRepo,
        runsRepo: runsRepo,
        pauseRepo: pauseRepo,
        fixedNow: fixedNow,
      );

      await _capture(
        tester,
        name: '03_expanded_short_1280x480_${entry.key}',
        size: const Size(1280, 480),
        theme: entry.value,
        expanded: true,
        location: '/overview',
        workspaceRepo: workspaceRepo,
        runsRepo: runsRepo,
        pauseRepo: pauseRepo,
        fixedNow: fixedNow,
        before: (t) async {
          await t.drag(
            find
                .descendant(
                  of: find.byType(HiveSideRail),
                  matching: find.byType(SingleChildScrollView),
                )
                .first,
            const Offset(0, -160),
          );
          await t.pumpAndSettle();
        },
      );
    }
  });
}
