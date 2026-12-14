import 'package:agentic_hive_frontend/core/backend/backend_connection.dart';
import 'package:agentic_hive_frontend/data/harnesses/model_catalog_changes_providers.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_backend_session.dart';

void main() {
  group('modelCatalogChangesSource', () {
    test('forwards modelCatalog.changed, ignores others/malformed, and follows reconnect', () async {
      final session1 = FakeBackendSession();
      final conn = FakeBackendConnection(session1);
      final container = ProviderContainer.test(
        overrides: [backendConnectionProvider.overrideWith(() => conn)],
      );
      addTearDown(() async {
        await session1.close();
        container.dispose();
      });

      final sourceSub = container.listen(
        modelCatalogChangesSourceProvider,
        (_, _) {},
      );
      addTearDown(sourceSub.close);
      final source = sourceSub.read();
      final received = <ModelCatalogChangedPayload>[];
      final sub = source.changes.listen(received.add);
      addTearDown(sub.cancel);

      // Other envelope types and malformed payloads are ignored.
      session1
        ..emit(runEventEnvelope(RunEventType.runStarted))
        ..emit(
          const WsEnvelope(
            type: WsMessageType.modelCatalogChanged,
            id: 'bad-1',
            payload: <String, dynamic>{'bad': true},
          ),
        );

      const payload1 = ModelCatalogChangedPayload(
        nodeType: NodeTypeId.claudeCode,
        response: ModelCatalogResponse.listing(nodeType: NodeTypeId.claudeCode),
      );
      session1.emit(modelCatalogChangedEnvelope(payload1));
      await pumpEventQueue();

      expect(received, hasLength(1));
      expect(received.single.nodeType, NodeTypeId.claudeCode);
      expect(received.single.response, isA<ModelCatalogListing>());

      // Reconnect switches subscription to the new session.
      final session2 = FakeBackendSession();
      addTearDown(session2.close);
      conn.reconnectWith(session2);
      await pumpEventQueue();

      const payload2 = ModelCatalogChangedPayload(
        nodeType: NodeTypeId.codex,
        response: ModelCatalogResponse.unavailable(
          nodeType: NodeTypeId.codex,
          reason: ModelCatalogUnavailableReason.probeFailed,
        ),
      );
      session2.emit(modelCatalogChangedEnvelope(payload2));
      await pumpEventQueue();

      expect(received, hasLength(2));
      expect(received[1].nodeType, NodeTypeId.codex);
      expect(received[1].response, isA<ModelCatalogUnavailable>());
    });
  });
}
