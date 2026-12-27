import 'dart:io';

import 'package:agentic_hive_frontend/core/backend/platform_paths.dart';
import 'package:agentic_hive_frontend/core/preferences/chat_review_diff_layout.dart';
import 'package:agentic_hive_frontend/core/preferences/chat_review_diff_layout_controller.dart';
import 'package:agentic_hive_frontend/core/preferences/chat_review_diff_layout_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  group('FileChatReviewDiffLayoutStore', () {
    late Directory tempDir;
    late FileChatReviewDiffLayoutStore store;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('diff_layout_store_');
      store = FileChatReviewDiffLayoutStore(_FixedPaths(tempDir.path));
    });

    tearDown(() async {
      if (tempDir.existsSync()) await tempDir.delete(recursive: true);
    });

    test('defaults to unified when file is missing or corrupt', () async {
      expect(await store.load(), ChatReviewDiffLayout.unified);
      File(p.join(tempDir.path, 'chat_review_diff_layout.json'))
          .writeAsStringSync('{not json');
      expect(await store.load(), ChatReviewDiffLayout.unified);
    });

    test('persists and restores sideBySide and unified', () async {
      await store.save(ChatReviewDiffLayout.sideBySide);
      expect(await store.load(), ChatReviewDiffLayout.sideBySide);

      await store.save(ChatReviewDiffLayout.unified);
      expect(await store.load(), ChatReviewDiffLayout.unified);
    });
  });

  group('ChatReviewDiffLayoutController', () {
    test('loads saved layout on startup and remembers updates', () async {
      final store = _MemoryLayoutStore(ChatReviewDiffLayout.sideBySide);
      final container = ProviderContainer.test(
        overrides: [chatReviewDiffLayoutStoreProvider.overrideWithValue(store)],
      )..read(chatReviewDiffLayoutControllerProvider);
      await Future<void>.delayed(Duration.zero);
      expect(
        container.read(chatReviewDiffLayoutControllerProvider),
        ChatReviewDiffLayout.sideBySide,
      );

      final notifier = container.read(
        chatReviewDiffLayoutControllerProvider.notifier,
      );
      await notifier.setLayout(ChatReviewDiffLayout.unified);
      expect(
        container.read(chatReviewDiffLayoutControllerProvider),
        ChatReviewDiffLayout.unified,
      );
      expect(store.saved, ChatReviewDiffLayout.unified);
    });
  });
}

final class _FixedPaths implements PlatformPaths {
  const new(this._dir);
  final String _dir;

  @override
  p.Context get context => p.context;

  @override
  String defaultDataDir() => _dir;

  @override
  String serverInfoPath() => p.join(_dir, 'server.json');
}

final class _MemoryLayoutStore implements ChatReviewDiffLayoutStore {
  new(this.saved);

  ChatReviewDiffLayout saved;

  @override
  Future<ChatReviewDiffLayout> load() async => saved;

  @override
  Future<void> save(ChatReviewDiffLayout layout) async {
    saved = layout;
  }
}
