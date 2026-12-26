import 'package:agentic_hive_frontend/domain/updates/app_release.dart';

/// How this copy of the app was installed, which decides how it upgrades.
abstract interface class Installation {
  /// Shell command that upgrades to [release], or `null` when the user
  /// upgrades by downloading from the release page.
  String? upgradeCommand(AppRelease release);
}

/// Installed by the setup or extracted from an archive: upgrade from the
/// release page.
final class ManualInstallation implements Installation {
  /// Creates a [ManualInstallation].
  const new();

  @override
  String? upgradeCommand(AppRelease release) => null;
}

/// Installed from the `.deb` package: upgrade with `apt`.
final class DebInstallation implements Installation {
  /// Creates a [DebInstallation].
  const new();

  static const String _assetSuffix = '-linux-x64.deb';

  // The name and URL are pasted into a shell, so allow no shell syntax.
  static final RegExp _safeName = RegExp(r'^[A-Za-z0-9._+-]+$');

  @override
  String? upgradeCommand(AppRelease release) {
    for (final MapEntry(key: name, value: url) in release.assets.entries) {
      final link = url.toString();
      if (name.endsWith(_assetSuffix) &&
          _safeName.hasMatch(name) &&
          !link.contains("'")) {
        return "wget -O $name '$link' && sudo apt install ./$name";
      }
    }
    return null;
  }
}
