import 'package:agentic_hive_frontend/domain/updates/app_release.dart';
import 'package:agentic_hive_frontend/domain/updates/installation.dart';

/// Gives the shell command that upgrades this installation, if it has one.
final class GetUpgradeCommandUseCase {
  /// Creates a [GetUpgradeCommandUseCase].
  const new(this._installation);

  final Installation _installation;

  /// Returns the command that upgrades to [release], or `null`.
  String? call(AppRelease release) => _installation.upgradeCommand(release);
}
