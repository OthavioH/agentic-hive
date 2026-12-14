import 'dart:async';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/harnesses/drift_model_catalog_repository.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/executable_locator.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_events.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_repository.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_trace.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_execution_context.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_outcome.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_registry.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:drift/native.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

final class _FakeCatalogNode extends Node {
  new(this.typeId, this.onRead, {this._executableName, this.onReadEfforts});

  @override
  final String typeId;

  final String? _executableName;
  final Future<ModelCatalogResponse> Function(
    String workingDirectory,
    ModelCatalogTrace? trace,
  )
  onRead;
  final Future<ModelEffortsResponse> Function(
    String modelId,
    String workingDirectory,
    ModelCatalogTrace? trace,
  )?
  onReadEfforts;

  @override
  String? get modelCatalogExecutable => _executableName;

  @override
  Future<ModelCatalogResponse> readModelCatalog({
    required String workingDirectory,
    ModelCatalogTrace? trace,
  }) => onRead(workingDirectory, trace);

  @override
  Future<ModelEffortsResponse> readModelEfforts({
    required String modelId,
    required String workingDirectory,
    ModelCatalogTrace? trace,
  }) =>
      onReadEfforts?.call(modelId, workingDirectory, trace) ??
      super.readModelEfforts(
        modelId: modelId,
        workingDirectory: workingDirectory,
        trace: trace,
      );

  @override
  Future<Result<NodeOutcome>> execute(NodeExecutionContext context) =>
      throw UnimplementedError();
}

final class _RecordingEvents implements ModelCatalogEvents {
  final List<ModelCatalogResponse> recorded = [];

  @override
  void catalogChanged(ModelCatalogResponse response) {
    recorded.add(response);
  }
}

final class _FakeLocator implements ExecutableLocator {
  new(this.onLocate);

  final Future<String?> Function(String name) onLocate;

  @override
  Future<String?> locate(String executableName) => onLocate(executableName);
}

final class _FailingRepo implements ModelCatalogRepository {
  @override
  Future<Result<SavedModelCatalog?>> find(String nodeType) async =>
      const FailureResult(PersistenceFailure('db broken'));

  @override
  Future<Result<void>> save(SavedModelCatalog saved) async =>
      const FailureResult(PersistenceFailure('db broken'));
}

