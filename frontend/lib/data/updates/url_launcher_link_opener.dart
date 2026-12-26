import 'package:agentic_hive_frontend/domain/updates/external_link_opener.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:url_launcher/url_launcher.dart';

part 'url_launcher_link_opener.g.dart';

/// [ExternalLinkOpener] backed by `url_launcher`.
final class UrlLauncherLinkOpener implements ExternalLinkOpener {
  /// Creates a [UrlLauncherLinkOpener].
  const new();

  @override
  Future<bool> open(Uri url) async {
    try {
      return await launchUrl(url, mode: LaunchMode.externalApplication);
    } on Object {
      return false;
    }
  }
}

/// Provides the [ExternalLinkOpener].
@Riverpod(keepAlive: true)
ExternalLinkOpener externalLinkOpener(Ref ref) => const UrlLauncherLinkOpener();
