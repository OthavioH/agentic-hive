import 'dart:async';
import 'dart:convert';

import 'package:agentic_hive_frontend/core/backend/backend_connection.dart';
import 'package:agentic_hive_frontend/core/backend/backend_web_socket_session.dart';
import 'package:agentic_hive_frontend/core/backend/pty_platform.dart';
import 'package:agentic_hive_frontend/core/di/use_case_providers.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'pty_terminal_controller.g.dart';

/// View state for an embedded PTY terminal session in the Run Monitor.
@immutable
final class PtyTerminalState {
  /// Creates a [PtyTerminalState].
  const new({
    required this.mode,
    required this.terminalController,
    this.hasOutput = false,
  });

  /// Current interaction mode (`watch`, `interactive`, or `ended`).
  final HiveTerminalMode mode;

  /// Terminal emulator controller holding screen buffer and scrollback.
  final HiveTerminalController terminalController;

  /// Whether any terminal output bytes have been rendered for this session.
  final bool hasOutput;

  /// Returns a copy with updated fields.
  PtyTerminalState copyWith({
    HiveTerminalMode? mode,
    HiveTerminalController? terminalController,
    bool? hasOutput,
  }) {
    return PtyTerminalState(
      mode: mode ?? this.mode,
      terminalController: terminalController ?? this.terminalController,
      hasOutput: hasOutput ?? this.hasOutput,
    );
  }
}

/// Allocates a unique request-id prefix per [PtyTerminalController] build for
/// the lifetime of the Riverpod container, even when the auto-dispose PTY
/// repository is recreated and restarts its sequence counter.
@Riverpod(keepAlive: true)
String Function() ptyRequestToken(Ref ref) {
  var next = 0;
  return () => 'pty${++next}';
}

/// Manages WebSocket subscription, output decoding, input gating, debounced
/// resize, and reconnect scrollback replay for a single `(runId, nodeId,
/// attempt)` PTY session.
@riverpod
class PtyTerminalController extends _$PtyTerminalController {
  static const int _resizeDebounceMs = 80;

  /// Debounce duration applied to viewport cell size changes before sending
  /// `pty.resize`.
  static const Duration resizeDebounceDuration = Duration(
    milliseconds: _resizeDebounceMs,
  );

  // Unique for the container's lifetime because the auto-dispose repository
  // restarts its counter.
  late String _requestIdPrefix;
  late bool _windowsPty;
  late HiveTerminalController _terminalController;
  BackendWebSocketSession? _subscribedSession;
  bool _hasReceivedOutput = false;
  bool _isEnded = false;
  Timer? _resizeTimer;
  (int, int)? _pendingResize;
  (int, int)? _lastSentResize;

  @override
  PtyTerminalState build(String runId, String nodeId, int attempt) {
    _requestIdPrefix = ref.read(ptyRequestTokenProvider)();
    _windowsPty = ref.read(ptyPlatformProvider).usesConPty;
    _terminalController = HiveTerminalController(windowsPty: _windowsPty);
    _subscribedSession = null;
    _hasReceivedOutput = false;
    _isEnded = false;
    _resizeTimer = null;
    _pendingResize = null;
    _lastSentResize = null;

    final unsubscribe = ref.read(unsubscribePtyProvider);
    final prefix = _requestIdPrefix;

    ref.onDispose(() {
      _resizeTimer?.cancel();
      _resizeTimer = null;
      final session = _subscribedSession;
      _subscribedSession = null;
      if (session != null && !session.isClosed) {
        unawaited(
          unsubscribe(
            runId: runId,
            nodeId: nodeId,
            attempt: attempt,
            requestIdPrefix: prefix,
          ),
        );
      }
      _terminalController.dispose();
    });

    ref.listen<BackendWebSocketSession?>(backendWebSocketSessionProvider, (
      previous,
      next,
    ) {
      if (_isEnded) return;
      if (next != null &&
          !next.isClosed &&
          !identical(_subscribedSession, next)) {
        _subscribe(next);
      }
    });

    ref.listen<AsyncValue<WsEnvelope>>(backendWsMessagesProvider, (_, next) {
      final envelope = next.asData?.value;
      if (envelope != null) {
        _handleWsEnvelope(envelope);
      }
    });

    final activeSession = ref.read(backendWebSocketSessionProvider);
    if (activeSession != null && !activeSession.isClosed) {
      _subscribe(activeSession);
    }

    return PtyTerminalState(
      mode: HiveTerminalMode.watch,
      terminalController: _terminalController,
    );
  }

  /// Switches from [HiveTerminalMode.watch] to [HiveTerminalMode.interactive].
  void takeOver() {
    if (!ref.mounted || state.mode != HiveTerminalMode.watch) return;
    state = state.copyWith(mode: HiveTerminalMode.interactive);
  }

