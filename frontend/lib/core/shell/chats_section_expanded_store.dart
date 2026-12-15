import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_frontend/core/backend/platform_paths.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'chats_section_expanded_store.g.dart';

/// Persistence abstraction for the locally stored Chats section expanded
/// state.
abstract interface class ChatsSectionExpandedStore {
  /// Loads the persisted expanded state, defaulting to `true` when unset or
  /// unreadable.
  Future<bool> load();

  /// Persists [expanded] locally.
  Future<void> save(bool expanded);
}

/// File-backed [ChatsSectionExpandedStore] writing
/// `chats_section_expanded.json` inside [PlatformPaths.defaultDataDir].
final class FileChatsSectionExpandedStore implements ChatsSectionExpandedStore {
  /// Creates a [FileChatsSectionExpandedStore].
  const new(this._platformPaths);

  static const String _fileName = 'chats_section_expanded.json';

  final PlatformPaths _platformPaths;

  File get _file => File(
    _platformPaths.context.join(_platformPaths.defaultDataDir(), _fileName),
  );

  @override
  Future<bool> load() async {
    try {
      final file = _file;
      if (!file.existsSync()) return true;
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, Object?>) {
        final expanded = decoded['expanded'];
        if (expanded is bool) return expanded;
      }
      return true;
    } on Object {
      return true;
    }
  }

  @override
  Future<void> save(bool expanded) async {
    final file = _file;
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode(<String, bool>{'expanded': expanded}));
  }
}

/// Provides the local [ChatsSectionExpandedStore].
@Riverpod(keepAlive: true)
ChatsSectionExpandedStore chatsSectionExpandedStore(Ref ref) =>
    FileChatsSectionExpandedStore(currentPlatformPaths());
