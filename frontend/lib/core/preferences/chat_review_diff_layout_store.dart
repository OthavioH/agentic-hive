import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_frontend/core/backend/platform_paths.dart';
import 'package:agentic_hive_frontend/core/preferences/chat_review_diff_layout.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'chat_review_diff_layout_store.g.dart';

/// Persistence abstraction for [ChatReviewDiffLayout].
abstract interface class ChatReviewDiffLayoutStore {
  /// Loads the persisted diff layout, defaulting to
  /// [ChatReviewDiffLayout.unified] when unset or unreadable.
  Future<ChatReviewDiffLayout> load();

  /// Persists [layout] locally.
  Future<void> save(ChatReviewDiffLayout layout);
}

/// File-backed [ChatReviewDiffLayoutStore] writing
/// `chat_review_diff_layout.json` inside [PlatformPaths.defaultDataDir].
final class FileChatReviewDiffLayoutStore implements ChatReviewDiffLayoutStore {
  /// Creates a [FileChatReviewDiffLayoutStore].
  const new(this._platformPaths);

  static const String _fileName = 'chat_review_diff_layout.json';

  final PlatformPaths _platformPaths;

  File get _file => File(
    _platformPaths.context.join(_platformPaths.defaultDataDir(), _fileName),
  );

  @override
  Future<ChatReviewDiffLayout> load() async {
    try {
      final file = _file;
      if (!file.existsSync()) return ChatReviewDiffLayout.unified;
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, Object?>) {
        final layout = decoded['layout'];
        if (layout == ChatReviewDiffLayout.sideBySide.name) {
          return ChatReviewDiffLayout.sideBySide;
        }
      }
      return ChatReviewDiffLayout.unified;
    } on Object {
      return ChatReviewDiffLayout.unified;
    }
  }

  @override
  Future<void> save(ChatReviewDiffLayout layout) async {
    final file = _file;
    await file.parent.create(recursive: true);
    await file.writeAsString(
      jsonEncode(<String, String>{'layout': layout.name}),
    );
  }
}

/// Provides the local [ChatReviewDiffLayoutStore].
@Riverpod(keepAlive: true)
ChatReviewDiffLayoutStore chatReviewDiffLayoutStore(Ref ref) =>
    FileChatReviewDiffLayoutStore(currentPlatformPaths());