  /// Returns from [HiveTerminalMode.interactive] to [HiveTerminalMode.watch].
  void release() {
    if (!ref.mounted || state.mode != HiveTerminalMode.interactive) return;
    state = state.copyWith(mode: HiveTerminalMode.watch);
  }

  /// Toggles between [HiveTerminalMode.watch] and
  /// [HiveTerminalMode.interactive].
  void toggleTakeOver() {
    switch (state.mode) {
      case HiveTerminalMode.watch:
        takeOver();
      case HiveTerminalMode.interactive:
        release();
      case HiveTerminalMode.ended:
        break;
    }
  }

  /// Locks the terminal permanently to [HiveTerminalMode.ended] while
  /// preserving the final screen and scrollback output.
  void markEnded() {
    if (!ref.mounted || _isEnded || state.mode == HiveTerminalMode.ended) {
      return;
    }
    _isEnded = true;
    _resizeTimer?.cancel();
    _resizeTimer = null;
    _pendingResize = null;
    state = state.copyWith(mode: HiveTerminalMode.ended);
  }

  /// Sends raw terminal input [bytes] to the backend PTY, only when in
  /// [HiveTerminalMode.interactive].
  void sendInput(Uint8List bytes) {
    if (!ref.mounted || !state.mode.acceptsInput || bytes.isEmpty) return;
    unawaited(
      ref
          .read(sendPtyInputProvider)
          .call(
            runId: runId,
            nodeId: nodeId,
            attempt: attempt,
            bytes: bytes,
            requestIdPrefix: _requestIdPrefix,
          ),
    );
  }

  /// Debounces viewport cell dimension changes before sending `pty.resize`.
  void onResize(int cols, int rows) {
    if (!ref.mounted || state.mode == HiveTerminalMode.ended) return;
    if (cols <= 0 || rows <= 0) return;

    final nextSize = (cols, rows);
    if (nextSize == _lastSentResize && _resizeTimer == null) return;

    _pendingResize = nextSize;
    _resizeTimer?.cancel();
    _resizeTimer = Timer(resizeDebounceDuration, () {
      _resizeTimer = null;
      if (!ref.mounted || state.mode == HiveTerminalMode.ended) return;
      final size = _pendingResize;
      _pendingResize = null;
      if (size == null || size == _lastSentResize) return;
      _lastSentResize = size;
      unawaited(
        ref
            .read(resizePtyProvider)
            .call(
              runId: runId,
              nodeId: nodeId,
              attempt: attempt,
              cols: size.$1,
              rows: size.$2,
              requestIdPrefix: _requestIdPrefix,
            ),
      );
    });
  }

  void _subscribe(BackendWebSocketSession session) {
    if (_isEnded || session.isClosed) return;
    _subscribedSession = session;

    unawaited(
      ref
          .read(subscribePtyProvider)
          .call(
            runId: runId,
            nodeId: nodeId,
            attempt: attempt,
            requestIdPrefix: _requestIdPrefix,
          ),
    );
  }

  void _resetTerminalController() {
    final previous = _terminalController;
    final replacement = HiveTerminalController(windowsPty: _windowsPty);
    _terminalController = replacement;
    _hasReceivedOutput = false;
    previous.dispose();
    if (ref.mounted) {
      state = state.copyWith(terminalController: replacement, hasOutput: false);
    }
  }

  void _handleWsEnvelope(WsEnvelope envelope) {
    if (!ref.mounted) return;
    if (envelope.type == WsMessageType.error) {
      final WsErrorPayload errorPayload;
      try {
        errorPayload = WsErrorPayload.fromJson(envelope.payload);
      } on FormatException {
        return;
      }
      final replyTo = errorPayload.replyTo;
      if (errorPayload.code == WsErrorCode.ptySessionNotActive &&
          replyTo != null &&
          replyTo.startsWith('$_requestIdPrefix-')) {
        markEnded();
      }
      return;
    }

    if (envelope.type != WsMessageType.ptyOutput) return;
    final PtyOutputPayload payload;
    try {
      payload = PtyOutputPayload.fromJson(envelope.payload);
    } on FormatException {
      return;
    }

    if (payload.runId != runId ||
        payload.nodeId != nodeId ||
        payload.attempt != attempt) {
      return;
    }

    final List<int> bytes;
    try {
      bytes = base64Decode(payload.data);
    } on FormatException {
      return;
    }

    if (payload.isSnapshot && _hasReceivedOutput) {
      _resetTerminalController();
    }
    _hasReceivedOutput = true;
    _terminalController.appendBytes(bytes);
    if (!state.hasOutput && bytes.isNotEmpty) {
      state = state.copyWith(hasOutput: true);
    }
  }
}
