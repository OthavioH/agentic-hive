import 'dart:async';

import 'package:agentic_hive_frontend/core/di/use_case_providers.dart';
import 'package:agentic_hive_frontend/domain/updates/app_release.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/updates/controllers/update_controller.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Global banner shown when a newer release of Agentic Hive exists.
class UpdateBanner extends ConsumerWidget {
  /// Creates an [UpdateBanner].
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final update = ref.watch(availableUpdateProvider).asData?.value;
    final dismissed = ref.watch(dismissedUpdateVersionProvider);
    if (update == null || dismissed == update.release.version) {
      return const SizedBox.shrink();
    }

    final release = update.release;
    final command = update.upgradeCommand;
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: EdgeInsets.only(bottom: context.hiveSpacing.space2),
      child: HiveSlideIn(
        child: HiveBanner(
          key: const ValueKey<String>('update_banner'),
          tone: HiveFeedbackTone.info,
          liveRegion: true,
          title: l10n.updateBannerTitle(release.version),
          message: command == null ? null : l10n.updateBannerAptMessage,
          detail: command == null
              ? null
              : HiveCodeBlock(
                  key: const ValueKey<String>('update_banner_command'),
                  code: command,
                  copyLabel: l10n.updateBannerCopyCommand,
                  onCopied: () => HiveToast.show(
                    context,
                    message: l10n.updateBannerCommandCopied,
                    tone: HiveToastTone.success,
                  ),
                ),
          actions: <Widget>[
            HiveButton(
              key: const ValueKey<String>('update_banner_open'),
              label: l10n.updateBannerOpen,
              variant: HiveButtonVariant.secondary,
              size: HiveButtonSize.small,
              onPressed: () => unawaited(_openRelease(context, ref, release)),
            ),
          ],
          onDismiss: () => ref
              .read(dismissedUpdateVersionProvider.notifier)
              .dismiss(release),
          dismissSemanticLabel: l10n.updateBannerDismiss,
        ),
      ),
    );
  }

  Future<void> _openRelease(
    BuildContext context,
    WidgetRef ref,
    AppRelease release,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final opened = await ref.read(openExternalLinkUseCaseProvider)(release.url);
    if (opened || !context.mounted) return;
    HiveToast.show(
      context,
      message: l10n.updateBannerOpenError(release.url.toString()),
      tone: HiveToastTone.danger,
    );
  }
}
