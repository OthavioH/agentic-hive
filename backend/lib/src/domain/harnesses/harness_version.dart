/// Extracts the first semantic version in [text], or `null` when there is none.
String? parseSemver(String text) => _semverPattern.firstMatch(text)?.group(1);

/// Whether [version] is at or above [minimum], comparing numeric components.
///
/// A pre-release sorts below the same triple without one (SemVer). Build
/// metadata is ignored. A malformed version is never at least [minimum].
bool isVersionAtLeast(String version, String minimum) {
  final current = _parseTriple(version);
  final floor = _parseTriple(minimum);
  if (current == null || floor == null) return false;

  for (var i = 0; i < 3; i++) {
    if (current.numbers[i] != floor.numbers[i]) {
      return current.numbers[i] > floor.numbers[i];
    }
  }
  return !current.prerelease || floor.prerelease;
}

final _semverPattern = RegExp(r'\bv?(\d+\.\d+\.\d+(?:[-+][0-9A-Za-z.-]+)?)\b');

({List<int> numbers, bool prerelease})? _parseTriple(String version) {
  final withoutBuild = version.split('+').first;
  final dash = withoutBuild.indexOf('-');
  final core = dash == -1 ? withoutBuild : withoutBuild.substring(0, dash);
  final parts = core.split('.');
  if (parts.length != 3) return null;
  final numbers = [for (final part in parts) int.tryParse(part)];
  if (numbers.contains(null)) return null;
  return (numbers: [for (final n in numbers) n!], prerelease: dash != -1);
}
