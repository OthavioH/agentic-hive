import 'dart:async';
import 'dart:io';

import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_skill_commands.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/acp_harness_profile.dart';
import 'package:agentic_hive_backend/src/domain/skills/skill_discovery_service.dart';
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

  /// Returns cached commands for [harnessId] and [workingDirectory] when fresh
  /// (merged with `.agents/skills`), or `null` when missing or expired.
  List<ChatAvailableCommand>? cached(
    HarnessId harnessId,
    String workingDirectory,
  );

  /// Returns cached raw ACP commands for [harnessId] and [workingDirectory]
  /// when fresh (before merging `.agents/skills`), or `null` when missing or
  /// expired.
  List<ChatAvailableCommand>? cachedHarnessCommands(
    HarnessId harnessId,
    String workingDirectory,
  );

  /// Forgets what [harnessId] announced, after its skills changed.
  void forget(HarnessId harnessId);

  /// Merges raw ACP [harnessCommands] of [harnessId] with discovered
  /// `.agents/skills` for [workingDirectory] (and the user's home directory).
  List<ChatAvailableCommand> merge(
    List<ChatAvailableCommand> harnessCommands, {
    required HarnessId harnessId,
    String? workingDirectory,
  });

  /// Returns available commands for [harnessId] in [workingDirectory] (or a
  /// temporary directory when `null`), merged with `.agents/skills`,
  /// deduplicating concurrent probes and caching harness results briefly so
  /// typing `/` never spawns repeatedly.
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
    this._skillDiscovery,
    this._pathContext,
    this._cacheTtl = const Duration(minutes: 5),
    this._emptyCacheTtl = const Duration(seconds: 30),
    DateTime Function()? now,
  }) : _profiles = {for (final profile in profiles) profile.harnessId: profile},
       _now = now ?? _utcNow;

  static DateTime _utcNow() => DateTime.now().toUtc();

  final Map<HarnessId, AcpHarnessProfile> _profiles;
  final SkillDiscoveryService? _skillDiscovery;
  final p.Context? _pathContext;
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
    final raw = cachedHarnessCommands(harnessId, workingDirectory);
    if (raw == null) return null;
    return merge(raw, harnessId: harnessId, workingDirectory: workingDirectory);
  }

  @override
  void forget(HarnessId harnessId) =>
      _cache.removeWhere((key, _) => key.$1 == harnessId);

  @override
  List<ChatAvailableCommand>? cachedHarnessCommands(
    HarnessId harnessId,
    String workingDirectory,
  ) {
    final entry = _cache[_key(harnessId, workingDirectory)];
    if (entry == null || !_isFresh(entry, _now())) return null;
    return entry.commands;
  }

  @override
  List<ChatAvailableCommand> merge(
    List<ChatAvailableCommand> harnessCommands, {
    required HarnessId harnessId,
    String? workingDirectory,
  }) {
    final discovery = _skillDiscovery;
    if (discovery == null) return harnessCommands;
    return mergeCommandsWithSkills(
      harnessCommands: harnessCommands,
      skills: discovery.discover(
        workspaceDirectory: workingDirectory,
        harnessId: harnessId,
      ),
      pathContext: _pathContext,
    );
  }

  @override
  Future<List<ChatAvailableCommand>> read({
    required HarnessId harnessId,
    String? workingDirectory,
  }) async {
    if (_disposed) return const <ChatAvailableCommand>[];
    final profile = _profiles[harnessId];
    if (profile == null) {
      return merge(
        const <ChatAvailableCommand>[],
        harnessId: harnessId,
        workingDirectory: workingDirectory,
      );
    }

    final key = _key(harnessId, workingDirectory);
    final existing = _cache[key];
    if (existing != null && _isFresh(existing, _now())) {
      return merge(
        existing.commands,
        harnessId: harnessId,
        workingDirectory: workingDirectory,
      );
    }

    final pending = _inFlight[key];
    final raw =
        await (pending ??
            (_inFlight[key] = _probeAndCache(key, profile, workingDirectory)));
    return merge(raw, harnessId: harnessId, workingDirectory: workingDirectory);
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
