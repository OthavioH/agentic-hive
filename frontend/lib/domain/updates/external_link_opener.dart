/// Opens links outside the app, in the user's default browser.
abstract interface class ExternalLinkOpener {
  /// Opens [url]; returns `false` when no browser could open it.
  Future<bool> open(Uri url);
}
