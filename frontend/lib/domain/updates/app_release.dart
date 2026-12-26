/// A published release of Agentic Hive.
final class AppRelease {
  /// Creates an [AppRelease].
  const new({
    required this.version,
    required this.url,
    this.assets = const <String, Uri>{},
  });

  /// Release version as `X.Y.Z`, without the tag's leading `v`.
  final String version;

  /// Release page where the installers can be downloaded.
  final Uri url;

  /// Downloadable files of the release, by file name.
  final Map<String, Uri> assets;
}
