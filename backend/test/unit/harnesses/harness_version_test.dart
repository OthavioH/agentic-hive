import 'package:agentic_hive_backend/src/domain/harnesses/harness_version.dart';
import 'package:test/test.dart';

void main() {
  group('isVersionAtLeast', () {
    test('compares numerically per component', () {
      expect(isVersionAtLeast('1.4.9', '1.5.0'), isFalse);
      expect(isVersionAtLeast('1.5.0', '1.5.0'), isTrue);
      expect(isVersionAtLeast('1.10.0', '1.5.0'), isTrue);
      expect(isVersionAtLeast('0.112.9', '0.113.0'), isFalse);
      expect(isVersionAtLeast('0.113.0', '0.113.0'), isTrue);
      expect(isVersionAtLeast('2.12.0', '2.12.1'), isFalse);
      expect(isVersionAtLeast('2.12.1', '2.12.1'), isTrue);
      expect(isVersionAtLeast('3.0.0', '2.12.1'), isTrue);
    });

    test('sorts a pre-release below its release', () {
      expect(isVersionAtLeast('1.5.0-rc.1', '1.5.0'), isFalse);
      expect(isVersionAtLeast('1.5.1-rc.1', '1.5.0'), isTrue);
    });

    test('ignores build metadata', () {
      expect(isVersionAtLeast('1.5.0+build.7', '1.5.0'), isTrue);
    });

    test('returns false for a malformed version', () {
      expect(isVersionAtLeast('one.two', '1.5.0'), isFalse);
    });
  });

  group('parseSemver', () {
    test('extracts a pre-release version after a prefix', () {
      expect(parseSemver('Antigravity v1.4.2-beta.1'), '1.4.2-beta.1');
    });

    test('extracts a plain version followed by a newline', () {
      expect(parseSemver('codex-acp 2.12.1\n'), '2.12.1');
    });

    test('returns null when there is no version', () {
      expect(parseSemver('usage: codex-acp [options]'), isNull);
    });
  });
}