void main() {
  late AppDatabase db;
  late DriftModelCatalogRepository repo;
  late _RecordingEvents events;
  late Directory tempBinDir;
  late File exeFile;
  late DateTime clock;
  late int probes;
  late int effortProbes;
  late List<String> workingDirs;
  late Future<ModelCatalogResponse> Function(String, ModelCatalogTrace?)
  nextProbe;
  late Future<ModelEffortsResponse> Function(String, String, ModelCatalogTrace?)
  nextEffortsProbe;
  late Future<String?> Function(String) nextLocate;
  late NodeRegistry registry;
  late DefaultModelCatalogService service;

  ModelCatalog sampleCatalog({
    String nodeType = NodeTypeId.claudeCode,
    String modelId = 'default',
  }) => ModelCatalog(
    nodeType: nodeType,
    defaultModelId: modelId,
    models: [CatalogModel(id: modelId, label: modelId)],
  );

  DefaultModelCatalogService buildService({
    ModelCatalogRepository? repository,
    Duration freshFor = const Duration(hours: 6),
    Duration failureMemory = const Duration(seconds: 30),
    Duration firstListingWait = const Duration(seconds: 15),
  }) => DefaultModelCatalogService(
    registry: registry,
    repository: repository ?? repo,
    events: events,
    executableLocator: _FakeLocator((name) => nextLocate(name)),
    now: () => clock,
    freshFor: freshFor,
    failureMemory: failureMemory,
    firstListingWait: firstListingWait,
  );

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = DriftModelCatalogRepository(db);
    events = _RecordingEvents();
    tempBinDir = Directory.systemTemp.createTempSync('hive_exe_test_');
    exeFile = File(p.join(tempBinDir.path, 'claude-agent-acp'))
      ..writeAsStringSync('binary-v1');
    clock = DateTime.utc(2026, 12, 9, 10);
    probes = 0;
    workingDirs = [];
    nextLocate = (_) async => exeFile.path;
    nextProbe = (_, trace) async {
      trace?.source = ModelCatalogSource.acp;
      trace?.phasesMs['spawnMs'] = 12;
      return ModelCatalogResponse.available(catalog: sampleCatalog());
    };
    effortProbes = 0;
    nextEffortsProbe = (modelId, _, trace) async {
      trace?.source = ModelCatalogSource.acp;
      trace?.phasesMs['effortMs'] = 15;
      return ModelEffortsResponse.available(
        nodeType: NodeTypeId.claudeCode,
        modelId: modelId,
        levels: const [EffortLevel(id: 'high', label: 'High')],
      );
    };
    registry = NodeRegistry()
      ..register(
        NodeDescriptors.claudeCode,
        () => _FakeCatalogNode(
          NodeTypeId.claudeCode,
          (dir, trace) {
            probes++;
            workingDirs.add(dir);
            return nextProbe(dir, trace);
          },
          executableName: 'claude-agent-acp',
          onReadEfforts: (modelId, dir, trace) {
            effortProbes++;
            return nextEffortsProbe(modelId, dir, trace);
          },
        ),
      )
      ..register(
        NodeDescriptors.command,
        () => _FakeCatalogNode(
          NodeTypeId.command,
          (_, _) => throw StateError('must not be probed'),
        ),
      );
    service = buildService();
  });

  tearDown(() async {
    await db.close();
    if (tempBinDir.existsSync()) {
      tempBinDir.deleteSync(recursive: true);
    }
  });

  test('returns NotFoundFailure for unknown node type', () async {
    final result = await service.read('harness.unknown');
    expect(result.failureOrNull, isA<NotFoundFailure>());
    expect(probes, 0);
  });

  test('returns ValidationFailure for non-harness node type', () async {
    final result = await service.read(NodeTypeId.command);
    expect(result.failureOrNull, isA<ValidationFailure>());
    expect(probes, 0);
  });

  test('serves fresh saved catalog without spawning node or locator', () async {
    final stat = exeFile.statSync();
    final catalog = sampleCatalog(modelId: 'saved-model');
    await repo.save(
      SavedModelCatalog(
        catalog: catalog,
        source: ModelCatalogSource.acp,
        listedAt: clock.subtract(const Duration(hours: 6)),
        fingerprint: ExecutableFingerprint(
          path: exeFile.path,
          modifiedAt: stat.modified.toUtc(),
          size: stat.size,
        ),
      ),
    );

    nextProbe = (_, _) => throw StateError('must not probe');
    nextLocate = (_) => throw StateError('must not locate');

    final result = await service.read(NodeTypeId.claudeCode);
    expect(
      result.valueOrNull,
      ModelCatalogResponse.available(catalog: catalog),
    );
    expect(probes, 0);
    expect(events.recorded, isEmpty);
  });

  test('falls back to listing when repository find fails', () async {
    final brokenService = buildService(repository: _FailingRepo());
    final result = await brokenService.read(NodeTypeId.claudeCode);
    expect(result.valueOrNull, isA<ModelCatalogAvailable>());
    expect(probes, 1);
    expect(Directory(workingDirs.single).existsSync(), isFalse);
  });

  test('serves stale row immediately when past TTL, refreshes once, and '
      'broadcasts', () async {
    final oldCatalog = sampleCatalog(modelId: 'old');
    final newCatalog = sampleCatalog(modelId: 'new');
    await repo.save(
      SavedModelCatalog(
        catalog: oldCatalog,
        source: ModelCatalogSource.acp,
        listedAt: clock.subtract(const Duration(hours: 6, seconds: 1)),
        fingerprint: null,
      ),
    );

    final gate = Completer<ModelCatalogResponse>();
    nextProbe = (_, _) => gate.future;

    final results = await Future.wait([
      service.read(NodeTypeId.claudeCode),
      service.read(NodeTypeId.claudeCode),
    ]);

    for (final r in results) {
      expect(
        r.valueOrNull,
        ModelCatalogResponse.available(
          catalog: oldCatalog,
          stale: true,
          refreshing: true,
        ),
      );
    }
    expect(probes, 1);
    expect(events.recorded, isEmpty);

    clock = clock.add(const Duration(seconds: 5));
    gate.complete(ModelCatalogResponse.available(catalog: newCatalog));
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(events.recorded, [
      ModelCatalogResponse.available(catalog: newCatalog),
    ]);

    final after = await service.read(NodeTypeId.claudeCode);
    expect(
      after.valueOrNull,
      ModelCatalogResponse.available(catalog: newCatalog),
    );
    final saved = (await repo.find(
      NodeTypeId.claudeCode,
    ) as Success<SavedModelCatalog?>).value!;
    expect(saved.listedAt, clock);
  });

  test(
    'invalidates when executable size or mtime changes or file is deleted',
    () async {
      final stat = exeFile.statSync();
      final oldCatalog = sampleCatalog(modelId: 'old');
      await repo.save(
        SavedModelCatalog(
          catalog: oldCatalog,
          source: ModelCatalogSource.acp,
          listedAt: clock,
          fingerprint: ExecutableFingerprint(
            path: exeFile.path,
            modifiedAt: stat.modified.toUtc(),
            size: stat.size,
          ),
        ),
      );

      exeFile.writeAsStringSync('binary-v2-longer');
      final gate = Completer<ModelCatalogResponse>();
      nextProbe = (_, _) => gate.future;

      final r1 = await service.read(NodeTypeId.claudeCode);
      expect(
        r1.valueOrNull,
        ModelCatalogResponse.available(
          catalog: oldCatalog,
          stale: true,
          refreshing: true,
        ),
      );
      expect(probes, 1);
      gate.complete(
        ModelCatalogResponse.available(catalog: sampleCatalog(modelId: 'v2')),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Now delete the executable -> invalidates again.
      exeFile.deleteSync();
      final gate2 = Completer<ModelCatalogResponse>();
      nextProbe = (_, _) => gate2.future;

      final r2 = await service.read(NodeTypeId.claudeCode);
      expect(
        r2.valueOrNull,
        ModelCatalogResponse.available(
          catalog: sampleCatalog(modelId: 'v2'),
          stale: true,
          refreshing: true,
        ),
      );
      expect(probes, 2);
      gate2.complete(
        ModelCatalogResponse.available(catalog: sampleCatalog(modelId: 'v3')),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
    },
  );

  test('manual refresh with fresh row returns immediately with '
      'refreshing=true', () async {
    final oldCatalog = sampleCatalog(modelId: 'old');
    await repo.save(
      SavedModelCatalog(
        catalog: oldCatalog,
        source: ModelCatalogSource.acp,
        listedAt: clock,
        fingerprint: null,
      ),
    );

    final gate = Completer<ModelCatalogResponse>();
    nextProbe = (_, _) => gate.future;

    final refreshResult = await service.read(
      NodeTypeId.claudeCode,
      refresh: true,
    );
    expect(
      refreshResult.valueOrNull,
      ModelCatalogResponse.available(catalog: oldCatalog, refreshing: true),
    );
    expect(probes, 1);

    // A concurrent non-refresh read on the fresh row also sees refreshing=true.
    final concurrent = await service.read(NodeTypeId.claudeCode);
    expect(
      concurrent.valueOrNull,
      ModelCatalogResponse.available(catalog: oldCatalog, refreshing: true),
    );
    expect(probes, 1);

    final updated = sampleCatalog(modelId: 'updated');
    gate.complete(ModelCatalogResponse.available(catalog: updated));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(events.recorded, [ModelCatalogResponse.available(catalog: updated)]);
  });

  test(
    'failed refresh over saved row never overwrites row or broadcasts',
    () async {
      final savedCatalog = sampleCatalog(modelId: 'saved');
      await repo.save(
        SavedModelCatalog(
          catalog: savedCatalog,
          source: ModelCatalogSource.acp,
          listedAt: clock,
          fingerprint: null,
        ),
      );

      nextProbe = (_, _) async => const ModelCatalogResponse.unavailable(
        nodeType: NodeTypeId.claudeCode,
        reason: ModelCatalogUnavailableReason.probeFailed,
      );

      final result = await service.read(NodeTypeId.claudeCode, refresh: true);
      expect(
        result.valueOrNull,
        ModelCatalogResponse.available(catalog: savedCatalog, refreshing: true),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(events.recorded, isEmpty);
      final after = await service.read(NodeTypeId.claudeCode);
      expect(
        after.valueOrNull,
        ModelCatalogResponse.available(catalog: savedCatalog),
      );
    },
  );

  test('with no saved row, failure is remembered for 30 s, not persisted, and '
      'bypassed on refresh', () async {
    const failureResponse = ModelCatalogResponse.unavailable(
      nodeType: NodeTypeId.claudeCode,
      reason: ModelCatalogUnavailableReason.notSignedIn,
    );
    nextProbe = (_, _) async => failureResponse;

    final first = await service.read(NodeTypeId.claudeCode);
    expect(first.valueOrNull, failureResponse);
    expect(probes, 1);
    expect(events.recorded, [failureResponse]);
    expect(
      (await repo.find(
        NodeTypeId.claudeCode,
      ) as Success<SavedModelCatalog?>).value,
      isNull,
    );

    // +29 s: returns remembered failure without probing.
    clock = clock.add(const Duration(seconds: 29));
    final remembered = await service.read(NodeTypeId.claudeCode);
    expect(remembered.valueOrNull, failureResponse);
    expect(probes, 1);

    // +31 s: memory expired, probes again.
    clock = clock.add(const Duration(seconds: 2));
    await service.read(NodeTypeId.claudeCode);
    expect(probes, 2);

    // Within 30 s, refresh=true bypasses failure memory.
    await service.read(NodeTypeId.claudeCode, refresh: true);
    expect(probes, 3);
  });

  test(
    'unexpected exception from node becomes unavailable(probeFailed) cleanly',
    () async {
      nextProbe = (_, _) async => throw StateError('boom');

      final result = await service.read(NodeTypeId.claudeCode);
      expect(
        result.valueOrNull,
        const ModelCatalogResponse.unavailable(
          nodeType: NodeTypeId.claudeCode,
          reason: ModelCatalogUnavailableReason.probeFailed,
        ),
      );
      expect(events.recorded, [result.valueOrNull]);
    },
  );

  test('cold read times out to listing after firstListingWait and broadcasts '
      'when done', () async {
    final fastWaitService = buildService(
      firstListingWait: const Duration(milliseconds: 40),
    );
    final gate = Completer<ModelCatalogResponse>();
    nextProbe = (_, _) => gate.future;

    final results = await Future.wait([
      fastWaitService.read(NodeTypeId.claudeCode),
      fastWaitService.read(NodeTypeId.claudeCode),
    ]);
    for (final r in results) {
      expect(
        r.valueOrNull,
        const ModelCatalogResponse.listing(nodeType: NodeTypeId.claudeCode),
      );
    }
    expect(probes, 1);
    expect(events.recorded, isEmpty);

    final catalog = sampleCatalog(modelId: 'late');
    gate.complete(ModelCatalogResponse.available(catalog: catalog));
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(events.recorded, [ModelCatalogResponse.available(catalog: catalog)]);
    expect(
      (await repo.find(
        NodeTypeId.claudeCode,
      ) as Success<SavedModelCatalog?>).value!.catalog,
      catalog,
    );
  });

  test('logs source, trigger, outcome, timings, and invalidations', () async {
    hierarchicalLoggingEnabled = true;
    final logger = Logger('model_catalog')..level = Level.INFO;
    final messages = <String>[];
    final sub = logger.onRecord.listen((r) => messages.add(r.message));
    addTearDown(sub.cancel);

    await service.read(NodeTypeId.claudeCode);
    expect(
      messages.any(
        (m) =>
            m.contains('nodeType=${NodeTypeId.claudeCode}') &&
            m.contains('source=acp') &&
            m.contains('trigger=read') &&
            m.contains('outcome=available') &&
            m.contains('models=1') &&
            m.contains('durationMs=') &&
            m.contains('spawnMs=12'),
      ),
      isTrue,
    );

    clock = clock.add(const Duration(hours: 7));
    nextProbe = (_, _) async => const ModelCatalogResponse.unavailable(
      nodeType: NodeTypeId.claudeCode,
      reason: ModelCatalogUnavailableReason.probeFailed,
    );
    await service.read(NodeTypeId.claudeCode);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(
      messages.any(
        (m) => m.contains('invalidated') && m.contains('reason=ttl'),
      ),
      isTrue,
    );
    expect(
      messages.any(
        (m) => m.contains('served_stale') && m.contains('reason=ttl'),
      ),
      isTrue,
    );
    expect(
      messages.any(
        (m) =>
            m.contains('outcome=unavailable') &&
            m.contains('reason=probe_failed'),
      ),
      isTrue,
    );
  });

  test(
    'fingerprints trace.executable when set instead of node default',
    () async {
      final claudeFile = File(p.join(tempBinDir.path, 'claude'))
        ..writeAsStringSync('claude-v1');
      nextLocate = (name) async =>
          name == 'claude' ? claudeFile.path : exeFile.path;
      nextProbe = (_, trace) async {
        trace?.source = ModelCatalogSource.native;
        trace?.executable = 'claude';
        return ModelCatalogResponse.available(catalog: sampleCatalog());
      };

      await service.read(NodeTypeId.claudeCode);

      final saved = (await repo.find(
        NodeTypeId.claudeCode,
      ) as Success<SavedModelCatalog?>).value!;
      expect(saved.fingerprint?.path, claudeFile.path);
    },
  );

  group('readEfforts', () {
    test('validates nodeType and blank modelId', () async {
      final unknown = await service.readEfforts('harness.unknown', 'opus');
      expect(unknown.failureOrNull, isA<NotFoundFailure>());

      final nonHarness = await service.readEfforts(NodeTypeId.command, 'opus');
      expect(nonHarness.failureOrNull, isA<ValidationFailure>());

      final blankModel = await service.readEfforts(NodeTypeId.claudeCode, '  ');
      expect(blankModel.failureOrNull, isA<ValidationFailure>());
    });

    test(
      'merges levels into saved SQLite row preserving metadata and broadcasts',
      () async {
        final listedAt = DateTime.utc(2026, 12, 9, 8);
        const initialCatalog = ModelCatalog(
          nodeType: NodeTypeId.claudeCode,
          defaultModelId: 'default',
          models: [
            CatalogModel(
              id: 'default',
              label: 'Default',
              levels: [EffortLevel(id: 'low', label: 'Low')],
            ),
            CatalogModel(id: 'opus', label: 'Opus', levelsKnown: false),
          ],
        );
        final fp = await ExecutableFingerprint.stat(exeFile.path);
        await repo.save(
          SavedModelCatalog(
            catalog: initialCatalog,
            source: ModelCatalogSource.native,
            listedAt: listedAt,
            fingerprint: fp,
          ),
        );

        final result = await service.readEfforts(NodeTypeId.claudeCode, 'opus');
        expect(
          result.valueOrNull,
          const ModelEffortsResponse.available(
            nodeType: NodeTypeId.claudeCode,
            modelId: 'opus',
            levels: [EffortLevel(id: 'high', label: 'High')],
          ),
        );

        final savedAfter = (await repo.find(
          NodeTypeId.claudeCode,
        ) as Success<SavedModelCatalog?>).value!;
        expect(savedAfter.source, ModelCatalogSource.native);
        expect(savedAfter.listedAt, listedAt);
        expect(savedAfter.fingerprint?.key, fp?.key);
        expect(savedAfter.catalog.levelsFor('opus'), const [
          EffortLevel(id: 'high', label: 'High'),
        ]);
        expect(savedAfter.catalog.offersModel('opus'), isTrue);
        expect(
          savedAfter.catalog.models
              .firstWhere((m) => m.id == 'opus')
              .levelsKnown,
          isTrue,
        );
        expect(savedAfter.catalog.levelsFor('default'), const [
          EffortLevel(id: 'low', label: 'Low'),
        ]);
        expect(events.recorded, hasLength(1));
        expect(
          events.recorded.single,
          ModelCatalogResponse.available(catalog: savedAfter.catalog),
        );
      },
    );

    test('deduplicates concurrent requests for same (nodeType, model) and '
        'merges different models without clobbering', () async {
      const initialCatalog = ModelCatalog(
        nodeType: NodeTypeId.claudeCode,
        models: [
          CatalogModel(id: 'opus', label: 'Opus', levelsKnown: false),
          CatalogModel(id: 'sonnet', label: 'Sonnet', levelsKnown: false),
        ],
      );
      await repo.save(
        SavedModelCatalog(
          catalog: initialCatalog,
          source: ModelCatalogSource.acp,
          listedAt: clock,
          fingerprint: null,
        ),
      );

      final opusGate = Completer<ModelEffortsResponse>();
      final sonnetGate = Completer<ModelEffortsResponse>();
      nextEffortsProbe = (modelId, _, _) =>
          modelId == 'opus' ? opusGate.future : sonnetGate.future;

      final fOpus1 = service.readEfforts(NodeTypeId.claudeCode, 'opus');
      final fOpus2 = service.readEfforts(NodeTypeId.claudeCode, 'opus');
      final fSonnet = service.readEfforts(NodeTypeId.claudeCode, 'sonnet');
      await Future<void>.delayed(Duration.zero);

      expect(effortProbes, 2);

      opusGate.complete(
        const ModelEffortsResponse.available(
          nodeType: NodeTypeId.claudeCode,
          modelId: 'opus',
          levels: [EffortLevel(id: 'max', label: 'Max')],
        ),
      );
      sonnetGate.complete(
        const ModelEffortsResponse.available(
          nodeType: NodeTypeId.claudeCode,
          modelId: 'sonnet',
          levels: [EffortLevel(id: 'low', label: 'Low')],
        ),
      );

      final results = await Future.wait([fOpus1, fOpus2, fSonnet]);
      expect(results[0].valueOrNull, results[1].valueOrNull);
      final savedAfter = (await repo.find(
        NodeTypeId.claudeCode,
      ) as Success<SavedModelCatalog?>).value!;
      expect(savedAfter.catalog.levelsFor('opus'), const [
        EffortLevel(id: 'max', label: 'Max'),
      ]);
      expect(savedAfter.catalog.levelsFor('sonnet'), const [
        EffortLevel(id: 'low', label: 'Low'),
      ]);
    });

    test(
      'returns levels without saving or broadcasting when saved row or model '
      'is absent',
      () async {
        final noRow = await service.readEfforts(NodeTypeId.claudeCode, 'opus');
        expect(noRow.valueOrNull, isA<ModelEffortsAvailable>());
        expect(events.recorded, isEmpty);

        await repo.save(
          SavedModelCatalog(
            catalog: sampleCatalog(),
            source: ModelCatalogSource.acp,
            listedAt: clock,
            fingerprint: null,
          ),
        );
        final unknownModel = await service.readEfforts(
          NodeTypeId.claudeCode,
          'other',
        );
        expect(unknownModel.valueOrNull, isA<ModelEffortsAvailable>());
        expect(events.recorded, isEmpty);
      },
    );

    test(
      'does not overwrite saved row or broadcast on failure or exception',
      () async {
        await repo.save(
          SavedModelCatalog(
            catalog: const ModelCatalog(
              nodeType: NodeTypeId.claudeCode,
              models: [
                CatalogModel(id: 'opus', label: 'Opus', levelsKnown: false),
              ],
            ),
            source: ModelCatalogSource.acp,
            listedAt: clock,
            fingerprint: null,
          ),
        );

        nextEffortsProbe = (modelId, _, _) async =>
            ModelEffortsResponse.unavailable(
              nodeType: NodeTypeId.claudeCode,
              modelId: modelId,
              reason: ModelCatalogUnavailableReason.notSignedIn,
            );
        final unavail = await service.readEfforts(
          NodeTypeId.claudeCode,
          'opus',
        );
        expect(
          (unavail.valueOrNull! as ModelEffortsUnavailable).reason,
          ModelCatalogUnavailableReason.notSignedIn,
        );

        nextEffortsProbe = (_, _, _) => throw StateError('boom');
        final crashed = await service.readEfforts(
          NodeTypeId.claudeCode,
          'opus',
        );
        expect(
          (crashed.valueOrNull! as ModelEffortsUnavailable).reason,
          ModelCatalogUnavailableReason.probeFailed,
        );

        expect(events.recorded, isEmpty);
        final saved = (await repo.find(
          NodeTypeId.claudeCode,
        ) as Success<SavedModelCatalog?>).value!;
        expect(saved.catalog.models.single.levelsKnown, isFalse);
      },
    );

    test('logs INFO line with trigger=efforts and phase timings', () async {
      hierarchicalLoggingEnabled = true;
      final logger = Logger('model_catalog')..level = Level.INFO;
      final messages = <String>[];
      final sub = logger.onRecord.listen((r) => messages.add(r.message));
      addTearDown(sub.cancel);

      await service.readEfforts(NodeTypeId.claudeCode, 'opus');
      expect(
        messages.any(
          (m) =>
              m.contains('nodeType=${NodeTypeId.claudeCode}') &&
              m.contains('source=acp') &&
              m.contains('trigger=efforts') &&
              m.contains('outcome=available') &&
              m.contains('levels=1') &&
              m.contains('durationMs=') &&
              m.contains('effortMs=15'),
        ),
        isTrue,
      );
    });
  });

  group('prewarm', () {
    test(
      'probes when no row is saved, saves it, and logs trigger=prewarm',
      () async {
        hierarchicalLoggingEnabled = true;
        final logger = Logger('model_catalog')..level = Level.INFO;
        final messages = <String>[];
        final sub = logger.onRecord.listen((r) => messages.add(r.message));
        addTearDown(sub.cancel);

        await service.prewarm(NodeTypeId.claudeCode);

        expect(probes, 1);
        final saved = (await repo.find(
          NodeTypeId.claudeCode,
        ) as Success<SavedModelCatalog?>).value;
        expect(saved?.catalog, sampleCatalog());
        expect(
          messages.any(
            (m) =>
                m.contains('nodeType=${NodeTypeId.claudeCode}') &&
                m.contains('trigger=prewarm') &&
                m.contains('outcome=available'),
          ),
          isTrue,
        );

        final readResult = await service.read(NodeTypeId.claudeCode);
        expect(readResult.valueOrNull, isA<ModelCatalogAvailable>());
        expect(probes, 1);
      },
    );

    test('skips probe and emits no event when saved row is fresh', () async {
      final fp = await ExecutableFingerprint.stat(exeFile.path);
      await repo.save(
        SavedModelCatalog(
          catalog: sampleCatalog(modelId: 'fresh'),
          source: ModelCatalogSource.acp,
          listedAt: clock,
          fingerprint: fp,
        ),
      );

      await service.prewarm(NodeTypeId.claudeCode);

      expect(probes, 0);
      expect(events.recorded, isEmpty);
    });

    test('probes when saved row is past TTL', () async {
      final fp = await ExecutableFingerprint.stat(exeFile.path);
      await repo.save(
        SavedModelCatalog(
          catalog: sampleCatalog(modelId: 'old'),
          source: ModelCatalogSource.acp,
          listedAt: clock,
          fingerprint: fp,
        ),
      );
      clock = clock.add(const Duration(hours: 6, minutes: 1));

      await service.prewarm(NodeTypeId.claudeCode);

      expect(probes, 1);
    });

    test('probes when executable fingerprint changed', () async {
      final fp = await ExecutableFingerprint.stat(exeFile.path);
      await repo.save(
        SavedModelCatalog(
          catalog: sampleCatalog(modelId: 'old'),
          source: ModelCatalogSource.acp,
          listedAt: clock,
          fingerprint: fp,
        ),
      );
      exeFile.writeAsStringSync('binary-v2-longer');

      await service.prewarm(NodeTypeId.claudeCode);

      expect(probes, 1);
    });

    test(
      'ignores unknown or non-harness node types without throwing',
      () async {
        await service.prewarm('harness.unknown');
        await service.prewarm(NodeTypeId.command);

        expect(probes, 0);
        expect(events.recorded, isEmpty);
      },
    );

    test('shares in-flight listing with concurrent read', () async {
      final gate = Completer<ModelCatalogResponse>();
      nextProbe = (_, _) => gate.future;

      final readFuture = service.read(NodeTypeId.claudeCode);
      await pumpEventQueue();
      final prewarmFuture = service.prewarm(NodeTypeId.claudeCode);
      await pumpEventQueue();

      expect(probes, 1);

      gate.complete(ModelCatalogResponse.available(catalog: sampleCatalog()));
      await Future.wait<void>([readFuture, prewarmFuture]);

      expect(probes, 1);
    });
  });

  group('offerSessionCatalog', () {
    test(
      'saves offered catalog with source=session when no row exists',
      () async {
        const offered = ModelCatalog(
          nodeType: NodeTypeId.claudeCode,
          defaultModelId: 'sonnet',
          models: [
            CatalogModel(
              id: 'sonnet',
              label: 'Sonnet',
              levels: [EffortLevel(id: 'high', label: 'High')],
            ),
            CatalogModel(id: 'opus', label: 'Opus', levelsKnown: false),
          ],
        );

        await service.offerSessionCatalog(offered);

        final saved = (await repo.find(
          NodeTypeId.claudeCode,
        ) as Success<SavedModelCatalog?>).value!;
        expect(saved.source, ModelCatalogSource.session);
        expect(saved.listedAt, clock);
        expect(saved.catalog, offered);
        expect(events.recorded, [
          const ModelCatalogResponse.available(catalog: offered),
        ]);
      },
    );

    test(
      'replaces acp row while preserving known levels for models with unknown '
      'levels in offer',
      () async {
        final fp = await ExecutableFingerprint.stat(exeFile.path);
        await repo.save(
          SavedModelCatalog(
            catalog: const ModelCatalog(
              nodeType: NodeTypeId.claudeCode,
              defaultModelId: 'b',
              models: [
                CatalogModel(
                  id: 'b',
                  label: 'B',
                  levels: [EffortLevel(id: 'medium', label: 'Medium')],
                ),
              ],
            ),
            source: ModelCatalogSource.acp,
            listedAt: clock.subtract(const Duration(hours: 1)),
            fingerprint: fp,
          ),
        );

        const offered = ModelCatalog(
          nodeType: NodeTypeId.claudeCode,
          defaultModelId: 'a',
          models: [
            CatalogModel(
              id: 'a',
              label: 'A',
              levels: [EffortLevel(id: 'high', label: 'High')],
            ),
            CatalogModel(id: 'b', label: 'B', levelsKnown: false),
          ],
        );

        await service.offerSessionCatalog(offered);

        final saved = (await repo.find(
          NodeTypeId.claudeCode,
        ) as Success<SavedModelCatalog?>).value!;
        expect(saved.source, ModelCatalogSource.session);
        expect(saved.listedAt, clock);
        expect(saved.catalog.defaultModelId, 'a');
        expect(saved.catalog.models.last.levelsKnown, isTrue);
        expect(saved.catalog.models.last.levels, [
          const EffortLevel(id: 'medium', label: 'Medium'),
        ]);
        expect(events.recorded.length, 1);
      },
    );

    test(
      'skips save and broadcast when session row is identical to offer',
      () async {
        final earlier = clock.subtract(const Duration(hours: 1));
        const catalog = ModelCatalog(
          nodeType: NodeTypeId.claudeCode,
          defaultModelId: 'sonnet',
          models: [CatalogModel(id: 'sonnet', label: 'Sonnet')],
        );
        await repo.save(
          SavedModelCatalog(
            catalog: catalog,
            source: ModelCatalogSource.session,
            listedAt: earlier,
            fingerprint: null,
          ),
        );

        await service.offerSessionCatalog(catalog);

        final saved = (await repo.find(
          NodeTypeId.claudeCode,
        ) as Success<SavedModelCatalog?>).value!;
        expect(saved.listedAt, earlier);
        expect(events.recorded, isEmpty);
      },
    );

    test(
      'never replaces native model list, only fills unknown levels',
      () async {
        final earlier = clock.subtract(const Duration(hours: 1));
        final fp = await ExecutableFingerprint.stat(exeFile.path);
        await repo.save(
          SavedModelCatalog(
            catalog: const ModelCatalog(
              nodeType: NodeTypeId.claudeCode,
              defaultModelId: 'b',
              models: [
                CatalogModel(id: 'a', label: 'A', levelsKnown: false),
                CatalogModel(
                  id: 'b',
                  label: 'B',
                  levels: [EffortLevel(id: 'low', label: 'Low')],
                ),
              ],
            ),
            source: ModelCatalogSource.native,
            listedAt: earlier,
            fingerprint: fp,
          ),
        );

        await service.offerSessionCatalog(
          const ModelCatalog(
            nodeType: NodeTypeId.claudeCode,
            defaultModelId: 'c',
            models: [
              CatalogModel(
                id: 'a',
                label: 'A',
                levels: [EffortLevel(id: 'high', label: 'High')],
              ),
              CatalogModel(id: 'c', label: 'C', levelsKnown: false),
            ],
          ),
        );

        final saved = (await repo.find(
          NodeTypeId.claudeCode,
        ) as Success<SavedModelCatalog?>).value!;
        expect(saved.source, ModelCatalogSource.native);
        expect(saved.listedAt, earlier);
        expect(saved.fingerprint?.key, fp?.key);
        expect(saved.catalog.defaultModelId, 'b');
        expect(saved.catalog.models.map((m) => m.id), ['a', 'b']);
        expect(saved.catalog.models.first.levelsKnown, isTrue);
        expect(saved.catalog.models.first.levels, [
          const EffortLevel(id: 'high', label: 'High'),
        ]);
        expect(saved.catalog.models.last.levels, [
          const EffortLevel(id: 'low', label: 'Low'),
        ]);
        expect(events.recorded.length, 1);
      },
    );

    test('skips save and broadcast for native row when all levels are already '
        'known', () async {
      final earlier = clock.subtract(const Duration(hours: 1));
      const nativeCatalog = ModelCatalog(
        nodeType: NodeTypeId.claudeCode,
        defaultModelId: 'a',
        models: [
          CatalogModel(
            id: 'a',
            label: 'A',
            levels: [EffortLevel(id: 'low', label: 'Low')],
          ),
        ],
      );
      await repo.save(
        SavedModelCatalog(
          catalog: nativeCatalog,
          source: ModelCatalogSource.native,
          listedAt: earlier,
          fingerprint: null,
        ),
      );

      await service.offerSessionCatalog(
        const ModelCatalog(
          nodeType: NodeTypeId.claudeCode,
          defaultModelId: 'b',
          models: [
            CatalogModel(
              id: 'a',
              label: 'A',
              levels: [EffortLevel(id: 'high', label: 'High')],
            ),
          ],
        ),
      );

      final saved = (await repo.find(
        NodeTypeId.claudeCode,
      ) as Success<SavedModelCatalog?>).value!;
      expect(saved.listedAt, earlier);
      expect(saved.catalog, nativeCatalog);
      expect(events.recorded, isEmpty);
    });

    test('completes normally without throwing or broadcasting when repository '
        'fails', () async {
      final failingService = buildService(repository: _FailingRepo());

      await failingService.offerSessionCatalog(
        const ModelCatalog(
          nodeType: NodeTypeId.claudeCode,
          defaultModelId: 'a',
          models: [CatalogModel(id: 'a', label: 'A')],
        ),
      );

      expect(events.recorded, isEmpty);
    });
  });
}
