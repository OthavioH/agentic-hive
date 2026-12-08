import 'dart:async';
import 'dart:io';

import 'package:agentic_hive_frontend/core/shell/chats_section_expanded_controller.dart';
import 'package:agentic_hive_frontend/core/shell/chats_section_expanded_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final class _ThrowingExpandedStore implements ChatsSectionExpandedStore {
  @override
  Future<bool> load() async => true;

  @override
  Future<void> save(bool expanded) async {
    throw const FileSystemException('disk full');
  }
}

final class _FakeChatsSectionExpandedStore
    implements ChatsSectionExpandedStore {
  new({this.initial = true});

  bool initial;
  Completer<bool>? pendingLoad;
  final List<bool> saved = <bool>[];

  @override
  Future<bool> load() => pendingLoad?.future ?? Future<bool>.value(initial);

  @override
  Future<void> save(bool expanded) async {
    saved.add(expanded);
    initial = expanded;
  }
}

void main() {
  group('ChatsSectionExpandedController', () {
    test('defaults to true before load and applies persisted false', () async {
      final store = _FakeChatsSectionExpandedStore(initial: false);
      final container = ProviderContainer.test(
        overrides: [chatsSectionExpandedStoreProvider.overrideWithValue(store)],
      );

      expect(container.read(chatsSectionExpandedControllerProvider), isTrue);

      await Future<void>.delayed(Duration.zero);
      expect(container.read(chatsSectionExpandedControllerProvider), isFalse);
    });

    test('setExpanded updates state immediately and persists', () async {
      final store = _FakeChatsSectionExpandedStore();
      final container = ProviderContainer.test(
        overrides: [chatsSectionExpandedStoreProvider.overrideWithValue(store)],
      );

      await container
          .read(chatsSectionExpandedControllerProvider.notifier)
          .setExpanded(false);
      expect(container.read(chatsSectionExpandedControllerProvider), isFalse);

      await container
          .read(chatsSectionExpandedControllerProvider.notifier)
          .setExpanded(true);
      expect(container.read(chatsSectionExpandedControllerProvider), isTrue);
      expect(store.saved, <bool>[false, true]);
    });

    test('save failure keeps the in-memory expanded value', () async {
      final container = ProviderContainer.test(
        overrides: [
          chatsSectionExpandedStoreProvider.overrideWithValue(
            _ThrowingExpandedStore(),
          ),
        ],
      );

      await container
          .read(chatsSectionExpandedControllerProvider.notifier)
          .setExpanded(false);
      expect(container.read(chatsSectionExpandedControllerProvider), isFalse);
    });
  });
}
