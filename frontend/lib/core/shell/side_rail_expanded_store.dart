import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_frontend/core/backend/platform_paths.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'side_rail_expanded_store.g.dart';

/// Persistence abstraction for the locally stored side-rail expanded state.
abstract interface class SideRailExpandedStore {
  /// Loads the persisted expanded state, defaulting to `true` when unset or
  /// unreadable.
  Future<bool> load();

  /// Persists [expanded] locally.
  Future<void> save(bool expanded);
}

/// File-backed [SideRailExpandedStore] writing `side_rail_expanded.json`
/// inside [PlatformPaths.defaultDataDir].
final class FileSideRailExpandedStore implements SideRailExpandedStore {
  /// Creates a [FileSideRailExpandedStore].
  const new(this._platformPaths);

  static const String _fileName = 'side_rail_expanded.json';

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

/// Provides the local [SideRailExpandedStore].
@Riverpod(keepAlive: true)
SideRailExpandedStore sideRailExpandedStore(Ref ref) =>
    FileSideRailExpandedStore(currentPlatformPaths());
