import 'package:agentic_hive_frontend/domain/updates/external_link_opener.dart';

/// Opens a link, such as a release page, in the user's default browser.
final class OpenExternalLinkUseCase {
  /// Creates an [OpenExternalLinkUseCase].
  const new(this._opener);

  final ExternalLinkOpener _opener;

  /// Opens [url]; returns `false` when no browser could open it.
  Future<bool> call(Uri url) => _opener.open(url);
}
