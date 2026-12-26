import 'package:agentic_hive_frontend/core/backend/app_version_provider.dart';
import 'package:agentic_hive_frontend/core/di/use_case_providers.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/updates/github_release_repository.dart';
import 'package:agentic_hive_frontend/data/updates/installation_providers.dart';
import 'package:agentic_hive_frontend/data/updates/url_launcher_link_opener.dart';
import 'package:agentic_hive_frontend/domain/settings/get_settings.dart';
import 'package:agentic_hive_frontend/domain/settings/settings_repository.dart';
import 'package:agentic_hive_frontend/domain/updates/app_release.dart';
import 'package:agentic_hive_frontend/domain/updates/external_link_opener.dart';
import 'package:agentic_hive_frontend/domain/updates/installation.dart';
import 'package:agentic_hive_frontend/domain/updates/release_repository.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/updates/controllers/update_controller.dart';
import 'package:agentic_hive_frontend/presentation/updates/widgets/update_banner.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// Longer than any toast stays on screen.
const int _toastLifetimeSeconds = 10;

final _release = AppRelease(
  version: '0.7.0',
  url: Uri.parse(
    'https://github.com/OthavioH/agentic-hive/releases/tag/v0.7.0',
  ),
  assets: <String, Uri>{
    'agentic-hive-0.7.0-linux-x64.deb': Uri.parse(
      'https://github.com/OthavioH/agentic-hive/releases/download/v0.7.0/'
      'agentic-hive-0.7.0-linux-x64.deb',
    ),
  },
);

final class _FakeSettingsRepository implements SettingsRepository {
  new({required this.updateChecks});

  final bool updateChecks;

  @override
  Future<Result<AppSettings>> getSettings() async => Success(
    AppSettings(
      effectiveAgentsDir: '/agents',
      defaultAgentsDir: '/agents',
      updateChecks: updateChecks,
    ),
  );

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeReleaseRepository implements ReleaseRepository {
  int calls = 0;

  @override
  Future<Result<List<AppRelease>>> listReleases() async {
    calls++;
    return Success(<AppRelease>[_release]);
  }
}

final class _FakeLinkOpener implements ExternalLinkOpener {
  new({required this.succeeds});

  final bool succeeds;
  final List<Uri> opened = <Uri>[];

  @override
  Future<bool> open(Uri url) async {
    opened.add(url);
    return succeeds;
  }
}

Future<void> _pumpBanner(
  WidgetTester tester, {
  required _FakeLinkOpener opener,
  String? upgradeCommand,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        availableUpdateProvider.overrideWith(
          (ref) async => AvailableUpdate(
            release: _release,
            upgradeCommand: upgradeCommand,
          ),
        ),
        externalLinkOpenerProvider.overrideWithValue(opener),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: HiveTheme.dark(),
        home: const Scaffold(body: UpdateBanner()),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('availableUpdate', () {
    ProviderContainer containerWith({
      required bool updateChecks,
      required _FakeReleaseRepository releases,
    }) => ProviderContainer.test(
      overrides: [
        appVersionProvider.overrideWithValue('0.6.0'),
        getSettingsProvider.overrideWithValue(
          GetSettings(_FakeSettingsRepository(updateChecks: updateChecks)),
        ),
        releaseRepositoryProvider.overrideWithValue(releases),
      ],
    );

    test('returns the newer release when update checks are on', () async {
      final releases = _FakeReleaseRepository();
      final container = containerWith(updateChecks: true, releases: releases);

      final update = await container.read(availableUpdateProvider.future);

      expect(update?.release.version, '0.7.0');
      expect(update?.upgradeCommand, isNull);
    });

    test('adds the apt command for a .deb installation', () async {
      final container = ProviderContainer.test(
        overrides: [
          appVersionProvider.overrideWithValue('0.6.0'),
          getSettingsProvider.overrideWithValue(
            GetSettings(_FakeSettingsRepository(updateChecks: true)),
          ),
          releaseRepositoryProvider.overrideWithValue(_FakeReleaseRepository()),
          installationProvider.overrideWithValue(const DebInstallation()),
        ],
      );

      final update = await container.read(availableUpdateProvider.future);

      expect(update?.upgradeCommand, contains('sudo apt install'));
    });

    test('never contacts GitHub when update checks are off', () async {
      final releases = _FakeReleaseRepository();
      final container = containerWith(updateChecks: false, releases: releases);

      final update = await container.read(availableUpdateProvider.future);

      expect(update, isNull);
      expect(releases.calls, 0);
    });
  });

  group('UpdateBanner', () {
    testWidgets('shows the version and opens the release page', (tester) async {
      final opener = _FakeLinkOpener(succeeds: true);
      await _pumpBanner(tester, opener: opener);

      final banner = tester.widget<HiveBanner>(
        find.byKey(const ValueKey<String>('update_banner')),
      );
      expect(banner.title, 'Agentic Hive 0.7.0 is available.');

      await tester.tap(
        find.byKey(const ValueKey<String>('update_banner_open')),
      );
      await tester.pumpAndSettle();

      expect(opener.opened, <Uri>[_release.url]);
    });

    testWidgets('shows the link in a toast when no browser opens', (
      tester,
    ) async {
      await _pumpBanner(tester, opener: _FakeLinkOpener(succeeds: false));

      await tester.tap(
        find.byKey(const ValueKey<String>('update_banner_open')),
      );
      await tester.pump();

      expect(find.textContaining(_release.url.toString()), findsOneWidget);
      await tester.pumpAndSettle(
        const Duration(seconds: _toastLifetimeSeconds),
      );
    });

    testWidgets('shows no command for a manual installation', (tester) async {
      await _pumpBanner(tester, opener: _FakeLinkOpener(succeeds: true));

      expect(
        find.byKey(const ValueKey<String>('update_banner_command')),
        findsNothing,
      );
    });

    testWidgets('shows the apt command and the release link for a .deb', (
      tester,
    ) async {
      const command = 'wget -O a.deb https://x && sudo apt install ./a.deb';
      await _pumpBanner(
        tester,
        opener: _FakeLinkOpener(succeeds: true),
        upgradeCommand: command,
      );

      expect(
        find.text('To upgrade, run this command in a terminal:'),
        findsOneWidget,
      );
      final block = tester.widget<HiveCodeBlock>(
        find.byKey(const ValueKey<String>('update_banner_command')),
      );
      expect(block.code, command);
      expect(
        find.byKey(const ValueKey<String>('update_banner_open')),
        findsOneWidget,
      );
    });

    testWidgets('dismiss hides the banner', (tester) async {
      await _pumpBanner(tester, opener: _FakeLinkOpener(succeeds: true));

      await tester.tap(find.bySemanticsLabel('Dismiss new version notice'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('update_banner')), findsNothing);
    });
  });
}
