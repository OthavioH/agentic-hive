import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_active_turn.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_folder_store.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_live_session.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_timeline.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_transcript_replay.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/acp_harness_profile.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_mcp_installer.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_mcp_manager.dart';
import 'package:agentic_hive_backend/src/domain/nodes/acp_permission_policy.dart'
    as policy;
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/logging/log_event.dart';
import 'package:agentic_hive_backend/src/version.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

/// Starts harness processes for chats and opens their ACP sessions.
final class ChatSessionOpener {
  /// Creates an opener that writes to [_timeline].
  const new(
    this._timeline,
    this._folders,
    this._hiveMcpServer, {
    this._mcpManagers,
    this._harnessExecutablePath,
  });

  static const int _maxStderrLength = 64 * 1024;
  static final Logger _log = Logger('chats');

  final ChatTimeline _timeline;
  final ChatFolderStore _folders;
  final AcpStdioMcpServer? Function(String chatId)? _hiveMcpServer;
  final HarnessMcpManagerRegistry? _mcpManagers;
  final String? Function(HarnessId harnessId)? _harnessExecutablePath;

  /// Starts the harness process of [chat] and connects to it, without opening
  /// an ACP session. Throws [ChatSpawnFailed] when it cannot start.
  Future<ChatLiveSession> spawn(
    Chat chat,
    AcpHarnessProfile profile, {
    required ({List<String> allowed, List<String> denied}) tools,
    required void Function(AcpSessionUpdate update) onUpdate,
    required Future<Map<String, Object?>> Function(AcpPermissionRequest request)
    onPermissionRequest,
    required Future<Map<String, Object?>> Function(AcpQuestionRequest request)
    onQuestionRequest,
  }) async {
    // Granted for every session: a live session cannot gain a folder when a
    // later turn first attaches files.
    final attDirResult = await _folders.createAttachmentsDir(chat.id);
    if (attDirResult case FailureResult<String>(:final failure)) {
      throw ChatSpawnFailed(failure.message);
    }
    final hiveDisabled = await _isHiveExplicitlyDisabled(chat);
    final server = hiveDisabled ? null : _resolveHiveMcp(chat.id);
    final HiveMcpLaunch? hiveMcp;
    try {
      hiveMcp = server == null
          ? null
          : await profile.prepareHiveMcp(
              server,
              configDir: _folders.mcpDir(chat.id),
            );
    } on FileSystemException catch (error) {
      throw ChatSpawnFailed(
        'Could not prepare the hive MCP server: ${error.message}',
      );
    }
    final started = await profile.processLauncher.start(
      ProcessInvocation(
        executable: profile.executable,
        arguments: <String>[
          ...profile.buildLaunchArguments(
            attachmentsDir: attDirResult.valueOrNull,
          ),
          ...?hiveMcp?.arguments,
        ],
        workingDirectory: chat.targetPath,
        environment: hiveMcp?.environment ?? const <String, String>{},
        runId: 'chat:${chat.id}',
        nodeId: 'chat',
      ),
    );
    if (started case FailureResult<DuplexProcess>(:final failure)) {
      throw ChatSpawnFailed(failure.message);
    }
    final process = started.valueOrNull!;
    late final ChatLiveSession live;

    final client = AcpClient(
      input: process.stdout,
      output: process.stdin,
      onAgentRequest: (request) => switch (request) {
        AcpPermissionRequest() =>
          policy.answerPermission(
                request,
                fullPermissions: live.fullPermissions,
                allowedTools: live.tools.allowed,
                deniedTools: live.tools.denied,
              ) ??
              onPermissionRequest(request),
        AcpQuestionRequest() => onQuestionRequest(request),
        AcpOtherRequest() => throw AcpRpcError.methodNotFound(request.method),
      },
    );

    final stderrDone = Completer<void>();
    var stderrLength = 0;

    live =
        ChatLiveSession(
            harnessId: chat.harnessId,
            workingDirectory: chat.targetPath,
            process: process,
            client: client,
            stderrDone: stderrDone,
            fullPermissions: chat.fullPermissions,
            tools: tools,
            hiveMcpServers:
                hiveMcp?.sessionServers ?? const <AcpStdioMcpServer>[],
            hasHiveMcp: hiveMcp != null,
          )
          ..updatesSub = client.updates.listen((update) {
            if (live.discardUpdates && update is! AcpAvailableCommandsUpdate) {
              return;
            }
            onUpdate(update);
          })
          ..stderrSub = const Utf8Decoder(allowMalformed: true)
              .bind(process.stderr)
              .transform(const LineSplitter())
              .listen(
                (line) {
                  final trimmed = line.trim();
                  if (trimmed.isNotEmpty && stderrLength < _maxStderrLength) {
                    live.lastStderrLine = trimmed;
                    stderrLength += line.length;
                  }
                },
                onError: (Object _) {},
                onDone: () {
                  if (!stderrDone.isCompleted) stderrDone.complete();
                },
              );

    unawaited(
      process.exitCode.then((_) async {
        await client.done.timeout(
          ChatLiveSession.drainTimeout,
          onTimeout: () {},
        );
        await client.close();
      }),
    );

    return live;
  }

