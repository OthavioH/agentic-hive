import 'package:agentic_hive_backend/src/api/harnesses/model_catalog_handler.dart';
import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_service.dart';
import 'package:agentic_hive_backend/src/http/api_handler.dart';
import 'package:agentic_hive_backend/src/http/handlers/shutdown_handler.dart';
import 'package:agentic_hive_backend/src/http/handlers/status_handler.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

import 'support.dart';

final class _FakeModelCatalogService implements ModelCatalogService {
  final List<({String nodeType, bool refresh})> calls = [];
  final List<({String nodeType, String modelId})> effortsCalls = [];
  Result<ModelCatalogResponse> nextResult = const Success(
    ModelCatalogResponse.available(
      catalog: ModelCatalog(
        nodeType: NodeTypeId.antigravity,
        defaultModelId: 'gemini-4-neon',
        models: [
          CatalogModel(
            id: 'gemini-4-neon',
            label: 'Gemini 4 Neon',
            levels: [EffortLevel(id: 'high', label: 'High')],
          ),
        ],
      ),
    ),
  );
  Result<ModelEffortsResponse> nextEffortsResult = const Success(
    ModelEffortsResponse.available(
      nodeType: NodeTypeId.antigravity,
      modelId: 'claude-opus-5-5',
      levels: [EffortLevel(id: 'high', label: 'High')],
    ),
  );

  @override
  Future<Result<ModelCatalogResponse>> read(
    String nodeType, {
    bool refresh = false,
  }) async {
    calls.add((nodeType: nodeType, refresh: refresh));
    return nextResult;
  }

  @override
  Future<Result<ModelEffortsResponse>> readEfforts(
    String nodeType,
    String modelId,
  ) async {
    effortsCalls.add((nodeType: nodeType, modelId: modelId));
    return nextEffortsResult;
  }

  @override
  Future<void> prewarm(String nodeType) async {}

  @override
  Future<void> offerSessionCatalog(ModelCatalog offered) async {}
}

