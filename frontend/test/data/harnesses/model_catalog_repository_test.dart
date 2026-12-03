import 'package:agentic_hive_frontend/core/backend/backend_client.dart';
import 'package:agentic_hive_frontend/core/backend/backend_web_socket_session.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/harnesses/model_catalog_repository_impl.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeBackendClient implements BackendClient {
  String? lastPath;
  Duration? lastTimeout;
  Result<JsonMap> response = const Success<JsonMap>(<String, dynamic>{});

  @override
  Future<Result<JsonMap>> getJson(String path, {Duration? timeout}) async {
    lastPath = path;
    lastTimeout = timeout;
    return response;
  }

  @override
  Future<Result<StatusResponse>> checkStatus() => throw UnimplementedError();

  @override
  Future<Result<JsonMap>> postJson(
    String path, {
    JsonMap? body,
    Duration? timeout,
  }) => throw UnimplementedError();

  @override
  Future<Result<BackendWebSocketSession>> connectWebSocket() =>
      throw UnimplementedError();

  @override
  Future<Result<JsonMap>> putJson(String path, JsonMap body) =>
      throw UnimplementedError();

  @override
  Future<Result<void>> delete(String path) => throw UnimplementedError();

  @override
  Future<Result<ShutdownResponse>> shutdown({required bool force}) =>
      throw UnimplementedError();

  @override
  Future<Result<JsonMap>> sendJsonRequest(
    String method,
    String path, {
    JsonMap? body,
  }) => throw UnimplementedError();

  @override
  Future<void> close() async {}
}

void main() {
  group('ModelCatalogRepositoryImpl', () {
    test(
      'requests encoded nodeType, refresh flag, and >= 60s timeout',
      () async {
        final client = _FakeBackendClient()
          ..response = Success<JsonMap>(
            const ModelCatalogResponse.available(
              catalog: ModelCatalog(
                nodeType: NodeTypeId.antigravity,
                defaultModelId: 'gemini-4-neon',
                models: <CatalogModel>[
                  CatalogModel(
                    id: 'gemini-4-neon',
                    label: 'Gemini 4 Neon',
                    levels: <EffortLevel>[
                      EffortLevel(id: 'low', label: 'Low'),
                      EffortLevel(id: 'high', label: 'High'),
                    ],
                  ),
                ],
              ),
            ).toJson(),
          );
        final repo = ModelCatalogRepositoryImpl(client);

        final result = await repo.read(NodeTypeId.antigravity, refresh: false);

        expect(
          client.lastPath,
          '/api/v1/model-catalog?nodeType=harness.antigravity&refresh=false',
        );
        expect(client.lastTimeout, isNotNull);
        expect(client.lastTimeout!.inSeconds >= 60, isTrue);
        expect(
          result,
          isA<Success<ModelCatalogResponse>>().having(
            (s) => s.value,
            'value',
            isA<ModelCatalogAvailable>().having(
              (a) => a.catalog.defaultModelId,
              'defaultModelId',
              'gemini-4-neon',
            ),
          ),
        );
      },
    );

    test('passes refresh=true and decodes unavailable response', () async {
      final client = _FakeBackendClient()
        ..response = Success<JsonMap>(
          const ModelCatalogResponse.unavailable(
            nodeType: NodeTypeId.codex,
            reason: ModelCatalogUnavailableReason.adapterMissing,
          ).toJson(),
        );
      final repo = ModelCatalogRepositoryImpl(client);

      final result = await repo.read('harness.codex+beta', refresh: true);

      expect(
        client.lastPath,
        '/api/v1/model-catalog?nodeType=harness.codex%2Bbeta&refresh=true',
      );
      expect(
        result,
        isA<Success<ModelCatalogResponse>>().having(
          (s) => s.value,
          'value',
          isA<ModelCatalogUnavailable>().having(
            (u) => u.reason,
            'reason',
            ModelCatalogUnavailableReason.adapterMissing,
          ),
        ),
      );
    });

    test('maps FormatException to BackendFailure', () async {
      final client = _FakeBackendClient()
        ..response = const Success<JsonMap>(<String, dynamic>{'status': 'bad'});
      final repo = ModelCatalogRepositoryImpl(client);

      final result = await repo.read(NodeTypeId.antigravity, refresh: false);

      expect(
        result,
        isA<FailureResult<ModelCatalogResponse>>().having(
          (f) => f.failure,
          'failure',
          isA<BackendFailure>(),
        ),
      );
    });

    test('propagates transport Failure', () async {
      final client = _FakeBackendClient()
        ..response = const FailureResult<JsonMap>(
          NetworkFailure('Backend disconnected'),
        );
      final repo = ModelCatalogRepositoryImpl(client);

      final result = await repo.read(NodeTypeId.antigravity, refresh: false);

      expect(
        result,
        isA<FailureResult<ModelCatalogResponse>>().having(
          (f) => f.failure,
          'failure',
          isA<NetworkFailure>().having(
            (e) => e.message,
            'message',
            'Backend disconnected',
          ),
        ),
      );
    });
  });
}
