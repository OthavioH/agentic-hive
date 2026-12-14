import 'dart:async';
import 'dart:convert';

import 'package:agentic_hive_backend/src/ws/connection_registry.dart';
import 'package:agentic_hive_backend/src/ws/ws_model_catalog_events.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

import '../workflows/fake_web_socket_channel.dart';

void main() {
  late FakeWebSocketChannel channel;
  late List<WsEnvelope> envelopes;
  late StreamSubscription<Object?> subscription;
  late WsModelCatalogEvents events;

  setUp(() {
    final registry = ConnectionRegistry();
    channel = FakeWebSocketChannel();
    registry.add(WsConnection(id: 'conn-1', channel: channel));
    envelopes = [];
    subscription = channel.outgoing.listen((frame) {
      envelopes.add(WsEnvelope.decode(frame! as String));
    });
    events = WsModelCatalogEvents(registry, generateId: () => 'evt-1');
  });

  tearDown(() => subscription.cancel());

  test('broadcasts modelCatalog.changed with nodeType and response', () async {
    const response = ModelCatalogResponse.available(
      catalog: ModelCatalog(
        nodeType: 'harness.codex',
        models: [CatalogModel(id: 'm1', label: 'M1')],
      ),
    );
    events.catalogChanged(response);
    await Future<void>.delayed(Duration.zero);

    expect(envelopes, hasLength(1));
    expect(envelopes.single.type, WsMessageType.modelCatalogChanged);
    expect(envelopes.single.id, 'evt-1');
    final payload = ModelCatalogChangedPayload.fromJson(
      jsonDecode(jsonEncode(envelopes.single.payload)) as Map<String, dynamic>,
    );
    expect(payload.nodeType, 'harness.codex');
    expect(payload.response, response);
  });
}
