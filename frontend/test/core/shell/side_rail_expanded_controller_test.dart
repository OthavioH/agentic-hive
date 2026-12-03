import 'dart:async';
import 'dart:io';

import 'package:agentic_hive_frontend/core/backend/platform_paths.dart';
import 'package:agentic_hive_frontend/core/shell/side_rail_expanded_controller.dart';
import 'package:agentic_hive_frontend/core/shell/side_rail_expanded_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

final class _ThrowingExpandedStore implements SideRailExpandedStore {
  @override
  Future<bool> load() async => true;

  @override
  Future<void> save(bool expanded) async {
    throw const FileSystemException('disk full');
  }
}

final class _FakeSideRailExpandedStore implements SideRailExpandedStore {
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

final class _TempPlatformPaths implements PlatformPaths {
  new(this._dir);

  final String _dir;

  @override
  p.Context get context => p.context;

  @override
  String defaultDataDir() => _dir;

  @override
  String serverInfoPath() => context.join(_dir, 'server.json');
}

void main() {
  group('SideRailExpandedController', () {
    test('defaults to true before load and applies persisted false', () async {
      final store = _FakeSideRailExpandedStore(initial: false);
      final container = ProviderContainer.test(
        overrides: [sideRailExpandedStoreProvider.overrideWithValue(store)],
      );

      expect(container.read(sideRailExpandedControllerProvider), isTrue);

      await Future<void>.delayed(Duration.zero);
      expect(container.read(sideRailExpandedControllerProvider), isFalse);
    });

    test('setExpanded updates state immediately and persists', () async {
      final store = _FakeSideRailExpandedStore();
      final container = ProviderContainer.test(
        overrides: [sideRailExpandedStoreProvider.overrideWithValue(store)],
      );

      await container
          .read(sideRailExpandedControllerProvider.notifier)
          .setExpanded(false);
      expect(container.read(sideRailExpandedControllerProvider), isFalse);

      await container
          .read(sideRailExpandedControllerProvider.notifier)
          .setExpanded(true);
      expect(container.read(sideRailExpandedControllerProvider), isTrue);
      expect(store.saved, <bool>[false, true]);
    });

    test('user toggle before load completes is not overwritten', () async {
      final pending = Completer<bool>();
      final store = _FakeSideRailExpandedStore()..pendingLoad = pending;
      final container = ProviderContainer.test(
        overrides: [sideRailExpandedStoreProvider.overrideWithValue(store)],
      );

      await container
          .read(sideRailExpandedControllerProvider.notifier)
          .setExpanded(false);

      pending.complete(true);
      await Future<void>.delayed(Duration.zero);

      expect(container.read(sideRailExpandedControllerProvider), isFalse);
    });

    test('setExpanded keeps in-memory state when save fails', () async {
      final container = ProviderContainer.test(
        overrides: [
          sideRailExpandedStoreProvider.overrideWithValue(
            _ThrowingExpandedStore(),
          ),
        ],
      );

      await container
          .read(sideRailExpandedControllerProvider.notifier)
          .setExpanded(false);

      expect(container.read(sideRailExpandedControllerProvider), isFalse);
    });
  });

  group('FileSideRailExpandedStore', () {
    test('returns true when file does not exist', () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'hive_expanded_test_',
      );
      addTearDown(() => tempDir.delete(recursive: true));

      final store = FileSideRailExpandedStore(_TempPlatformPaths(tempDir.path));
      expect(await store.load(), isTrue);
    });

    test('round-trips false and true', () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'hive_expanded_test_',
      );
      addTearDown(() => tempDir.delete(recursive: true));

      final store = FileSideRailExpandedStore(_TempPlatformPaths(tempDir.path));
      await store.save(false);
      expect(await store.load(), isFalse);

      await store.save(true);
      expect(await store.load(), isTrue);
    });

    test('returns true for malformed content', () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'hive_expanded_test_',
      );
      addTearDown(() => tempDir.delete(recursive: true));

      final file = File(p.join(tempDir.path, 'side_rail_expanded.json'));
      final store = FileSideRailExpandedStore(_TempPlatformPaths(tempDir.path));

      await file.writeAsString('{not valid json');
      expect(await store.load(), isTrue);

      await file.writeAsString('{"expanded": "no"}');
      expect(await store.load(), isTrue);

      await file.writeAsString('[]');
      expect(await store.load(), isTrue);
    });
  });
}
