import 'dart:async';
import 'dart:io';

import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/acp_harness_profile.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;

/// Converts an ACP [command] into the shared [ChatAvailableCommand] contract,
/// keeping the command name verbatim and classifying skills into
/// [ChatCommandGroup.skills].
ChatAvailableCommand toChatAvailableCommand(AcpAvailableCommand command) {
  final isSkill =
      command.kind == 'skill' ||
      command.skillPath != null ||
      command.name.startsWith(r'$');
  return ChatAvailableCommand(
    name: command.name,
    description: command.description,
    inputHint: command.inputHint,
    group: isSkill ? ChatCommandGroup.skills : ChatCommandGroup.harness,
    skillPath: command.skillPath,
  );
}

/// Caches and lazily probes slash commands announced by ACP harnesses before
/// the first message of a chat.
abstract interface class ChatCommandsService {
  /// Updates the cache for [harnessId] and [workingDirectory] from a live
  /// `available_commands_update`.
  void record(
    HarnessId harnessId,
    String workingDirectory,
    List<ChatAvailableCommand> commands,
  );

  /// Returns cached commands for [harnessId] and [workingDirectory] when fresh,
  /// or `null` when missing or expired.
  List<ChatAvailableCommand>? cached(
    HarnessId harnessId,
    String workingDirectory,
  );

  /// Returns available commands for [harnessId] in [workingDirectory] (or a
  /// temporary directory when `null`), deduplicating concurrent probes and
  /// caching results briefly so typing `/` never spawns repeatedly.
  Future<List<ChatAvailableCommand>> read({
    required HarnessId harnessId,
    String? workingDirectory,
  });

  /// Stops accepting new probes on shutdown.
  void dispose();
}

/// Default in-memory [ChatCommandsService] backed by [AcpHarnessProfile]s.
final class DefaultChatCommandsService implements ChatCommandsService {
  /// Creates a commands service over [profiles].
  new({
    required List<AcpHarnessProfile> profiles,
    this._cacheTtl = const Duration(minutes: 5),
    this._emptyCacheTtl = const Duration(seconds: 30),
    DateTime Function()? now,
  }) : _profiles = {for (final profile in profiles) profile.harnessId: profile},
       _now = now ?? _utcNow;

  static DateTime _utcNow() => DateTime.now().toUtc();

  final Map<HarnessId, AcpHarnessProfile> _profiles;
  final Duration _cacheTtl;
  final Duration _emptyCacheTtl;
  final DateTime Function() _now;

  final Map<
    (HarnessId, String),
    ({List<ChatAvailableCommand> commands, DateTime at})
  >
  _cache = {};
  final Map<(HarnessId, String), Future<List<ChatAvailableCommand>>> _inFlight =
      {};
  bool _disposed = false;

  (HarnessId, String) _key(HarnessId harnessId, String? workingDirectory) => (
    harnessId,
    workingDirectory == null || workingDirectory.isEmpty
        ? ''
        : p.normalize(workingDirectory),
  );

  bool _isFresh(
    ({List<ChatAvailableCommand> commands, DateTime at}) entry,
    DateTime current,
  ) {
    final ttl = entry.commands.isEmpty ? _emptyCacheTtl : _cacheTtl;
    return current.difference(entry.at) < ttl;
  }

  @override
  void record(
    HarnessId harnessId,
    String workingDirectory,
    List<ChatAvailableCommand> commands,
  ) {
    _cache[_key(harnessId, workingDirectory)] = (
      commands: List<ChatAvailableCommand>.unmodifiable(commands),
      at: _now(),
    );
  }

  @override
  List<ChatAvailableCommand>? cached(
    HarnessId harnessId,
    String workingDirectory,
  ) {
    final entry = _cache[_key(harnessId, workingDirectory)];
    if (entry == null || !_isFresh(entry, _now())) return null;
    return entry.commands;
  }

  @override
  Future<List<ChatAvailableCommand>> read({
    required HarnessId harnessId,
    String? workingDirectory,
  }) {
    if (_disposed) return Future.value(const <ChatAvailableCommand>[]);
    final profile = _profiles[harnessId];
    if (profile == null) return Future.value(const <ChatAvailableCommand>[]);

    final key = _key(harnessId, workingDirectory);
    final existing = _cache[key];
    if (existing != null && _isFresh(existing, _now())) {
      return Future.value(existing.commands);
    }

    final pending = _inFlight[key];
    if (pending != null) return pending;

    final future = _probeAndCache(key, profile, workingDirectory);
    _inFlight[key] = future;
    return future;
  }

  Future<List<ChatAvailableCommand>> _probeAndCache(
    (HarnessId, String) key,
    AcpHarnessProfile profile,
    String? workingDirectory,
  ) async {
    Directory? tempDir;
    try {
      final cwd = workingDirectory != null && workingDirectory.isNotEmpty
          ? workingDirectory
          : (tempDir = await Directory.systemTemp.createTemp(
              'hive-chat-commands-',
            )).path;
      final announced = await profile.readAvailableCommands(
        workingDirectory: cwd,
      );
      final converted = List<ChatAvailableCommand>.unmodifiable([
        for (final cmd in announced) toChatAvailableCommand(cmd),
      ]);
      if (!_disposed) {
        _cache[key] = (commands: converted, at: _now());
      }
      return converted;
    } finally {
      unawaited(_inFlight.remove(key));
      if (tempDir != null) {
        try {
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        } on FileSystemException {
          // Windows can hold the temp directory briefly after process kill.
        }
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
  }
}
