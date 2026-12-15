import 'dart:async';

import 'package:agentic_hive_frontend/core/backend/backend_connection.dart';
import 'package:agentic_hive_frontend/domain/harnesses/model_catalog_changes_source.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'model_catalog_changes_providers.g.dart';

/// Provides the [ModelCatalogChangesSource], forwarding
/// `modelCatalog.changed` WebSocket events from [backendConnectionProvider].
@Riverpod(keepAlive: true)
ModelCatalogChangesSource modelCatalogChangesSource(Ref ref) {
  final controller = StreamController<ModelCatalogChangedPayload>.broadcast();
  StreamSubscription<WsEnvelope>? sessionSub;

  void attachSession(BackendConnectionState conn) {
    unawaited(sessionSub?.cancel());
    sessionSub = null;
    final session = conn.sessionOrNull;
    if (session == null) return;
    sessionSub = session.messages.listen((envelope) {
      if (envelope.type != WsMessageType.modelCatalogChanged) return;
      try {
        controller.add(ModelCatalogChangedPayload.fromJson(envelope.payload));
      } on FormatException {
        // Ignore malformed WebSocket event payloads.
      }
    });
  }

  attachSession(ref.read(backendConnectionProvider));
  ref
    ..listen(backendConnectionProvider, (_, next) => attachSession(next))
    ..onDispose(() {
      unawaited(sessionSub?.cancel());
      unawaited(controller.close());
    });
  return _StreamModelCatalogChangesSource(controller.stream);
}

final class _StreamModelCatalogChangesSource
    implements ModelCatalogChangesSource {
  const new(this.changes);

  @override
  final Stream<ModelCatalogChangedPayload> changes;
}
