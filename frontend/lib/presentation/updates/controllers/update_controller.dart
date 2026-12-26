import 'package:agentic_hive_frontend/core/backend/app_version_provider.dart';
import 'package:agentic_hive_frontend/core/di/use_case_providers.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/updates/app_release.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'update_controller.g.dart';

/// A release newer than the running app, or `null` when the app is up to
/// date, the check is off in Settings, or GitHub could not be reached.
///
/// Checked once per backend connection while the shell shows the banner, so
/// a new value of the Settings toggle applies on the next app start.
@riverpod
Future<AppRelease?> availableUpdate(Ref ref) async {
  final version = ref.watch(appVersionProvider);
  if (version == null) return null;

  final settings = await ref.read(getSettingsProvider)();
  if (settings case Success(:final value) when value.updateChecks) {
    final result = await ref.read(checkForUpdateUseCaseProvider)(version);
    return result.valueOrNull;
  }
  return null;
}

/// Version whose update banner the user dismissed in this session.
@Riverpod(keepAlive: true)
class DismissedUpdateVersion extends _$DismissedUpdateVersion {
  @override
  String? build() => null;

  /// Hides the banner for [release] until the app restarts.
  void dismiss(AppRelease release) => state = release.version;
}
