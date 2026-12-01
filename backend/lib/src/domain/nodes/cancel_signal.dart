import 'dart:async';

/// Lets a running node end its work gracefully before the engine kills its
/// process tree (ADR 0033). Nodes without a graceful stop never register.
final class CancelSignal {
  final List<Future<void> Function()> _handlers = <Future<void> Function()>[];
  bool _requested = false;

  /// Whether [request] was called.
  bool get isRequested => _requested;

  /// Registers [handler] and returns a callback that unregisters it. After a
  /// [request] the handler runs at once, so a late node still stops.
  void Function() onCancel(Future<void> Function() handler) {
    if (_requested) {
      unawaited(handler());
    } else {
      _handlers.add(handler);
    }
    return () => _handlers.remove(handler);
  }

  /// Runs every registered handler once and waits for all of them. Later calls
  /// do nothing.
  Future<void> request() async {
    if (_requested) return;
    _requested = true;
    await Future.wait(<Future<void>>[
      for (final handler in List.of(_handlers)) handler(),
    ]);
  }
}
