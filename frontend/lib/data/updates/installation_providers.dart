import 'dart:io';

import 'package:agentic_hive_frontend/domain/updates/installation.dart';
import 'package:path/path.dart' as p;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'installation_providers.g.dart';

/// Detects how the running app was installed from the `install_source`
/// file that `frontend/linux/packaging/build_deb.sh` writes next to the
/// executable.
@Riverpod(keepAlive: true)
Installation installation(Ref ref) {
  final marker = File(
    p.join(p.dirname(Platform.resolvedExecutable), 'install_source'),
  );
  try {
    if (marker.readAsStringSync().trim() == 'deb') {
      return const DebInstallation();
    }
  } on FileSystemException {
    // No marker: setup, archive or development build.
  }
  return const ManualInstallation();
}