void main() {
  late _FakeModelCatalogService service;
  late Handler handler;

  setUp(() {
    service = _FakeModelCatalogService();
    handler = buildApiHandler(
      statusHandler: StatusHandler(
        databaseHealthCheck: FakeDatabaseHealthCheck(
          const DatabaseStatus(ok: true, schemaVersion: 1),
        ),
        version: '0.1.0',
        dataDir: '/data',
        startedAt: DateTime.utc(2026, 12, 2),
      ),
      shutdownHandler: ShutdownHandler(onShutdown: () async {}),
      webSocketHandler: (_) => Response(418),
      modelCatalogHandler: ModelCatalogHandler(service: service),
    );
  });

  test(
    'returns 200 with available catalog and default refresh=false',
    () async {
      final response = await handler(
        buildRequest('/api/v1/model-catalog?nodeType=harness.antigravity'),
      );

      expect(response.statusCode, 200);
      final body = await readJson(response);
      expect(body['status'], 'available');
      expect(body['stale'], isFalse);
      expect(body['refreshing'], isFalse);
      expect(service.calls, [
        (nodeType: 'harness.antigravity', refresh: false),
      ]);
    },
  );

  test('returns 200 with refreshing=true on refresh=true', () async {
    service.nextResult = const Success(
      ModelCatalogResponse.available(
        catalog: ModelCatalog(
          nodeType: NodeTypeId.codex,
          models: [CatalogModel(id: 'm1', label: 'M1')],
        ),
        refreshing: true,
      ),
    );
    final response = await handler(
      buildRequest('/api/v1/model-catalog?nodeType=harness.codex&refresh=true'),
    );

    expect(response.statusCode, 200);
    final body = await readJson(response);
    expect(body['status'], 'available');
    expect(body['refreshing'], isTrue);
    expect(service.calls, [(nodeType: 'harness.codex', refresh: true)]);
  });

  test('returns 200 with listing status when listing is in flight', () async {
    service.nextResult = const Success(
      ModelCatalogResponse.listing(nodeType: NodeTypeId.claudeCode),
    );
    final response = await handler(
      buildRequest('/api/v1/model-catalog?nodeType=harness.claude_code'),
    );

    expect(response.statusCode, 200);
    final body = await readJson(response);
    expect(body, {'status': 'listing', 'nodeType': NodeTypeId.claudeCode});
  });

  test('forwards refresh=true and refresh=false', () async {
    final rTrue = await handler(
      buildRequest('/api/v1/model-catalog?nodeType=harness.codex&refresh=true'),
    );
    final rFalse = await handler(
      buildRequest(
        '/api/v1/model-catalog?nodeType=harness.codex&refresh=false',
      ),
    );

    expect(rTrue.statusCode, 200);
    expect(rFalse.statusCode, 200);
    expect(service.calls, [
      (nodeType: 'harness.codex', refresh: true),
      (nodeType: 'harness.codex', refresh: false),
    ]);
  });

  test('returns 200 unavailable for all four reasons without 5xx', () async {
    const expectedReasons = {
      ModelCatalogUnavailableReason.adapterMissing: 'adapter_missing',
      ModelCatalogUnavailableReason.notSignedIn: 'not_signed_in',
      ModelCatalogUnavailableReason.probeFailed: 'probe_failed',
      ModelCatalogUnavailableReason.empty: 'empty',
    };

    for (final reason in ModelCatalogUnavailableReason.values) {
      service.nextResult = Success(
        ModelCatalogResponse.unavailable(
          nodeType: NodeTypeId.codex,
          reason: reason,
          message: reason == ModelCatalogUnavailableReason.probeFailed
              ? 'boom'
              : null,
        ),
      );

      final response = await handler(
        buildRequest('/api/v1/model-catalog?nodeType=harness.codex'),
      );

      expect(response.statusCode, 200);
      final body = await readJson(response);
      expect(body['status'], 'unavailable');
      expect(body['reason'], expectedReasons[reason]);
      if (reason == ModelCatalogUnavailableReason.probeFailed) {
        expect(body['message'], 'boom');
      }
    }
  });

  test('returns 400 when nodeType is missing or blank', () async {
    for (final path in [
      '/api/v1/model-catalog',
      '/api/v1/model-catalog?nodeType=',
      '/api/v1/model-catalog?nodeType=%20%20',
    ]) {
      final response = await handler(buildRequest(path));
      expect(response.statusCode, 400);
    }
    expect(service.calls, isEmpty);
  });

  test('returns 400 when refresh is invalid', () async {
    final response = await handler(
      buildRequest(
        '/api/v1/model-catalog?nodeType=harness.codex&refresh=maybe',
      ),
    );

    expect(response.statusCode, 400);
    expect(service.calls, isEmpty);
  });

  test('maps NotFoundFailure to 404 and ValidationFailure to 400', () async {
    service.nextResult = const FailureResult(NotFoundFailure('Unknown'));
    final notFound = await handler(
      buildRequest('/api/v1/model-catalog?nodeType=harness.unknown'),
    );
    expect(notFound.statusCode, 404);

    service.nextResult = const FailureResult(ValidationFailure('Not harness'));
    final invalid = await handler(
      buildRequest('/api/v1/model-catalog?nodeType=command'),
    );
    expect(invalid.statusCode, 400);
  });

  group('GET /api/v1/model-catalog/efforts', () {
    test('returns 200 with available efforts and trims params', () async {
      final response = await handler(
        buildRequest(
          '/api/v1/model-catalog/efforts'
          '?nodeType=%20harness.antigravity%20&model=%20claude-opus-5-5%20',
        ),
      );

      expect(response.statusCode, 200);
      final body = await readJson(response);
      expect(body['status'], 'available');
      expect(body['modelId'], 'claude-opus-5-5');
      expect(service.effortsCalls, [
        (nodeType: 'harness.antigravity', modelId: 'claude-opus-5-5'),
      ]);
    });

    test('returns 200 unavailable for all four reasons', () async {
      const expectedReasons = {
        ModelCatalogUnavailableReason.adapterMissing: 'adapter_missing',
        ModelCatalogUnavailableReason.notSignedIn: 'not_signed_in',
        ModelCatalogUnavailableReason.probeFailed: 'probe_failed',
        ModelCatalogUnavailableReason.empty: 'empty',
      };

      for (final reason in ModelCatalogUnavailableReason.values) {
        service.nextEffortsResult = Success(
          ModelEffortsResponse.unavailable(
            nodeType: NodeTypeId.codex,
            modelId: 'gpt-5.6-terra',
            reason: reason,
            message: reason == ModelCatalogUnavailableReason.probeFailed
                ? 'boom'
                : null,
          ),
        );

        final response = await handler(
          buildRequest(
            '/api/v1/model-catalog/efforts'
            '?nodeType=harness.codex&model=gpt-5.6-terra',
          ),
        );

        expect(response.statusCode, 200);
        final body = await readJson(response);
        expect(body['status'], 'unavailable');
        expect(body['reason'], expectedReasons[reason]);
      }
    });

    test('returns 400 when nodeType or model is missing or blank', () async {
      for (final path in [
        '/api/v1/model-catalog/efforts',
        '/api/v1/model-catalog/efforts?nodeType=harness.codex',
        '/api/v1/model-catalog/efforts?nodeType=harness.codex&model=%20',
        '/api/v1/model-catalog/efforts?nodeType=%20&model=opus',
      ]) {
        final response = await handler(buildRequest(path));
        expect(response.statusCode, 400);
      }
      expect(service.effortsCalls, isEmpty);
    });

    test('maps NotFoundFailure to 404 and ValidationFailure to 400', () async {
      service.nextEffortsResult = const FailureResult(
        NotFoundFailure('Unknown'),
      );
      final notFound = await handler(
        buildRequest(
          '/api/v1/model-catalog/efforts?nodeType=harness.unknown&model=opus',
        ),
      );
      expect(notFound.statusCode, 404);

      service.nextEffortsResult = const FailureResult(
        ValidationFailure('Not harness'),
      );
      final invalid = await handler(
        buildRequest(
          '/api/v1/model-catalog/efforts?nodeType=command&model=opus',
        ),
      );
      expect(invalid.statusCode, 400);
    });
  });
}