  /// Resumes, loads or creates the ACP session of [chat] in [session] and
  /// configures it. Returns the transcript to replay when a new ACP session
  /// continues a chat that already has turns.
  Future<String?> open(
    Chat chat,
    AcpHarnessProfile profile,
    ChatLiveSession session,
    ChatActiveTurn activeTurn, {
    required List<ChatBlock> priorBlocks,
    required int? restoreSeq,
  }) async {
    String? replay;
    final init = await session.client.initialize(
      clientName: 'agentic-hive',
      clientVersion: backendVersion,
      terminalOutputDelta: true,
      asyncTasks: true,
      elicitationForm: true,
      compactionUpdates: true,
    );
    session.capabilities = init.capabilities;
    // Off is the default, and the session drop announces it going away.
    if (init.capabilities.steering) {
      _timeline.emit(
        ChatEventPayload.steeringSupportChanged(
          chatId: chat.id,
          supported: true,
        ),
      );
    }
    // Granted for every session: a live session cannot gain a folder
    // when a later turn first attaches files.
    final additionalDirs = profile.buildAdditionalDirectories(
      attachmentsDir: _folders.attachmentsDir(chat.id),
    );
    final mcpServers = session.hiveMcpServers;
    final storedId = (await _timeline.chats.getExternalSessionId(chat.id))
        .valueOrNull;
    var usedNew = false;
    AcpNewSessionResult? reopened;
    final caps = init.capabilities;
    if (storedId != null && caps.resumeSession) {
      try {
        reopened = await session.client.resumeSession(
          sessionId: storedId,
          cwd: chat.targetPath,
          mcpServers: mcpServers,
          additionalDirectories: additionalDirs,
        );
      } on AcpRpcError {
        reopened = null;
      }
    }
    if (reopened == null && storedId != null && caps.loadSession) {
      session.discardUpdates = true;
      try {
        reopened = await session.client.loadSession(
          sessionId: storedId,
          cwd: chat.targetPath,
          mcpServers: mcpServers,
          additionalDirectories: additionalDirs,
        );
      } on AcpRpcError {
        reopened = null;
      } finally {
        // Flush queued session/update events before re-enabling.
        await Future<void>.delayed(Duration.zero);
        session.discardUpdates = false;
      }
    }
    if (reopened == null) {
      usedNew = true;
      reopened = await session.client.newSession(
        cwd: chat.targetPath,
        mcpServers: mcpServers,
        additionalDirectories: additionalDirs,
      );
    }
    if (usedNew) profile.reportSessionCatalog(reopened.configOptions);
    session.sessionId = reopened.sessionId;
    final setExtResult = await _timeline.chats.setExternalSessionId(
      chat.id,
      reopened.sessionId,
    );
    if (setExtResult case FailureResult<void>(:final failure)) {
      _log.warning(
        LogEvent(
          'chat.session.warning',
          fields: {'chatId': chat.id, 'message': failure.message},
        ),
      );
    }
    final useBypass = session.fullPermissions;
    session.bypass = useBypass;
    session.configOptions = await profile.configureSession(
      session.client,
      reopened,
      model: chat.model,
      effort: chat.effort,
      fullPermissions: useBypass,
      warn: (message) => _log.warning(
        LogEvent(
          'chat.session.warning',
          fields: {'chatId': chat.id, 'message': message},
        ),
      ),
    );
    if (usedNew && priorBlocks.any((b) => b.turnId != null)) {
      final attResult = await _timeline.chats.listAttachmentFiles(chat.id);
      final attMap = <String, ({String path, String fileName})>{
        if (attResult case Success(:final value))
          for (final (att, storedName) in value)
            att.id: (
              path: p.join(_folders.attachmentsDir(chat.id), storedName),
              fileName: att.fileName,
            ),
      };
      replay = buildChatTranscriptReplay(priorBlocks, attachments: attMap);
      if (priorBlocks.lastOrNull is! ChatBlockDivider) {
        final divider = ChatBlock.divider(
          id: _timeline.generateId(),
          sequence: restoreSeq ?? activeTurn.nextBlockSeq(),
          createdAt: _timeline.now(),
          kind: ChatDividerKind.sessionRestored,
        );
        await activeTurn.enqueue(() => _timeline.saveBlock(chat.id, divider));
      }
    }
    return replay;
  }

  Future<bool> _isHiveExplicitlyDisabled(Chat chat) async {
    final manager = _mcpManagers?[chat.harnessId];
    if (manager == null) return false;
    return await manager.isServerExplicitlyDisabled(
      executablePath: _harnessExecutablePath?.call(chat.harnessId),
      folderPath: chat.targetPath,
      serverName: hiveMcpServerName,
    );
  }

  AcpStdioMcpServer? _resolveHiveMcp(String chatId) {
    final factory = _hiveMcpServer;
    if (factory == null) return null;
    final server = factory(chatId);
    if (server == null) {
      _log.warning(
        LogEvent(
          'chat.session.warning',
          fields: {
            'chatId': chatId,
            'message':
                'Could not resolve hive-mcp; starting chat session without '
                'Hive MCP tools.',
          },
        ),
      );
    }
    return server;
  }
}

/// The harness process of a chat could not start.
final class ChatSpawnFailed implements Exception {
  /// Creates the exception with a user-facing [message].
  const new(this.message);

  /// Why the process could not start.
  final String message;
}
