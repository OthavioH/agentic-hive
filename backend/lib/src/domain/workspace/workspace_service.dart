import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_folder_store.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_repository.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_session_manager.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_capabilities_service.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_repository.dart';
import 'package:agentic_hive_backend/src/util/canonical_folder.dart';
import 'package:agentic_hive_backend/src/util/ids.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;

/// Domain service for registering, listing, renaming and unregistering
/// [Workspace]s (ADR 0025).
///
/// A workspace has exactly one root folder, unique across workspaces. Non-git
/// folders are valid. Unregistering never deletes files.
final class WorkspaceService {
  /// Creates a workspace service.
  new({
    required this._workspaces,
    required this._capabilities,
    this._chats,
    this._chatFolders,
    this._chatSessions,
    String Function()? generateId,
    DateTime Function()? now,
    p.Context? pathContext,
  }) : _generateId = generateId ?? randomId,
       _now = now ?? _utcNow,
       _path = pathContext ?? p.context;

  static DateTime _utcNow() => DateTime.now().toUtc();

  final WorkspaceRepository _workspaces;
  final WorkspaceCapabilitiesService _capabilities;
  final ChatRepository? _chats;
  final ChatFolderStore? _chatFolders;
  final ChatSessionManager? _chatSessions;
  final String Function() _generateId;
  final DateTime Function() _now;
  final p.Context _path;

  /// Registers the folder in [request]; the name defaults to the folder name
  /// and git is auto-detected.
  Future<Result<Workspace>> create(CreateWorkspaceRequest request) async {
    final rootPath = _validateRoot(request.rootPath);
    if (rootPath case FailureResult<String>(:final failure)) {
      return FailureResult(failure);
    }
    final root = rootPath.valueOrNull!;

    String name;
    final requestedName = request.name?.trim();
    if (requestedName == null) {
      name = _defaultName(root);
    } else if (requestedName.isEmpty) {
      return const FailureResult(
        ValidationFailure('Field "name" must not be blank.'),
      );
    } else {
      name = requestedName;
    }
    return await _register(root, name);
  }

  /// Lists every registered workspace.
  Future<Result<List<Workspace>>> list() => _workspaces.list();

  /// Loads workspace [id].
  Future<Result<Workspace>> get(String id) => _workspaces.getById(id);

  /// Renames workspace [id].
  Future<Result<Workspace>> rename(
    String id,
    UpdateWorkspaceRequest request,
  ) async {
    final name = request.name.trim();
    if (name.isEmpty) {
      return const FailureResult(
        ValidationFailure('Field "name" must not be blank.'),
      );
    }
    return await _workspaces.rename(id, name: name, updatedAt: _now());
  }

  /// Unregisters workspace [id]. Files in the workspace and worktrees are
  /// never touched; only Agentic Hive's own chat folders are removed. Refused
  /// with a conflict while any of its runs is active.
  Future<Result<void>> unregister(String id) async {
    var chatIds = const <String>[];
    if (_chats case final chats?) {
      final idsResult = await chats.listIdsForWorkspace(id);
      if (idsResult case FailureResult<List<String>>(:final failure)) {
        return FailureResult(failure);
      }
      chatIds = idsResult.valueOrNull!;
    }
    if (_chatSessions case final sessions?) {
      for (final chatId in chatIds) {
        final ended = await sessions.end(chatId);
        if (ended case FailureResult<void>(:final failure)) {
          return FailureResult(failure);
        }
      }
    }
    final deleted = await _workspaces.delete(id);
    if (deleted.isSuccess) {
      if (_chatSessions case final sessions?) {
        for (final chatId in chatIds) {
          // A turn may have started just before the delete.
          await sessions.end(chatId);
        }
      }
      if (_chatFolders case final folders?) {
        for (final chatId in chatIds) {
          await folders.deleteChatBestEffort(chatId);
        }
      }
    }
    return deleted;
  }

  Future<Result<Workspace>> _register(String root, String name) async {
    final existing = await _findByRoot(root);
    if (existing case FailureResult<Workspace?>(:final failure)) {
      return FailureResult(failure);
    }
    if (existing.valueOrNull != null) {
      return FailureResult(
        ConflictFailure('A workspace is already registered for "$root".'),
      );
    }

    final capabilities = await _capabilities.getCapabilities(path: root);
    if (capabilities case FailureResult<WorkspaceCapabilities>(
      :final failure,
    )) {
      return FailureResult(failure);
    }
    final now = _now().toUtc();
    return await _workspaces.create(
      Workspace(
        id: _generateId(),
        name: name,
        rootPath: root,
        isGit: capabilities.valueOrNull!.isGitRepo,
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  Future<Result<Workspace?>> _findByRoot(String root) async {
    final all = await _workspaces.list();
    if (all case FailureResult<List<Workspace>>(:final failure)) {
      return FailureResult(failure);
    }
    final key = canonicalFolder(root, _path);
    for (final workspace in all.valueOrNull!) {
      if (canonicalFolder(workspace.rootPath, _path) == key) {
        return Success(workspace);
      }
    }
    return const Success(null);
  }

  Result<String> _validateRoot(String rawPath) {
    final trimmed = rawPath.trim();
    if (trimmed.isEmpty) {
      return const FailureResult(
        ValidationFailure('Field "rootPath" must not be blank.'),
      );
    }
    if (!_path.isAbsolute(trimmed)) {
      return const FailureResult(
        ValidationFailure('Field "rootPath" must be an absolute path.'),
      );
    }
    if (!Directory(trimmed).existsSync()) {
      return FailureResult(
        ValidationFailure('Folder "$trimmed" does not exist.'),
      );
    }
    return Success(_path.normalize(trimmed));
  }

  String _defaultName(String root) {
    final name = _path.basename(root);
    return name.isEmpty ? root : name;
  }
}
