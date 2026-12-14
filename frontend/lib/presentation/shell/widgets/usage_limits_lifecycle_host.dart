import 'dart:async';

import 'package:agentic_hive_frontend/presentation/overview/controllers/usage_limits_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Zero-size host that triggers a silent usage limits stale check when the
/// application window regains focus.
class UsageLimitsLifecycleHost extends ConsumerStatefulWidget {
  /// Creates a [UsageLimitsLifecycleHost].
  const new({super.key});

  @override
  ConsumerState<UsageLimitsLifecycleHost> createState() =>
      _UsageLimitsLifecycleHostState();
}

class _UsageLimitsLifecycleHostState
    extends ConsumerState<UsageLimitsLifecycleHost> {
  late final AppLifecycleListener _lifecycleListener;

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(
      onResume: () => unawaited(
        ref.read(usageLimitsControllerProvider.notifier).onWindowResumed(),
      ),
    );
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
