import 'dart:async';

import 'package:agentic_hive_frontend/core/shell/chats_section_expanded_store.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'chats_section_expanded_controller.g.dart';

/// Manages whether the Chats rail section is expanded and persists changes
/// locally.
@Riverpod(keepAlive: true)
class ChatsSectionExpandedController extends _$ChatsSectionExpandedController {
  bool _hasUserSelection = false;

  @override
  bool build() {
    _hasUserSelection = false;
    unawaited(Future<void>.microtask(_loadSaved));
    return true;
  }

  Future<void> _loadSaved() async {
    final loaded = await ref.read(chatsSectionExpandedStoreProvider).load();
    if (!ref.mounted || _hasUserSelection) return;
    state = loaded;
  }

  /// Updates the expanded state immediately and persists it locally.
  Future<void> setExpanded(bool expanded) async {
    _hasUserSelection = true;
    state = expanded;
    try {
      await ref.read(chatsSectionExpandedStoreProvider).save(expanded);
    } on Object {
      // Keep the active in-memory expanded state if local persistence fails.
    }
  }
}
