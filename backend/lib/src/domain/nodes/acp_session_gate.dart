import 'dart:async';
import 'dart:collection';

import 'package:agentic_hive_backend/src/domain/nodes/cancel_signal.dart';

/// One slot, first come first served (#346).
///
/// Kept in memory on purpose: a backend restart starts with a free slot.
final class AcpSessionGate {
  final Queue<Completer<bool>> _waiting = Queue<Completer<bool>>();
  bool _busy = false;

  /// Completes with a release callback once the slot is free, or with `null`
  /// when [cancelSignal] fires first (the waiter is removed from the queue).
  ///
  /// [onQueued] runs once when the caller has to wait.
  Future<void Function()?> acquire({
    CancelSignal? cancelSignal,
    void Function()? onQueued,
  }) async {
    if (!_busy) {
      _busy = true;
      return _releaser();
    }
    final waiter = Completer<bool>();
    // Add before registering onCancel, which runs at once if already requested.
    _waiting.add(waiter);
    onQueued?.call();
    final unregister = cancelSignal?.onCancel(() async {
      if (_waiting.remove(waiter)) waiter.complete(false);
    });
    final granted = await waiter.future;
    unregister?.call();
    return granted ? _releaser() : null;
  }

  void Function() _releaser() {
    var released = false;
    return () {
      if (released) return;
      released = true;
      _release();
    };
  }

  // Hands the slot straight to the next waiter, so _busy stays true.
  void _release() {
    if (_waiting.isEmpty) {
      _busy = false;
    } else {
      _waiting.removeFirst().complete(true);
    }
  }
}
