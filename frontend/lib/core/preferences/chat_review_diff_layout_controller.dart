import 'dart:async';

import 'package:agentic_hive_frontend/core/preferences/chat_review_diff_layout.dart';
import 'package:agentic_hive_frontend/core/preferences/chat_review_diff_layout_store.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'chat_review_diff_layout_controller.g.dart';

/// Manages the user's preferred diff layout (unified or side-by-side) and
/// persists it locally across sessions.
@Riverpod(keepAlive: true)
class ChatReviewDiffLayoutController extends _$ChatReviewDiffLayoutController {
  bool _hasUserSelection = false;

  @override
  ChatReviewDiffLayout build() {
    _hasUserSelection = false;
    unawaited(Future<void>.microtask(_loadSavedPreference));
    return ChatReviewDiffLayout.unified;
  }

  Future<void> _loadSavedPreference() async {
    final loaded = await ref.read(chatReviewDiffLayoutStoreProvider).load();
    if (!ref.mounted || _hasUserSelection) return;
    state = loaded;
  }

  /// Switches to [layout] and persists the choice locally.
  Future<void> setLayout(ChatReviewDiffLayout layout) async {
    _hasUserSelection = true;
    state = layout;
    try {
      await ref.read(chatReviewDiffLayoutStoreProvider).save(layout);
    } on Object {
      // Keep the active in-memory selection if local persistence fails.
    }
  }
}
