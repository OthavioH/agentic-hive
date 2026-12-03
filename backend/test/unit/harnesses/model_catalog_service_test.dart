import 'dart:async';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_service.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_execution_context.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_outcome.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_registry.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

final class _FakeCatalogNode extends Node {
  new(this.typeId, this.onRead);

  @override
  final String typeId;

  final Future<ModelCatalogResponse> Function(String workingDirectory) onRead;

  @override
  Future<ModelCatalogResponse> readModelCatalog({
    required String workingDirectory,
  }) => onRead(workingDirectory);

  @override
  Future<Result<NodeOutcome>> execute(NodeExecutionContext context) =>
      throw UnimplementedError();
}

void main() {
  late NodeRegistry registry;
  late DefaultModelCatalogService service;
  late int probes;
  late List<String> workingDirs;
  late Future<ModelCatalogResponse> Function(String) nextProbe;

  setUp(() {
    probes = 0;
    workingDirs = [];
    nextProbe = (_) async => const ModelCatalogResponse.available(
      catalog: ModelCatalog(
        nodeType: NodeTypeId.claudeCode,
        defaultModelId: 'default',
        models: [CatalogModel(id: 'default', label: 'Default')],
      ),
    );
    registry = NodeRegistry()
      ..register(NodeDescriptors.claudeCode, () {
        return _FakeCatalogNode(NodeTypeId.claudeCode, (dir) {
          probes++;
          workingDirs.add(dir);
          return nextProbe(dir);
        });
      })
      ..register(
        NodeDescriptors.command,
        () => _FakeCatalogNode(
          NodeTypeId.command,
          (_) => throw StateError('must not be probed'),
        ),
      );
    service = DefaultModelCatalogService(registry: registry);
  });

  test(
    'caches available result until refresh is true and cleans temp dir',
    () async {
      final first = await service.read(NodeTypeId.claudeCode);
      final second = await service.read(NodeTypeId.claudeCode);

      expect(probes, 1);
      expect(first.valueOrNull, isA<ModelCatalogAvailable>());
      expect(second.valueOrNull, first.valueOrNull);
      expect(Directory(workingDirs.single).existsSync(), isFalse);

      final refreshed = await service.read(
        NodeTypeId.claudeCode,
        refresh: true,
      );
      expect(probes, 2);
      expect(refreshed.valueOrNull, isA<ModelCatalogAvailable>());
      expect(Directory(workingDirs.last).existsSync(), isFalse);
    },
  );

  test(
    'coalesces concurrent reads and a refresh during an in-flight probe',
    () async {
      final gate = Completer<ModelCatalogResponse>();
      nextProbe = (_) => gate.future;

      final f1 = service.read(NodeTypeId.claudeCode);
      final f2 = service.read(NodeTypeId.claudeCode);
      final f3 = service.read(NodeTypeId.claudeCode, refresh: true);

      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(probes, 1);
      const expected = ModelCatalogResponse.available(
        catalog: ModelCatalog(
          nodeType: NodeTypeId.claudeCode,
          defaultModelId: 'opus',
          models: [CatalogModel(id: 'opus', label: 'Opus')],
        ),
      );
      gate.complete(expected);

      final results = await Future.wait([f1, f2, f3]);
      expect(probes, 1);
      for (final r in results) {
        expect(r.valueOrNull, expected);
      }
    },
  );

  test('caches unavailable responses without re-probing', () async {
    nextProbe = (_) async => const ModelCatalogResponse.unavailable(
      nodeType: NodeTypeId.claudeCode,
      reason: ModelCatalogUnavailableReason.notSignedIn,
    );

    final first = await service.read(NodeTypeId.claudeCode);
    final second = await service.read(NodeTypeId.claudeCode);

    expect(probes, 1);
    expect(
      first.valueOrNull,
      const ModelCatalogResponse.unavailable(
        nodeType: NodeTypeId.claudeCode,
        reason: ModelCatalogUnavailableReason.notSignedIn,
      ),
    );
    expect(second.valueOrNull, first.valueOrNull);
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
}
